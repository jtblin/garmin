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

2. **Summarize baseline context concisely:**
   Report recent dive load (4d dive count, max depth, last dive end time) and
   14-day running volume.

3. **Confirm shore dates & subjective feel:**
   If the user has not already provided both, ask in one brief prompt:
   - Upcoming shore dates (`YYYY-MM-DD,...`)
   - Subjective readiness (`normal`, `easy`, or `rest`)

4. **Generate deterministic plan:**
   ```bash
   cd /Users/jerome/src/garmin/tools/run-coach && uv run run-coach plan --dates <YYYY-MM-DD,...> --fatigue <normal|easy|rest>
   ```
   Present the clearance tier, 14-day volume tier, rationale, and exact pace
   bands for each shore date. Allow 1-turn negotiation (adjusting `--fatigue`
   or `--dates` and re-running `run-coach plan`).

5. **Push & log ONLY after explicit user confirmation:**
   ```bash
   cd /Users/jerome/src/garmin/tools/run-coach && \
     uv run run-coach push --dates <YYYY-MM-DD,...> --fatigue <normal|easy|rest> --replace-existing --apply && \
     uv run run-coach log --dates <YYYY-MM-DD,...> --fatigue <normal|easy|rest> --notes "<terse summary>"
   ```
   Optionally refresh watch-pinned fallbacks (`[SC-PIN]`) if requested or if
   the 14-day volume tier shifted:
   ```bash
   cd /Users/jerome/src/garmin/tools/run-coach && uv run run-coach pin-fallbacks --apply
   ```

6. **Sync reminder:**
   Remind the user to open Garmin Connect on their phone so the Descent G2
   syncs the scheduled workouts before heading out.
