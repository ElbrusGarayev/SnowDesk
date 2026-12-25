import AppKit
import QuartzCore

/// Creates one overlay per display and drives rendering from each display's own refresh.
@MainActor
final class OverlayManager {
    final class Entry: NSObject {
        let window: OverlayWindow
        let canvas: MetalCanvas
        var link: CADisplayLink?
        var isHidden = false
        /// False while macOS shows the overlay nowhere, e.g. in the full-screen Space of an app.
        var isSeen: Bool { !isHidden && window.occlusionState.contains(.visible) }
        weak var manager: OverlayManager?

        @MainActor init(window: OverlayWindow, canvas: MetalCanvas) {
            self.window = window
            self.canvas = canvas
        }
        @MainActor @objc func tick(_ link: CADisplayLink) { manager?.frame(self, link) }
    }

    private(set) var entries: [CGDirectDisplayID: Entry] = [:]
    private let renderer: MetalRenderer
    private let input: OverlayInputController
    /// Called before drawing; advances the simulation to the given time.
    var onFrame: ((CFTimeInterval) -> RenderScene)?

    private(set) var isInteractive = false
    private(set) var isRunning = false
    /// Frames are being produced on at least one display.
    var isDrawing: Bool { isRunning && entries.values.contains(where: \.isSeen) }
    private var visibility: NSObjectProtocol?
    private var fps: Float = 60
    private var renderScale: CGFloat = 2

    init(renderer: MetalRenderer, input: OverlayInputController) {
        self.renderer = renderer
        self.input = input
        visibility = NotificationCenter.default.addObserver(forName: NSWindow.didChangeOcclusionStateNotification, object: nil, queue: .main) { [weak self] n in
            guard n.object is OverlayWindow else { return }
            MainActor.assumeIsolated { self?.updateLinks() }
        }
    }

    deinit { visibility.map(NotificationCenter.default.removeObserver) }

    /// Matches the overlays to the connected displays.
    func sync(_ displays: [DisplayInfo], excluded: Set<String>, allSpaces: Bool, fullScreen: Bool) {
        let wanted = displays.filter { !excluded.contains($0.uuid) }
        for (id, e) in entries where !wanted.contains(where: { $0.id == id }) {
            e.link?.invalidate()
            e.window.orderOut(nil)
            e.window.close()
            entries[id] = nil
        }
        for d in wanted {
            guard let screen = DisplayManager.screen(for: d.id) else { continue }
            let e: Entry
            if let old = entries[d.id] { e = old } else {
                let w = OverlayWindow(screen: screen, displayID: d.id)
                w.overlayView.input = input
                e = Entry(window: w, canvas: renderer.makeCanvas(layer: w.overlayView.metalLayer))
                e.manager = self
                let link = w.overlayView.displayLink(target: e, selector: #selector(Entry.tick(_:)))
                link.add(to: .main, forMode: .common)
                link.isPaused = true
                e.link = link
                entries[d.id] = e
            }
            e.window.configure(allSpaces: allSpaces, fullScreen: fullScreen)
            e.window.isInteractive = isInteractive
            if e.window.frame != screen.frame { e.window.setFrame(screen.frame, display: false) }
            e.canvas.configure(frame: d.frame, scale: min(renderScale, d.scale))
            if !e.isHidden { e.window.orderFrontRegardless() }
        }
        updateLinks()
    }

    func setRunning(_ on: Bool) {
        guard on != isRunning else { return }
        isRunning = on
        updateLinks()
    }

    func setPerformance(fps: Float, renderScale: CGFloat, displays: [DisplayInfo]) {
        guard fps != self.fps || renderScale != self.renderScale else { return }
        self.fps = fps
        self.renderScale = renderScale
        for d in displays { entries[d.id]?.canvas.configure(frame: d.frame, scale: min(renderScale, d.scale)) }
        updateLinks()
    }

    private func updateLinks() {
        for e in entries.values {
            e.link?.preferredFrameRateRange = CAFrameRateRange(minimum: fps * 0.5, maximum: fps, preferred: fps)
            e.link?.isPaused = !isRunning || !e.isSeen
        }
    }

    /// Hides the overlay on a display, for example while an excluded app is in front.
    func setHidden(_ hidden: Bool, display: CGDirectDisplayID) {
        guard let e = entries[display], e.isHidden != hidden else { return }
        e.isHidden = hidden
        if hidden { e.window.orderOut(nil) } else { e.window.orderFrontRegardless() }
        updateLinks()
    }

    func setInteractive(_ on: Bool, hidePointer: Bool) {
        isInteractive = on
        for e in entries.values {
            e.window.isInteractive = on
            e.window.overlayView.hidesPointer = on && hidePointer
        }
        if on {
            let mouse = NSEvent.mouseLocation
            let w = entries.values.first { $0.window.frame.contains(mouse) && !$0.isHidden } ?? entries.values.first
            w?.window.makeKeyAndOrderFront(nil)
            w?.window.makeFirstResponder(w?.window.overlayView)
        } else if let key = entries.values.first(where: { $0.window.isKeyWindow })?.window {
            // Give keyboard focus straight back to the user's window.
            key.resignKey()
            key.orderOut(nil)
            key.orderFrontRegardless()
        }
    }

    /// Draws one last frame, e.g. to show an empty overlay after everything has melted.
    func drawOnce(_ scene: RenderScene) {
        for e in entries.values where !e.isHidden { e.canvas.draw(scene) }
    }

    private func frame(_ e: Entry, _ link: CADisplayLink) {
        guard let scene = onFrame?(link.targetTimestamp) else { return }
        e.canvas.draw(scene)
    }

    var visibleWindowNumbers: Set<Int> { Set(entries.values.map(\.window.windowNumber)) }
}
