#!/bin/bash
# Builds SnowDesk if its sources changed, then starts it.
#   ./run.sh            build if needed and start
#   ./run.sh --rebuild  always build
set -euo pipefail
cd "$(dirname "$0")"
APP="$PWD/dist/SnowDesk.app"
BIN="$APP/Contents/MacOS/SnowDesk"
if [ "${1:-}" = "--rebuild" ] || [ ! -x "$BIN" ] ||
    [ -n "$(find SnowDesk SnowDesk.xcodeproj/project.pbxproj -type f -newer "$BIN" -print -quit)" ]; then
    ./build.sh
fi
# Replace a copy started from this folder; other copies are left alone.
if PID=$(pgrep -f "^$BIN"); then
    kill $PID
    for _ in $(seq 50); do pgrep -f "^$BIN" >/dev/null || break; sleep 0.1; done
fi
open "$APP"
echo "SnowDesk is running. Look for the snowflake in the menu bar."
