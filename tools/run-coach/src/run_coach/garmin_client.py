"""Safe Garmin Connect transport wrapper and local pull-cache serialization."""

from __future__ import annotations

import json
import os
from dataclasses import asdict
from datetime import UTC, date, datetime, timedelta
from pathlib import Path
from typing import Any
from zoneinfo import ZoneInfo

from garminconnect import Garmin, GarminConnectAuthenticationError

from run_coach.garmin_dto import workout_to_garmin_dto
from run_coach.models import AthleteProfile, DiveSummary, RunSummary, WorkoutSpec
from run_coach.physiology import parse_garmin_dive, parse_garmin_run

AUTH_REFRESH_CMD = "uvx --from git+https://github.com/Taxuspt/garmin_mcp garmin-mcp-auth"


class GarminAuthExpiredError(RuntimeError):
    """Raised when Garmin Connect OAuth tokens are missing or expired."""


def _serialize_dive(d: DiveSummary) -> dict[str, Any]:
    raw = asdict(d)
    raw["end_utc"] = d.end_utc.isoformat()
    return raw


def _deserialize_dive(raw: dict[str, Any]) -> DiveSummary:
    return DiveSummary(
        activity_id=int(raw["activity_id"]),
        activity_type=str(raw["activity_type"]),
        is_scuba=bool(raw["is_scuba"]),
        end_utc=datetime.fromisoformat(raw["end_utc"]),
        duration_min=float(raw["duration_min"]),
        bottom_time_min=float(raw["bottom_time_min"]),
        max_depth_m=float(raw["max_depth_m"]),
        avg_depth_m=float(raw["avg_depth_m"]),
        surface_interval_min=(
            float(raw["surface_interval_min"])
            if raw.get("surface_interval_min") is not None
            else None
        ),
        deco_dive=bool(raw["deco_dive"]),
        oxygen_pct=int(raw["oxygen_pct"]) if raw.get("oxygen_pct") is not None else None,
    )


def _serialize_run(r: RunSummary) -> dict[str, Any]:
    raw = asdict(r)
    raw["start_utc"] = r.start_utc.isoformat()
    raw["local_date"] = r.local_date.isoformat()
    return raw


def _deserialize_run(raw: dict[str, Any]) -> RunSummary:
    return RunSummary(
        activity_id=int(raw["activity_id"]),
        activity_type=str(raw["activity_type"]),
        start_utc=datetime.fromisoformat(raw["start_utc"]),
        local_date=date.fromisoformat(raw["local_date"]),
        distance_km=float(raw["distance_km"]),
        duration_min=float(raw["duration_min"]),
        avg_pace_sec_per_km=(
            float(raw["avg_pace_sec_per_km"])
            if raw.get("avg_pace_sec_per_km") is not None
            else None
        ),
    )


def save_pull_cache(path: Path, data: dict[str, Any]) -> None:
    """Persist privacy-scrubbed pull payload to disk."""
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(data, indent=2) + "\n", encoding="utf-8")


def load_pull_cache(
    path: Path,
) -> tuple[list[DiveSummary], list[RunSummary], list[dict[str, Any]], str]:
    """Load cached dives, runs, scheduled workouts, and timestamp."""
    data = json.loads(path.read_text(encoding="utf-8"))
    dives = [_deserialize_dive(d) for d in data.get("dives", [])]
    runs = [_deserialize_run(r) for r in data.get("runs", [])]
    scheduled = list(data.get("scheduled_workouts", []))
    pulled_at = str(data.get("pulled_at_utc", ""))
    return dives, runs, scheduled, pulled_at


class GarminCoachClient:
    """Namespace-guarded wrapper around python-garminconnect."""

    def __init__(self, profile: AthleteProfile, client: Any | None = None) -> None:
        self.profile = profile
        self._client = client

    def connect(self) -> Any:
        if self._client is not None:
            return self._client
        tokenstore = os.path.expanduser(self.profile.garmin.tokenstore)
        garmin = Garmin()
        try:
            garmin.login(tokenstore)
        except (FileNotFoundError, GarminConnectAuthenticationError) as exc:
            raise GarminAuthExpiredError(
                f"Garmin authentication failed or expired. Run:\n  {AUTH_REFRESH_CMD}"
            ) from exc
        self._client = garmin
        return garmin

    def is_managed_name(self, name: str) -> bool:
        return name.startswith(self.profile.garmin.scheduled_prefix) or name.startswith(
            self.profile.garmin.pinned_prefix
        )

    def get_scheduled_range(self, start_date: date, end_date: date) -> list[dict[str, Any]]:
        g = self.connect()
        query = {
            "query": (
                "query{workoutScheduleSummariesScalar("
                f'startDate:"{start_date.isoformat()}", '
                f'endDate:"{end_date.isoformat()}")}}'
            )
        }
        res = g.query_garmin_graphql(query)
        rows = (res or {}).get("data", {}).get("workoutScheduleSummariesScalar") or []
        curated: list[dict[str, Any]] = []
        for row in rows:
            curated.append(
                {
                    "scheduledWorkoutId": row.get("scheduledWorkoutId"),
                    "workoutId": row.get("workoutId"),
                    "workoutName": row.get("workoutName"),
                    "scheduleDate": row.get("scheduleDate"),
                    "workoutType": row.get("workoutType"),
                }
            )
        return curated

    def pull_recent(
        self, days: int = 14, *, now_utc: datetime | None = None
    ) -> dict[str, Any]:
        g = self.connect()
        ref_now = (now_utc or datetime.now(UTC)).astimezone(UTC)
        cutoff = ref_now - timedelta(days=days)

        activities = g.get_activities(0, 80) or []
        dives: list[DiveSummary] = []
        runs: list[RunSummary] = []

        for raw in activities:
            dive = parse_garmin_dive(raw)
            if dive is not None:
                if dive.end_utc >= cutoff:
                    dives.append(dive)
                continue
            run = parse_garmin_run(raw, self.profile.timezone)
            if run is not None and run.start_utc >= cutoff:
                runs.append(run)

        today_local = ref_now.astimezone(ZoneInfo(self.profile.timezone)).date()
        scheduled = self.get_scheduled_range(today_local, today_local + timedelta(days=14))

        return {
            "pulled_at_utc": ref_now.isoformat(),
            "days": days,
            "dives": [_serialize_dive(d) for d in dives],
            "runs": [_serialize_run(r) for r in runs],
            "scheduled_workouts": scheduled,
        }

    def list_managed_workouts(self, prefix: str | None = None) -> list[dict[str, Any]]:
        g = self.connect()
        workouts = g.get_workouts(0, 100) or []
        matched: list[dict[str, Any]] = []
        for w in workouts:
            name = str(w.get("workoutName") or "")
            if prefix is not None:
                if not name.startswith(prefix):
                    continue
            elif not self.is_managed_name(name):
                continue
            matched.append({"workoutId": int(w["workoutId"]), "workoutName": name})
        return matched

    def safe_delete_workout(self, workout_id: int, workout_name: str) -> bool:
        if not self.is_managed_name(workout_name):
            raise ValueError(f"Refusing to delete unmanaged workout: {workout_name!r}")

        g = self.connect()
        url = f"{g.garmin_workouts}/workout/{workout_id}"
        resp = g.client.delete("connectapi", url, api=True)

        # garminconnect >= 0.3.2 returns a dict on DELETE instead of an HTTP Response object.
        if isinstance(resp, dict) or resp is None:
            try:
                g.get_workout_by_id(workout_id)
            except Exception:
                return True
            raise RuntimeError(f"Workout {workout_id} ({workout_name}) still exists after DELETE.")

        status = getattr(resp, "status_code", None)
        if status not in (200, 204):
            raise RuntimeError(f"Failed to delete workout {workout_id}: HTTP {status}")
        return True

    def upload_and_schedule(self, spec: WorkoutSpec, run_date: date) -> dict[str, Any]:
        g = self.connect()
        dto = workout_to_garmin_dto(spec)
        uploaded = g.upload_workout(dto)
        if not isinstance(uploaded, dict) or "workoutId" not in uploaded:
            raise RuntimeError(f"Unexpected upload_workout response: {uploaded!r}")
        workout_id = int(uploaded["workoutId"])

        sched_resp = g.client.post(
            "connectapi",
            f"workout-service/schedule/{workout_id}",
            json={"date": run_date.isoformat()},
        )
        status = getattr(sched_resp, "status_code", 200)
        if status not in (200, 201):
            raise RuntimeError(f"Failed to schedule workout {workout_id}: HTTP {status}")

        return {
            "workout_id": workout_id,
            "name": spec.name,
            "date": run_date.isoformat(),
        }

    def clean_scheduled_workouts(self, dates: list[date] | None = None) -> list[dict[str, Any]]:
        prefix = self.profile.garmin.scheduled_prefix
        today_local = datetime.now(ZoneInfo(self.profile.timezone)).date()
        start = min(dates) if dates else today_local
        end = max(dates) if dates else today_local + timedelta(days=30)
        target_dates = {d.isoformat() for d in dates} if dates else None

        scheduled = self.get_scheduled_range(start, end)
        seen_ids: set[int] = set()
        deleted: list[dict[str, Any]] = []
        for row in scheduled:
            name = str(row.get("workoutName") or "")
            sdate = str(row.get("scheduleDate") or "")
            wid = row.get("workoutId")
            if wid is None or not name.startswith(prefix):
                continue
            if target_dates is not None and sdate not in target_dates:
                continue
            wid_int = int(wid)
            if wid_int in seen_ids:
                continue
            seen_ids.add(wid_int)
            self.safe_delete_workout(wid_int, name)
            deleted.append({"workout_id": wid_int, "name": name, "date": sdate})
        return deleted

    def upsert_pinned_fallbacks(self, specs: list[WorkoutSpec]) -> list[dict[str, Any]]:
        g = self.connect()
        prefix = self.profile.garmin.pinned_prefix
        existing = self.list_managed_workouts(prefix=prefix)
        for item in existing:
            self.safe_delete_workout(item["workoutId"], item["workoutName"])

        uploaded_list: list[dict[str, Any]] = []
        for spec in specs:
            if not spec.name.startswith(prefix):
                raise ValueError(f"Fallback workout must start with {prefix!r}: {spec.name!r}")
            res = g.upload_workout(workout_to_garmin_dto(spec))
            uploaded_list.append(
                {
                    "workout_id": int(res["workoutId"]),
                    "name": spec.name,
                }
            )
        return uploaded_list
