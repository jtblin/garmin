# Quipu Large — High-Legibility Garmin Descent G2 Watch Face

A high-legibility sibling to [quipu-g2](../quipu-g2/README.md) built specifically for the **Garmin Descent G2's 1.2-inch AMOLED** screen (`390×390`, 325 PPI, API `5.1`). Preserves Quipu's instrument-gauge aesthetic while scaling labels to `16px`, date/battery to `18px`, and all 6 data values to `28px` bold tabular numerals.

Uses its own unique App UUID so it installs side-by-side with `Quipu G2`.

---

## Dial Layout (6 Hero Metrics)

| Position | Metric | Font Size | Data Source & Fallback Chain |
| :--- | :--- | :--- | :--- |
| **Top Arc + Center** | **Steps** + Dive Cyan Goal Arc | `16px` / `28px` | `ActivityMonitor.getInfo()` |
| **Upper-Left** | **HR** | `16px` / `28px` | Live `Activity.currentHeartRate` → `ActivityMonitor.getHeartRateHistory(5)` |
| **Upper-Center** | **TEMP** (Dive Cyan accent label) | `16px` / `28px` | `Weather.getCurrentConditions()` (respects °C/°F) |
| **Upper-Right** | **RAIN `%`** | `16px` / `28px` | `Weather.getCurrentConditions().precipitationChance` |
| **Center Hero** | **Clock** + **`DAY DD MMM`** | `80px` / `18px` | `System.getClockTime()` (respects 12h/24h) + `Gregorian.info()` |
| **Lower-Left** | **PRESS (`hPa`)** + 3h Trend Arrow | `16px` / `28px` | `COMPLICATION_TYPE_SEA_LEVEL_PRESSURE` → `meanSeaLevelPressure`/history; 3h `±1.2 hPa` trend |
| **Lower-Right** | **Next `SUNRISE` / `SUNSET`** | `16px` / `28px` | `COMPLICATION_TYPE_SUNRISE`/`SUNSET` → `Weather` + persisted `Storage` location |
| **Bottom + Arc** | **Battery `%`** + Arc | `18px` | `System.getSystemStats().battery` (cyan >30%, amber ≤30%, red ≤15%) |

---

## AMOLED & Power Design

- **Medium AOD:** Dimmed `TEMP`, Hero Clock, `DAY DD MMM`, and Battery `%` in place with a `5×3` per-minute pixel shift.
- **Display Off Short-Circuit:** Immediately clears and returns on `System.DISPLAY_MODE_OFF`.
- **Tiered Caching:** Precomputed arc ticks (`0` trig calls/sec), 30s medium cache, 3 min slow cache, and full `try/catch` isolation.

---

## Build & Run

```bash
# Debug build + launch Descent G2 Simulator
./scripts/build.sh --run

# Optimized release build for sideloading (~32 KB)
./scripts/build.sh --release

# Regenerate 60x60 launcher icon and custom BMFonts
swift ./scripts/gen_assets.swift .
```

Release binary output: `bin/quipu-large-release.prg`.
