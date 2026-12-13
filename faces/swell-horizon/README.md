# Swell Horizon — Marine Garmin Descent G2 Watch Face

A minimalist, high-legibility marine watch face for the **Garmin Descent G2** (`390×390` AMOLED, API `5.1`), built for boat and offshore diving days with `20px`–`32px` bold typography and a **72-hour offline forecast cache**.

Installs side-by-side with `Quipu G2` and `Quipu Large` using its own unique App UUID.

---

## Dial Layout (High-Legibility Boat Edition)

| Position | Metric | Font / Icon | Data Source & Offline Behavior |
| :--- | :--- | :--- | :--- |
| **Top Dome** | **12h Harmonic Tide Curve (`-3h` / `+9h`)** | Polygon ribbon (`198px`) | Open-Meteo Marine `sea_level_height_msl` (`past_hours=6` + `72h` cache, M2/K1 harmonic fit; muted sea-teal past, bright cyan/sky future, white-core `NOW` dot) |
| **Top Readout** | **Next `HI`/`LO` + Range (`▲ HI 9:30 · 1.6m`)** | `20px` bold | Parabolic extremum refinement + visible 12h peak-to-trough height differential |
| **Top Right Pill** | **Offline Age (`6h`–`72h`)** | `15px` bold | Appears automatically in muted amber when cached forecast age reaches `>= 6h` |
| **Upper-Left** | **Waves (`1.2m 8s`)** | `22px` icon / `28px` bold | Open-Meteo `wave_height` & `wave_period` (amber at `>= 2.0m`) |
| **Upper-Right** | **Wind + Gusts (`14/22kt`)** | `22px` icon / `28px` bold | Open-Meteo `wind_speed_10m` & `wind_gusts_10m` (amber at `>= 20kt` / `>= 25kt` gust; `Toybox.Weather` pre-sync fallback) |
| **Center Hero** | **Clock + Date / Temp / Rain** | `82px` / `20px` bold | `System.getClockTime()` (`is24Hour`-aware) + `DAY DD MMM · TEMP · [droplet] RAIN%` (`°C`/`°F`-aware) |
| **Lower-Left** | **Barometer (`1014 ▲/▼`)** | `22px` icon / `32px` bold | 100% live on-watch `COMPLICATION_TYPE_SEA_LEVEL_PRESSURE` + 3h `SensorHistory` trend (`±1.2 hPa`, `>= 1h` span) |
| **Lower-Right** | **Next `SUNRISE` / `SUNSET`** | `22px` icon / `32px` bold | 100% live offline via `COMPLICATION_TYPE_SUNRISE`/`SUNSET` → `Weather.getSunrise`/`getSunset` + persisted `Storage` location |
| **Bottom Arc** | **Arc-Only Battery** | `5px` arc (`15px` alert) | Clean 84° bottom arc (cyan >30%, amber ≤30%, red ≤15%; compact `%` shown only at `<= 20%`) |

---

## Automatic Location & 1–2 Day Offline Architecture

- **Automatic Location:** Resolves coordinates passively (`Position.getInfo()` → `Activity.currentLocation` → `Weather.observationLocationPosition` → `Storage["lastLoc"]`), updating whenever you move `> 0.05°` and triggering a background refresh when connected and moved `> 0.15°` (~16 km).
- **Zero-Signal Resilience:** When `phoneConnected == false`, the background service exits immediately with zero battery waste. The watch face steps through the quantized 72-hour forecast (`mCache` + `wCache` in `Application.Storage`), while barometer trend and sunrise/sunset stay 100% live on-watch.
- **AMOLED Burn-In Safety:** Short-circuits on `System.DISPLAY_MODE_OFF`; Medium AOD renders dimmed `▲/▼ HI/LO`, `82px` Clock, `DAY DD MMM`, and a `2px` bottom battery arc with a `5×3` per-minute pixel shift.

---

## Build & Run

```bash
# Regenerate 60x60 launcher icon and trimmed tabular BMFonts
swift ./scripts/gen_assets.swift .

# Debug build + launch Descent G2 Simulator
./scripts/build.sh --run

# Optimized release build for sideloading
./scripts/build.sh --release
```

Release binary output: `bin/swell-horizon-release.prg`.
