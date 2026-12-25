#!/bin/bash
# Measures CPU and memory of the Release build with temporary settings; the user's own
# settings are not read or changed.
# Usage: measure.sh <seconds> '<settings json>' [app]
set -euo pipefail
cd "$(dirname "$0")/.."
APP="${3:-build/DerivedData/Build/Products/Release/SnowDesk.app}"
HEX="<$(printf '%s' "$2" | xxd -p | tr -d '\n')>"
"$APP/Contents/MacOS/SnowDesk" -settings.v1 "$HEX" >/dev/null 2>&1 &
PID=$!
trap 'kill $PID 2>/dev/null || true' EXIT
cpu() { ps -o cputime= -p $PID | awk -F'[:.]' '{print ($1*60+$2)*100+$3}'; }
sleep 14   # start-up and the first flakes reaching the ground
A=$(cpu); sleep "$1"; B=$(cpu)
awk -v a="$A" -v b="$B" -v s="$1" 'BEGIN{printf "CPU %.1f%% of one core\n", (b-a)/s}'
footprint $PID | grep -E "Footprint|IOSurface|graphics|Malloc Small"
