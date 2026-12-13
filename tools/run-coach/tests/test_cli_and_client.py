"""Tests for safe Garmin transport wrapper and run-coach CLI."""

from __future__ import annotations

import json
from dataclasses import dataclass
from datetime import UTC, datetime, timedelta
from pathlib import Path
from typing import Any

import pytest

from run_coach.cli import main as cli_main
from run_coach.garmin_client import GarminCoachClient, save_pull_cache
from run_coach.models import AthleteProfile


@dataclass
class _FakeResponse:
    status_code: int
    text: str = ""


class _FakeInnerClient:
    def __init__(self, delete_return: Any = None, post_status: int = 200) -> None:
        self.delete_return = {} if delete_return is None else delete_return
        self.post_status = post_status
        self.deleted_urls: list[str] = []
        self.posted: list[tuple[str, Any]] = []

    def delete(self, _service: str, url: str, api: bool = True) -> Any:
        self.deleted_urls.append(url)
        return self.delete_return

    def post(self, _service: str, url: str, json: Any = None) -> _FakeResponse:
        self.posted.append((url, json))
        return _FakeResponse(status_code=self.post_status)


class _FakeGarmin:
    def __init__(self, activities: list[dict[str, Any]] | None = None, delete_return: Any = None):
        self.garmin_workouts = "/workout-service"
        self.client = _FakeInnerClient(delete_return=delete_return)
        self._activities = activities or []
        self._workouts: list[dict[str, Any]] = []
        self._scheduled: list[dict[str, Any]] = []
        self.uploaded: list[dict[str, Any]] = []

    def get_activities(self, start: int = 0, limit: int = 80) -> list[dict[str, Any]]:
        return self._activities[start : start + limit]

    def query_garmin_graphql(self, _query: dict[str, Any]) -> dict[str, Any]:
        return {"data": {"workoutScheduleSummariesScalar": self._scheduled}}

    def get_workouts(self, start: int = 0, limit: int = 100) -> list[dict[str, Any]]:
        return self._workouts[start : start + limit]

    def get_workout_by_id(self, _workout_id: int) -> dict[str, Any]:
        raise RuntimeError("404 NotFoundException")

    def upload_workout(self, dto: dict[str, Any]) -> dict[str, Any]:
        self.uploaded.append(dto)
        return {"workoutId": 999001, "workoutName": dto["workoutName"]}


def test_safe_delete_refuses_unmanaged_workout() -> None:
    profile = AthleteProfile(vma_kmh=14.0)
    fake = _FakeGarmin()
    gc = GarminCoachClient(profile, client=fake)

    with pytest.raises(ValueError, match="Refusing to delete unmanaged workout"):
        gc.safe_delete_workout(1320387431, "Pull Day 2")
    assert fake.client.deleted_urls == []


def test_safe_delete_handles_dict_and_response() -> None:
    profile = AthleteProfile(vma_kmh=14.0)

    fake_dict = _FakeGarmin(delete_return={})
    gc_dict = GarminCoachClient(profile, client=fake_dict)
    assert gc_dict.safe_delete_workout(101, "[SC] Aerobic EF") is True
    assert fake_dict.client.deleted_urls == ["/workout-service/workout/101"]

    fake_resp = _FakeGarmin(delete_return=_FakeResponse(status_code=204))
    gc_resp = GarminCoachClient(profile, client=fake_resp)
    assert gc_resp.safe_delete_workout(102, "[SC-PIN] Post-Dive Flush") is True
    assert fake_resp.client.deleted_urls == ["/workout-service/workout/102"]


def test_pull_recent_strips_gps_and_activity_names() -> None:
    now = datetime.now(UTC)
    recent_dive_end = (now - timedelta(hours=20)).strftime("%Y-%m-%d %H:%M:%S")
    recent_run_start = (now - timedelta(days=1)).strftime("%Y-%m-%d %H:%M:%S")
    old_run_start = (now - timedelta(days=30)).strftime("%Y-%m-%d %H:%M:%S")

    activities = [
        {
            "activityId": 1,
            "activityName": "Secret Reef",
            "activityType": {"typeKey": "single_gas_diving"},
            "endTimeGMT": recent_dive_end,
            "duration": 3000.0,
            "bottomTime": 2700.0,
            "maxDepth": 2100.0,
            "avgDepth": 1200.0,
            "endLatitude": 8.64,
            "endLongitude": 98.19,
        },
        {
            "activityId": 2,
            "activityName": "Phuket Morning Run",
            "activityType": {"typeKey": "running"},
            "startTimeGMT": recent_run_start,
            "distance": 3500.0,
            "duration": 1260.0,
            "startLatitude": 7.89,
            "startLongitude": 98.39,
        },
        {
            "activityId": 3,
            "activityName": "Old Phuket Run",
            "activityType": {"typeKey": "running"},
            "startTimeGMT": old_run_start,
            "distance": 10000.0,
            "duration": 3600.0,
        },
    ]

    profile = AthleteProfile(vma_kmh=14.0)
    gc = GarminCoachClient(profile, client=_FakeGarmin(activities=activities))
    data = gc.pull_recent(days=14)

    serialized = json.dumps(data)
    assert "Latitude" not in serialized
    assert "Longitude" not in serialized
    assert "Phuket" not in serialized
    assert "Secret Reef" not in serialized
    assert len(data["dives"]) == 1
    assert len(data["runs"]) == 1


def _seed_temp_workspace(tmp_path: Path) -> Path:
    vault = tmp_path / "vault"
    cache = tmp_path / ".cache"
    vault.mkdir(parents=True)
    cache.mkdir(parents=True)

    (vault / "athlete-profile.md").write_text(
        """---
vma_kmh: 14.0
mode: norwegian_liveaboard
timezone: Asia/Bangkok
default_run_time: "07:30"
---
# Profile
""",
        encoding="utf-8",
    )
    (vault / "training-log.md").write_text("# Training Log\n", encoding="utf-8")

    pull_data = {
        "pulled_at_utc": "2026-12-13T06:00:00+00:00",
        "days": 14,
        "dives": [
            {
                "activity_id": 1,
                "activity_type": "single_gas_diving",
                "is_scuba": True,
                "end_utc": "2026-12-12T04:26:24+00:00",
                "duration_min": 53.9,
                "bottom_time_min": 48.8,
                "max_depth_m": 15.9,
                "avg_depth_m": 11.6,
                "surface_interval_min": 150.3,
                "deco_dive": False,
                "oxygen_pct": 21,
            }
        ],
        "runs": [
            {
                "activity_id": 2,
                "activity_type": "running",
                "start_utc": "2026-12-13T02:20:03+00:00",
                "local_date": "2026-12-13",
                "distance_km": 0.98,
                "duration_min": 7.0,
                "avg_pace_sec_per_km": 428.6,
            }
        ],
        "scheduled_workouts": [],
    }
    save_pull_cache(cache / "latest_pull.json", pull_data)
    return tmp_path


def test_cli_plan_push_dry_run_and_log(tmp_path: Path, capsys: pytest.CaptureFixture[str]) -> None:
    root = _seed_temp_workspace(tmp_path)

    rc = cli_main(["--root", str(root), "plan", "--dates", "2026-12-14,2026-12-15"])
    assert rc == 0
    out = capsys.readouterr().out
    assert "2026-12-14" in out
    assert "2026-12-15" in out
    assert "[SC]" in out

    rc_push = cli_main(
        ["--root", str(root), "push", "--dates", "2026-12-14,2026-12-15", "--dry-run"]
    )
    assert rc_push == 0
    push_out = capsys.readouterr().out
    assert "DRY RUN" in push_out
    assert "pace.zone" in push_out

    rc_log = cli_main(
        [
            "--root",
            str(root),
            "log",
            "--dates",
            "2026-12-14,2026-12-15",
            "--notes",
            "Legs good",
        ]
    )
    assert rc_log == 0
    log_text = (root / "vault" / "training-log.md").read_text(encoding="utf-8")
    assert "2026-12-14..2026-12-15" in log_text
    assert "Legs good" in log_text

    rc_pin = cli_main(["--root", str(root), "pin-fallbacks", "--dry-run"])
    assert rc_pin == 0
    pin_out = capsys.readouterr().out
    assert "[SC-PIN] Post-Dive Flush" in pin_out
    assert "[SC-PIN] Aerobic EF" in pin_out


def test_cli_schedule_and_auto_dates(tmp_path: Path, capsys: pytest.CaptureFixture[str]) -> None:
    root = _seed_temp_workspace(tmp_path)
    src_sched = Path(__file__).resolve().parents[1] / "vault" / "schedule.md"
    (root / "vault" / "schedule.md").write_text(
        src_sched.read_text(encoding="utf-8"), encoding="utf-8"
    )

    rc_sched = cli_main(
        ["--root", str(root), "schedule", "--from-date", "2026-12-14", "--days", "18"]
    )
    assert rc_sched == 0
    sched_out = capsys.readouterr().out
    assert "2026-12-14" in sched_out
    assert "2026-12-19" in sched_out
    assert "2026-12-24" in sched_out
    assert "2026-12-29" in sched_out

    # Auto-select next runnable shore window without --dates
    rc_auto = cli_main(["--root", str(root), "plan", "--from-date", "2026-12-14"])
    assert rc_auto == 0
    auto_out = capsys.readouterr().out
    assert "2026-12-14" in auto_out
    assert "2026-12-15" not in auto_out

    # Warn if an explicit date is a blocked boat/dive day
    rc_warn = cli_main(["--root", str(root), "plan", "--dates", "2026-12-15"])
    assert rc_warn == 0
    warn_out = capsys.readouterr().out
    assert "blocked boat/dive day" in warn_out.lower()
