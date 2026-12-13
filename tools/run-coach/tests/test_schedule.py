"""Tests for boat schedule parsing and embarkation-morning window detection."""

from __future__ import annotations

from datetime import date
from pathlib import Path

from run_coach.schedule import (
    BoatSchedule,
    TripBlock,
    blocked_dates_in,
    find_runnable_dates,
    group_contiguous_windows,
    load_schedule,
    next_shore_window,
)


def test_load_schedule_from_vault() -> None:
    sched_path = Path(__file__).resolve().parents[1] / "vault" / "schedule.md"
    sched = load_schedule(sched_path)
    assert sched.embarkation_morning_runnable is True
    assert len(sched.trips) == 5
    assert sched.trips[1].trip_id == "2026-12/02"
    assert sched.trips[1].start == date(2026, 12, 14)
    assert sched.trips[1].end == date(2026, 12, 18)


def test_find_runnable_dates_includes_embarkation_mornings() -> None:
    sched_path = Path(__file__).resolve().parents[1] / "vault" / "schedule.md"
    sched = load_schedule(sched_path)
    runnable = find_runnable_dates(sched, date(2026, 12, 14), date(2026, 12, 31))
    assert runnable == [
        date(2026, 12, 14),
        date(2026, 12, 19),
        date(2026, 12, 24),
        date(2026, 12, 29),
    ]


def test_find_runnable_dates_blocks_embarkation_when_disabled() -> None:
    sched = BoatSchedule(
        embarkation_morning_runnable=False,
        trips=(TripBlock("T1", date(2026, 12, 14), date(2026, 12, 18), "confirmed"),),
    )
    runnable = find_runnable_dates(sched, date(2026, 12, 14), date(2026, 12, 19))
    assert runnable == [date(2026, 12, 19)]


def test_group_contiguous_windows_splits_separate_trips() -> None:
    dates = [date(2026, 12, 14), date(2026, 12, 19), date(2026, 12, 20)]
    assert group_contiguous_windows(dates) == [
        [date(2026, 12, 14)],
        [date(2026, 12, 19), date(2026, 12, 20)],
    ]


def test_next_shore_window_and_blocked_dates() -> None:
    sched_path = Path(__file__).resolve().parents[1] / "vault" / "schedule.md"
    sched = load_schedule(sched_path)

    assert next_shore_window(sched, from_date=date(2026, 12, 14)) == [date(2026, 12, 14)]
    assert next_shore_window(sched, from_date=date(2026, 12, 15)) == [date(2026, 12, 19)]
    assert blocked_dates_in(sched, [date(2026, 12, 14), date(2026, 12, 15)]) == [
        date(2026, 12, 15)
    ]
