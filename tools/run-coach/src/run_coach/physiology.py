"""Deterministic physiology calculations, Garmin telemetry parsing, and dive gates."""

from __future__ import annotations

from datetime import UTC, date, datetime, timedelta
from typing import Any
from zoneinfo import ZoneInfo

from run_coach.models import (
    AthleteProfile,
    ClearanceState,
    ClearanceTier,
    DiveSummary,
    PaceBand,
    RunSummary,
    VolumeTier,
)

# VMA percentage multipliers for pace bands: (low_pct, high_pct)
_PACE_BAND_SPECS: dict[str, tuple[float, float]] = {
    "post_dive_flush": (0.60, 0.65),
    "easy_ef": (0.65, 0.72),
    "sub_t_short": (0.84, 0.87),
    "sub_t_long": (0.81, 0.84),
    "ae_vma": (0.95, 1.05),
}


def compute_pace_bands(vma_kmh: float) -> dict[str, PaceBand]:
    """Compute target pace bands in m/s from athlete VMA (km/h)."""
    if vma_kmh <= 0:
        raise ValueError("vma_kmh must be positive.")
    vma_ms = vma_kmh / 3.6
    return {
        name: PaceBand(
            name=name,
            fast_ms=round(vma_ms * high_pct, 4),
            slow_ms=round(vma_ms * low_pct, 4),
        )
        for name, (low_pct, high_pct) in _PACE_BAND_SPECS.items()
    }


def _parse_garmin_utc(value: str | None) -> datetime | None:
    if not value:
        return None
    normalized = value.strip().replace(" ", "T")
    if normalized.endswith("Z"):
        normalized = normalized[:-1] + "+00:00"
    dt = datetime.fromisoformat(normalized)
    if dt.tzinfo is None:
        return dt.replace(tzinfo=UTC)
    return dt.astimezone(UTC)


def _activity_type_key(raw: dict[str, Any]) -> str:
    atype = raw.get("activityType")
    if isinstance(atype, dict):
        return str(atype.get("typeKey") or "")
    return str(raw.get("activityTypeKey") or "")


def parse_garmin_dive(raw: dict[str, Any]) -> DiveSummary | None:
    """Normalize a raw Garmin dive activity, stripping all GPS/location metadata."""
    type_key = _activity_type_key(raw)
    if "div" not in type_key.lower():
        return None

    duration_s = float(raw.get("duration") or 0.0)
    end_utc = _parse_garmin_utc(raw.get("endTimeGMT"))
    if end_utc is None:
        start_utc = _parse_garmin_utc(raw.get("startTimeGMT"))
        if start_utc is None:
            return None
        end_utc = start_utc + timedelta(seconds=duration_s)

    bottom_s = float(raw.get("bottomTime") or duration_s)
    max_depth_cm = float(raw.get("maxDepth") or 0.0)
    avg_depth_cm = float(raw.get("avgDepth") or 0.0)
    surf_ms = raw.get("surfaceInterval")
    surf_min = float(surf_ms) / 60_000.0 if surf_ms is not None else None

    oxygen_pct: int | None = None
    dive_info = raw.get("summarizedDiveInfo")
    if isinstance(dive_info, dict):
        gases = dive_info.get("summarizedDiveGases")
        if isinstance(gases, list) and gases and isinstance(gases[0], dict):
            oxy = gases[0].get("oxygenContent")
            if oxy is not None:
                oxygen_pct = int(oxy)

    return DiveSummary(
        activity_id=int(raw["activityId"]),
        activity_type=type_key,
        is_scuba="apnea" not in type_key.lower(),
        end_utc=end_utc,
        duration_min=duration_s / 60.0,
        bottom_time_min=bottom_s / 60.0,
        max_depth_m=max_depth_cm / 100.0,
        avg_depth_m=avg_depth_cm / 100.0,
        surface_interval_min=surf_min,
        deco_dive=bool(raw.get("decoDive") or raw.get("isDecoDive") or False),
        oxygen_pct=oxygen_pct,
    )


def parse_garmin_run(raw: dict[str, Any], timezone_name: str) -> RunSummary | None:
    """Normalize a raw Garmin run activity, stripping GPS and city/activityName."""
    type_key = _activity_type_key(raw)
    if "run" not in type_key.lower():
        return None

    tz = ZoneInfo(timezone_name)
    start_utc = _parse_garmin_utc(raw.get("startTimeGMT"))
    if start_utc is None:
        local_raw = raw.get("startTimeLocal")
        if not local_raw:
            return None
        local_dt = datetime.fromisoformat(str(local_raw).strip().replace(" ", "T"))
        if local_dt.tzinfo is None:
            local_dt = local_dt.replace(tzinfo=tz)
        start_utc = local_dt.astimezone(UTC)

    distance_km = float(raw.get("distance") or 0.0) / 1000.0
    duration_s = float(raw.get("duration") or 0.0)
    avg_pace = (duration_s / distance_km) if distance_km > 0 else None

    return RunSummary(
        activity_id=int(raw["activityId"]),
        activity_type=type_key,
        start_utc=start_utc,
        local_date=start_utc.astimezone(tz).date(),
        distance_km=distance_km,
        duration_min=duration_s / 60.0,
        avg_pace_sec_per_km=avg_pace,
    )


def evaluate_clearance(
    dives: list[DiveSummary],
    planned_run_dt: datetime,
    profile: AthleteProfile,
) -> ClearanceState:
    """Evaluate post-dive physiological clearance for a planned shore run."""
    cfg = profile.dive_clearance
    if planned_run_dt.tzinfo is None:
        planned_run_utc = planned_run_dt.replace(tzinfo=ZoneInfo(profile.timezone)).astimezone(UTC)
    else:
        planned_run_utc = planned_run_dt.astimezone(UTC)

    prior_scuba = [d for d in dives if d.is_scuba and d.end_utc <= planned_run_utc]
    if not prior_scuba:
        return ClearanceState(
            tier=ClearanceTier.GREEN,
            hours_since_last_dive=None,
            dives_4d=0,
            max_depth_4d_m=0.0,
            deco_within_window=False,
            reasons=("No recent scuba dives recorded before planned run.",),
        )

    latest = max(prior_scuba, key=lambda d: d.end_utc)
    hours_since = (planned_run_utc - latest.end_utc).total_seconds() / 3600.0

    cutoff_4d = planned_run_utc - timedelta(days=4)
    recent_4d = [d for d in prior_scuba if d.end_utc >= cutoff_4d]
    dives_4d = len(recent_4d)
    max_depth_4d = max((d.max_depth_m for d in recent_4d), default=0.0)
    deco_within_window = any(
        d.deco_dive and (planned_run_utc - d.end_utc).total_seconds() / 3600.0 < cfg.deco_red_hours
        for d in recent_4d
    )

    reasons: list[str] = [
        f"{hours_since:.1f}h post-dive ({dives_4d} scuba dives in prior 4d, "
        f"max {max_depth_4d:.1f}m)."
    ]

    if hours_since < cfg.red_max_hours:
        reasons.append(f"Surface interval < {cfg.red_max_hours:.0f}h post-dive lockout.")
        tier = ClearanceTier.RED
    elif deco_within_window:
        reasons.append(f"Deco dive within {cfg.deco_red_hours:.0f}h lockout.")
        tier = ClearanceTier.RED
    elif hours_since < cfg.amber_max_hours:
        reasons.append(
            f"Surface interval {cfg.red_max_hours:.0f}–{cfg.amber_max_hours:.0f}h: "
            "easy/flush only."
        )
        tier = ClearanceTier.AMBER
    elif dives_4d >= cfg.heavy_dive_count_4d and hours_since < cfg.heavy_dive_amber_hours:
        reasons.append(
            f"Heavy 4d dive load ({dives_4d} dives) with < {cfg.heavy_dive_amber_hours:.0f}h "
            "surface interval: easy/flush only."
        )
        tier = ClearanceTier.AMBER
    elif hours_since < cfg.yellow_max_hours:
        reasons.append(
            f"Surface interval {cfg.amber_max_hours:.0f}–{cfg.yellow_max_hours:.0f}h: "
            "moderate clearance."
        )
        tier = ClearanceTier.YELLOW
    else:
        reasons.append(f"Surface interval >= {cfg.yellow_max_hours:.0f}h: full clearance.")
        tier = ClearanceTier.GREEN

    return ClearanceState(
        tier=tier,
        hours_since_last_dive=hours_since,
        dives_4d=dives_4d,
        max_depth_4d_m=max_depth_4d,
        deco_within_window=deco_within_window,
        reasons=tuple(reasons),
    )


def compute_volume_14d_km(runs: list[RunSummary], reference_date: date) -> float:
    """Sum running distance (km) over the 14 days ending on reference_date (inclusive)."""
    start_date = reference_date - timedelta(days=13)
    return sum(r.distance_km for r in runs if start_date <= r.local_date <= reference_date)


def classify_volume_tier(volume_14d_km: float, profile: AthleteProfile) -> VolumeTier:
    """Classify 14-day running volume into RAMP, BASE, or FULL."""
    cfg = profile.volume_tiers_14d_km
    if volume_14d_km < cfg.ramp_max:
        return VolumeTier.RAMP
    if volume_14d_km <= cfg.base_max:
        return VolumeTier.BASE
    return VolumeTier.FULL
