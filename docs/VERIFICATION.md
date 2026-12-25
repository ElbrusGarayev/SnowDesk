# Verification

State of 26 December 2026, on one Mac: M5 Pro, macOS 27.2.1, Xcode 27.3, one built-in display.

## Automated tests

92 tests. 90 were run after the last change and pass; the two live tests passed on 25 December and were not repeated.

```bash
Scripts/test.sh
```

Two tests use the real desktop for about 20 seconds and are skipped unless you ask for them:

```bash
PARALLEL=NO TEST_RUNNER_SNOWDESK_LIVE=1 Scripts/test.sh -only-testing:SnowDeskTests/InterfaceTests
```

They cover conservation of mass, terminal velocity, frame-rate independence, wind, occlusion, several displays (simulated), window movement and closing, avalanches, melting, every tool, settings, persistence, the performance policy, sound levels, off-screen rendering, and all interface panels.

For the wallpapers: all five scenes load, differ in geometry and picture, and move while rigid parts stay put; snow is conserved; the six clearing tools uncover the surface and snow returns; sprayer and Magic Clean; materials; lamps; meteor; saving, restoring and the limit on absence; one weather for both worlds; gradual changes; the day cycle; coverage, frame rates and quality levels; schedule and rotation; loading settings of the previous version; window levels.

Snow height at default settings, simulated. Measured before the last tuning of flake count and slopes; the test's allowed ranges still hold.

| Time | On a window | At the bottom |
| --- | --- | --- |
| 1 min | 0.6 pt | 1.0 pt |
| 5 min | 3.7 pt | 6.3 pt |
| 15 min | 11.0 pt | 18.5 pt |
| 30 min | 17.7 pt | 34.0 pt |
| 60 min | 21.5 pt | 59.9 pt |

## Checked on the real desktop

- Snow falls, settles on a real window's edge and at the bottom of the screen.
- Tool mode, switching tools with number keys, Esc, return of keyboard focus, and pass-through afterwards (with generated key events).
- The user's application stays active while a tool is in use.
- Rendering stops while the overlay is hidden, and resumes.
- The overlay stays out of another application's full-screen Space when that option is off. Since 26 December it is on by default; **snow and Santa over another application's full-screen Space have not been watched yet**, only the rules are tested.
- Settings and welcome windows open; quitting saves the snow.
- CPU and memory, as listed in the README. Measured before the last two fixes to hiding rules.

- Live wallpaper test: loading (0.3 s), running in real time, crossfade, interaction mode and Esc, pause, both modes, the choice after a relaunch, and the system's wallpaper setting being unchanged. The test ignores visibility, and the desktop snow's overlay was not being drawn at that moment, so **both together were never measured or watched**.

Wallpapers were looked at as off-screen renders: every scene at its own hour and at noon, some at dusk, in fog and in a blizzard, and after using seven of the tools.

A screen recording of Nordic Aurora showed the snow on the lake vanishing in one sweep and growing back: a slide that began on a tilted block of ice spread over level ground. Fixed, with a test that watches level ground in all five scenes for ten simulated minutes.

Problems found this way and fixed: a transparent full-display window of another utility made SnowDesk hide its snow, and SnowDesk kept computing while its overlay was invisible in a full-screen Space.

## Not verified

These need hardware, permissions or time that were not available. The code handles them, but **nobody has seen them work**. Please go through this list before distributing.

| Scenario | Expected |
| --- | --- |
| Safari, Finder, VS Code, Terminal, IntelliJ in turn | Snow follows each window's top edge; clicks, text selection and scrolling work normally |
| Overlapping windows, then change which is in front | No snow on covered edges; it appears and disappears with the order |
| Drag a window slowly, then shake it | Slowly: snow stays. Shaken: it falls off |
| Resize, minimise and close a window with snow | Unsupported snow falls; nothing is left in the air |
| All eight tools with the mouse | As described in the README; pointer hidden, tool follows it |
| Second display, window moved between displays | Snow on both; the pile moves with the window |
| Disconnect a display | Its overlay disappears, the rest continues |
| Switch Spaces, open Mission Control | Snow piles do not collapse on return |
| Full-screen application, with the option off and on | Off: no snow. On: snow |
| Keynote or PowerPoint slide show | No snow |
| Sleep, wake, lock and unlock | Continues without a burst of snow |
| Allow Accessibility, then revoke it while running | Snow on the Dock appears, then goes; no crash |
| Launch at login | Starts after logging in |
| Quit and reopen with windows still open | Snow returns to the same windows |
| Sound switched on, every tool | Pleasant, no clicks. Only levels were checked, nobody has listened |
| Each wallpaper on the desktop | Icons in front, clicks and dragging files as usual, your own wallpaper back after quitting |
| Interaction mode with the mouse | Highlight, clicks, dragging, footprints; windows in front keep working |
| All eight tools on a wallpaper | Work beside windows, never through them |
| *Hide Windows & Interact* | Other applications hide, and exactly those return |
| Different wallpapers on two displays | Independent; unplugging one leaves the other running |
| Mission Control, Stage Manager and switching Spaces with a wallpaper | It stays in place behind everything |
| A wallpaper for a whole day cycle, or for hours | No jumps, memory stays level |
| Several hours in the background | Memory and CPU stay level |
| An Intel Mac; macOS 14, 15 and 26 | Builds for both architectures, but ran only on the Mac above |
