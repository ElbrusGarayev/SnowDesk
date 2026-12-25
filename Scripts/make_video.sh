#!/bin/bash
# Renders the promotional video, see make_video.swift. Needs dist/SnowDesk.app for shaders and scenes.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build video
if [ ! -x build/make_video ] || [ -n "$(find Scripts/make_video.swift SnowDesk -name '*.swift' -newer build/make_video -print -quit)" ]; then
    find SnowDesk -name '*.swift' ! -name SnowDeskApp.swift -print0 | xargs -0 swiftc -O -swift-version 5 -parse-as-library -suppress-warnings -o build/make_video Scripts/make_video.swift
fi
if [ $# -eq 0 ]; then build/make_video dist/SnowDesk.app video; rm -f video/SnowDesk-*.mp4.sb-*; else build/make_video dist/SnowDesk.app "$@"; fi
