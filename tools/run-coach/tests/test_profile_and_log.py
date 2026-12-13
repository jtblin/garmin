"""Tests for athlete-profile loading and privacy-scrubbed training-log I/O."""

from __future__ import annotations

from datetime import UTC, date, datetime
from pathlib import Path

from run_coach.models import (
    ClearanceState,
    ClearanceTier,
    DayPlan,
    VolumeTier,
    WindowPlan,
    WorkoutSpec,
)
from run_coach.profile import append_training_log, load_profile, sanitize_text


def test_load_profile_from_vault() -> None:
    vault_profile = Path(__file__).resolve().parents[1] / "vault" / "athlete-profile.md"
    profile = load_profile(vault_profile)
    assert profile.vma_kmh == 14.0
    assert profile.mode == "norwegian_liveaboard"
    assert profile.timezone == "Asia/Bangkok"
    assert profile.default_run_time == "07:30"
    assert profile.dive_clearance.red_max_hours == 12.0
    assert profile.dive_clearance.amber_max_hours == 18.0
    assert profile.volume_tiers_14d_km.ramp_max == 10.0
    assert profile.garmin.scheduled_prefix == "[SC]"
    assert profile.garmin.pinned_prefix == "[SC-PIN]"


def test_sanitize_text_strips_gps_and_known_locations() -> None:
    dirty = "Ran near 7.8912, 98.3981 in Phuket after Similan dive (lat: 8.64, lon: 98.20)."
    clean = sanitize_text(dirty)
    assert "7.8912" not in clean
    assert "98.3981" not in clean
    assert "8.64" not in clean
    assert "Phuket" not in clean


def test_append_training_log_is_privacy_clean(tmp_path: Path) -> None:
    log_path = tmp_path / "training-log.md"
    log_path.write_text("# Training Log\n", encoding="utf-8")

    clearance = ClearanceState(
        tier=ClearanceTier.YELLOW,
        hours_since_last_dive=20.1,
        dives_4d=2,
        max_depth_4d_m=18.3,
        deco_within_window=False,
        reasons=("20.1h post-dive (2 scuba dives in prior 4d, max 18.3m).",),
    )
    wo = WorkoutSpec(
        name="[SC] Aerobic EF",
        description="30m easy (5:57–6:36 /km)",
        category="easy",
        steps=(),
        estimated_minutes=30,
    )
    plan = WindowPlan(
        mode="norwegian_liveaboard",
        volume_tier=VolumeTier.RAMP,
        volume_14d_km=3.17,
        days=(DayPlan(date(2026, 12, 14), clearance, wo, "Easy ramp day"),),
        warnings=("Low 14d run volume: impact ramp guard active.",),
    )

    append_training_log(
        log_path,
        plan,
        notes="Felt fresh in Phuket at 7.8912, 98.3981",
        timestamp=datetime(2026, 12, 13, 14, 0, tzinfo=UTC),
    )

    text = log_path.read_text(encoding="utf-8")
    assert "2026-12-14" in text
    assert "[SC] Aerobic EF" in text
    assert "Phuket" not in text
    assert "7.8912" not in text
    assert "98.3981" not in text
