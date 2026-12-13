# Garmin Connect IQ Projects

Personal collection of custom **Garmin Connect IQ** watch faces and apps built for the **Garmin Descent G2** (`390×390` AMOLED, API `5.1`).

---

## Projects

### Watch Faces (`faces/`)
| Project | Target | Description |
| :--- | :--- | :--- |
| [quipu-g2](faces/quipu-g2/README.md) | `descentg2` | Data-dense 10-metric AMOLED watch face tailored for diving, fitness, and weather (symmetric Weather Trio, knots wind, 3h barometer trend, sunrise/sunset, burn-in-safe Medium AOD). |
| [quipu-large](faces/quipu-large/README.md) | `descentg2` | High-legibility 6-metric sibling scaled for the Descent G2's 1.2" screen (`16px` labels, `18px` date/battery, `28px` bold tabular values). Installs side-by-side with `quipu-g2`. |
| [swell-horizon](faces/swell-horizon/README.md) | `descentg2` | High-legibility minimalist marine watch face (`20px`–`32px` tabular values, `-3h/+9h` bright tide curve + meter range, waves, wind/gusts, barometer, inline vector icons, arc-only battery, and 72h offline Open-Meteo caching). |

### Apps (`apps/`)
| Project | Target | Description |
| :--- | :--- | :--- |
| [marine-briefing](apps/marine-briefing/README.md) | `descentg2` | Standalone 120h (5-day) offline marine briefing Glance + 3-page app (6h/3h swell & wind timeline, M2+K1 harmonic tides & moon phase, 100% offline 24h barometer & twilight) across GPS + 4 offshore dive sites. |

---

## Prerequisites (macOS)

1. **Java (OpenJDK):**
   ```bash
   brew install openjdk
   # Ensure /opt/homebrew/opt/openjdk/bin is in PATH (~/.zshrc)
   ```
2. **Garmin Connect IQ SDK Manager:**
   - Download from [developer.garmin.com/connect-iq/sdk](https://developer.garmin.com/connect-iq/sdk/).
   - Install the latest SDK and download the **Descent G2** (`descentg2`) device profile.
3. **Developer Signing Key (one-time):**
   ```bash
   mkdir -p ~/.garmin
   openssl genrsa -out ~/.garmin/developer_key.pem 4096
   openssl pkcs8 -topk8 -inform PEM -outform DER \
     -in ~/.garmin/developer_key.pem -out ~/.garmin/developer_key.der -nocrypt
   chmod 600 ~/.garmin/developer_key.pem ~/.garmin/developer_key.der
   ```
4. **OpenMTP (for USB sideloading):**
   ```bash
   brew install --cask openmtp
   ```

---

## Building & Testing in Simulator

Inside any project directory (e.g., `faces/quipu-g2/`):

```bash
# Build debug binary (-O 2 -l 3 -w) and launch Connect IQ Simulator
./scripts/build.sh --run

# Build optimized, stripped release binary (-r -O 2 -l 3 -w) for the watch
./scripts/build.sh --release
```

### Simulator Verification Checklist
- **Populate mock data:** **Simulation → Activity Monitor**, **Simulation → Activity Data** (Play), and **Simulation → Weather**.
- **Test Always-On Display:** **Settings → Display Mode → Always-On**.
- **Verify AMOLED Burn-in Safety:** **File → View Screen Heat Map** → click **Start** (24-hour simulation must maintain `Burn-in State: NO` and `<10%` luminance).

---

## Sideloading to Garmin Descent G2 (macOS)

1. On the watch: switch temporarily to a **stock Garmin watch face**, and confirm **Settings → System → USB Mode → MTP**.
2. Quit **Garmin Express** and any stale **OpenMTP** window (`Cmd+Q`).
3. Plug in the Descent G2 with the official Garmin USB cable, then open **OpenMTP** (set **Settings → MTP Mode → Kalam**).
4. Copy the compiled `bin/*-release.prg` into `Primary/GARMIN/APPS/`.
5. Unplug the watch, then hold **MENU (UP) → Watch Face** and apply your face.

*(Modern Garmin firmware automatically moves/hides sideloaded `.prg` files from `GARMIN/APPS/` after unplugging — your faces remain installed. Uninstall via **Connect IQ phone app → My Device → My Watch Faces**.)*

### Alternatives to OpenMTP
- **Wireless OTA (Roadmap):** Export a `.iq` package (`monkeyc -e`) and upload it as a private **Connect IQ Beta App** (visible only to your Garmin account, no public review) to install/update over Bluetooth without cables.
- **Finder-integrated USB:** **MacDroid** mounts Garmin MTP storage directly in macOS Finder.
