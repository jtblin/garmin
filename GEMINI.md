# Garmin Connect IQ Workspace (`~/src/garmin`)

Workspace guidelines, target hardware constraints, and Monkey C engineering standards for custom Garmin watch faces and Connect IQ apps.

---

## 1. Repository Structure

```text
~/src/garmin/
├── GEMINI.md                     # Agent engineering instructions (this file)
├── README.md                     # Setup, project catalog, simulator & sideloading guide
├── .gitignore                    # Excludes bin/, *.prg, *.iq, *.der, *.pem, .DS_Store
├── faces/                        # Custom Connect IQ watch faces
│   ├── quipu-g2/                 # Data-dense 10-metric Quipu face for Descent G2
│   ├── quipu-large/              # High-legibility 6-metric Quipu face for 1.2" Descent G2
│   └── swell-horizon/            # High-legibility marine face (72h offline Open-Meteo, -3h/+9h tide curve, 20-32px icons/metrics)
└── apps/                         # Custom or audited open-source Connect IQ apps & glances
```

---

## 2. Target Hardware Profile (`descentg2`)

- **Device ID:** `descentg2` (Garmin Descent G2)
- **Display:** `390×390` round **AMOLED** touchscreen (`1.2"` / `30.4 mm`, `325 PPI` ≈ `12.8 px/mm`, `screenProtectionSupport: true`, `alphaBlendingSupport: true`)
- **Wrist Legibility Baseline:** Because `12px` is sub-millimeter (`0.94 mm`) on a `1.2"` dial, prefer `>=16px` labels, `>=18px` date/battery, and `>=28px` bold tabular values for effortless at-a-glance readability.
- **API Level:** `5.1` (System 8; `minApiLevel="5.0.0"`)
- **Memory Limits:** `128 KB` (`watchFace`), `768 KB` (`watchApp`), `64 KB` (`glance`/`background`), `3 MB` Graphics Resource Pool
- **Launcher Icon:** `60×60` PNG
- **Hardware `SensorHistory` Intervals:** HR `60s`, Pressure `120s`, Body Battery `180s`
- **Dive Computer Safety Boundary:** Connect IQ is automatically suspended during active dives. Garmin does **not** expose dive telemetry (`CNS %`, `OTU`, tissue load, `No-Fly`, `Surface Interval`, dive log) to third-party watch faces.

---

## 3. Local Toolchain & Build Standards

- **Java:** Homebrew OpenJDK (`/opt/homebrew/opt/openjdk/bin`, on `PATH` in `~/.zshrc`)
- **Connect IQ SDK:** Resolved dynamically via `~/Library/Application Support/Garmin/ConnectIQ/current-sdk.cfg`
- **Signing Key:** `~/.garmin/developer_key.der` (never commit keys into this repo)
- **MTP Sideloading:** `/Applications/OpenMTP.app` (Kalam mode)

### Mandatory Compiler Flags
- **Debug / Simulator:** `-d descentg2 -w -l 3 -O 2` (strict type checking + optimization, 0 warnings)
- **Device Release (Sideload):** `-d descentg2 -w -l 3 -r -O 2` (stripped release binary; ~4× smaller than debug)

### Standard Project Commands (per face/app)
```bash
# Debug build
./scripts/build.sh

# Optimized release build for sideloading
./scripts/build.sh --release

# Build and launch in Connect IQ Simulator
./scripts/build.sh --run

# Regenerate custom BMFonts & launcher icon (macOS CoreText/AppKit via Swift)
swift ./scripts/gen_assets.swift .
```

---

## 4. Monkey C & Real-Hardware Reliability Rules

1. **Permissions (`manifest.xml`):**
   - Always declare `Positioning` when reading `Weather.CurrentConditions.observationLocationPosition` or `Activity.Info.currentLocation` — Garmin silently returns `null` without it.
   - Declare `ComplicationSubscriber` to read API 5.1 native OS metrics (`COMPLICATION_TYPE_BODY_BATTERY`, `COMPLICATION_TYPE_SUNRISE`, `COMPLICATION_TYPE_SUNSET`, `COMPLICATION_TYPE_SEA_LEVEL_PRESSURE`).
   - Declare `SensorHistory` for Body Battery / Pressure history fallbacks.
2. **Never Trust Single-Sample `SensorHistory` Queries:**
   - The newest bucket on real hardware frequently has `sample.data == null`. Query `:period => 10` (Body Battery) or `5` (HR history) and scan for the first valid in-bounds sample (`0..100` for Body Battery, `1..254` for HR).
   - For meteorological pressure trends, use a `3h` duration window (`>= 1h` actual span, `±1.2 hPa` threshold) rather than short sample counts.
3. **Weather & Location Fallbacks:**
   - `Weather.getCurrentConditions().windSpeed` is often `null` on regional feeds — fall back to the closest `Weather.getHourlyForecast()` slot (±2h) and retain valid readings across brief Bluetooth drops.
   - Persist last valid `(lat, lon)` to `Application.Storage` (only on `>0.05°` movement, rejecting `(0,0)` / invalid sentinels) for offline `Weather.getSunrise`/`getSunset` fallback. Compute tomorrow's sunrise via local noon of day+1 (DST-safe).
4. **Tiered Caching & Zero 1 Hz Waste:**
   - Awake `onUpdate()` runs at 1 Hz. Only update seconds and live `currentHeartRate` at 1 Hz; cache `ActivityMonitor`/battery (`30s`), shared `Weather`/`SensorHistory` (`180s`), and date/sun (`600s` / day rollover). Call `invalidateCache()` on `onShow()` / `onExitSleep()`.
   - Precompute static arc/tick trig geometry once in `onLayout()`.
   - Wrap every independent data query in `try / catch` so a sensor/API glitch degrades to `"--"` instead of crashing to `IQ!`.
5. **Monkey C Strict Type (`-l 3`) Pitfalls:**
   - `Numeric` is a compile-time typedef and cannot be used with runtime `instanceof`; check `Number`, `Float`, `Double`, and `Long` explicitly.
   - Always import `Toybox.Math` when calling `Math.*` to avoid slow dynamic lookups and `-l 3` errors.
   - Narrow nullable object properties into local variables before accessing methods across boolean expressions.
6. **AMOLED Burn-In & Battery Hygiene:**
   - Short-circuit `onUpdate()` when `(System has :getDisplayMode) && System.getDisplayMode() == System.DISPLAY_MODE_OFF`.
   - Keep Always-On Display luminance well below `10%` with per-minute pixel shifting; verify via Simulator **File → View Screen Heat Map** (24-hour simulation must end with `Burn-in State: NO`).
   - Trim custom BMFont charsets to only rendered glyphs and use `NSFont.monospacedDigitSystemFont` for numeric fonts to prevent 1 Hz horizontal jitter.
   - Restore `dc.setPenWidth(1)` after thick arc/stroke rendering.
7. **Device Sideloading & Deployment Hygiene:**
   - Before overwriting a sideloaded `.prg`, switch the watch to a stock watch face, quit stale OpenMTP sessions (`Cmd+Q`), plug in via the official Garmin data cable (`USB Mode = MTP`), then reopen OpenMTP fresh (Kalam mode) and copy `bin/*-release.prg` into `Primary/GARMIN/APPS/`.
   - Firmware automatically moves/hides `.prg` files out of `GARMIN/APPS/` upon unplugging (normal anti-piracy behavior).
   - For zero-cable wireless updates, consider exporting a `.iq` bundle (`monkeyc -e`) as a Connect IQ **Private Beta App** (private to your Garmin account, no public review).
