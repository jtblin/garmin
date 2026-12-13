"""Tests for deterministic physiology math, Garmin unit normalization, and dive gates."""

from __future__ import annotations

from datetime import UTC, date, datetime, timedelta
from zoneinfo import ZoneInfo

import pytest

from run_coach.models import (
    AthleteProfile,
    ClearanceTier,
    DiveSummary,
    RunSummary,
    VolumeTier,
)
from run_coach.physiology import (
    classify_volume_tier,
    compute_pace_bands,
    compute_volume_14d_km,
    evaluate_clearance,
    parse_garmin_dive,
    parse_garmin_run,
)

BKK = ZoneInfo("Asia/Bangkok")


def test_compute_pace_bands_vma_14() -> None:
    bands = compute_pace_bands(14.0)
    assert set(bands.keys()) == {
        "post_dive_flush",
        "easy_ef",
        "sub_t_short",
        "sub_t_long",
        "ae_vma",
    }
    for band in bands.values():
        assert band.fast_ms > band.slow_ms > 0

    assert bands["post_dive_flush"].format_range() == "6:36–7:09 /km"
    assert bands["easy_ef"].format_range() == "5:57–6:36 /km"
    assert bands["sub_t_short"].format_range() == "4:56–5:06 /km"
    assert bands["sub_t_long"].format_range() == "5:06–5:17 /km"
    assert bands["ae_vma"].format_range() == "4:05–4:31 /km"


def test_parse_garmin_dive_converts_real_units() -> None:
    raw = {
        "activityId": 25368455582,
        "activityName": "Secret Island Dive Site",
        "activityType": {"typeKey": "single_gas_diving"},
        "startTimeGMT": "2026-12-12 03:32:33",
        "endTimeGMT": "2026-12-12 04:26:24",
        "duration": 3231.051,
        "bottomTime": 2929.247,
        "maxDepth": 1594.2,
        "avgDepth": 1162.8,
        "surfaceInterval": 9018000.0,
        "decoDive": False,
        "endLatitude": 8.64,
        "endLongitude": 98.19,
        "summarizedDiveInfo": {
            "summarizedDiveGases": [{"oxygenContent": 21, "heliumContent": 0}]
        },
    }
    dive = parse_garmin_dive(raw)
    assert dive is not None
    assert dive.is_scuba is True
    assert dive.end_utc == datetime(2026, 12, 12, 4, 26, 24, tzinfo=UTC)
    assert dive.max_depth_m == pytest.approx(15.942, rel=1e-4)
    assert dive.avg_depth_m == pytest.approx(11.628, rel=1e-4)
    assert dive.bottom_time_min == pytest.approx(2929.247 / 60.0, rel=1e-4)
    assert dive.surface_interval_min == pytest.approx(150.3, rel=1e-4)
    assert dive.deco_dive is False
    assert dive.oxygen_pct == 21
    assert not hasattr(dive, "endLatitude")
    assert not hasattr(dive, "activityName")


def test_parse_garmin_dive_apnea_and_missing_fields() -> None:
    raw = {
        "activityId": 999,
        "activityType": {"typeKey": "apnea_diving"},
        "startTimeGMT": "2026-12-12 06:00:00",
        "duration": 1800.0,
    }
    dive = parse_garmin_dive(raw)
    assert dive is not None
    assert dive.is_scuba is False
    assert dive.end_utc == datetime(2026, 12, 12, 6, 30, 0, tzinfo=UTC)
    assert dive.max_depth_m == 0.0
    assert dive.surface_interval_min is None
    assert dive.oxygen_pct is None


def test_parse_garmin_run_scrubs_location() -> None:
    raw = {
        "activityId": 25378320270,
        "activityName": "Phuket Running",
        "activityType": {"typeKey": "running"},
        "startTimeGMT": "2026-12-13 02:20:03",
        "startTimeLocal": "2026-12-13 09:20:03",
        "distance": 980.0,
        "duration": 420.0,
        "startLatitude": 7.89,
        "startLongitude": 98.39,
    }
    run = parse_garmin_run(raw, "Asia/Bangkok")
    assert run is not None
    assert run.local_date == date(2026, 12, 13)
    assert run.distance_km == pytest.approx(0.98)
    assert run.duration_min == pytest.approx(7.0)
    assert run.avg_pace_sec_per_km == pytest.approx(420.0 / 0.98)
    assert not hasattr(run, "activityName")
    assert not hasattr(run, "startLatitude")


def _make_scuba_dive(
    end_local: datetime, *, depth_m: float = 20.0, deco: bool = False, aid: int = 1
) -> DiveSummary:
    return DiveSummary(
        activity_id=aid,
        activity_type="single_gas_diving",
        is_scuba=True,
        end_utc=end_local.astimezone(UTC),
        duration_min=50.0,
        bottom_time_min=45.0,
        max_depth_m=depth_m,
        avg_depth_m=12.0,
        surface_interval_min=90.0,
        deco_dive=deco,
        oxygen_pct=21,
    )


def test_evaluate_clearance_tiers() -> None:
    profile = AthleteProfile(vma_kmh=14.0)
    run_dt = datetime(2026, 12, 13, 7, 30, tzinfo=BKK)

    # No dives -> GREEN
    assert evaluate_clearance([], run_dt, profile).tier == ClearanceTier.GREEN

    # < 12h -> RED
    d_8h = _make_scuba_dive(run_dt - timedelta(hours=8))
    assert evaluate_clearance([d_8h], run_dt, profile).tier == ClearanceTier.RED

    # Deco dive < 24h -> RED
    d_deco = _make_scuba_dive(run_dt - timedelta(hours=16), deco=True)
    assert evaluate_clearance([d_deco], run_dt, profile).tier == ClearanceTier.RED

    # 12–18h non-deco -> AMBER
    d_14h = _make_scuba_dive(run_dt - timedelta(hours=14))
    assert evaluate_clearance([d_14h], run_dt, profile).tier == ClearanceTier.AMBER

    # 18–24h with heavy 4d dive load (>=12 dives) -> AMBER
    heavy_dives = [
        _make_scuba_dive(run_dt - timedelta(hours=19 + i * 3), aid=i + 1) for i in range(12)
    ]
    assert evaluate_clearance(heavy_dives, run_dt, profile).tier == ClearanceTier.AMBER

    # 20h after 2 morning dives (normal Day 4 turnaround) -> YELLOW
    d_20h_a = _make_scuba_dive(run_dt - timedelta(hours=23), aid=1)
    d_20h_b = _make_scuba_dive(run_dt - timedelta(hours=20), aid=2)
    state_yellow = evaluate_clearance([d_20h_a, d_20h_b], run_dt, profile)
    assert state_yellow.tier == ClearanceTier.YELLOW
    assert state_yellow.dives_4d == 2

    # >= 24h -> GREEN
    d_25h = _make_scuba_dive(run_dt - timedelta(hours=25))
    assert evaluate_clearance([d_25h], run_dt, profile).tier == ClearanceTier.GREEN

    # Apnea dive does not trigger scuba lockout
    apnea = DiveSummary(
        activity_id=77,
        activity_type="apnea_diving",
        is_scuba=False,
        end_utc=(run_dt - timedelta(hours=5)).astimezone(UTC),
        duration_min=30.0,
        bottom_time_min=10.0,
        max_depth_m=15.0,
        avg_depth_m=8.0,
        surface_interval_min=None,
        deco_dive=False,
        oxygen_pct=None,
    )
    assert evaluate_clearance([apnea], run_dt, profile).tier == ClearanceTier.GREEN


def test_volume_tier_classification() -> None:
    profile = AthleteProfile(vma_kmh=14.0)
    ref = date(2026, 12, 13)
    runs = [
        RunSummary(
            1, "running", datetime(2026, 12, 8, 1, 0, tzinfo=UTC),
            date(2026, 12, 8), 2.19, 15.2, 415.0,
        ),
        RunSummary(
            2, "running", datetime(2026, 12, 13, 2, 20, tzinfo=UTC),
            date(2026, 12, 13), 0.98, 7.0, 429.0,
        ),
        RunSummary(
            3, "running", datetime(2026, 11, 20, 2, 0, tzinfo=UTC),
            date(2026, 11, 20), 15.0, 80.0, 320.0,
        ),
    ]
    vol = compute_volume_14d_km(runs, ref)
    assert vol == pytest.approx(3.17)
    assert classify_volume_tier(vol, profile) == VolumeTier.RAMP
    assert classify_volume_tier(15.0, profile) == VolumeTier.BASE
    assert classify_volume_tier(30.0, profile) == VolumeTier.FULL
