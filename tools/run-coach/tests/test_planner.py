"""Tests for pluggable TrainingMode and NorwegianLiveaboardMode shore-window planner."""

from __future__ import annotations

from datetime import UTC, date, datetime, timedelta
from zoneinfo import ZoneInfo

import pytest

from run_coach.models import (
    AthleteProfile,
    DiveSummary,
    RepeatBlockSpec,
    RunSummary,
    VolumeTier,
)
from run_coach.planner import NorwegianLiveaboardMode, build_pinned_fallbacks, get_mode

BKK = ZoneInfo("Asia/Bangkok")


def _dive(end_local: datetime, *, deco: bool = False, aid: int = 1) -> DiveSummary:
    return DiveSummary(
        activity_id=aid,
        activity_type="single_gas_diving",
        is_scuba=True,
        end_utc=end_local.astimezone(UTC),
        duration_min=50.0,
        bottom_time_min=45.0,
        max_depth_m=22.0,
        avg_depth_m=12.0,
        surface_interval_min=90.0,
        deco_dive=deco,
        oxygen_pct=21,
    )


def _runs_for_km(total_km: float, ref: date) -> list[RunSummary]:
    if total_km <= 0:
        return []
    return [
        RunSummary(
            activity_id=10,
            activity_type="running",
            start_utc=datetime(ref.year, ref.month, ref.day, 1, 0, tzinfo=UTC) - timedelta(days=2),
            local_date=ref - timedelta(days=2),
            distance_km=total_km,
            duration_min=total_km * 6.0,
            avg_pace_sec_per_km=360.0,
        )
    ]


def test_mode_registry() -> None:
    mode = get_mode("norwegian_liveaboard")
    assert isinstance(mode, NorwegianLiveaboardMode)
    with pytest.raises(NotImplementedError, match="ae_vma_land"):
        get_mode("ae_vma_land")
    with pytest.raises(ValueError, match="Unknown training mode"):
        get_mode("nonexistent_mode")


def test_one_day_red_schedules_rest() -> None:
    profile = AthleteProfile(vma_kmh=14.0)
    d1 = date(2026, 12, 14)
    # Dive finished 6h before 07:30 run -> RED
    dives = [_dive(datetime(2026, 12, 14, 1, 30, tzinfo=BKK))]
    plan = get_mode(profile.mode).plan_window([d1], profile, dives, _runs_for_km(20.0, d1))
    assert len(plan.days) == 1
    assert plan.days[0].workout is None


def test_one_day_amber_schedules_easy_only() -> None:
    profile = AthleteProfile(vma_kmh=14.0)
    d1 = date(2026, 12, 14)
    # Dive finished 14h before 07:30 run -> AMBER
    dives = [_dive(datetime(2026, 12, 13, 17, 30, tzinfo=BKK))]
    plan = get_mode(profile.mode).plan_window([d1], profile, dives, _runs_for_km(30.0, d1))
    wo = plan.days[0].workout
    assert wo is not None
    assert wo.category in ("flush", "easy")
    assert wo.name.startswith("[SC]")


def test_one_day_yellow_or_green_respects_ramp_vs_base() -> None:
    profile = AthleteProfile(vma_kmh=14.0)
    d1 = date(2026, 12, 14)
    # Dive finished 20h before 07:30 run -> YELLOW
    dives = [_dive(datetime(2026, 12, 13, 11, 30, tzinfo=BKK))]

    # RAMP (<10km) -> easy EF <= 30 min
    plan_ramp = get_mode(profile.mode).plan_window([d1], profile, dives, _runs_for_km(3.2, d1))
    assert plan_ramp.volume_tier == VolumeTier.RAMP
    wo_ramp = plan_ramp.days[0].workout
    assert wo_ramp is not None
    assert wo_ramp.category == "easy"
    assert wo_ramp.estimated_minutes <= 30

    # BASE (15km) -> controlled sub-T
    plan_base = get_mode(profile.mode).plan_window([d1], profile, dives, _runs_for_km(15.0, d1))
    assert plan_base.volume_tier == VolumeTier.BASE
    wo_base = plan_base.days[0].workout
    assert wo_base is not None
    assert wo_base.category == "sub_t_short"


def test_two_day_window_scales_sub_t_by_volume_tier() -> None:
    profile = AthleteProfile(vma_kmh=14.0)
    dates = [date(2026, 12, 14), date(2026, 12, 15)]
    dives = [_dive(datetime(2026, 12, 13, 11, 30, tzinfo=BKK))]

    for km, expected_iters in [(3.0, 3), (15.0, 5), (30.0, 5)]:
        plan = get_mode(profile.mode).plan_window(dates, profile, dives, _runs_for_km(km, dates[0]))
        assert len(plan.days) == 2
        d1_wo = plan.days[0].workout
        d2_wo = plan.days[1].workout
        assert d1_wo is not None and d1_wo.category in ("flush", "easy")
        assert d2_wo is not None and d2_wo.category in ("sub_t_short", "sub_t_long")
        repeats = [s for s in d2_wo.steps if isinstance(s, RepeatBlockSpec)]
        assert len(repeats) == 1
        assert repeats[0].iterations == expected_iters


def test_four_and_six_day_windows_prevent_back_to_back_quality_and_cap_pre_boat() -> None:
    profile = AthleteProfile(vma_kmh=14.0)
    dives = [_dive(datetime(2026, 12, 12, 11, 30, tzinfo=BKK))]

    for length in (4, 6):
        dates = [date(2026, 12, 13) + timedelta(days=i) for i in range(length)]
        plan = get_mode(profile.mode).plan_window(
            dates, profile, dives, _runs_for_km(28.0, dates[0])
        )
        assert len(plan.days) == length
        cats = [d.workout.category if d.workout else "rest" for d in plan.days]

        # Day 1 is shakeout/easy, final day is pre-boat easy
        assert cats[0] in ("flush", "easy")
        assert cats[-1] == "easy"

        # No back-to-back quality days
        quality = {"sub_t_short", "sub_t_long"}
        for a, b in zip(cats, cats[1:], strict=False):
            assert not (a in quality and b in quality)

        # Day 2 is quality; 6-day window also includes Day 4 sub_t_long
        assert cats[1] in quality
        if length == 6:
            assert cats[3] == "sub_t_long"


def test_fatigue_overrides() -> None:
    profile = AthleteProfile(vma_kmh=14.0)
    dates = [date(2026, 12, 14), date(2026, 12, 15)]
    runs = _runs_for_km(20.0, dates[0])

    plan_easy = get_mode(profile.mode).plan_window(
        dates, profile, [], runs, fatigue_override="easy"
    )
    for day in plan_easy.days:
        assert day.workout is not None
        assert day.workout.category in ("flush", "easy")

    plan_rest = get_mode(profile.mode).plan_window(
        dates, profile, [], runs, fatigue_override="rest"
    )
    for day in plan_rest.days:
        assert day.workout is None


def test_pinned_fallbacks() -> None:
    profile = AthleteProfile(vma_kmh=14.0)
    fallbacks = build_pinned_fallbacks(profile)
    assert len(fallbacks) == 2
    assert all(w.name.startswith("[SC-PIN]") for w in fallbacks)
    assert fallbacks[0].category == "flush"
    assert fallbacks[1].category == "easy"


def test_non_contiguous_turnaround_mornings_plan_independently() -> None:
    profile = AthleteProfile(vma_kmh=14.0)
    dates = [date(2026, 12, 14), date(2026, 12, 19)]
    runs = _runs_for_km(15.0, dates[0])  # BASE tier, GREEN clearance
    plan = get_mode(profile.mode).plan_window(dates, profile, [], runs)
    assert len(plan.days) == 2
    for day in plan.days:
        assert day.workout is not None
        assert day.workout.category == "sub_t_short"
        assert "1-day turnaround" in day.rationale
