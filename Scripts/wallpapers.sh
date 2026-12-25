#!/bin/bash
# Renders wallpapers without opening a window. See render_wallpapers.swift for the options.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
S="$ROOT/SnowDesk"; OUT="$ROOT/build/wallpapers"
mkdir -p "$OUT/res"
ln -sfn "$S/Rendering/Shaders" "$OUT/res/Shaders"; ln -sfn "$S/Resources/Wallpapers" "$OUT/res/Wallpapers"
SRC=("$ROOT/Scripts/render_wallpapers.swift" "$S"/Environment/*.swift "$S"/Scenes/*.swift "$S"/Weather/{WindField,WeatherTransition,FogSystem,AtmosphericLighting,DayNightCycle}.swift
     "$S"/Wallpaper/{WallpaperConfiguration,WallpaperScene,WallpaperRenderer}.swift "$S"/Simulation/MathSupport.swift "$S"/Tools/ToolKinds.swift "$S"/Rendering/RendererError.swift)
if [ ! -x "$OUT/render" ] || [ -n "$(find "${SRC[@]}" -newer "$OUT/render" -print -quit)" ]; then
    swiftc -O -swift-version 5 -parse-as-library -o "$OUT/render" "${SRC[@]}"
fi
"$OUT/render" "$OUT/res" "$@"
