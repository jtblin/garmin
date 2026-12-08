#!/usr/bin/env bash
set -euo pipefail

if ! command -v java >/dev/null 2>&1 && [[ -d "/opt/homebrew/opt/openjdk/bin" ]]; then
  export PATH="/opt/homebrew/opt/openjdk/bin:$PATH"
fi

PROJECT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
CIQ_BASE="$HOME/Library/Application Support/Garmin/ConnectIQ"
SDK_DIR="$(cat "$CIQ_BASE/current-sdk.cfg")"
KEY_PATH="$HOME/.garmin/developer_key.der"

MODE="debug"
RUN_SIM=false
for arg in "$@"; do
  case "$arg" in
    --release) MODE="release" ;;
    --run) RUN_SIM=true ;;
  esac
done

mkdir -p "$PROJECT_DIR/bin"

if [[ "$MODE" == "release" ]]; then
  OUT_PRG="$PROJECT_DIR/bin/swell-horizon-release.prg"
  EXTRA_FLAGS=(-r -O 2)
  echo "Compiling Swell Horizon RELEASE (-r -O 2 -l 3 -w) for descentg2..."
else
  OUT_PRG="$PROJECT_DIR/bin/swell-horizon.prg"
  EXTRA_FLAGS=(-O 2)
  echo "Compiling Swell Horizon DEBUG (-O 2 -l 3 -w) for descentg2..."
fi

"$SDK_DIR/bin/monkeyc" \
  -d descentg2 \
  -f "$PROJECT_DIR/monkey.jungle" \
  -o "$OUT_PRG" \
  -y "$KEY_PATH" \
  -w \
  -l 3 \
  "${EXTRA_FLAGS[@]}"

echo "Build succeeded: $OUT_PRG ($(du -h "$OUT_PRG" | awk '{print $1}'))"

if [[ "$RUN_SIM" == "true" ]]; then
  echo "Launching Connect IQ Simulator..."
  open -a "$SDK_DIR/bin/ConnectIQ.app"
  for _ in $(seq 1 20); do
    if pgrep -f "ConnectIQ.app/Contents/MacOS/simulator" >/dev/null 2>&1; then
      sleep 1
      break
    fi
    sleep 0.5
  done
  "$SDK_DIR/bin/monkeydo" "$OUT_PRG" descentg2
fi
