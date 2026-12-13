"""Immutable domain models for Shore-Window Run Coach."""

from __future__ import annotations

from dataclasses import dataclass
from datetime import date, datetime
from enum import StrEnum


class ClearanceTier(StrEnum):
    """Post-dive readiness level for a planned shore run."""

    RED = "red"
    AMBER = "amber"
    YELLOW = "yellow"
    GREEN = "green"


class VolumeTier(StrEnum):
    """14-day running volume tier used to guard against acute tendon overload."""

    RAMP = "ramp"
    BASE = "base"
    FULL = "full"


@dataclass(frozen=True)
class PaceBand:
    """Target pace band stored in m/s (Garmin native pace unit)."""

    name: str
    fast_ms: float
    slow_ms: float

    def __post_init__(self) -> None:
        if self.fast_ms <= 0 or self.slow_ms <= 0:
            raise ValueError("PaceBand speeds must be positive.")
        if self.fast_ms <= self.slow_ms:
            raise ValueError("fast_ms must be strictly greater than slow_ms.")

    @property
    def fast_sec_per_km(self) -> float:
        return 1000.0 / self.fast_ms

    @property
    def slow_sec_per_km(self) -> float:
        return 1000.0 / self.slow_ms

    @staticmethod
    def format_sec_per_km(sec_per_km: float) -> str:
        total_sec = round(sec_per_km)
        mins, secs = divmod(total_sec, 60)
        return f"{mins}:{secs:02d}"

    def format_range(self) -> str:
        fast = self.format_sec_per_km(self.fast_sec_per_km)
        slow = self.format_sec_per_km(self.slow_sec_per_km)
        return f"{fast}–{slow} /km"


@dataclass(frozen=True)
class DiveClearanceConfig:
    """Configurable post-dive clearance thresholds."""

    red_max_hours: float = 12.0
    amber_max_hours: float = 18.0
    yellow_max_hours: float = 24.0
    deco_red_hours: float = 24.0
    heavy_dive_count_4d: int = 12
    heavy_dive_amber_hours: float = 20.0


@dataclass(frozen=True)
class VolumeTierConfig:
    """14-day running volume thresholds in km."""

    ramp_max: float = 10.0
    base_max: float = 25.0


@dataclass(frozen=True)
class GarminConfig:
    """Garmin Connect client and workout naming settings."""

    tokenstore: str = "~/.garminconnect"
    scheduled_prefix: str = "[SC]"
    pinned_prefix: str = "[SC-PIN]"


@dataclass(frozen=True)
class AthleteProfile:
    """Athlete configuration loaded from vault/athlete-profile.md."""

    vma_kmh: float
    mode: str = "norwegian_liveaboard"
    timezone: str = "Asia/Bangkok"
    default_run_time: str = "07:30"
    target_mode: str = "pace"
    dive_clearance: DiveClearanceConfig = DiveClearanceConfig()
    volume_tiers_14d_km: VolumeTierConfig = VolumeTierConfig()
    garmin: GarminConfig = GarminConfig()
    notes: str = ""


@dataclass(frozen=True)
class DiveSummary:
    """Privacy-scrubbed dive summary normalized from Garmin Connect telemetry."""

    activity_id: int
    activity_type: str
    is_scuba: bool
    end_utc: datetime
    duration_min: float
    bottom_time_min: float
    max_depth_m: float
    avg_depth_m: float
    surface_interval_min: float | None
    deco_dive: bool
    oxygen_pct: int | None


@dataclass(frozen=True)
class RunSummary:
    """Privacy-scrubbed run summary normalized from Garmin Connect telemetry."""

    activity_id: int
    activity_type: str
    start_utc: datetime
    local_date: date
    distance_km: float
    duration_min: float
    avg_pace_sec_per_km: float | None


@dataclass(frozen=True)
class ClearanceState:
    """Computed dive clearance for a specific planned run timestamp."""

    tier: ClearanceTier
    hours_since_last_dive: float | None
    dives_4d: int
    max_depth_4d_m: float
    deco_within_window: bool
    reasons: tuple[str, ...]


@dataclass(frozen=True)
class WorkoutStepSpec:
    """A single structured workout step."""

    step_type: str  # warmup | cooldown | interval | recovery
    duration_sec: int
    pace_band: PaceBand | None = None
    description: str = ""


@dataclass(frozen=True)
class RepeatBlockSpec:
    """A repeated interval block."""

    iterations: int
    steps: tuple[WorkoutStepSpec, ...]


@dataclass(frozen=True)
class WorkoutSpec:
    """Complete structured workout specification."""

    name: str
    description: str
    category: str  # flush | easy | sub_t_short | sub_t_long
    steps: tuple[WorkoutStepSpec | RepeatBlockSpec, ...]
    estimated_minutes: int


@dataclass(frozen=True)
class DayPlan:
    """Planned workout (or rest) for one shore date."""

    run_date: date
    clearance: ClearanceState
    workout: WorkoutSpec | None
    rationale: str


@dataclass(frozen=True)
class WindowPlan:
    """Complete shore-window plan returned by a TrainingMode."""

    mode: str
    volume_tier: VolumeTier
    volume_14d_km: float
    days: tuple[DayPlan, ...]
    warnings: tuple[str, ...] = ()
