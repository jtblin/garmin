"""Liveaboard boat schedule parser and embarkation-morning window logic."""

from __future__ import annotations

from dataclasses import dataclass
from datetime import date, timedelta
from pathlib import Path

from run_coach.profile import split_frontmatter


@dataclass(frozen=True)
class TripBlock:
    """A single confirmed or completed liveaboard trip block."""

    trip_id: str
    start: date
    end: date
    status: str = "confirmed"
    notes: str = ""


@dataclass(frozen=True)
class BoatSchedule:
    """Parsed liveaboard boat schedule from vault/schedule.md."""

    embarkation_morning_runnable: bool
    trips: tuple[TripBlock, ...]


def load_schedule(path: Path) -> BoatSchedule:
    """Load BoatSchedule from a Markdown file with YAML frontmatter."""
    meta, _body = split_frontmatter(path.read_text(encoding="utf-8"))
    embark_ok = bool(meta.get("embarkation_morning_runnable", True))
    raw_trips = meta.get("trips") or []
    trips = tuple(
        TripBlock(
            trip_id=str(item["id"]),
            start=date.fromisoformat(str(item["start"])),
            end=date.fromisoformat(str(item["end"])),
            status=str(item.get("status", "confirmed")),
            notes=str(item.get("notes", "")),
        )
        for item in raw_trips
    )
    return BoatSchedule(embarkation_morning_runnable=embark_ok, trips=trips)


def is_blocked_boat_day(day: date, schedule: BoatSchedule) -> bool:
    """Return True if day is a non-runnable dive/return day on a boat trip."""
    for trip in schedule.trips:
        if trip.status.lower() == "cancelled":
            continue
        if schedule.embarkation_morning_runnable:
            if trip.start < day <= trip.end:
                return True
        elif trip.start <= day <= trip.end:
            return True
    return False


def find_runnable_dates(
    schedule: BoatSchedule, start_date: date, end_date: date
) -> list[date]:
    """List all dates in [start_date, end_date] that are not blocked boat days."""
    if end_date < start_date:
        return []
    out: list[date] = []
    cur = start_date
    while cur <= end_date:
        if not is_blocked_boat_day(cur, schedule):
            out.append(cur)
        cur += timedelta(days=1)
    return out


def group_contiguous_windows(dates: list[date]) -> list[list[date]]:
    """Group sorted unique dates into contiguous runs of consecutive calendar days."""
    ordered = sorted(set(dates))
    if not ordered:
        return []
    windows: list[list[date]] = [[ordered[0]]]
    for d in ordered[1:]:
        if d == windows[-1][-1] + timedelta(days=1):
            windows[-1].append(d)
        else:
            windows.append([d])
    return windows


def next_shore_window(
    schedule: BoatSchedule, from_date: date, horizon_days: int = 30
) -> list[date]:
    """Return the next contiguous runnable shore window starting on/after from_date."""
    runnable = find_runnable_dates(
        schedule, from_date, from_date + timedelta(days=horizon_days)
    )
    windows = group_contiguous_windows(runnable)
    return windows[0] if windows else []


def blocked_dates_in(schedule: BoatSchedule, dates: list[date]) -> list[date]:
    """Return any dates from the input list that fall on blocked boat/dive days."""
    return [d for d in sorted(set(dates)) if is_blocked_boat_day(d, schedule)]
