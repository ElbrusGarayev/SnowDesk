import AppKit
import SwiftUI
import XCTest
@testable import SnowDesk

@MainActor
final class InterfaceTests: XCTestCase {
    private let suite = "SnowDeskTests.interface"
    private var folder: URL { URL(fileURLWithPath: NSTemporaryDirectory() + "SnowDeskRenders") }

    private func coordinator() throws -> AppCoordinator {
        UserDefaults().removePersistentDomain(forName: suite)
        let d = UserDefaults(suiteName: suite)!
        let store = PreferencesStore(defaults: d)
        store.settings.general.onboardingDone = true
        store.settings.general.showStatistics = true
        store.save()
        return try AppCoordinator(defaults: d, storage: FileManager.default.temporaryDirectory.appendingPathComponent("SnowDeskLive-\(UUID().uuidString)"))
    }

    private func snapshot<V: View>(_ name: String, _ view: V, _ c: AppCoordinator, size: CGSize? = nil, dark: Bool = false) throws {
        let host = NSHostingView(rootView: view.environmentObject(c).environmentObject(c.prefs).environmentObject(c.tools)
            .environmentObject(c.permissions).environmentObject(c.hotKeys).environmentObject(PaletteModel()))
        let w = NSWindow(contentRect: CGRect(origin: CGPoint(x: -9000, y: -9000), size: size ?? host.fittingSize), styleMask: [.borderless], backing: .buffered, defer: false)
        w.isReleasedWhenClosed = false
        w.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        w.contentView = host
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date() + 0.25)
        XCTAssertGreaterThan(host.bounds.width, 100, name)
        let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: rep)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try rep.representation(using: .png, properties: [:])?.write(to: folder.appendingPathComponent("ui-\(name).png"))
        w.close()
    }

    func testMenuAndPanelsRender() throws {
        let c = try coordinator()
        for dark in [false, true] {
            let s = dark ? "-dark" : ""
            try snapshot("menu" + s, MenuBarView().background(Color(nsColor: .windowBackgroundColor)), c, dark: dark)
            c.tools.activate(.leafBlower, at: V2(300, 300), settings: AppSettings.Tools())
            try snapshot("palette" + s, ToolPaletteView(close: {}), c, dark: dark)
            try snapshot("controls" + s, ToolControlsView(), c, dark: dark)
            c.tools.deactivate()
        }
        try snapshot("onboarding", OnboardingView(done: {}).background(Color(nsColor: .windowBackgroundColor)), c)
    }

    func testGalleryRenders() throws {
        let c = try coordinator()
        for s in WallpaperGalleryView.Section.allCases {
            try snapshot("gallery-\(s.rawValue)", WallpaperGalleryView(section: s).environmentObject(c.wallpapers).background(Color(nsColor: .windowBackgroundColor)), c, size: CGSize(width: 1060, height: 900), dark: s == .favorites)
        }
        try snapshot("interaction", InteractionBar().environmentObject(c.wallpapers), c)
    }

    func testEverySettingsSectionRenders() throws {
        let c = try coordinator()
        for s in SettingsView.Section.allCases {
            try snapshot("settings-\(s.rawValue)", SettingsView(section: s).background(Color(nsColor: .windowBackgroundColor)), c, size: CGSize(width: 760, height: 620))
        }
    }

    /// Starts the real application on the real desktop for a few seconds. It briefly takes
    /// the pointer, so it runs only on request: TEST_RUNNER_SNOWDESK_LIVE=1 Scripts/test.sh
    func testLiveToolModeAndEscape() throws {
        guard ProcessInfo.processInfo.environment["SNOWDESK_LIVE"] == "1" else { throw XCTSkip("needs the desktop; opt in with SNOWDESK_LIVE=1") }
        let c = try coordinator()
        c.prefs.settings.general.fullScreenSupport = true
        c.prefs.settings.exclusions.duringPresentations = false
        let front = NSWorkspace.shared.frontmostApplication
        c.start()
        defer { c.shutdown() }
        RunLoop.main.run(until: Date() + 1.5)
        XCTAssertGreaterThan(c.engine.snow.count, 5, "display link drives the simulation")
        XCTAssertEqual(c.overlays.entries.count, NSScreen.screens.count)
        let w = try XCTUnwrap(c.overlays.entries.values.first?.window)
        XCTAssertTrue(w.ignoresMouseEvents)
        XCTAssertFalse(w.canBecomeKey)
        XCTAssertFalse(w.isOpaque)
        XCTAssertFalse(w.hasShadow)

        func key(_ code: UInt16, _ s: String) -> NSEvent {
            NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber,
                             context: nil, characters: s, charactersIgnoringModifiers: s, isARepeat: false, keyCode: code)!
        }
        c.activate(.broom)
        RunLoop.main.run(until: Date() + 0.3)
        XCTAssertFalse(w.ignoresMouseEvents)
        XCTAssertTrue(w.isKeyWindow)
        XCTAssertEqual(NSWorkspace.shared.frontmostApplication, front, "the user's application stays active")
        w.sendEvent(key(18, "1"))
        XCTAssertEqual(c.tools.active, .leafBlower)
        w.sendEvent(key(26, "7"))
        XCTAssertEqual(c.tools.active, .sprayer)
        w.sendEvent(key(53, "\u{1b}"))
        XCTAssertNil(c.tools.active)
        XCTAssertTrue(w.ignoresMouseEvents, "clicks pass through again")
        XCTAssertFalse(w.isKeyWindow, "keyboard focus is returned")
        XCTAssertTrue(w.isVisible)

        // Pausing freezes the flakes, resuming moves them again.
        c.setPaused(true)
        RunLoop.main.run(until: Date() + 0.2)
        let t = c.engine.time
        RunLoop.main.run(until: Date() + 0.4)
        XCTAssertEqual(c.engine.time, t)
        c.setPaused(false)
        RunLoop.main.run(until: Date() + 0.4)
        XCTAssertGreaterThan(c.engine.time, t)

        // Nothing is computed while the overlay cannot be seen.
        w.orderOut(nil)
        RunLoop.main.run(until: Date() + 0.4)
        XCTAssertFalse(c.overlays.isDrawing)
        let hiddenAt = c.engine.time
        RunLoop.main.run(until: Date() + 0.4)
        XCTAssertEqual(c.engine.time, hiddenAt)
        w.orderFrontRegardless()
        RunLoop.main.run(until: Date() + 0.8)
        XCTAssertTrue(c.overlays.isDrawing)
        XCTAssertGreaterThan(c.engine.time, hiddenAt)
        print("LIVE conflicts: \(c.hotKeys.conflicts)")
    }

    /// Shows real wallpapers on the real desktop for about a quarter of a minute; on request only,
    /// like the test above. Prints what they cost.
    func testLiveWallpapers() throws {
        guard ProcessInfo.processInfo.environment["SNOWDESK_LIVE"] == "1" else { throw XCTSkip("needs the desktop; opt in with SNOWDESK_LIVE=1") }
        func originals() -> [URL?] { NSScreen.screens.map { NSWorkspace.shared.desktopImageURL(for: $0) } }
        let before = originals()
        // A locked or sleeping screen delivers no display refreshes. The frames are then driven
        // by hand: same code, but nothing is said about what is visible.
        let asleep = CGDisplayIsAsleep(CGMainDisplayID()) != 0
        print("LIVE screen \(asleep ? "asleep: frames driven by hand" : "awake")")
        let c = try coordinator()
        c.prefs.settings.wallpaper.staticOnBattery = false
        c.wallpapers.ignoresVisibility = true
        c.start()
        func pump(_ seconds: Double, until done: () -> Bool = { false }) {
            let end = CACurrentMediaTime() + seconds
            while !done(), CACurrentMediaTime() < end {
                let next = CACurrentMediaTime() + 1 / 30
                if asleep { for s in c.wallpapers.stages.values { c.wallpapers.frame(s, now: next) } }
                RunLoop.main.run(until: Date() + max(0.001, next - CACurrentMediaTime()))
            }
        }
        func wait(_ limit: Double, _ done: () -> Bool) { pump(limit, until: done) }
        func measure(_ name: String) {
            let cpu = PerformanceMonitor.cpuTime(), t = Date(), f = c.wallpapers.stages.values.map { $0.current?.renderer.relights ?? 0 }
            pump(3)
            let s = c.wallpapers.stages.values.first
            print(String(format: "LIVE %@: %.1f%% CPU, %.0f MB, wallpaper GPU %.1f ms, overlay drawing %@, lit layers %@", name, (PerformanceMonitor.cpuTime() - cpu) / Date().timeIntervalSince(t) * 100, PerformanceMonitor.memoryMB(),
                         s?.gpuTime.milliseconds ?? 0, "\(c.overlays.isDrawing)", "\(f) -> \(c.wallpapers.stages.values.map { $0.current?.renderer.relights ?? 0 })"))
        }
        measure("desktop snow")
        XCTAssertTrue(c.wallpapers.stages.isEmpty)

        let began = Date()
        c.applyWallpaper("AlpineCabin")
        wait(10) { c.wallpapers.stages.values.first?.current != nil }
        print(String(format: "LIVE first wallpaper after %.2f s", Date().timeIntervalSince(began)))
        let stage = try XCTUnwrap(c.wallpapers.stages.values.first)
        XCTAssertNil(c.wallpapers.error)
        XCTAssertEqual(c.wallpapers.stages.count, NSScreen.screens.count)
        XCTAssertTrue(stage.window.isVisible)
        XCTAssertTrue(stage.window.ignoresMouseEvents)
        XCTAssertTrue(c.engine.isSnowing, "immersive mode keeps the desktop snow")
        pump(1.4)
        if !asleep { XCTAssertEqual(stage.window.alphaValue, 1, accuracy: 0.01) }
        let t0 = try XCTUnwrap(stage.current).engine.time
        measure("immersive")
        XCTAssertGreaterThan(try XCTUnwrap(stage.current).engine.time, t0 + 2, "the scene runs in real time")

        // Crossfade: two wallpapers at most, and only for a moment.
        c.applyWallpaper("NordicAurora")
        wait(10) { stage.current?.id == "NordicAurora" }
        XCTAssertNotNil(stage.outgoing)
        wait(4) { stage.outgoing == nil }
        XCTAssertNil(stage.outgoing)

        c.prefs.settings.wallpaper.mode = .interactiveWallpaper
        pump(0.3)
        XCTAssertFalse(c.engine.isSnowing)
        measure("interactive wallpaper")

        c.toggleInteraction()
        XCTAssertTrue(c.wallpapers.isInteracting)
        c.wallpapers.pointer(.down, V2(0.4, 0.15), stage)
        c.wallpapers.pointer(.up, V2(0.4, 0.15), stage)
        XCTAssertGreaterThanOrEqual(stage.current?.engine.meteor.w ?? -1, 0)
        XCTAssertLessThan(stage.window.level.rawValue, NSWindow.Level.normal.rawValue)
        c.hotKeys.onEscape?()
        XCTAssertFalse(c.wallpapers.isInteracting)

        c.setPaused(true)
        pump(1.2)
        let held = stage.current?.engine.time
        pump(0.5)
        XCTAssertEqual(stage.current?.engine.time, held, "paused")
        c.setPaused(false)
        c.shutdown()

        // The choice survives a relaunch; the user's own wallpaper was never touched.
        let again = PreferencesStore(defaults: UserDefaults(suiteName: suite)!)
        XCTAssertEqual(again.settings.wallpaper.selected, "NordicAurora")
        XCTAssertEqual(again.settings.wallpaper.mode, .interactiveWallpaper)
        XCTAssertEqual(originals(), before)
    }
}
