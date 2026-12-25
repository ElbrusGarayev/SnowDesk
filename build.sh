#!/bin/bash
# Builds SnowDesk and puts the finished application at dist/SnowDesk.app.
#   ./build.sh                 Release build
#   ./build.sh --test          run the automated tests first
#   SIGN_IDENTITY="Developer ID Application: …" ./build.sh    sign for distribution
set -euo pipefail
cd "$(dirname "$0")"

TEST=no
for a in "$@"; do
    case "$a" in
        --test) TEST=yes ;;
        -h|--help) sed -n '2,5p' "$0" | sed 's/^# *//'; exit 0 ;;
        *) echo "Unknown option: $a (try --help)" >&2; exit 2 ;;
    esac
done
if ! xcodebuild -version >/dev/null 2>&1; then
    echo "The full Xcode application is required, not just the Command Line Tools." >&2
    echo "After installing it: sudo xcode-select -s /Applications/Xcode.app" >&2
    exit 1
fi
[ "$TEST" = no ] || Scripts/test.sh

mkdir -p build dist
echo "Building SnowDesk (Release)…"
if ! xcodebuild -project SnowDesk.xcodeproj -scheme SnowDesk -configuration Release \
    -destination "generic/platform=macOS" -derivedDataPath build/DerivedData build > build/build.log 2>&1; then
    grep -E "error:" build/build.log | sort -u | head -20 || true
    echo "Build failed. Full log: build/build.log" >&2
    exit 1
fi
rm -rf dist/SnowDesk.app
ditto build/DerivedData/Build/Products/Release/SnowDesk.app dist/SnowDesk.app
if [ -n "${SIGN_IDENTITY:-}" ]; then
    codesign --force --options runtime --timestamp --sign "$SIGN_IDENTITY" dist/SnowDesk.app
fi
codesign --verify --strict dist/SnowDesk.app
echo "Done: dist/SnowDesk.app ($(lipo -archs dist/SnowDesk.app/Contents/MacOS/SnowDesk))"
