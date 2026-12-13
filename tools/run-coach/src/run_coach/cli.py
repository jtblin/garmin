"""Command-line interface for Shore-Window Run Coach."""

from __future__ import annotations

import argparse
import json
import os
import sys
from collections.abc import Sequence
from datetime import date, timedelta
from pathlib import Path
from typing import Any

from run_coach.garmin_client import (
    GarminAuthExpiredError,
    GarminCoachClient,
    load_pull_cache,
    save_pull_cache,
)
from run_coach.garmin_dto import workout_to_garmin_dto
from run_coach.models import AthleteProfile, DiveSummary, RunSummary, WindowPlan, WorkoutSpec
from run_coach.planner import build_pinned_fallbacks, get_mode
from run_coach.profile import append_training_log, load_profile


def _resolve_root(root_arg: str | None) -> Path:
    if root_arg:
        return Path(root_arg).expanduser().resolve()
    env_root = os.environ.get("RUN_COACH_ROOT")
    if env_root:
        return Path(env_root).expanduser().resolve()
    return Path(__file__).resolve().parents[2]


def _parse_dates(raw: str) -> list[date]:
    parts = [p.strip() for p in raw.split(",") if p.strip()]
    if not parts:
        raise ValueError("Provide at least one date in YYYY-MM-DD format.")
    return [date.fromisoformat(p) for p in parts]


def _load_telemetry(
    root: Path,
    profile: AthleteProfile,
    *,
    live: bool,
    days: int = 14,
) -> tuple[list[DiveSummary], list[RunSummary], list[dict[str, Any]], str]:
    cache_path = root / ".cache" / "latest_pull.json"
    if live or not cache_path.exists():
        gc = GarminCoachClient(profile)
        data = gc.pull_recent(days=days)
        save_pull_cache(cache_path, data)
    return load_pull_cache(cache_path)


def _format_plan_markdown(plan: WindowPlan) -> str:
    lines: list[str] = [
        f"Mode: {plan.mode} | 14d Run Volume: {plan.volume_14d_km:.2f} km "
        f"({plan.volume_tier.value})",
    ]
    for w in plan.warnings:
        lines.append(f"Guard: {w}")
    lines.append("")
    for day in plan.days:
        hrs = (
            f"{day.clearance.hours_since_last_dive:.1f}h"
            if day.clearance.hours_since_last_dive is not None
            else "n/a"
        )
        header = (
            f"- {day.run_date.isoformat()} [{day.clearance.tier.value.upper()}] "
            f"(4d dives: {day.clearance.dives_4d}, SI: {hrs})"
        )
        if day.workout is None:
            lines.append(f"{header} -> REST")
            lines.append(f"  Rationale: {day.rationale}")
        else:
            lines.append(
                f"{header} -> {day.workout.name} (~{day.workout.estimated_minutes}m)"
            )
            lines.append(f"  Target: {day.workout.description}")
            lines.append(f"  Rationale: {day.rationale}")
    return "\n".join(lines)


def _plan_to_dict(plan: WindowPlan) -> dict[str, Any]:
    return {
        "mode": plan.mode,
        "volume_tier": plan.volume_tier.value,
        "volume_14d_km": round(plan.volume_14d_km, 2),
        "warnings": list(plan.warnings),
        "days": [
            {
                "date": d.run_date.isoformat(),
                "clearance_tier": d.clearance.tier.value,
                "hours_since_last_dive": d.clearance.hours_since_last_dive,
                "dives_4d": d.clearance.dives_4d,
                "max_depth_4d_m": d.clearance.max_depth_4d_m,
                "workout_name": d.workout.name if d.workout else None,
                "category": d.workout.category if d.workout else "rest",
                "estimated_minutes": d.workout.estimated_minutes if d.workout else 0,
                "description": d.workout.description if d.workout else "",
                "rationale": d.rationale,
            }
            for d in plan.days
        ],
    }


def _cmd_pull(root: Path, profile: AthleteProfile, args: argparse.Namespace) -> int:
    gc = GarminCoachClient(profile)
    data = gc.pull_recent(days=args.days)
    cache_path = root / ".cache" / "latest_pull.json"
    save_pull_cache(cache_path, data)

    if args.json:
        print(json.dumps(data, indent=2))
        return 0

    dives = data["dives"]
    runs = data["runs"]
    total_km = sum(float(r["distance_km"]) for r in runs)
    latest_dive = dives[0] if dives else None
    print(f"Pulled last {args.days}d -> {cache_path}")
    print(f"Dives: {len(dives)} | Runs: {len(runs)} ({total_km:.2f} km)")
    if latest_dive:
        print(
            f"Latest dive end (UTC): {latest_dive['end_utc']} | "
            f"max depth: {latest_dive['max_depth_m']:.1f}m | "
            f"deco: {latest_dive['deco_dive']}"
        )
    print(f"Upcoming scheduled workouts: {len(data['scheduled_workouts'])}")
    return 0


def _build_plan(
    root: Path,
    profile: AthleteProfile,
    dates: list[date],
    *,
    fatigue: str | None,
    live: bool,
) -> WindowPlan:
    dives, runs, _scheduled, _pulled = _load_telemetry(root, profile, live=live)
    mode = get_mode(profile.mode)
    return mode.plan_window(
        dates, profile, dives, runs, fatigue_override=fatigue or "normal"
    )


def _cmd_plan(root: Path, profile: AthleteProfile, args: argparse.Namespace) -> int:
    dates = _parse_dates(args.dates)
    plan = _build_plan(root, profile, dates, fatigue=args.fatigue, live=args.live)
    if args.json:
        print(json.dumps(_plan_to_dict(plan), indent=2))
    else:
        print(_format_plan_markdown(plan))
    return 0


def _cmd_push(root: Path, profile: AthleteProfile, args: argparse.Namespace) -> int:
    dates = _parse_dates(args.dates)
    plan = _build_plan(root, profile, dates, fatigue=args.fatigue, live=args.live)
    planned_items: list[tuple[date, WorkoutSpec, dict[str, Any]]] = []
    for day in plan.days:
        if day.workout is not None:
            dto = workout_to_garmin_dto(day.workout)
            planned_items.append((day.run_date, day.workout, dto))

    if not args.apply:
        print("DRY RUN (pass --apply to upload and schedule on Garmin Connect)")
        print(_format_plan_markdown(plan))
        print("\nValidated DTO summary:")
        for run_date, wo, dto in planned_items:
            steps = dto["workoutSegments"][0]["workoutSteps"]
            print(
                f"  - {run_date.isoformat()}: {wo.name} "
                f"(steps={len(steps)}, targets=pace.zone)"
            )
        return 0

    gc = GarminCoachClient(profile)
    if args.replace_existing:
        removed = gc.clean_scheduled_workouts(dates)
        for item in removed:
            print(f"Removed prior [SC] workout: {item['name']} ({item['date']})")

    for run_date, wo, _dto in planned_items:
        res = gc.upload_and_schedule(wo, run_date)
        print(f"Scheduled {res['name']} (id={res['workout_id']}) -> {res['date']}")
    return 0


def _cmd_pin_fallbacks(_root: Path, profile: AthleteProfile, args: argparse.Namespace) -> int:
    fallbacks = build_pinned_fallbacks(profile)

    if not args.apply:
        print("DRY RUN (pass --apply to upsert pinned fallbacks on Garmin Connect)")
        for wo in fallbacks:
            dto = workout_to_garmin_dto(wo)
            step_count = len(dto["workoutSegments"][0]["workoutSteps"])
            print(f"  - {wo.name}: {wo.description} (steps={step_count})")
        return 0

    gc = GarminCoachClient(profile)
    uploaded = gc.upsert_pinned_fallbacks(fallbacks)
    for item in uploaded:
        print(f"Pinned fallback ready: {item['name']} (id={item['workout_id']})")
    return 0


def _cmd_clean(_root: Path, profile: AthleteProfile, args: argparse.Namespace) -> int:
    dates = _parse_dates(args.dates) if args.dates else None
    gc = GarminCoachClient(profile)
    prefix = profile.garmin.scheduled_prefix

    if not args.apply:
        start = min(dates) if dates else date.today()
        end = max(dates) if dates else date.today() + timedelta(days=30)
        target_dates = {d.isoformat() for d in dates} if dates else None
        rows = gc.get_scheduled_range(start, end)
        matches = [
            r
            for r in rows
            if str(r.get("workoutName") or "").startswith(prefix)
            and (target_dates is None or r.get("scheduleDate") in target_dates)
        ]
        print("DRY RUN (pass --apply to delete matching [SC] workouts)")
        for r in matches:
            print(
                f"  - Would delete {r['workoutName']} "
                f"(id={r['workoutId']}, date={r['scheduleDate']})"
            )
        if not matches:
            print("  - No matching [SC] scheduled workouts found.")
        return 0

    deleted = gc.clean_scheduled_workouts(dates)
    for item in deleted:
        print(f"Deleted {item['name']} (id={item['workout_id']}, date={item['date']})")
    return 0


def _cmd_log(root: Path, profile: AthleteProfile, args: argparse.Namespace) -> int:
    dates = _parse_dates(args.dates)
    plan = _build_plan(root, profile, dates, fatigue=args.fatigue, live=False)
    log_path = root / "vault" / "training-log.md"
    entry = append_training_log(log_path, plan, notes=args.notes)
    print(f"Appended debrief to {log_path}:\n{entry}")
    return 0


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(prog="run-coach", description="Shore-Window Run Coach CLI")
    parser.add_argument("--root", default=None, help="Override tools/run-coach root directory")
    sub = parser.add_subparsers(dest="command", required=True)

    p_pull = sub.add_parser("pull", help="Pull recent dives, runs, and scheduled workouts")
    p_pull.add_argument("--days", type=int, default=14)
    p_pull.add_argument("--json", action="store_true")

    p_plan = sub.add_parser("plan", help="Generate deterministic shore-window running plan")
    p_plan.add_argument("--dates", required=True, help="Comma-separated YYYY-MM-DD shore dates")
    p_plan.add_argument("--fatigue", choices=["normal", "easy", "rest"], default="normal")
    p_plan.add_argument("--live", action="store_true", help="Refresh Garmin pull before planning")
    p_plan.add_argument("--json", action="store_true")

    p_push = sub.add_parser("push", help="Upload and schedule shore workouts on Garmin Connect")
    p_push.add_argument("--dates", required=True, help="Comma-separated YYYY-MM-DD shore dates")
    p_push.add_argument("--fatigue", choices=["normal", "easy", "rest"], default="normal")
    p_push.add_argument("--live", action="store_true")
    p_push.add_argument("--replace-existing", action="store_true")
    mode_grp = p_push.add_mutually_exclusive_group()
    mode_grp.add_argument("--dry-run", action="store_true", help="Validate only (default)")
    mode_grp.add_argument("--apply", action="store_true", help="Actually mutate Garmin Connect")

    p_pin = sub.add_parser("pin-fallbacks", help="Upsert [SC-PIN] watch fallback workouts")
    pin_grp = p_pin.add_mutually_exclusive_group()
    pin_grp.add_argument("--dry-run", action="store_true", help="Preview only (default)")
    pin_grp.add_argument("--apply", action="store_true", help="Actually upload to Garmin Connect")

    p_clean = sub.add_parser("clean", help="Delete [SC]-prefixed scheduled workouts")
    p_clean.add_argument("--dates", default=None, help="Comma-separated YYYY-MM-DD dates")
    p_clean.add_argument("--all-scheduled", action="store_true", help="Next 30 days of [SC] items")
    clean_grp = p_clean.add_mutually_exclusive_group()
    clean_grp.add_argument("--dry-run", action="store_true", help="Preview only (default)")
    clean_grp.add_argument("--apply", action="store_true", help="Actually delete from Garmin")

    p_log = sub.add_parser("log", help="Append privacy-scrubbed debrief to vault/training-log.md")
    p_log.add_argument("--dates", required=True, help="Comma-separated YYYY-MM-DD shore dates")
    p_log.add_argument("--fatigue", choices=["normal", "easy", "rest"], default="normal")
    p_log.add_argument("--notes", default="", help="Optional subjective debrief notes")

    return parser


def main(argv: Sequence[str] | None = None) -> int:
    parser = build_parser()
    args = parser.parse_args(argv)
    root = _resolve_root(args.root)
    profile = load_profile(root / "vault" / "athlete-profile.md")

    try:
        if args.command == "pull":
            return _cmd_pull(root, profile, args)
        if args.command == "plan":
            return _cmd_plan(root, profile, args)
        if args.command == "push":
            return _cmd_push(root, profile, args)
        if args.command == "pin-fallbacks":
            return _cmd_pin_fallbacks(root, profile, args)
        if args.command == "clean":
            return _cmd_clean(root, profile, args)
        if args.command == "log":
            return _cmd_log(root, profile, args)
    except GarminAuthExpiredError as exc:
        print(f"ERROR: {exc}", file=sys.stderr)
        return 2
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
