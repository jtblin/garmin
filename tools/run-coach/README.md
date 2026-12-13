# Shore-Window Run Coach

Deterministic, dive-aware running planner for the **Garmin Descent G2**, built around irregular liveaboard turnarounds (`4 days diving`, `1–2 days ashore`, occasional `4–6 day` shore breaks).

- **Target method:** Pace-only (`pace.zone`, `workoutTargetTypeId: 6`) anchored on `VMA = 14.0 km/h` (`vault/athlete-profile.md`)—no chest strap required and optical wrist HR excluded.
- **Safety gates:** Evaluates real Descent G2 dive telemetry (`maxDepth`, `bottomTime`, `endTimeGMT`, `decoDive`) plus a 14-day running volume impact guard (`ramp < 10 km`, `base 10–25 km`, `full > 25 km`).
- **Namespace isolation:** Only manages `[SC]` (scheduled) and `[SC-PIN]` (pinned fallback) workouts; existing strength or manual workouts are never touched.

---

## 1. One-Time Watch Setup (Disable Daily Suggested Workouts)

On your **Garmin Descent G2**:
1. Open the **Run** activity profile.
2. Hold the **Menu / Up** button.
3. Navigate to **Training → Workouts → Daily Suggestions → Settings**.
4. Set **Workout Prompt** to **Off**.

Boat days will stay blank until you push a shore-window plan.

---

## 2. Refresh Garmin OAuth Tokens (When Needed)

Tokens live in `~/.garminconnect`. If `run-coach` reports an expired session, refresh interactively in your terminal:

```bash
uvx --from git+https://github.com/Taxuspt/garmin_mcp garmin-mcp-auth
```

---

## 3. CLI Quick Reference

Run inside `/Users/jerome/src/garmin/tools/run-coach`:

```bash
# Install / sync dependencies
uv sync

# 1. Pull last 14 days of dives, runs, and scheduled workouts (privacy-scrubbed cache)
uv run run-coach pull --days 14

# 2. Show upcoming runnable shore windows from vault/schedule.md
#    (embarkation day mornings = runnable; trip.start+1..trip.end = blocked)
uv run run-coach schedule --days 21

# 3. Preview deterministic plan (auto-picks next shore window if --dates omitted)
uv run run-coach plan --fatigue normal
uv run run-coach plan --dates 2026-12-14,2026-12-19 --fatigue normal

# 4. Validate DTOs without mutating Garmin Connect (dry-run is default)
uv run run-coach push --dry-run

# 5. Upload and schedule onto Garmin Connect Calendar
uv run run-coach push --replace-existing --apply

# 5. Upsert 2 pinned watch fallback workouts ([SC-PIN], never scheduled on calendar)
uv run run-coach pin-fallbacks --apply

# 6. Clean up [SC] scheduled workouts (dry-run first, then --apply)
uv run run-coach clean --dates 2026-12-14,2026-12-15 --apply

# 7. Append privacy-scrubbed debrief to vault/training-log.md
uv run run-coach log --dates 2026-12-14,2026-12-15 --notes "Legs fresh, ready for sub-T"
```

---

## 4. Extending Modes (Future `ae_vma_land`)

`src/run_coach/planner.py` exposes the `TrainingMode` protocol and `get_mode(name)` registry:
- Active MVP mode: `norwegian_liveaboard`
- Reserved slot: `ae_vma_land` (Athlete-Endurance VMA multi-week land block). Implement a class matching `TrainingMode` (`plan_window` and `build_pinned_fallbacks`), register it in `get_mode()`, and flip `mode: ae_vma_land` in `vault/athlete-profile.md`.
