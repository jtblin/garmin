"""Pluggable shore-window workout planner and Norwegian liveaboard mode."""

from __future__ import annotations

from datetime import date, datetime, time, timedelta
from typing import Protocol
from zoneinfo import ZoneInfo

from run_coach.models import (
    AthleteProfile,
    ClearanceTier,
    DayPlan,
    DiveSummary,
    PaceBand,
    RepeatBlockSpec,
    RunSummary,
    VolumeTier,
    WindowPlan,
    WorkoutSpec,
    WorkoutStepSpec,
)
from run_coach.physiology import (
    classify_volume_tier,
    compute_pace_bands,
    compute_volume_14d_km,
    evaluate_clearance,
)
from run_coach.schedule import group_contiguous_windows


class TrainingMode(Protocol):
    """Protocol for pluggable training methodologies."""

    name: str

    def plan_window(
        self,
        shore_dates: list[date],
        profile: AthleteProfile,
        dives: list[DiveSummary],
        runs: list[RunSummary],
        fatigue_override: str = "normal",
    ) -> WindowPlan: ...


def _make_steady_workout(
    name: str,
    category: str,
    main_min: int,
    main_band: PaceBand,
    warmup_band: PaceBand,
    warmup_min: int = 5,
    cooldown_min: int = 5,
) -> WorkoutSpec:
    steps = (
        WorkoutStepSpec("warmup", warmup_min * 60, warmup_band, "Easy warmup"),
        WorkoutStepSpec("interval", main_min * 60, main_band, f"Steady {main_band.name}"),
        WorkoutStepSpec("cooldown", cooldown_min * 60, None, "Easy cooldown"),
    )
    total_min = warmup_min + main_min + cooldown_min
    return WorkoutSpec(
        name=name,
        description=f"{total_min}m {category} ({main_band.format_range()})",
        category=category,
        steps=steps,
        estimated_minutes=total_min,
    )


def _make_sub_t_workout(
    prefix: str,
    category: str,
    reps: int,
    rep_min: int,
    rest_sec: int,
    rep_band: PaceBand,
    warmup_band: PaceBand,
    warmup_min: int = 10,
    cooldown_min: int = 5,
) -> WorkoutSpec:
    steps = (
        WorkoutStepSpec("warmup", warmup_min * 60, warmup_band, "Easy warmup"),
        RepeatBlockSpec(
            iterations=reps,
            steps=(
                WorkoutStepSpec("interval", rep_min * 60, rep_band, "Sub-T rep"),
                WorkoutStepSpec("recovery", rest_sec, None, "Easy float/walk"),
            ),
        ),
        WorkoutStepSpec("cooldown", cooldown_min * 60, None, "Easy cooldown"),
    )
    total_sec = (warmup_min + cooldown_min) * 60 + reps * (rep_min * 60 + rest_sec)
    total_min = round(total_sec / 60)
    return WorkoutSpec(
        name=f"{prefix} Sub-T {reps}x{rep_min}m",
        description=f"{reps}x{rep_min}m w/ {rest_sec}s rest @ {rep_band.format_range()}",
        category=category,
        steps=steps,
        estimated_minutes=total_min,
    )


def _parse_run_time(hhmm: str) -> time:
    parts = hhmm.strip().split(":")
    return time(int(parts[0]), int(parts[1]))


class NorwegianLiveaboardMode:
    """Norwegian sub-threshold + aerobic base adapted for irregular liveaboard windows."""

    name = "norwegian_liveaboard"

    def _easy_for_tier(
        self,
        prefix: str,
        clearance_tier: ClearanceTier,
        volume_tier: VolumeTier,
        bands: dict[str, PaceBand],
        *,
        pre_boat: bool = False,
    ) -> WorkoutSpec:
        if clearance_tier == ClearanceTier.AMBER:
            main_min = 15 if volume_tier == VolumeTier.RAMP else 20
            return _make_steady_workout(
                f"{prefix} Post-Dive Flush",
                "flush",
                main_min=main_min,
                main_band=bands["post_dive_flush"],
                warmup_band=bands["post_dive_flush"],
            )
        if volume_tier == VolumeTier.RAMP:
            main_min = 20
        elif pre_boat or volume_tier == VolumeTier.BASE:
            main_min = 25
        else:
            main_min = 35
        label = "Pre-Boat Aerobic EF" if pre_boat else "Aerobic EF"
        return _make_steady_workout(
            f"{prefix} {label}",
            "easy",
            main_min=main_min,
            main_band=bands["easy_ef"],
            warmup_band=bands["post_dive_flush"],
        )

    def _quality_workout(
        self,
        prefix: str,
        kind: str,
        volume_tier: VolumeTier,
        bands: dict[str, PaceBand],
    ) -> WorkoutSpec:
        if kind == "sub_t_short":
            specs = {
                VolumeTier.RAMP: (3, 4),
                VolumeTier.BASE: (5, 5),
                VolumeTier.FULL: (5, 6),
            }
            reps, rep_min = specs[volume_tier]
            return _make_sub_t_workout(
                prefix,
                "sub_t_short",
                reps=reps,
                rep_min=rep_min,
                rest_sec=60,
                rep_band=bands["sub_t_short"],
                warmup_band=bands["easy_ef"],
            )
        specs_long = {
            VolumeTier.RAMP: (3, 7),
            VolumeTier.BASE: (3, 8),
            VolumeTier.FULL: (3, 10),
        }
        reps, rep_min = specs_long[volume_tier]
        return _make_sub_t_workout(
            prefix,
            "sub_t_long",
            reps=reps,
            rep_min=rep_min,
            rest_sec=60,
            rep_band=bands["sub_t_long"],
            warmup_band=bands["easy_ef"],
        )

    def plan_window(
        self,
        shore_dates: list[date],
        profile: AthleteProfile,
        dives: list[DiveSummary],
        runs: list[RunSummary],
        fatigue_override: str = "normal",
    ) -> WindowPlan:
        if fatigue_override not in {"normal", "easy", "rest"}:
            raise ValueError(f"Invalid fatigue_override: {fatigue_override}")

        ordered_dates = sorted(set(shore_dates))
        if not ordered_dates:
            raise ValueError("At least one shore date is required.")

        tz = ZoneInfo(profile.timezone)
        run_clock = _parse_run_time(profile.default_run_time)
        bands = compute_pace_bands(profile.vma_kmh)

        vol_14d = compute_volume_14d_km(runs, ordered_dates[0] - timedelta(days=1))
        vol_tier = classify_volume_tier(vol_14d, profile)
        prefix = profile.garmin.scheduled_prefix

        warnings: list[str] = []
        if vol_tier == VolumeTier.RAMP:
            ramp_cap = profile.volume_tiers_14d_km.ramp_max
            warnings.append(
                f"Low 14d run volume ({vol_14d:.1f} km < {ramp_cap:.0f} km): "
                "impact ramp guard active."
            )

        day_plans: list[DayPlan] = []
        for window in group_contiguous_windows(ordered_dates):
            quality_count = 0
            prev_was_quality = False
            n = len(window)

            for idx, d in enumerate(window):
                planned_dt = datetime.combine(d, run_clock, tzinfo=tz)
                clearance = evaluate_clearance(dives, planned_dt, profile)

                if fatigue_override == "rest":
                    day_plans.append(
                        DayPlan(d, clearance, None, "Rest requested via fatigue override.")
                    )
                    prev_was_quality = False
                    continue

                if clearance.tier == ClearanceTier.RED:
                    reason = "Dive clearance RED: " + " ".join(clearance.reasons)
                    day_plans.append(DayPlan(d, clearance, None, reason))
                    prev_was_quality = False
                    continue

                if fatigue_override == "easy":
                    wo = self._easy_for_tier(prefix, clearance.tier, vol_tier, bands)
                    day_plans.append(
                        DayPlan(d, clearance, wo, "Easy session selected via fatigue override.")
                    )
                    prev_was_quality = False
                    continue

                if n == 1:
                    if clearance.tier == ClearanceTier.AMBER or vol_tier == VolumeTier.RAMP:
                        wo = self._easy_for_tier(prefix, clearance.tier, vol_tier, bands)
                        cause = (
                            "AMBER clearance"
                            if clearance.tier == ClearanceTier.AMBER
                            else "14d ramp guard"
                        )
                        reason = f"1-day turnaround: easy aerobic cap due to {cause}."
                        prev_was_quality = False
                    else:
                        wo = self._quality_workout(prefix, "sub_t_short", vol_tier, bands)
                        reason = (
                            "1-day turnaround with clearance & base: controlled sub-T short."
                        )
                        prev_was_quality = True
                elif n == 2:
                    if idx == 0 or clearance.tier == ClearanceTier.AMBER:
                        wo = self._easy_for_tier(prefix, clearance.tier, vol_tier, bands)
                        reason = "2-day turnaround Day 1: post-boat aerobic shakeout."
                        prev_was_quality = False
                    else:
                        wo = self._quality_workout(prefix, "sub_t_short", vol_tier, bands)
                        reason = (
                            f"2-day turnaround Day 2 ({vol_tier.value} tier): "
                            "controlled sub-T."
                        )
                        prev_was_quality = True
                else:
                    is_first = idx == 0
                    is_last = idx == n - 1
                    if is_first:
                        wo = self._easy_for_tier(prefix, clearance.tier, vol_tier, bands)
                        reason = f"{n}-day block Day 1: post-boat shakeout."
                        prev_was_quality = False
                    elif is_last:
                        wo = self._easy_for_tier(
                            prefix, clearance.tier, vol_tier, bands, pre_boat=True
                        )
                        reason = f"{n}-day block final day: easy pre-boat aerobic."
                        prev_was_quality = False
                    elif clearance.tier == ClearanceTier.AMBER or prev_was_quality:
                        wo = self._easy_for_tier(prefix, clearance.tier, vol_tier, bands)
                        reason = (
                            "AMBER dive clearance: easy aerobic only."
                            if clearance.tier == ClearanceTier.AMBER
                            else "Recovery aerobic day between quality sessions."
                        )
                        prev_was_quality = False
                    else:
                        kind = "sub_t_short" if quality_count == 0 else "sub_t_long"
                        wo = self._quality_workout(prefix, kind, vol_tier, bands)
                        quality_count += 1
                        prev_was_quality = True
                        reason = (
                            f"{n}-day block quality slot #{quality_count} ({vol_tier.value} tier): "
                            f"{kind}."
                        )

                day_plans.append(DayPlan(d, clearance, wo, reason))

        return WindowPlan(
            mode=self.name,
            volume_tier=vol_tier,
            volume_14d_km=vol_14d,
            days=tuple(day_plans),
            warnings=tuple(warnings),
        )


def build_pinned_fallbacks(profile: AthleteProfile) -> list[WorkoutSpec]:
    """Return the 2 timeless fallback workouts kept pinned on the Descent G2."""
    bands = compute_pace_bands(profile.vma_kmh)
    prefix = profile.garmin.pinned_prefix
    return [
        _make_steady_workout(
            f"{prefix} Post-Dive Flush",
            "flush",
            main_min=15,
            main_band=bands["post_dive_flush"],
            warmup_band=bands["post_dive_flush"],
        ),
        _make_steady_workout(
            f"{prefix} Aerobic EF",
            "easy",
            main_min=30,
            main_band=bands["easy_ef"],
            warmup_band=bands["post_dive_flush"],
        ),
    ]


def get_mode(mode_name: str) -> TrainingMode:
    """Resolve a configured TrainingMode by name."""
    if mode_name == "norwegian_liveaboard":
        return NorwegianLiveaboardMode()
    if mode_name == "ae_vma_land":
        raise NotImplementedError(
            "ae_vma_land mode is reserved for future land-based VMA blocks."
        )
    raise ValueError(f"Unknown training mode: {mode_name}")
