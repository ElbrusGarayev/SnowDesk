import AppKit
import QuartzCore

/// Transparent, borderless panel covering one display.
///
/// It sits directly below the Dock's window level: above every ordinary, floating and modal
/// window, yet beneath the Dock, the menu bar, menus, notifications and Spotlight.
@MainActor
final class OverlayWindow: NSPanel {
    let displayID: CGDirectDisplayID
    let overlayView: OverlayView
    /// Only true while a tool is in use. The panel is non-activating, so even then the
    /// user's application stays the active one.
    var isInteractive = false {
        didSet {
            guard oldValue != isInteractive else { return }
            ignoresMouseEvents = !isInteractive
            acceptsMouseMovedEvents = isInteractive
        }
    }

    init(screen: NSScreen, displayID: CGDirectDisplayID) {
        self.displayID = displayID
        overlayView = OverlayView(frame: CGRect(origin: .zero, size: screen.frame.size))
        super.init(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        ignoresMouseEvents = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        canHide = false
        animationBehavior = .none
        isExcludedFromWindowsMenu = true
        level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.dockWindow)) - 1)
        contentView = overlayView
        setFrame(screen.frame, display: false)
    }

    func configure(allSpaces: Bool, fullScreen: Bool) {
        var b: NSWindow.CollectionBehavior = [.stationary, .ignoresCycle]
        if allSpaces { b.insert(.canJoinAllSpaces) }
        b.insert(fullScreen ? .fullScreenAuxiliary : .fullScreenNone)
        if collectionBehavior != b { collectionBehavior = b }
    }

    override var canBecomeKey: Bool { isInteractive }
    override var canBecomeMain: Bool { false }
    // The overlay covers the menu bar area too, which AppKit would otherwise forbid.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

/// Hosts the Metal layer and forwards input to the controller while a tool is active.
@MainActor
final class OverlayView: NSView {
    let metalLayer = CAMetalLayer()
    weak var input: OverlayInputController?

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layerContentsRedrawPolicy = .never
        autoresizingMask = [.width, .height]
    }
    required init?(coder: NSCoder) { fatalError("not used") }

    override func makeBackingLayer() -> CALayer { metalLayer }
    override var acceptsFirstResponder: Bool { true }

    /// The tool replaces the pointer. A transparent cursor affects only this view, so the
    /// normal pointer returns by itself over the palette.
    var hidesPointer = false {
        didSet {
            window?.invalidateCursorRects(for: self)
            if hidesPointer { Self.invisible.set() } else if oldValue { NSCursor.arrow.set() }
        }
    }
    private static let invisible = NSCursor(image: NSImage(size: NSSize(width: 16, height: 16), flipped: false) { _ in true }, hotSpot: .zero)

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .cursorUpdate, .activeAlways, .inVisibleRect], owner: self))
    }
    override func cursorUpdate(with event: NSEvent) { if hidesPointer { Self.invisible.set() } else { NSCursor.arrow.set() } }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseMoved(with e: NSEvent) {
        if hidesPointer { Self.invisible.set() }
        input?.moved()
    }
    override func mouseDragged(with e: NSEvent) { input?.moved() }
    override func mouseDown(with e: NSEvent) { input?.down() }
    override func mouseUp(with e: NSEvent) { input?.up() }
    override func rightMouseDown(with e: NSEvent) { input?.exit() }
    override func scrollWheel(with e: NSEvent) { input?.scroll(e) }
    override func flagsChanged(with e: NSEvent) { input?.flags(e.modifierFlags) }
    override func keyDown(with e: NSEvent) { input?.key(e) }
    override func cancelOperation(_ sender: Any?) { input?.exit() }
}
