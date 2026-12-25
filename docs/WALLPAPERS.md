# Live wallpapers: assets, licences and extension

## What the pictures are

The five scenes contain **no photographs, no downloaded models and no third-party textures**. Everything is built by the code in this repository: geometry in `SnowDesk/Scenes`, materials and light in `SnowDesk/Rendering/Shaders/Environment`. The gallery images are renders of the same scenes. All of it is original work of this project, so there is nothing to license or attribute. Building and place names are used descriptively; the skyline is a generic one with an Art Deco tower, not a model of a particular building.

**They look like carefully lit 3D, not like photographs.** The specification asked for scenes as photorealistic as possible. Lighting, shadows, reflections and snow come close; close-up foliage, cars, people and animals are simplified models. No photographic or AI-generated assets could be produced in the environment where this was written, so none are claimed.

## Files

| File in `SnowDesk/Resources/Wallpapers/<id>/` | Content | State |
| --- | --- | --- |
| `scene.json` | Name, text, camera, signature hour and weather, light, fog | Present for all five |
| `preview.jpg` | 1600×1000, gallery | Present, rendered |
| `motion.jpg` | 24 frames of 480×300 in 4 columns, played on hover | Present, rendered |

Depth, normals, materials, object masks, shadows and sky visibility are not files. They are rendered from the geometry when a wallpaper opens, at up to 3072 pixels, in 0.1 to 0.3 seconds on an M5 Pro.

After changing a scene, renew its images with `Scripts/wallpapers.sh previews <id>`.

## Missing assets, for a photographic version

None of these files exist, and **the current renderer does not load them**. The table is a brief for whoever produces them. Using them means adding a loader that fills the surface maps of `WallpaperRenderer` from files instead of geometry.

Each scene needs these layers at 5120×3200, seen from exactly the camera in `scene.json`:

| Path | Format | Requirement |
| --- | --- | --- |
| `<id>/plate_clean.heic` | 10-bit colour | The scene without any snow, evenly lit by an overcast sky, no baked lamps |
| `<id>/plate_plants.png` | RGBA | Flexible plants only, clean alpha |
| `<id>/depth.exr` | 16-bit float | Metres along the view axis, both layers |
| `<id>/normal.png` | 16-bit RGB | World-space normals |
| `<id>/material.png` | 8-bit, unfiltered | Material numbers of `SurfaceMaterial` |
| `<id>/objects.png` | 8-bit, unfiltered | One number per window, lamp, plant and vehicle, at most 126 |
| `<id>/lights.png` | RGB | Lamps and windows only, everything else black |

Common to all prompts: *“photorealistic, natural materials, neutral overcast light, no snow, no people, no text, no logos, sharp from foreground to background, 24 mm lens, 16:10”*. Then:

| Scene | Prompt for `plate_clean` |
| --- | --- |
| `AlpineCabin` | Weathered log cabin with stone chimney and covered porch in the Swiss Alps, wooden fences beside a flagstone path, tall spruces, jagged peaks behind, three iron lanterns on posts |
| `WinterKyoto` | Narrow lane in old Kyoto, dark timber houses with curved tile roofs, vermilion torii before a small shrine, arched wooden bridge with red railing over a stream, stone lanterns, bamboo on the left |
| `NordicAurora` | Shore of a frozen Lofoten lake, wooden jetty on the left, small rowing boat, red and ochre cabins on posts on the right, spruce forest and low mountains on the far shore, empty clear sky |
| `NewYorkWinter` | Manhattan avenue at a crossing seen from the middle of the road, brick buildings with fire escapes, shops with awnings, parked cars, traffic lights, steam pipe, Art Deco tower at the end of the street |
| `FrozenForest` | Narrow river through dense old spruce forest, mossy rocks, fallen log across the water, small wooden footbridge behind, low sun between the trees |

Only use images whose licence allows redistribution inside an application, and record source and licence here.

## Adding a wallpaper

1. Write a class that implements `WallpaperScene` in `SnowDesk/Scenes`. `build` places meshes, lamps and plants; `update` and `clicked` are optional.
2. Add `Resources/Wallpapers/<id>/scene.json`.
3. List the class in `SceneCatalog`.
4. Add the folder's files to `membershipExceptions` in the project file, next to the existing ones, so Xcode does not also copy them flat.
5. Run `Scripts/wallpapers.sh previews <id>`, then `Scripts/test.sh`.

Snow, tools, wind, weather, time of day, saving and the gallery then work without further changes.
