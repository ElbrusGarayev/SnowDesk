import AppKit
import Combine
import ServiceManagement

/// Connects the independent modules: settings, power and windows go into the simulation; the
/// simulation goes to the overlays and the sound system.
@MainActor
final class AppCoordinator: ObservableObject {
    struct Statistics: Equatable {
        var flakes = 0
        var mass: Float = 0
        var fps: Float = 0
        var cpu: Float = 0
        var memory: Double = 0
    }

    let prefs: PreferencesStore
    let engine = SimulationEngine()
    let tools: ToolManager
    let displays = DisplayManager()
    let permissions = PermissionManager()
    let hotKeys = HotKeyManager()

    @Published private(set) var isSnowing = true
    /// Paused by the user.
    @Published private(set) var isPaused = false
    @Published private(set) var stats = Statistics()
    @Published private(set) var launchAtLoginError: String?
    /// Reason for an automatic pause, if any.
    @Published private(set) var autoPause: String?

    private let renderer: MetalRenderer
    private let input: OverlayInputController
    let overlays: OverlayManager
    let wallpapers: WallpaperManager
    private let tracker = WindowTracker()
    private let audio = AudioManager()
    private let power = PowerManager()
    private let monitor = PerformanceMonitor()
    private let persistence: PersistenceManager
    private var menuBar: MenuBarController!
    private var palette: ToolPaletteController!
    private var windows: AuxiliaryWindows!
    private var interactionBar: InteractionBarController!

    private var budget = PerformanceBudget()
    private var pendingRestore: SavedSnow?
    private var restoreDeadline = 0.0
    private var lastFrame = 0.0
    private var lastSlowTick = 0.0
    private var lastSave = CACurrentMediaTime()
    private var spaceChangedAt = -100.0
    private var dockFrame: CGRect?
    private var hiddenDisplays = Set<CGDirectDisplayID>()
    private var subscriptions = Set<AnyCancellable>()
    private var slowTimer: Timer?
    private var lastSettings: AppSettings

    /// Tests pass their own storage, so they never touch the user's settings or snow.
    init(defaults: UserDefaults = .standard, storage: URL? = nil) throws {
        prefs = PreferencesStore(defaults: defaults)
        persistence = PersistenceManager(directory: storage)
        renderer = try MetalRenderer()
        tools = ToolManager(engine: engine)
        input = OverlayInputController(tools: tools)
        overlays = OverlayManager(renderer: renderer, input: input)
        wallpapers = WallpaperManager(engine: engine, tools: tools, device: renderer.device, storage: storage)
        lastSettings = prefs.settings
    }

    // MARK: Lifecycle

    func start() {
        let s = prefs.settings
        isSnowing = s.general.startAutomatically
        engine.isSnowing = isSnowing && s.wallpaper.mode.showsDesktopSnow
        engine.apply(s, immediately: true)

        menuBar = MenuBarController(coordinator: self)
        palette = ToolPaletteController(coordinator: self)
        windows = AuxiliaryWindows(coordinator: self)
        interactionBar = InteractionBarController(coordinator: self)

        overlays.onFrame = { [weak self] t in self?.frame(t) ?? RenderScene(engine: SimulationEngine(capacity: 1)) }
        input.onExit = { [weak self] in self?.tools.deactivate() }
        wallpapers.onFrame = { [weak self] t in self?.simulate(t) }
        wallpapers.onInteraction = { [weak self] on in self?.interactionChanged(on) }
        wallpapers.onSelect = { [weak self] id in
            self?.prefs.settings.wallpaper.selected = id
            self?.prefs.settings.wallpaper.rotatedAt = Date().timeIntervalSince1970
        }
        input.onSelect = { [weak self] k in self?.activate(k) }
        tools.onChange = { [weak self] k in self?.toolChanged(k) }
        displays.onChange = { [weak self] in self?.displaysChanged() }
        permissions.onChange = { [weak self] in self?.tracker.permissionChanged(); self?.refreshDock() }
        power.onChange = { [weak self] s in self?.powerChanged(s) }
        tracker.onUpdate = { [weak self] _ in self?.rebuildSurfaces() }
        tracker.onSpaceChange = { [weak self] in
            guard let self else { return }
            self.spaceChangedAt = self.engine.time
            self.tools.deactivate()
            self.wallpapers.setInteracting(false)
        }
        hotKeys.onAction = { [weak self] a in self?.perform(a) }
        hotKeys.onEscape = { [weak self] in self?.tools.deactivate(); self?.wallpapers.setInteracting(false) }

        if s.general.restoreSnow { pendingRestore = persistence.load(); restoreDeadline = CACurrentMediaTime() + 10 }
        refreshDock()
        displaysChanged()
        prefs.$settings.removeDuplicates().dropFirst().receive(on: RunLoop.main)
            .sink { [weak self] s in self?.settingsChanged(s) }.store(in: &subscriptions)
        settingsChanged(s)
        tracker.start()

        // Housekeeping once per second; tolerant, so macOS can coalesce it with other work.
        let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.slowTick() } }
        t.tolerance = 0.3
        RunLoop.main.add(t, forMode: .common)
        slowTimer = t

        if !s.general.onboardingDone { windows.showOnboarding() }
    }

    func shutdown() {
        tools.deactivate()
        saveSnow()
        wallpapers.shutdown()
        prefs.save()
        audio.stop()
        tracker.stop()
    }

    private func saveSnow() {
        lastSave = CACurrentMediaTime()
        if prefs.settings.general.restoreSnow { persistence.save(engine.registry, displays: displays.displays) } else { persistence.clear() }
    }

    // MARK: Frame

    /// Nothing moves by itself: paused, or snowfall is off and the air is clear.
    private var isFrozen: Bool { isPaused || budget.isPaused }

    /// With several displays each one asks, and so do the wallpapers; the simulation advances
    /// only once per moment.
    private func simulate(_ now: Double) {
        if now > lastFrame + 0.002 {
            let began = CACurrentMediaTime()
            let dt = Float(min(0.1, now - lastFrame))
            lastFrame = now
            tracker.tick(began)
            if tools.active != nil { input.moved() }
            if isFrozen { engine.registry.hideMissing() } else {
                wallpapers.advance(dt: dt)
                engine.advance(to: now)
                engine.events.avalanche += engine.registry.releaseMissing(now: engine.time, spaceChangedAt: spaceChangedAt,
                                                                          emitter: engine.emitter, effects: engine.effects)
            }
            let tool = tools.tool.map { ($0.kind, tools.state, $0.readout) }
            let audible = !isFrozen && !(prefs.settings.sound.muteWhenInactive && tool == nil)
            audio.update(engine, tool: tool, settings: prefs.settings, audible: audible, now: began, dt: dt)
            monitor.frame(duration: CACurrentMediaTime() - began, interval: 1 / Double(max(1, budget.fps)))
        }
    }

    private func frame(_ now: Double) -> RenderScene {
        simulate(now)
        var visual: ToolVisual?
        if let t = tools.tool {
            visual = ToolVisual(kind: t.kind, state: tools.state, readout: t.readout, opacity: prefs.settings.tools.opacity,
                                showRadius: prefs.settings.tools.showRadius)
        }
        return RenderScene(engine: engine, alpha: isFrozen ? 1 : engine.clock.alpha, tool: visual)
    }

    private func slowTick() {
        let now = CACurrentMediaTime()
        if menuBar.isPopoverShown || windows.isSettingsVisible {
            stats = Statistics(flakes: engine.snow.count, mass: engine.registry.totalMass, fps: monitor.fps, cpu: monitor.cpuPercent,
                               memory: PerformanceMonitor.memoryMB())
        }
        wallpapers.slowTick(now, showStatistics: menuBar.isPopoverShown || windows.isSettingsVisible || windows.isGalleryVisible)
        if now - lastSlowTick > 4 {
            lastSlowTick = now
            permissions.refresh()
            refreshDock()
            engine.forgetClosedWindows(exists: WindowSnapshot.exists)
        }
        if now - lastSave > 300, !power.state.isAway { saveSnow() }
        // Without frames, window changes must still be noticed (e.g. an excluded app was left).
        if !overlays.isDrawing {
            monitor.paused()
            if !power.state.isAway { tracker.tick(now) }
        }
        updateBudget()
    }

    // MARK: State changes

    private func settingsChanged(_ s: AppSettings) {
        // Moving a snow or wind slider means the desktop's weather is wanted again.
        let old = lastSettings
        lastSettings = s
        if s.wallpaper.mode.showsWallpaper, s.snowfall.density != old.snowfall.density || s.wind.strength != old.wind.strength || (s.preset != old.preset && s.preset != .custom),
           s.wallpaper.environment(wallpapers.leading).weather != .followDesktop {
            prefs.settings.wallpaper.environments[wallpapers.leading, default: SceneEnvironment()].weather = .followDesktop
        }
        engine.apply(s)
        engine.isSnowing = isSnowing && s.wallpaper.mode.showsDesktopSnow
        wallpapers.isSnowing = isSnowing
        tools.update(s.tools)
        NSApp.setActivationPolicy(s.general.showDockIcon ? .regular : .accessory)
        menuBar.setVisible(s.general.showMenuBarIcon)
        hotKeys.register(s.shortcuts)
        syncLaunchAtLogin(s.general.launchAtLogin)
        syncOverlays()
        palette.settingsChanged()
        rebuildSurfaces()
        updateBudget()
    }

    private func syncLaunchAtLogin(_ on: Bool) {
        let service = SMAppService.mainApp
        guard on != (service.status == .enabled) else { launchAtLoginError = nil; return }
        do {
            if on { try service.register() } else { try service.unregister() }
            launchAtLoginError = service.status == .requiresApproval ? "Approve SnowDesk in System Settings › General › Login Items." : nil
        } catch {
            // Turning off something that was never registered is not a problem.
            launchAtLoginError = on ? error.localizedDescription : nil
        }
    }

    private var activeDisplays: [DisplayInfo] {
        displays.displays.filter { !prefs.settings.exclusions.displays.contains($0.uuid) }
    }

    private func syncOverlays() {
        let s = prefs.settings
        overlays.sync(displays.displays, excluded: Set(s.exclusions.displays), allSpaces: s.general.allSpaces, fullScreen: s.general.fullScreenSupport)
        engine.displays = activeDisplays
        wallpapers.apply(s.wallpaper, displays: displays.displays, excluded: Set(s.exclusions.displays))
    }

    private func displaysChanged() {
        syncOverlays()
        rebuildSurfaces()
        tracker.poke()
    }

    private func refreshDock() {
        let f = prefs.settings.accumulation.aroundDock ? AccessibilityObserver.dockFrame(displays: displays.displays) : nil
        if f != dockFrame { dockFrame = f; rebuildSurfaces() }
    }

    private func rebuildSurfaces() {
        let s = prefs.settings
        let bundle: (pid_t) -> String? = { NSRunningApplication(processIdentifier: $0)?.bundleIdentifier }
        hiddenDisplays = ExclusionPolicy.hiddenDisplays(.init(
            displays: displays.displays, windows: tracker.windows, frontmostBundle: NSWorkspace.shared.frontmostApplication?.bundleIdentifier,
            bundle: bundle, exclusions: s.exclusions, fullScreenSupport: s.general.fullScreenSupport))
        for d in displays.displays { overlays.setHidden(hiddenDisplays.contains(d.id), display: d.id) }

        // Without desktop snow nothing in front of the windows can hold any.
        let on = s.accumulation.enabled && s.wallpaper.mode.showsDesktopSnow
        let builder = CollisionSurfaceBuilder(displays: activeDisplays, useWindows: on && s.accumulation.onWindows,
                                              useFloor: on && s.accumulation.atBottom, dock: on && s.accumulation.aroundDock ? dockFrame : nil)
        var excluded = Set<pid_t>()
        if !s.exclusions.apps.isEmpty {
            for pid in Set(tracker.windows.map(\.pid)) where s.exclusions.apps.contains(bundle(pid) ?? "") { excluded.insert(pid) }
        }
        let list = builder.build(tracker.windows, excluding: excluded)
        engine.events.avalanche += engine.registry.reconcile(list, now: engine.time, emitter: engine.emitter)
        for surface in engine.registry.surfaces where surface.field.baseDensity != s.accumulation.snowDensity {
            surface.field.baseDensity = s.accumulation.snowDensity
            surface.field.refreshAll()
        }

        if let saved = pendingRestore, !engine.registry.surfaces.isEmpty {
            let r = PersistenceManager.restore(saved, into: engine.registry, displays: displays.displays)
            engine.ledger.added += Double(r.mass)
            pendingRestore = r.rest.surfaces.isEmpty || CACurrentMediaTime() > restoreDeadline ? nil : r.rest
        }
        updateRunning()
    }

    private func powerChanged(_ s: PowerManager.State) {
        if s.isAway { tools.deactivate(); wallpapers.setInteracting(false); saveSnow(); wallpapers.saveAll(); audio.stop() } else { engine.clock.reset(); tracker.poke() }
        updateBudget()
    }

    private func updateBudget() {
        let p = prefs.settings.performance
        var b = PerformancePolicy.budget(p, power: power.state, toolActive: tools.active != nil, load: monitor.load)
        let calm = engine.tool == nil && engine.magic == nil
        // Settled snow under a clear sky hardly changes: a few frames per second are plenty.
        if calm, isPaused || b.isPaused || (!isSnowing && engine.snow.count == 0 && engine.effects.pool.count == 0 && engine.santa.flight == nil) { b.fps = min(b.fps, 15) }
        // Slow, sparse snowfall looks the same at 30 fps.
        else if calm, p.automaticQuality, prefs.settings.snowfall.density <= 0.5, prefs.settings.wind.strength < 0.5 { b.fps = min(b.fps, 30) }
        budget = b
        engine.quality = b.particles
        engine.effects.amount = b.effects
        engine.clock.step = b.fps > 31 ? 1.0 / 60 : 1.0 / 30
        // Polling can be lazier when Accessibility reports window changes.
        tracker.idleInterval = permissions.accessibility ? 0.8 : b.fps < 31 ? 0.5 : 0.35
        overlays.setPerformance(fps: b.fps, renderScale: b.renderScale, displays: displays.displays)
        let reason: String? = !b.isPaused || power.state.isAway ? nil : "Battery below \(p.pauseBelowBattery)%"
        if autoPause != reason { autoPause = reason }
        updateRunning()
    }

    private func updateRunning() {
        let allHidden = !displays.displays.isEmpty && displays.displays.allSatisfy { hiddenDisplays.contains($0.id) }
        let run = !power.state.isAway && !allHidden && !engine.isIdle
        if !run, engine.isIdle { overlays.drawOnce(RenderScene(engine: engine)) }
        if !run { monitor.paused() }
        overlays.setRunning(run)
        if !run || allHidden, !wallpapers.isActive { audio.stop() }
        wallpapers.update(windows: tracker.windows, power: power.state, paused: isFrozen)
    }

    // MARK: Commands

    func setSnowing(_ on: Bool) {
        isSnowing = on
        engine.isSnowing = on && prefs.settings.wallpaper.mode.showsDesktopSnow
        wallpapers.isSnowing = on
        if on { isPaused = false }
        engine.clock.reset()
        updateBudget()
    }

    func setPaused(_ on: Bool) {
        isPaused = on
        if on { tools.deactivate(); wallpapers.setInteracting(false) }
        engine.clock.reset()
        updateBudget()
    }

    func activate(_ k: ToolKind) {
        menuBar.closePopover()
        if isPaused { setPaused(false) }
        tools.activate(k, at: OverlayInputController.cursor, settings: prefs.settings.tools)
    }

    /// Sends Santa across the display with the pointer right away.
    func callSanta() {
        let mouse = DisplayManager.mouseLocation, all = activeDisplays
        guard let d = all.first(where: { $0.frame.contains(mouse) }) ?? all.first else { return }
        if isPaused { setPaused(false) }
        engine.santa.launch(on: d)
        updateBudget()
    }

    func deactivateTool() { tools.deactivate() }

    private func toolChanged(_ k: ToolKind?) {
        overlays.setInteractive(k != nil, hidePointer: prefs.settings.tools.cursor == .hide)
        hotKeys.setEscapeEnabled(k != nil || wallpapers.isInteracting)
        interactionBar.update()
        if k == nil { renderer.textures.releaseToolTextures() }
        palette.toolChanged(k)
        updateBudget()
    }

    func togglePalette() { menuBar.closePopover(); palette.toggle() }

    func clear(style: MagicCleanStyle? = nil, scope: MagicCleanScope? = nil, window: CGWindowID? = nil) {
        guard engine.magic == nil else { return }
        let whole = scope ?? prefs.settings.tools.magicScope
        if whole == .everything || whole == .currentDisplay {
            let mouse = DisplayManager.mouseLocation
            let here = displays.displays.first { $0.frame.contains(mouse) }?.id
            wallpapers.clear(style: style ?? prefs.settings.tools.magicStyle, display: whole == .everything ? nil : here)
        }
        if isPaused { setPaused(false) }
        let t = prefs.settings.tools
        let scope = scope ?? t.magicScope
        let mouse = DisplayManager.mouseLocation
        let display = displays.displays.first { $0.frame.contains(mouse) } ?? displays.displays.first
        let targets = MagicCleanJob.targets(scope, in: engine.registry, display: display?.frame, window: window)
        let all = displays.displays.map(\.frame).reduce(CGRect.null) { $0.union($1) }
        engine.startMagic(MagicCleanJob(style: style ?? t.magicStyle, targets: targets,
                                        bounds: scope == .currentDisplay ? display?.frame ?? all : all, clearsAir: scope == .everything))
        updateRunning()
    }

    /// Windows that currently carry snow, for the "selected window" menu. Applications only,
    /// never titles.
    var snowyWindows: [(id: CGWindowID, name: String)] {
        engine.registry.surfaces.filter { $0.isWindow && $0.isActive && $0.hasSnow }.sorted { $0.order < $1.order }.compactMap {
            if case .window(let id) = $0.kind { return (id, $0.ownerName) } else { return nil }
        }
    }

    private func perform(_ a: ShortcutAction) {
        switch a {
        case .toggleSnow: setSnowing(!isSnowing)
        case .openPalette: togglePalette()
        case .clearSnow: clear()
        case .pause: setPaused(!isPaused)
        case .interact: toggleInteraction()
        }
    }

    // MARK: Wallpaper

    /// Shows a wallpaper on one display or, without a display, everywhere.
    func applyWallpaper(_ id: String, display uuid: String? = nil) {
        var w = prefs.settings.wallpaper
        if let uuid { w.perDisplay[uuid] = id } else { w.selected = id; w.perDisplay = [:]; w.rotatedAt = Date().timeIntervalSince1970 }
        if !w.mode.showsWallpaper { w.mode = .immersive }
        prefs.settings.wallpaper = w
    }

    func restoreOriginalWallpaper() { prefs.settings.wallpaper.mode = .desktopSnow }

    func toggleInteraction(hideWindows: Bool = false) {
        menuBar.closePopover()
        if wallpapers.isInteracting { tools.deactivate(); wallpapers.setInteracting(false); return }
        // Nothing to interact with yet: offer the wallpapers instead.
        guard wallpapers.isActive else { showGallery(); return }
        if isPaused { setPaused(false) }
        wallpapers.setInteracting(true, hideWindows: hideWindows)
    }

    private func interactionChanged(_ on: Bool) {
        hotKeys.setEscapeEnabled(on || tools.active != nil)
        interactionBar.update()
        updateBudget()
    }

    func showGallery() { menuBar.closePopover(); windows.showGallery() }

    func showSettings() { menuBar.closePopover(); windows.showSettings() }
    func showOnboarding() { windows.showOnboarding() }
    func quit() { NSApp.terminate(nil) }

    var statusText: String {
        if let autoPause { return "Paused · \(autoPause)" }
        if isPaused { return "Paused" }
        return isSnowing ? prefs.settings.preset.title : "Snowfall is off"
    }
}
