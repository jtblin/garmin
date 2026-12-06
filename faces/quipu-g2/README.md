# Quipu G2 — Garmin Descent G2 Watch Face

A lightweight, battery-efficient Monkey C watch face for the **Garmin Descent G2** (`390×390` AMOLED, API `5.1`), inspired by Quipu's instrument-gauge layout and tailored for diving, weather, and daily fitness.

---

## Dial Layout

| Position | Metric | Data Source & Fallback Chain |
| :--- | :--- | :--- |
| **Top Arc + Center** | **Steps** + Goal Arc (`%` / `100%`) | `ActivityMonitor.getInfo()` |
| **Upper-Left** | **HR** | Live `Activity.currentHeartRate` → `ActivityMonitor.getHeartRateHistory(5)` |
| **Upper-Center** | **Weather Trio:** `RAIN` · **`[TEMP]`** · `HUM` | `Weather.getCurrentConditions()` (respects °C/°F device setting) |
| **Upper-Right** | **KCAL** | `ActivityMonitor.getInfo().calories` |
| **Clock Left** | **Wind (`KNTS`)** | `CurrentConditions.windSpeed` → closest `Weather.getHourlyForecast()` (±2h) → 2h cache (`m/s × 1.943844`) |
| **Center Hero** | **Clock** + **`DAY DD MMM`** | `System.getClockTime()` (respects 12h/24h setting) + `Gregorian.info()` |
| **Clock Right** | **Seconds (`SEC`)** | Awake only (hidden in AOD) |
| **Lower-Left** | **Body Battery (`ENERGY`)** | `Complications.COMPLICATION_TYPE_BODY_BATTERY` → `SensorHistory` (`:period => 10`, `0..100`) |
| **Lower-Center** | **Sea-Level Pressure (`PRESS`)** + Trend Arrow | `COMPLICATION_TYPE_SEA_LEVEL_PRESSURE` → `meanSeaLevelPressure` / history / ambient; 3-hour `SensorHistory` trend (`±1.2 hPa`, `>=1h` span) |
| **Lower-Right** | **Next `SUNRISE` / `SUNSET`** | `COMPLICATION_TYPE_SUNRISE`/`SUNSET` → `Weather.getSunrise`/`getSunset` via weather/activity/GPS/`Storage` location |
| **Bottom + Arc** | **Battery `%`** + Arc | `System.getSystemStats().battery` (cyan >30%, amber ≤30%, red ≤15%) |

---

## AMOLED & Power Design

- **Medium AOD:** Displays dimmed Weather Trio, Hero Clock, `DAY DD MMM`, and Battery `%` in place with a 5×3 per-minute pixel shift (~`2.9%` luminance in Simulator Heat Map, `Burn-in State: NO`).
- **Display Off Short-Circuit:** Immediately clears and returns on `System.DISPLAY_MODE_OFF` (Sleep Schedule / AOD off).
- **Tiered Caching:** Only seconds and live HR update at 1 Hz while awake; steps/kcal/battery refresh every 30s; shared Weather/Wind/Body Battery/Pressure refresh every 3 min; static arc ticks are precomputed once in `onLayout()`.
- **Custom Tabular BMFonts:** Generated via macOS CoreText/AppKit (`scripts/gen_assets.swift`) using `monospacedDigitSystemFont` with trimmed numeric charsets (`label_15`: `2.9 KB`, `value_23`: `3.7 KB`) to prevent 1 Hz horizontal jitter and minimize RAM.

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

Release binary output: `bin/quipu-g2-release.prg`.
