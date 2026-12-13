"""Athlete profile loader and privacy-scrubbed Markdown training log I/O."""

from __future__ import annotations

import re
from datetime import UTC, datetime
from pathlib import Path
from typing import Any

import yaml

from run_coach.models import (
    AthleteProfile,
    DiveClearanceConfig,
    GarminConfig,
    VolumeTierConfig,
    WindowPlan,
)

_COORD_PAIR_RE = re.compile(
    r"(?:lat(?:itude)?\s*[:=]?\s*)?-?\d{1,2}\.\d{2,}\s*,\s*"
    r"(?:lon(?:gitude)?\s*[:=]?\s*)?-?\d{1,3}\.\d{2,}",
    re.IGNORECASE,
)
_LABELED_COORD_RE = re.compile(
    r"\b(?:lat|latitude|lon|lng|longitude)\s*[:=]\s*-?\d{1,3}\.\d+\b",
    re.IGNORECASE,
)
_DEFAULT_LOCATION_WORDS = (
    "Phuket",
    "Khao Lak",
    "Similan",
    "Chalong",
    "Patong",
    "Rawai",
    "Thailand",
)


def split_frontmatter(raw_text: str) -> tuple[dict[str, Any], str]:
    """Parse leading YAML frontmatter block and return (metadata, body)."""
    text = raw_text.lstrip()
    if not text.startswith("---"):
        return {}, raw_text.strip()
    parts = text.split("---", 2)
    if len(parts) < 3:
        return {}, raw_text.strip()
    meta = yaml.safe_load(parts[1]) or {}
    if not isinstance(meta, dict):
        raise ValueError("Markdown frontmatter must be a YAML mapping.")
    return meta, parts[2].strip()


def load_profile(path: Path) -> AthleteProfile:
    """Load AthleteProfile from a Markdown file with YAML frontmatter."""
    meta, body = split_frontmatter(path.read_text(encoding="utf-8"))
    dc_raw = meta.get("dive_clearance") or {}
    vt_raw = meta.get("volume_tiers_14d_km") or {}
    gm_raw = meta.get("garmin") or {}

    return AthleteProfile(
        vma_kmh=float(meta.get("vma_kmh", 14.0)),
        mode=str(meta.get("mode", "norwegian_liveaboard")),
        timezone=str(meta.get("timezone", "Asia/Bangkok")),
        default_run_time=str(meta.get("default_run_time", "07:30")),
        target_mode=str(meta.get("target_mode", "pace")),
        dive_clearance=DiveClearanceConfig(
            red_max_hours=float(dc_raw.get("red_max_hours", 12.0)),
            amber_max_hours=float(dc_raw.get("amber_max_hours", 18.0)),
            yellow_max_hours=float(dc_raw.get("yellow_max_hours", 24.0)),
            deco_red_hours=float(dc_raw.get("deco_red_hours", 24.0)),
            heavy_dive_count_4d=int(dc_raw.get("heavy_dive_count_4d", 12)),
            heavy_dive_amber_hours=float(dc_raw.get("heavy_dive_amber_hours", 20.0)),
        ),
        volume_tiers_14d_km=VolumeTierConfig(
            ramp_max=float(vt_raw.get("ramp_max", 10.0)),
            base_max=float(vt_raw.get("base_max", 25.0)),
        ),
        garmin=GarminConfig(
            tokenstore=str(gm_raw.get("tokenstore", "~/.garminconnect")),
            scheduled_prefix=str(gm_raw.get("scheduled_prefix", "[SC]")),
            pinned_prefix=str(gm_raw.get("pinned_prefix", "[SC-PIN]")),
        ),
        notes=body,
    )


def sanitize_text(text: str, extra_terms: tuple[str, ...] = ()) -> str:
    """Strip GPS coordinates and known location/city names from log text."""
    cleaned = _COORD_PAIR_RE.sub("[redacted-coords]", text)
    cleaned = _LABELED_COORD_RE.sub("[redacted-coord]", cleaned)
    for term in (*_DEFAULT_LOCATION_WORDS, *extra_terms):
        if term:
            cleaned = re.sub(rf"\b{re.escape(term)}\b", "[redacted-loc]", cleaned, flags=re.I)
    return cleaned


def append_training_log(
    log_path: Path,
    plan: WindowPlan,
    *,
    notes: str = "",
    timestamp: datetime | None = None,
) -> str:
    """Append a concise, privacy-scrubbed Markdown debrief entry to training-log.md."""
    ts = (timestamp or datetime.now(UTC)).astimezone(UTC)
    date_span = (
        f"{plan.days[0].run_date.isoformat()}..{plan.days[-1].run_date.isoformat()}"
        if len(plan.days) > 1
        else (plan.days[0].run_date.isoformat() if plan.days else ts.date().isoformat())
    )

    first_clear = plan.days[0].clearance if plan.days else None
    lines: list[str] = [
        f"## {ts.date().isoformat()} — Shore Window ({date_span})",
        f"- **Mode:** `{plan.mode}` | **14d Run Volume:** `{plan.volume_14d_km:.2f} km` "
        f"(`{plan.volume_tier.value}`)",
    ]
    if first_clear is not None:
        hrs = (
            f"{first_clear.hours_since_last_dive:.1f}h"
            if first_clear.hours_since_last_dive is not None
            else "n/a"
        )
        lines.append(
            f"- **Pre-Window Dive Load:** {first_clear.dives_4d} scuba dives / 4d "
            f"(max `{first_clear.max_depth_4d_m:.1f}m`, surface interval `{hrs}`)"
        )
    if plan.warnings:
        lines.append(f"- **Guards:** {sanitize_text(' '.join(plan.warnings))}")

    lines.append("- **Planned Sessions:**")
    for day in plan.days:
        if day.workout is None:
            lines.append(
                f"  - `{day.run_date.isoformat()}` (`{day.clearance.tier.value.upper()}`): "
                f"REST — {sanitize_text(day.rationale)}"
            )
        else:
            lines.append(
                f"  - `{day.run_date.isoformat()}` (`{day.clearance.tier.value.upper()}`): "
                f"**{day.workout.name}** (~{day.workout.estimated_minutes}m) — "
                f"{sanitize_text(day.workout.description)}"
            )

    if notes.strip():
        lines.append(f"- **Notes:** {sanitize_text(notes.strip())}")

    entry = "\n".join(lines) + "\n"
    existing = log_path.read_text(encoding="utf-8") if log_path.exists() else "# Training Log\n"
    sep = "\n" if existing.endswith("\n") else "\n\n"
    log_path.write_text(f"{existing}{sep}{entry}", encoding="utf-8")
    return entry
