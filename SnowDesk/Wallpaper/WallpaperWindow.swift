import AppKit
import QuartzCore

/// Covers the user's wallpaper on one display, below the desktop icons. It takes no input and
/// changes nothing: closing it shows the original wallpaper again.
@MainActor
final class WallpaperWindow: NSWindow {
    let metalView = WallpaperView()

    init(screen: NSScreen) {
        super.init(contentRect: screen.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        isOpaque = false                       // it fades in and out
        backgroundColor = .clear
        hasShadow = false
        ignoresMouseEvents = true
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        canHide = false
        animationBehavior = .none
        isExcludedFromWindowsMenu = true
        level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)))
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone]
        contentView = metalView
        alphaValue = 0
        setFrame(screen.frame, display: false)
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    override func constrainFrameRect(_ r: NSRect, to screen: NSScreen?) -> NSRect { r }
}

final class WallpaperView: NSView {
    let metalLayer = CAMetalLayer()
    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layerContentsRedrawPolicy = .never
        autoresizingMask = [.width, .height]
    }
    required init?(coder: NSCoder) { fatalError("not used") }
    override func makeBackingLayer() -> CALayer { metalLayer }
}

/// Receives the pointer in interaction mode only: a transparent panel just above the desktop
/// icons, so ordinary windows stay in front of it and keep working.
@MainActor
final class InteractionWindow: NSPanel {
    init(screen: NSScreen, view: InteractionView) {
        super.init(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        ignoresMouseEvents = false
        acceptsMouseMovedEvents = true
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        canHide = false
        animationBehavior = .none
        isExcludedFromWindowsMenu = true
        level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone]
        contentView = view
        setFrame(screen.frame, display: false)
    }
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    override func constrainFrameRect(_ r: NSRect, to screen: NSScreen?) -> NSRect { r }
}

@MainActor
final class InteractionView: NSView {
    enum Event { case move, down, drag, up, leave, exit }
    var handler: (Event, V2) -> Void = { _, _ in }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .cursorUpdate, .activeAlways, .inVisibleRect], owner: self))
    }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func cursorUpdate(with event: NSEvent) { NSCursor.pointingHand.set() }

    /// Picture coordinates, y down.
    private func uv(_ e: NSEvent) -> V2 {
        let p = convert(e.locationInWindow, from: nil)
        return V2(Float(p.x / max(1, bounds.width)), 1 - Float(p.y / max(1, bounds.height)))
    }
    override func mouseMoved(with e: NSEvent) { handler(.move, uv(e)) }
    override func mouseDown(with e: NSEvent) { handler(e.modifierFlags.contains(.control) ? .exit : .down, uv(e)) }
    override func mouseDragged(with e: NSEvent) { handler(.drag, uv(e)) }
    override func mouseUp(with e: NSEvent) { handler(.up, uv(e)) }
    override func mouseExited(with e: NSEvent) { handler(.leave, uv(e)) }
    override func rightMouseDown(with e: NSEvent) { handler(.exit, uv(e)) }
}
