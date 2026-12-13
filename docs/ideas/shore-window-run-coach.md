# Shore-Window Run Coach

## Problem Statement
How might we replace Garmin's generic Daily Suggested Workouts with a pace-targeted, dive-aware running coach built around irregular liveaboard turnarounds (4 days diving, 1–2 days ashore, occasional 6-day breaks) that syncs native structured workouts directly to the Descent G2—using deterministic physiology rules, Git-versioned Markdown logs, and zero extra Gemini API billing?

## Recommended Direction
Turn Garmin's **Daily Suggested Workouts permanently OFF** on the Descent G2 so boat days stay completely blank, and replace it with an on-demand **Shore-Window Check-In Coach** (Direction A) paired with **2–3 pinned fallback workouts** on the watch (from Direction C).

Separate reasoning from math: a small, **deterministic Python physiology engine** in `tools/run-coach/` owns all pace zones (anchored on VMA / threshold pace + RPE—never unreliable optical wrist HR), post-dive clearance gates (computed from actual Garmin dive timestamps, depth, and dive count), and shore-window templates (`1-day turnaround`, `2-day turnaround`, `4–6 day mini-block`). Start with a `norwegian_liveaboard` mode optimized for low-frequency aerobic base and sub-threshold maintenance, with a clean pluggable interface to add `ae_vma_land` (Athlete-Endurance VMA) when transitioning to a land-based block.

When opening the laptop on turnaround day (or ahead of a 6-day shore break), invoke an **Antigravity skill (`/run-coach`)** running on the existing Google AI Ultra quota. It pulls recent dives and runs via Garmin MCP, runs the Python engine for the upcoming shore window, explains its exact rationale, allows 1-turn negotiation, appends to the Git Markdown vault (`athlete-profile.md`, `training-log.md`), and pushes **pace-targeted** structured workouts *only* onto shore dates in Garmin Connect Calendar.

## Baseline Context & Discovery Findings
- **Project Location:** `/Users/jerome/src/garmin/tools/run-coach/` *(Note: `~/src/garmin` currently has no git remote; if ever pushed publicly, keep personal dive/run logs private or gitignored.)*
- **Garmin MCP Discovered:** `Taxuspt/garmin-mcp` (`garmin-mcp` v0.1.0) is cached in `uv` (`~/.cache/uv/`) with existing tokens in `~/.garminconnect/garmin_tokens.json` (May 2026) and `~/.garminconnect_base64`. Its former editable directory `~/src/garmin_mcp` no longer exists, and it is **not currently registered** in `~/.gemini/antigravity/mcp_config.json`.
  - **Key Capability Confirmed:** `garmin_mcp/workouts.py` already implements `upload_workout`, `schedule_workout`, `delete_workout`, `get_workouts`, and `get_scheduled_workouts`, alongside `activity_management.py` (`get_activities_by_date`, `get_activity`, `get_activity_splits`), `health_wellness.py`, and `training.py`.
- **Reference Physiology Baseline:** `VMA = 14.0 km/h` (`4:17 /km` at 100% VMA), **pace-targeted only** (no HR strap; optical Descent G2 HR excluded from workout targets):
  - **Post-Dive Flush (60–65% VMA):** `6:36–7:09 /km`
  - **Easy / Aerobic EF (65–72% VMA):** `5:57–6:36 /km`
  - **Norwegian Sub-Threshold (82–87% VMA):** `4:56–5:14 /km` *(short reps ~`4:55–5:02 /km`, long 10m reps ~`5:05–5:14 /km`)*
  - **Future AE VMA Intervals (95–105% VMA):** `4:05–4:31 /km`

## Key Assumptions to Validate
- [x] **Garmin MCP reconnection & auth health:** Registered `garmin` (`Taxuspt/garmin_mcp`, `garminconnect 0.3.2`) in `~/.gemini/antigravity/mcp_config.json`; refreshed OAuth tokens in `~/.garminconnect/` and verified `AUTH: OK`.
- [x] **Garmin Connect write/schedule path works end-to-end:** Verified `upload_workout` (`pace.zone` + `RepeatGroupDTO` readback intact), `schedule_workout` (HTTP 200 + GraphQL `workoutScheduleSummariesScalar` confirmed), and deletion (HTTP 404 after delete + clean calendar). *(Note: watch-side sync with DSW disabled still to be confirmed on next Descent G2 sync, and `garmin-mcp` has a minor `delete_workout` quirk noted below.)*
- [x] **Descent G2 dive telemetry fidelity:** Verified via live `get_activities` query — `single_gas_diving` and `apnea_diving` activities include `startTimeLocal`, `endTimeGMT`, `maxDepth`/`avgDepth`, `bottomTime`, `surfaceInterval`, `decoDive`, and `summarizedDiveGases`.
- [ ] **Pace + RPE calibration without chest HR:** Validate over 2–3 real turnaround cycles that VMA-derived pace zones + post-dive pace backoff feel properly dialed in.

## Verified Garmin Telemetry & DTO Notes
- **Dive Telemetry Units & Fields (`single_gas_diving` / `apnea_diving`):**
  - `maxDepth` / `avgDepth` are returned in **centimeters** (divide by `100` for meters; e.g., `2740.2` → `27.4 m`).
  - `bottomTime` / `duration` are in **seconds**; `surfaceInterval` is in **milliseconds**.
  - `endTimeGMT`, `startTimeLocal`, `diveNumber`, `decoDive` / `isDecoDive`, and `summarizedDiveInfo.summarizedDiveGases` (`oxygenContent`, `heliumContent`) are all present.
  - **Observed Liveaboard Cadence (Dec 10–13, 2026):** 4 dives/day on intermediate dive days (up to `27.4 m`, last dive ending `~17:43` local), 2 morning dives on turnaround day (Dec 12 ending `11:26` local), followed by a `09:20` run on Dec 13 (~`22 h` post-dive surface interval, `0.98 km` @ `7:09 /km`).
- **Workout DTO & `garmin_mcp` Quirks (`garminconnect 0.3.2`):**
  - `pace.zone` (`workoutTargetTypeId: 6`) preserves `targetValueOne` (faster bound in **m/s**) and `targetValueTwo` (slower bound in **m/s**) verbatim on server readback; `RepeatGroupDTO` (`stepTypeId: 6`, `numberOfIterations`) nests child `ExecutableStepDTO` steps cleanly.
  - `schedule_workout` (`POST workout-service/schedule/{id}`) returns HTTP `200` and appears immediately in GraphQL `workoutScheduleSummariesScalar`.
  - **Delete quirk in `garminconnect 0.3.2`:** `garmin_client.client.delete("connectapi", ..., api=True)` succeeds on Garmin's servers and deletes the workout (subsequent `get_workout_by_id` returns `404` and schedule clears), **but** returns a `dict` instead of an HTTP `Response` object—so `garmin_mcp`'s `delete_workout` tool raises `AttributeError: 'dict' object has no attribute 'status_code'` even when deletion succeeded. Our `tools/run-coach/` transport or cleanup helper should either call `garminconnect` directly or verify `404` / calendar clearance cleanly.

## MVP Scope
**In (`tools/run-coach/` v0.1):**
- One-time Descent G2 setup: disable Daily Suggested Workouts prompt on-watch.
- Git-tracked Markdown vault: `athlete-profile.md` (VMA `14.0 km/h`, dive safety gates, active mode) and `training-log.md` (append-only debriefs & scheduled sessions).
- Deterministic Python engine (`norwegian_liveaboard` mode):
  - Post-dive clearance & impact-readiness rules for 1-day, 2-day, and 4–6-day shore windows.
  - Pace-only Garmin workout JSON generator (warmup, sub-threshold intervals or easy EF, cooldown).
- Garmin Connect integration via `Taxuspt/garmin-mcp` (`upload_workout`, `schedule_workout`, `delete_workout`).
- Antigravity `/run-coach` skill: read Garmin MCP → run Python engine → explain & negotiate → update Markdown vault → push shore-day workouts + maintain 2 pinned watch fallbacks (`PostDive-Easy`, `Aerobic-EF`).

**Out (deferred until MVP proves itself):**
- Background scheduled crons, Google Calendar roster sync, `ae_vma_land` multi-week plan generator, automatic heat/humidity pace adjustment.

## Not Doing (and Why)
- **Daily background cron / autopilot scheduling** — Offline liveaboard trips create watch-sync race conditions and silent token failures; a 60s turnaround check-in on the laptop is simpler and reliable.
- **Pure-LLM workout programming** — LLMs drift on pacing math and load-progression rules; deterministic Python owns the numbers while the LLM handles synthesis and negotiation.
- **Heart-rate targeted workouts or optical HR analytics** — Descent G2 optical wrist HR is unreliable without a chest strap; pace targets + RPE + dive-load gates are cleaner.
- **Athlete-Endurance VMA full block engine in MVP** — Keep the mode boundary pluggable now; build `ae_vma_land` when an actual land training block starts.
- **Custom Connect IQ watch app / web dashboard** — Native Garmin Calendar workouts already provide phone-free alerts and pace gauges on the Descent G2; Git Markdown already gives full inspectability.
- **Direct Gemini API / Google Cloud Billing** — Running as an Antigravity skill uses the existing Ultra quota with zero billing or server overhead.

## Open Questions Before Implementation
- Confirm typical liveaboard Day 4 last-dive time and dive profile (e.g., 3–4 NDL dives/day finishing early afternoon vs deco) to set default post-dive lockout hours in `athlete-profile.md`.
- Confirm whether `~/src/garmin` will stay private or eventually go public (if public, put `training-log.md` in `.gitignore` or a private sibling repo).
