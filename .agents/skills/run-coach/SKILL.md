---
name: run-coach
description: >
  Turnaround shore-window running coach for Garmin Descent G2. Use whenever
  planning, reviewing, or scheduling running workouts after diving or liveaboard
  trips, or when the user invokes /run-coach.
---

# Shore-Window Run Coach

Guides a 60-second liveaboard turnaround check-in using the deterministic Python
engine in `tools/run-coach/` and syncs pace-targeted workouts to Garmin Connect
Calendar.

## Rules

- **NEVER compute pace targets, dive-clearance tiers, or Garmin workout JSON manually.**
  Always call `uv run run-coach` in `/Users/jerome/src/garmin/tools/run-coach`.
- **NEVER mutate Garmin Connect (`--apply`) without explicit user approval.**
- **Respect privacy:** Never paste GPS coordinates or city/dive-site names into
  `vault/training-log.md`.

## Procedure

1. **Pull latest Garmin telemetry (14 days):**
   ```bash
   cd /Users/jerome/src/garmin/tools/run-coach && uv run run-coach pull --days 14
   ```
   If it exits with an auth error, print the refresh command and stop:
   ```bash
   uvx --from git+https://github.com/Taxuspt/garmin_mcp garmin-mcp-auth
   ```

2. **Read boat schedule & summarize baseline context:**
   - Run `cd /Users/jerome/src/garmin/tools/run-coach && uv run run-coach schedule`
     and read `vault/schedule.md` (if the user provides a new schedule
     screenshot or date change, update `vault/schedule.md` first).
   - **Liveaboard turnaround rule:** **Embarkation day (`trip.start`) mornings ARE runnable**
     (boarding is afternoon/evening; that is the main running window between
     back-to-back trips). Only `trip.start + 1` through `trip.end` (dive &
     return days) are blocked boat days.
   - Summarize recent dive load (4d dive count, max depth, last dive end time)
     and 14-day running volume.

3. **Confirm shore dates & subjective feel:**
   Propose the next runnable window (or multiple upcoming embarkation mornings)
   from `run-coach schedule`, and ask for subjective readiness (`normal`,
   `easy`, or `rest`) if not already stated.

4. **Generate deterministic plan:**
   Omit `--dates` to auto-plan the next runnable shore window from
   `vault/schedule.md`, or pass `--dates YYYY-MM-DD,...` to schedule multiple
   turnaround mornings at once:
   ```bash
   cd /Users/jerome/src/garmin/tools/run-coach && uv run run-coach plan --fatigue <normal|easy|rest>
   ```
   Present the clearance tier, 14-day volume tier, rationale, and exact pace
   bands for each shore date. Allow 1-turn negotiation (adjusting `--fatigue`
   or `--dates` and re-running `run-coach plan`).

5. **Push & log ONLY after explicit user confirmation:**
   ```bash
   cd /Users/jerome/src/garmin/tools/run-coach && \
     uv run run-coach push [--dates <YYYY-MM-DD,...>] --fatigue <normal|easy|rest> --replace-existing --apply && \
     uv run run-coach log [--dates <YYYY-MM-DD,...>] --fatigue <normal|easy|rest> --notes "<terse summary>"
   ```
   Optionally refresh watch-pinned fallbacks (`[SC-PIN]`) if requested or if
   the 14-day volume tier shifted:
   ```bash
   cd /Users/jerome/src/garmin/tools/run-coach && uv run run-coach pin-fallbacks --apply
   ```

6. **Sync reminder:**
   Remind the user to open Garmin Connect on their phone so the Descent G2
   syncs the scheduled workouts before heading out.
