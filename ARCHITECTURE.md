# Architecture

`AppCoordinator` owns everything and connects it. The simulation knows nothing about AppKit or Metal, so it can be tested without a screen.

```
WindowTracker ──windows──▶ CollisionSurfaceBuilder ──surfaces──▶ SurfaceRegistry
                                                                      │
display link ─▶ OverlayManager ─▶ AppCoordinator.frame ─▶ SimulationEngine ─▶ RenderScene ─▶ MetalRenderer
                                        ▲                     ▲
                     OverlayInputController ─▶ ToolManager ───┘
```

| Folder | Responsibility |
| --- | --- |
| `App` | Launch, coordination, menu bar, auxiliary windows, rules for hiding the overlay |
| `Overlay` | One transparent panel per display, tool input |
| `WindowTracking` | Window list, occlusion, conversion to surfaces, optional Accessibility events |
| `Simulation` | Clock, flakes, wind, turbulence, air flow, collisions, engine |
| `Accumulation` | Snow surfaces: deposit, compaction, avalanches, melting, window inertia |
| `Effects` | Dust, flame, steam, water, falling chunks |
| `Tools` | The eight tools |
| `Rendering` | Metal renderers, shaders, drawn tool and flake art |
| `Wallpaper` | Wallpaper windows, loading, crossfade, visibility, saved state, renderer |
| `Scenes` | The five wallpapers: geometry and behaviour of their own |
| `Environment` | Snow on scenery, plants, water, particles, interaction |
| `Weather` | Shared weather, wind in space, day cycle, light, fog |
| `Audio` | Synthesiser and mixing |
| `Services` | Permissions, power, performance budget, persistence, shortcuts |
| `Settings`, `UI` | Settings model and SwiftUI views |

## Decisions

**One coordinate system.** Everything uses points with the origin at the top left of the primary display and y pointing down, as `CGWindowList` reports them. AppKit coordinates are converted at the boundary in `CoordinateSpace`.

**Overlay.** Each display has a non-activating `NSPanel` one level below the Dock: above windows, below the Dock, menu bar and notifications. It ignores mouse events unless a tool is active, and cannot become key otherwise. Even with a tool the user's application stays active, and focus returns to it afterwards.

**Finding windows.** `CGWindowListCopyWindowInfo` needs no permission for geometry. It is polled lazily at rest and every frame while a window moves; workspace notifications and, if permitted, Accessibility events trigger an immediate look. Titles are not used.

**Occlusion.** For each window's top edge, the ranges covered by windows in front are subtracted. Snow lands only on visible ranges, and the shader hides existing snow behind front windows per pixel.

**Fixed time steps.** The simulation runs at 60 or 30 steps per second and the renderer interpolates, so movement does not depend on the frame rate. Drag is integrated exactly. Gaps, such as sleep, are dropped.

**Snow is mass.** A surface is a row of columns holding mass and compaction; height follows from both. A ledger tracks mass added, melted, removed and escaped, and tests check that it balances. Steep slopes relax, overfull ones release avalanches. A moved window keeps or sheds snow depending on its acceleration.

**Quality does not change the weather.** With fewer flakes, each carries more mass, so snow piles up equally fast.

**Shaders compile at launch.** The `.metal` sources ship inside the application and are compiled by the system on start. Xcode's separate Metal Toolchain download is therefore not needed to build.

**Performance budget.** `PerformancePolicy` is a pure function from settings, power, temperature and load to frame rate, particle count and render scale. Rendering stops when the display sleeps, the screen is locked, or the overlay cannot be seen.

**Hiding.** `ExclusionPolicy` decides from the window list. A window covering the display counts as full screen if there is no menu bar, or if it is raised above ordinary windows and belongs to the frontmost application. The second condition keeps transparent overlays of other utilities from hiding the snow.

## Live wallpapers

```
SimulationEngine ──wind, snowfall──▶ WeatherManager ──▶ EnvironmentEngine ─▶ WallpaperRenderer
       ▲                                  │                    ▲
       └────────── chosen condition ──────┘       EnvironmentInteractionManager ◀─ ToolManager, hand
```

**Window.** One window per display at the desktop level, above the system's wallpaper and below the icons. It ignores the mouse. In interaction mode a second, transparent panel just above the icon level catches the pointer, so application windows stay in front of it. No private API, and the system's wallpaper setting is never written.

**Real geometry, drawn once.** A scene of up to four million triangles is rasterised once into maps of position, normal, material and object, with shadows for four sun positions and light from the whole sky. After that a frame costs the same whatever the geometry. Lit layers are refreshed a few times per second, or at once while someone works on the snow; reflections, sky, fog, plants, vehicles, animals and particles move every frame. The camera is fixed, so nothing rigid can drift.

**Snow on scenery** lives on the CPU in a grid 448 cells wide, one cell per visible surface. Each cell knows its position, slope, material, shelter, temperature and moisture, where snow slides to and where it lands. A tool can only touch what can be seen. Volume is kept in a ledger, as on the desktop.

**One weather.** The desktop's simulation remains the source of wind and snowfall. A condition chosen for the wallpaper is handed to it as `weatherOverride`, and the user's sliders stay untouched. In *Interactive Wallpaper* mode the same simulation runs without flakes.

**Memory.** Baking uses its own command queue, one pass at a time. On the shared queue the driver kept about 450 MB of working memory for good. At most two wallpapers exist per display, and only during a crossfade.

**Covered.** A wallpaper nobody can see is not drawn. Its snow, weather and clock go on in four coarse steps per second.

## Changing things

- **A new wallpaper:** see [docs/WALLPAPERS.md](docs/WALLPAPERS.md).

- **A new tool:** add a case to `ToolKind`, a `CleaningTool` implementation, a case in `ToolManager`, and art in `ToolArt`.
- **A new preset:** add a case to `WeatherPreset` and its values in `apply(to:)`.
- **A new setting:** add a field with a default to `AppSettings`. Saved settings are merged over the defaults, so old files keep working.
- **New files** under `SnowDesk/` or `SnowDeskTests/` join the project automatically.
- **The icon** is drawn by `swift Scripts/make_icon.swift`.
