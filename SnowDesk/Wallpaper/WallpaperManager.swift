import AppKit
import Combine
import Metal
import QuartzCore
import simd

/// Owns the wallpaper of every display: windows, loading, crossfades, drawing, saved state and
/// interaction. Weather and tools come from the rest of the application.
@MainActor
final class WallpaperManager: ObservableObject {
    /// One loaded wallpaper.
    final class Picture {
        let id: String
        let renderer: WallpaperRenderer
        let engine: EnvironmentEngine
        let interaction: EnvironmentInteractionManager
        init(id: String, renderer: WallpaperRenderer, engine: EnvironmentEngine) {
            self.id = id; self.renderer = renderer; self.engine = engine
            interaction = EnvironmentInteractionManager(engine: engine)
        }
    }

    struct Statistics: Equatable {
        var fps: Float = 0, cpu: Float = 0, gpu: Float = 0
        /// Texture memory of all loaded wallpapers, MB.
        var memory: Double = 0
        var coverage: Float = 0
        var state = ""
    }

    final class Stage: NSObject {
        var display: DisplayInfo
        let window: WallpaperWindow
        var link: CADisplayLink?
        fileprivate(set) var current: Picture?
        fileprivate(set) var outgoing: Picture?
        fileprivate(set) var transition = WallpaperTransitionManager()
        /// What is being loaded; compared on arrival, so a late result can be dropped.
        fileprivate var request: Request?
        fileprivate var last = 0.0
        fileprivate let inFlight = DispatchSemaphore(value: 2)
        fileprivate(set) var activity = WallpaperVisibilityManager.Activity.animated
        fileprivate var budget = WallpaperQuality.balanced.budget
        fileprivate(set) var coverage: Float = 0
        fileprivate var stillFrames = 0
        fileprivate var isThrottled = false
        fileprivate var catcher: InteractionWindow?
        fileprivate var dragFrom: V2?
        fileprivate var dragged = false
        fileprivate var wasDown = false
        fileprivate var closing = false
        /// Frames since the last statistics.
        fileprivate(set) var frames = 0
        fileprivate var cpu: Float = 0
        let gpuTime = GPUClock()
        fileprivate weak var manager: WallpaperManager?

        @MainActor init(display: DisplayInfo, window: WallpaperWindow) { self.display = display; self.window = window }
        @MainActor @objc func tick(_ link: CADisplayLink) { manager?.frame(self, now: link.targetTimestamp) }
    }

    /// Written by Metal's completion thread, read by the main thread.
    final class GPUClock {
        private let lock = NSLock()
        private var value: Float = 0
        func add(_ ms: Float) { lock.lock(); value += (ms - value) * 0.1; lock.unlock() }
        func reset() { lock.lock(); value = 0; lock.unlock() }
        var milliseconds: Float { lock.lock(); defer { lock.unlock() }; return value }
    }

    struct Request: Equatable { var id: String; var quality: WallpaperQuality; var size: CGSize; var scale: CGFloat }

    @Published private(set) var isInteracting = false
    /// Display UUID to wallpaper that is being prepared.
    @Published private(set) var loading: [String: String] = [:]
    @Published private(set) var error: String?
    @Published private(set) var statistics = Statistics()
    /// Weather in force, for the gallery.
    @Published private(set) var currentWeather = EnvironmentWeather.followDesktop

    let weather = WeatherManager()
    let store: WallpaperStateStore
    private(set) var stages: [CGDirectDisplayID: Stage] = [:]
    private(set) var settings = WallpaperSettings()

    /// Advances the shared simulation to a moment; called before every wallpaper frame.
    var onFrame: (CFTimeInterval) -> Void = { _ in }
    var onInteraction: (Bool) -> Void = { _ in }
    /// Rotation and schedule want another wallpaper.
    var onSelect: (String) -> Void = { _ in }
    /// Snowfall as chosen by the user, also while no flakes are drawn in front of the windows.
    var isSnowing = true
    /// Draws even if windows cover everything; for measurements and tests.
    var ignoresVisibility = false

    private let engine: SimulationEngine
    private let tools: ToolManager
    private let device: MTLDevice
    private let bundle: Bundle
    private let loader = DispatchQueue(label: "app.snowdesk.wallpapers", qos: .userInitiated)
    private var gpu: EnvironmentGPU?
    private var windows: [WindowSnapshot] = []
    private var power = PowerManager.State()
    private var isPaused = false
    private var lastInput = 0.0
    private var lastSave = CACurrentMediaTime()
    private var lastStatistics = CACurrentMediaTime()
    private var lastScheduled: String?
    private var visibility: NSObjectProtocol?
    private var hiddenApps: [NSRunningApplication] = []

    init(engine: SimulationEngine, tools: ToolManager, device: MTLDevice, storage: URL? = nil, bundle: Bundle = .main) {
        self.engine = engine; self.tools = tools; self.device = device; self.bundle = bundle
        store = WallpaperStateStore(directory: storage)
        visibility = NotificationCenter.default.addObserver(forName: NSWindow.didChangeOcclusionStateNotification, object: nil, queue: .main) { [weak self] n in
            guard n.object is WallpaperWindow else { return }
            MainActor.assumeIsolated { self?.updateActivity() }
        }
    }

    deinit { visibility.map(NotificationCenter.default.removeObserver) }

    var isActive: Bool { settings.mode.showsWallpaper && !stages.isEmpty }
    /// The wallpaper whose weather is shared with the desktop: the one on the main display.
    var leading: String { stages.values.min { $0.display.id == CGMainDisplayID() || ($1.display.id != CGMainDisplayID() && $0.display.id < $1.display.id) }?.request?.id ?? settings.selected }

    // MARK: Displays and loading

    func apply(_ s: WallpaperSettings, displays: [DisplayInfo], excluded: Set<String>) {
        settings = s
        weather.stageMinutes = s.weatherStageMinutes
        let wanted = s.mode.showsWallpaper ? displays.filter { !excluded.contains($0.uuid) && s.wallpaper(on: $0.uuid) != nil } : []
        for (id, stage) in stages where !wanted.contains(where: { $0.id == id }) { close(stage); stages[id] = nil }
        for d in wanted {
            guard let screen = DisplayManager.screen(for: d.id), let id = s.wallpaper(on: d.uuid) else { continue }
            let stage = stages[d.id] ?? open(d, screen)
            stage.display = d
            if stage.window.frame != screen.frame { stage.window.setFrame(screen.frame, display: false) }
            let r = Request(id: id, quality: s.quality, size: d.frame.size, scale: d.scale)
            if stage.request != r { load(r, on: stage) }
        }
        if stages.isEmpty {
            setInteracting(false)
            gpu = nil                       // pipelines are rebuilt from Metal's cache when needed
        } else if isInteracting { openCatchers() }
        selectWeather()
        updateActivity(redraw: true)
    }

    private func open(_ d: DisplayInfo, _ screen: NSScreen) -> Stage {
        let w = WallpaperWindow(screen: screen), s = Stage(display: d, window: w), layer = w.metalView.metalLayer
        layer.device = device
        layer.pixelFormat = EnvironmentGPU.output
        layer.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        layer.framebufferOnly = true
        layer.isOpaque = true
        layer.maximumDrawableCount = 2
        layer.allowsNextDrawableTimeout = true
        layer.contentsGravity = .resize
        layer.actions = ["contents": NSNull(), "bounds": NSNull(), "position": NSNull(), "contentsScale": NSNull()]
        s.manager = self
        let link = w.metalView.displayLink(target: s, selector: #selector(Stage.tick(_:)))
        link.add(to: .main, forMode: .common)
        link.isPaused = true
        s.link = link
        stages[d.id] = s
        return s
    }

    /// Fades out to the user's own wallpaper, which was never touched.
    private func close(_ s: Stage) {
        if let p = s.current { save(p, s) }
        s.closing = true
        s.request = nil
        loading[s.display.uuid] = nil
        s.catcher?.orderOut(nil)
        s.catcher = nil
        NSAnimationContext.runAnimationGroup({ $0.duration = 0.8; s.window.animator().alphaValue = 0 }, completionHandler: {
            MainActor.assumeIsolated {
                s.link?.invalidate()
                s.link = nil
                s.window.orderOut(nil)
                s.window.close()
                s.current = nil; s.outgoing = nil
            }
        })
    }

    private func load(_ r: Request, on s: Stage) {
        // The same scene in another size or quality keeps its present state.
        var carried: WallpaperStateStore.State?
        if let p = s.current { save(p, s); if p.id == r.id { carried = WallpaperStateStore.capture(p.engine) } }
        s.request = r
        loading[s.display.uuid] = r.id
        var tier = WallpaperVisibilityManager.tier(settings, power: power).budget
        // Maps a little below the panel's resolution cannot be told apart, and save a third of
        // the memory. “Ultra” always uses the full size.
        if settings.quality == .automatic { tier.mapSize = min(tier.mapSize, 2560) }
        let budget = tier
        let device = device, bundle = bundle, known = gpu, aspect = Float(r.size.width / r.size.height)
        let pixels = Int(max(r.size.width, r.size.height) * r.scale)
        loader.async { [weak self] in
            let result = Result { () throws -> (EnvironmentGPU, WallpaperRenderer, EnvironmentEngine) in
                guard let scene = SceneCatalog.make(r.id) else { throw RendererError.shader("There is no wallpaper named \(r.id).") }
                let gpu: EnvironmentGPU
                if let known { gpu = known } else {
                    guard let q = device.makeCommandQueue() else { throw RendererError.noDevice }
                    gpu = try EnvironmentGPU(device: device, queue: q, bundle: bundle)
                }
                let c = try SceneConfiguration.load(r.id, bundle: bundle), m = SceneModel()
                scene.build(m)
                let renderer = try WallpaperRenderer(gpu: gpu, model: m, configuration: c, aspect: aspect, pixelWidth: pixels, budget: budget)
                m.batches = []              // the triangles live on in the surface maps only
                return (gpu, renderer, EnvironmentEngine(scene: scene, configuration: c, model: m, analysis: renderer.analysis, aspect: aspect))
            }
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.loaded(result, r, s, carried) } }
        }
    }

    private func loaded(_ result: Result<(EnvironmentGPU, WallpaperRenderer, EnvironmentEngine), Error>, _ r: Request, _ s: Stage, _ carried: WallpaperStateStore.State?) {
        // Another choice was made in the meantime, or the display is gone.
        guard s.request == r, !s.closing else { return }
        loading[s.display.uuid] = nil
        switch result {
        case .failure(let e):
            error = e.localizedDescription
            NSLog("SnowDesk: wallpaper \(r.id) failed: \(e.localizedDescription)")
        case .success(let (g, renderer, scene)):
            error = nil
            gpu = g
            if let c = carried { WallpaperStateStore.restore(c, into: scene, offline: nil) }
            else if settings.saveState, let saved = store.load(wallpaper: r.id, display: s.display.uuid) {
                let w = engine.settings
                let falling = settings.offlineAccumulation && isSnowing && w.accumulation.enabled
                WallpaperStateStore.restore(saved, into: scene, offline: falling ? (weather.override?.density ?? w.snowfall.density, w.accumulation.speed) : nil)
                if settings.environment(r.id).time == .cycle { scene.resume(hour: saved.hour) }
            }
            show(Picture(id: r.id, renderer: renderer, engine: scene), on: s)
        }
    }

    private func show(_ p: Picture, on s: Stage) {
        // At most two wallpapers per display are ever in memory, and only while they crossfade.
        s.outgoing = s.current
        s.current = p
        s.last = 0
        s.isThrottled = false
        s.gpuTime.reset(); s.cpu = 0
        let first = s.outgoing == nil
        if first { s.transition.finish() } else { s.transition.begin() }
        updateActivity(redraw: true)
        if first {
            // One finished picture before the window appears.
            step(s, dt: 1.0 / 30)
            draw(s)
            s.window.orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { $0.duration = 1.2; s.window.animator().alphaValue = 1 }
            updateActivity(redraw: true)
        }
        if isInteracting { openCatchers() }
    }

    // MARK: Power, visibility

    func update(windows w: [WindowSnapshot], power p: PowerManager.State, paused: Bool) {
        windows = w; power = p
        let wasPaused = isPaused
        isPaused = paused
        for s in stages.values { s.coverage = WallpaperVisibilityManager.coverage(of: s.display.frame, windows: w) }
        updateActivity(redraw: wasPaused != paused)
    }

    private func updateActivity(redraw: Bool = false) {
        for s in stages.values where !s.closing {
            let onScreen = s.window.alphaValue < 0.99 || s.window.occlusionState.contains(.visible)
            if !s.transition.isRunning, max(s.cpu, s.gpuTime.milliseconds) > 0.6 * 1000 / max(1, s.budget.fps) { s.isThrottled = true }
            let input = WallpaperVisibilityManager.Input(settings: settings, power: power, coverage: ignoresVisibility ? 0 : s.coverage, isOnScreen: onScreen || ignoresVisibility, isInteracting: isInteracting || tools.active != nil,
                                                         isPaused: isPaused, isThrottled: s.isThrottled)
            let a = WallpaperVisibilityManager.activity(input), b = WallpaperVisibilityManager.budget(input)
            if a == .still, redraw || s.activity != .still || s.budget != b { s.stillFrames = 24 }
            if s.activity != a { s.last = 0 }
            s.activity = a; s.budget = b
            s.current?.renderer.budget = b; s.outgoing?.renderer.budget = b
            s.link?.preferredFrameRateRange = CAFrameRateRange(minimum: max(8, b.fps * 0.5), maximum: b.fps, preferred: b.fps)
            s.link?.isPaused = s.current == nil || a == .covered || (a == .still && s.stillFrames == 0)
            let scale = CGFloat(min(b.scale, Float(s.display.scale))), layer = s.window.metalView.metalLayer
            let size = CGSize(width: (s.display.frame.width * scale).rounded(), height: (s.display.frame.height * scale).rounded())
            if layer.drawableSize != size { layer.contentsScale = scale; layer.drawableSize = size }
        }
    }

    /// Once per second.
    func slowTick(_ now: Double, showStatistics: Bool, date: Date = Date()) {
        for s in stages.values where s.activity == .covered && !power.isAway && !isPaused {
            // Nobody sees it, but snow keeps falling: four coarse steps are nearly free.
            for _ in 0..<4 { step(s, dt: 0.25, tools: false) }
        }
        if isInteracting, settings.inactivityExit > 0, now - lastInput > Double(settings.inactivityExit) { setInteracting(false) }
        if settings.saveState, now - lastSave > 300, !power.isAway { saveAll() }
        if settings.mode.showsWallpaper { chooseByClock(date) }
        if weather.current != currentWeather { currentWeather = weather.current }
        let dt = Float(max(0.5, now - lastStatistics))
        lastStatistics = now
        let stage = stages.values.max { $0.frames < $1.frames }
        let new = Statistics(fps: (Float(stage?.frames ?? 0) / dt).rounded(), cpu: stage?.cpu ?? 0, gpu: stage?.gpuTime.milliseconds ?? 0,
                             memory: Double(stages.values.flatMap { [$0.current, $0.outgoing] }.compactMap { $0?.renderer.memory }.reduce(0, +)) / 1e6,
                             coverage: stage?.coverage ?? 0, state: stage.map { $0.activity == .animated ? "Animated" : $0.activity == .still ? "Still" : "Covered" } ?? "Off")
        for s in stages.values { s.frames = 0 }
        if showStatistics, new != statistics { statistics = new }
    }

    private func chooseByClock(_ date: Date) {
        if let s = settings.scheduled(hour: Calendar.current.component(.hour, from: date)) {
            if s != lastScheduled { lastScheduled = s; if s != settings.selected { onSelect(s) } }
        } else if settings.rotation != .off, date.timeIntervalSince1970 - settings.rotatedAt >= Double(settings.rotation.rawValue), let n = settings.next(after: settings.selected) {
            onSelect(n)
        }
    }

    // MARK: Frames

    private func selectWeather() {
        weather.select(settings.mode.showsWallpaper ? settings.environment(leading).weather : .followDesktop)
        engine.weatherOverride = settings.mode.showsWallpaper ? weather.override : nil
        currentWeather = weather.current
    }

    /// Part of the shared simulation; called once per moment by the application.
    func advance(dt: Float) {
        guard settings.mode.showsWallpaper else { return }
        weather.step(dt: dt)
        engine.weatherOverride = weather.override
    }

    private func step(_ s: Stage, dt: Float, tools useTools: Bool = true) {
        guard let p = s.current else { return }
        for q in [s.outgoing, p].compactMap({ $0 }) {
            let e = q.engine
            if q === p, useTools { work(s, p, dt) }
            q.interaction.stepMagic(dt)
            e.step(weather.shared(for: e.configuration, engine: engine, isSnowing: isSnowing, dt: dt), time: settings.environment(q.id).timeSettings, dt: dt)
        }
    }

    func frame(_ s: Stage, now: Double) {
        guard s.current != nil, !s.closing else { return }
        let began = CACurrentMediaTime()
        onFrame(now)
        let dt = s.last == 0 ? 1 / s.budget.fps : Float(min(0.1, max(0.001, now - s.last)))
        s.last = now
        if s.activity == .still {
            if !isPaused { step(s, dt: 0.25) }
            s.stillFrames -= 1
            if s.stillFrames <= 0 { s.stillFrames = 0; s.link?.isPaused = true }
        } else { step(s, dt: dt) }
        if s.transition.isRunning {
            s.transition.step(s.activity == .still ? 0.1 : dt)
            if !s.transition.isRunning { s.outgoing = nil }
        }
        draw(s)
        s.frames += 1
        s.cpu += (Float(CACurrentMediaTime() - began) * 1000 - s.cpu) * 0.1
    }

    private func draw(_ s: Stage) {
        guard let p = s.current, s.inFlight.wait(timeout: .now()) == .success else { return }
        guard let d = s.window.metalView.metalLayer.nextDrawable(), let cb = p.renderer.gpu.queue.makeCommandBuffer() else { s.inFlight.signal(); return }
        do {
            if let o = s.outgoing {
                try o.renderer.encode(o.engine, to: d.texture, into: cb)
                try p.renderer.encode(p.engine, to: d.texture, load: .load, opacity: s.transition.opacity, into: cb)
            } else { try p.renderer.encode(p.engine, to: d.texture, into: cb) }
        } catch { self.error = error.localizedDescription }
        let semaphore = s.inFlight, clock = s.gpuTime
        cb.addCompletedHandler { b in
            clock.add(Float(b.gpuEndTime - b.gpuStartTime) * 1000)
            semaphore.signal()
        }
        cb.present(d)
        cb.commit()
    }

    // MARK: Tools

    /// Lets the active tool work on the wallpaper, where no application window is in between.
    private func work(_ s: Stage, _ p: Picture, _ dt: Float) {
        let now = CACurrentMediaTime()
        guard let kind = tools.active else {
            if s.wasDown { s.wasDown = false; p.interaction.putAway() }
            p.engine.jet = nil
            p.engine.isTouched = p.interaction.isMagicRunning || (isInteracting && now - lastInput < 2)
            return
        }
        let t = tools.state, f = s.display.frame
        let point = CGPoint(x: CGFloat(t.position.x), y: CGFloat(t.position.y))
        let here = f.contains(point) && !WallpaperVisibilityManager.isCovered(point, windows: windows)
        var step = EnvironmentInteractionManager.ToolStep(kind: kind, uv: V2(Float((point.x - f.minX) / f.width), Float((point.y - f.minY) / f.height)))
        step.velocity = t.velocity / Float(f.height)
        step.aim = t.aim
        step.isDown = t.isDown && here
        step.activation = here ? t.activation : 0
        step.power = min(1.4, t.effectivePower)
        step.spread = t.spread
        step.scale = t.scale
        step.hot = (tools.tool as? HairDryerTool)?.isHot ?? true
        if t.isDown { lastInput = now }
        if kind == .magicClean, step.isDown, !s.wasDown, !p.interaction.isMagicRunning, MagicCleanTool.pick(t.cursor, engine)?.isFloor ?? true {
            p.interaction.startMagic((tools.tool as? MagicCleanTool)?.style ?? .wave)
        }
        p.engine.isTouched = step.isDown || p.interaction.isMagicRunning
        p.interaction.step(step, dt: dt)
        s.wasDown = step.isDown
    }

    /// Clears the snow of all wallpapers, or of one display's.
    func clear(style: MagicCleanStyle, display: CGDirectDisplayID? = nil) {
        for s in stages.values where display == nil || s.display.id == display { s.current?.interaction.startMagic(style) }
        updateActivity(redraw: true)
    }

    // MARK: Interaction mode

    func setInteracting(_ on: Bool, hideWindows: Bool = false) {
        guard on != isInteracting, !on || isActive else { return }
        isInteracting = on
        lastInput = CACurrentMediaTime()
        if on {
            if hideWindows { hideOthers() }
            openCatchers()
        } else {
            for s in stages.values {
                s.catcher?.orderOut(nil); s.catcher = nil; s.dragFrom = nil
                s.current?.interaction.endDrag(); s.current?.interaction.leave()
            }
            NSCursor.arrow.set()
            // Only what this mode has hidden comes back.
            for a in hiddenApps where !a.isTerminated { a.unhide() }
            hiddenApps = []
        }
        updateActivity(redraw: true)
        onInteraction(on)
    }

    /// The same as the system's “Hide Others”, applied to applications that are visible now.
    private func hideOthers() {
        hiddenApps = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular && !$0.isHidden && $0 != .current && $0.bundleIdentifier != "com.apple.finder" }
        for a in hiddenApps { a.hide() }
    }

    private func openCatchers() {
        for s in stages.values where s.catcher == nil && s.current != nil {
            guard let screen = DisplayManager.screen(for: s.display.id) else { continue }
            let v = InteractionView()
            v.handler = { [weak self, weak s] event, uv in if let self, let s { self.pointer(event, uv, s) } }
            let w = InteractionWindow(screen: screen, view: v)
            s.catcher = w
            w.orderFrontRegardless()
        }
    }

    func pointer(_ event: InteractionView.Event, _ uv: V2, _ s: Stage) {
        lastInput = CACurrentMediaTime()
        guard let hand = s.current?.interaction else { return }
        switch event {
        case .move: hand.hover(uv)
        case .down: s.dragFrom = uv; s.dragged = false; hand.beginDrag(uv)
        case .drag:
            guard let from = s.dragFrom else { return }
            // A shaky click is still a click.
            if !s.dragged, simd_length((uv - from) * V2(s.current!.engine.aspect, 1)) < 0.006 { return }
            s.dragged = true
            hand.drag(uv, delta: uv - from)
            s.dragFrom = uv
        case .up:
            if !s.dragged, s.dragFrom != nil { hand.click(uv) }
            s.dragFrom = nil
            hand.endDrag()
        case .leave: hand.leave()
        case .exit: setInteracting(false)
        }
    }

    // MARK: State

    private func save(_ p: Picture, _ s: Stage) {
        guard settings.saveState else { return }
        store.save(WallpaperStateStore.capture(p.engine), wallpaper: p.id, display: s.display.uuid)
    }
    func saveAll() {
        lastSave = CACurrentMediaTime()
        for s in stages.values { if let p = s.current { save(p, s) } }
    }

    func resetSnow() { for s in stages.values { s.current?.engine.resetSnow() }; updateActivity(redraw: true) }
    /// Snow, lamps and melted places of the wallpapers on screen.
    func resetEnvironment() {
        for s in stages.values {
            guard let p = s.current else { continue }
            p.engine.resetSnow(); p.engine.setSwitches([:])
            store.forget(wallpaper: p.id, display: s.display.uuid)
        }
        updateActivity(redraw: true)
    }
    func resetAll() { store.forgetAll(); resetEnvironment() }

    /// Immediately back to the user's wallpaper, for quitting.
    func shutdown() {
        setInteracting(false)
        saveAll()
        for s in stages.values { s.closing = true; s.link?.invalidate(); s.window.orderOut(nil); s.window.close() }
        stages = [:]
    }
}
