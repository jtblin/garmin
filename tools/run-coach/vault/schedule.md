---
updated: 2026-12-13
embarkation_morning_runnable: true
trips:
  - id: "A26#15"
    start: "2026-12-08"
    end: "2026-12-12"
    status: completed
    notes: "Completed liveaboard block"
  - id: "2026-12/02"
    start: "2026-12-14"
    end: "2026-12-18"
    status: confirmed
    notes: "Embarkation morning runnable (Dec 14); dive/return days Dec 15-18 blocked"
  - id: "2026-12/03"
    start: "2026-12-19"
    end: "2026-12-23"
    status: confirmed
    notes: "Embarkation morning runnable (Dec 19); dive/return days Dec 20-23 blocked"
  - id: "2026-12/04"
    start: "2026-12-24"
    end: "2026-12-28"
    status: confirmed
    notes: "Embarkation morning runnable (Dec 24); dive/return days Dec 25-28 blocked"
  - id: "2026-12/05"
    start: "2026-12-29"
    end: "2027-01-03"
    status: confirmed
    notes: "Departure 29 or 30 Dec; return 2 or 3 Jan (TBC)"
---

# Liveaboard Boat Schedule

Confirmed boat blocks used by `/run-coach` to keep dive days blank and identify shore windows automatically.

- **Turnaround rule (`embarkation_morning_runnable: true`):** Embarkation day (`trip.start`) mornings are runnable ashore before afternoon/evening boarding (`Dec 14`, `Dec 19`, `Dec 24`, `Dec 29`).
- **Blocked boat days:** `trip.start + 1` through `trip.end` (`Dec 15–18`, `Dec 20–23`, `Dec 25–28`, `Dec 30–Jan 3`).

| Trip | Dates | Status | Runnable Morning | Blocked Dive/Return Days |
| :--- | :--- | :--- | :--- | :--- |
| `A26#15` | `2026-12-08` → `2026-12-12` | Completed | `2026-12-08` | `2026-12-09`..`2026-12-12` |
| `2026-12/02` | `2026-12-14` → `2026-12-18` | Confirmed | `2026-12-14` | `2026-12-15`..`2026-12-18` |
| `2026-12/03` | `2026-12-19` → `2026-12-23` | Confirmed | `2026-12-19` | `2026-12-20`..`2026-12-23` |
| `2026-12/04` | `2026-12-24` → `2026-12-28` | Confirmed | `2026-12-24` | `2026-12-25`..`2026-12-28` |
| `2026-12/05` | `2026-12-29` → `2027-01-03` | Confirmed | `2026-12-29` (TBC) | `2026-12-30`..`2027-01-03` |
