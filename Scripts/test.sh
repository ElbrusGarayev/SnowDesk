#!/bin/bash
# Runs the automated tests, optimised and in parallel. Extra arguments go to xcodebuild,
# for example: Scripts/test.sh -only-testing:SnowDeskTests/ToolTests
# Tests on the real desktop: PARALLEL=NO TEST_RUNNER_SNOWDESK_LIVE=1 Scripts/test.sh -only-testing:SnowDeskTests/InterfaceTests
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
if ! xcodebuild -project SnowDesk.xcodeproj -scheme SnowDesk -derivedDataPath build/TestData \
    -parallel-testing-enabled "${PARALLEL:-YES}" -parallel-testing-worker-count 4 \
    SWIFT_OPTIMIZATION_LEVEL=-O test "$@" > build/test.log 2>&1; then
    grep -E "error:|failed" build/test.log | sort -u | head -40
    echo "Tests failed. Full log: build/test.log"
    exit 1
fi
RESULT="$(ls -td build/TestData/Logs/Test/*.xcresult | head -1)"
xcrun xcresulttool get test-results summary --path "$RESULT" |
    awk -F'[:,]' '/"(passed|failed|skipped)Tests"/ {gsub(/[" ]/,""); v[$1]=$2} END {printf "Passed: %d   Failed: %d   Skipped: %d\n", v["passedTests"], v["failedTests"], v["skippedTests"]}'
