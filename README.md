# SnowDesk

Snow falls over your Mac desktop, settles on the top edges of your windows and at the bottom of the screen, and stays there until you clean it up with one of eight tools. Clicks and typing pass straight through to your applications.

It can also replace your wallpaper with one of five living winter scenes that share the same weather.

Native Swift, SwiftUI, AppKit and Metal. No third-party code. Requires macOS 14 or later; the build contains Apple silicon and Intel code.

![Tool palette](docs/palette.png)

## Build and run

You need the full Xcode application (developed with Xcode 27.3).

```bash
git clone https://github.com/ElbrusGarayev/SnowDesk.git && cd SnowDesk
```

```bash
./build.sh
```

```bash
./run.sh
```

`build.sh` puts the finished application at `dist/SnowDesk.app`. `run.sh` builds it if the sources changed and starts it. `./build.sh --test` runs the automated tests first. You can also open `SnowDesk.xcodeproj` and press Run.

To install, drag `dist/SnowDesk.app` into the Applications folder. To uninstall, turn off *Launch at login*, quit, and delete the application; its data is listed under [Privacy](#privacy).

A local build carries an ad-hoc signature: it runs on the Mac that built it, but Gatekeeper stops it on others. See [docs/DISTRIBUTION.md](docs/DISTRIBUTION.md).

## Use

SnowDesk has no Dock icon. Click the snowflake in the menu bar for weather, sliders, tools and settings. If you hide the menu bar icon, open SnowDesk again from the Applications folder to get the settings.

| Shortcut | Action |
| --- | --- |
| ⌃⌥S | Snowfall on or off |
| ⌃⌥T | Tool palette |
| ⌃⌥C | Clear snow |
| ⌃⌥P | Pause |
| ⌃⌥W | Interact with the wallpaper |
| 1–8 | Switch tool, while a tool is active |
| Esc or right-click | Put the tool away, leave interaction mode |

The first five can be changed under Settings › Shortcuts, which also reports conflicts.

| Tool | How it works |
| --- | --- |
| 1 Leaf Blower | Hold to blow. Scroll: power. ⇧: turbo. ⌥ scroll: aim |
| 2 Flamethrower | Hold to melt. Scroll: intensity. ⇧: wider flame. ⌥ scroll: aim |
| 3 Broom | Drag to push snow along, or over the edge |
| 4 Snow Shovel | Hold to scoop and carry, release to dump or throw |
| 5 Vacuum Cleaner | Hold to suck up snow. Scroll: power. E: empty the container |
| 6 Hair Dryer | Hold to blow. M: cold or hot. Scroll: power. ⌥ scroll: aim |
| 7 Snow Sprayer | Hold to add snow. Scroll: density. ⌥ scroll: spread |
| 8 Magic Clean | Clears everything, with six animations and five scopes |

While a tool is active, the overlay receives your clicks. Put the tool away to use your applications again.

To keep the bottom of the screen free, turn off *Pile up at the bottom of the screen* in the menu. Snow that lies there falls away; windows still collect snow.

**Santa** crosses the screen in his sleigh every two to four minutes while it snows, each time from another edge and height. He is only a picture: he takes no clicks and leaves the snow alone. Settings › General has a switch and a *Show Now* button.

## Live wallpapers

![Nordic Aurora](docs/wallpaper.jpg)

Open **Gallery** from the menu bar and click *Apply Wallpaper*: Alpine Cabin, Winter Kyoto, Nordic Aurora, New York Winter or Frozen Forest.

| Mode | What you see |
| --- | --- |
| Desktop Snow | Snow over your windows, your own wallpaper. The default |
| Interactive Wallpaper | A living scene behind icons and windows, no snow in front |
| Immersive Winter | Both, with one wind, one snowfall and one weather |

- **Your own wallpaper is never changed.** SnowDesk covers it with a window and removes that window when you choose *Restore Original Wallpaper* or quit.
- **Normally the scene takes no clicks**; desktop icons work as usual. In interaction mode you can switch single windows and lanterns, push lanterns, shake snow off branches, leave footprints, touch water, bend the aurora and send shooting stars. Clicks on the desktop then go to the scene instead of the icons. Esc, right-click, *Exit* or a minute without input ends it.
- **All eight tools work on the scene** wherever no window is in the way. Clearing snow shows the wood, stone, tiles or ice below, and snow gathers there again.
- **Weather and time** are remembered per wallpaper: nine conditions, an automatic sequence or the desktop’s own weather; seven times of day, the real time, a fixed hour, or a full day in 10 minutes to 24 hours.
- **Several displays** can show different scenes. Rotation, a schedule and favourites are under Gallery › Settings.
- Snow, lamps and melted places survive a restart. Up to twelve hours of snowfall are added for the time SnowDesk was closed; you can turn that off.

The scenes are drawn in 3D by the application and look like it: closer to a film set than to a photograph. See [docs/WALLPAPERS.md](docs/WALLPAPERS.md).

Sound is off by default. All sounds are synthesised; there are no recordings.

## Privacy

- No network code, no analytics, no accounts.
- No screen recording. SnowDesk asks macOS only for the position, size, order and owning application of windows. It does not read their titles or contents.
- Keyboard input is received only for the shortcuts above, and in full only while a tool is active. Nothing typed is logged.
- **Accessibility is optional.** It makes snow react sooner when windows move and lets it settle on the Dock. Everything else works without it.

Data stays in two places: preferences under `app.snowdesk.SnowDesk`, and the state of snow and wallpapers in `~/Library/Application Support/app.snowdesk.SnowDesk/`.

## Performance

Measured on one Mac (M5 Pro, macOS 27.2.1, one 1512×982 pt display, Release build, Cozy Winter preset). CPU is a share of one core.

| Mode | CPU | Memory |
| --- | --- | --- |
| Low power: 24 fps, 1× scale | 2.0 % | 110 MB |
| On battery: 30 fps, 1.5× scale | 2.3–2.6 % | 128 MB |
| 60 fps, high quality | 4.7 % | 151 MB |

**The memory target of under 100 MB for light use is not met.** About 74 MB is taken by the graphics driver as soon as a process renders anything with Metal: a minimal test program that draws a 64×64 image already uses 81 MB. The 60 fps mode sits at the 150 MB target. Energy use, other Macs and several displays have not been measured.

Measure it yourself with `Scripts/measure.sh 30 '{}'`.

A live wallpaper costs considerably more, mostly on the GPU. On the same Mac, automatic quality on battery or mains, 30 fps:

| | CPU | Memory | GPU per frame at 3024×1964 |
| --- | --- | --- | --- |
| Wallpaper, one display | 9–10 % | 370–390 MB | 4–5 ms for the cabin, Kyoto and the forest, 9 ms for the aurora, 12 ms for New York |

These come from an optimised test build over three seconds each, without desktop snow being drawn at the same time, not from a long run of the finished application. A wallpaper that windows cover completely is not drawn. *Still picture on battery* and *Eco* reduce the cost further.

## Known limits

- Snow also falls over full-screen applications. Turn it off in Settings › General, or for single applications under Exclusions. Slide shows stay free of snow by default.
- Maximised windows have no room above them, so snow falls past them.
- Snow settles on the Dock only with Accessibility access, and only when the Dock is at the bottom and not hidden.
- If the menu bar is set to hide automatically on the desktop, a maximised window looks like a full-screen one and hides the snow on that display.
- Without Accessibility, a window drag may be noticed a fraction of a second late.
- Snow on a window is restored after a relaunch only while that window is still open.

What was tested, and what was not, is in [docs/VERIFICATION.md](docs/VERIFICATION.md). How it works is in [ARCHITECTURE.md](ARCHITECTURE.md).
