import AppKit
import simd

/// Interprets mouse and keyboard input in tool mode. Receives nothing in passive mode,
/// because the overlays then ignore mouse events and can never become key.
@MainActor
final class OverlayInputController {
    let tools: ToolManager
    var onExit: () -> Void = {}
    var onSelect: (ToolKind) -> Void = { _ in }

    init(tools: ToolManager) { self.tools = tools }

    static var cursor: V2 {
        let p = DisplayManager.mouseLocation
        return V2(Float(p.x), Float(p.y))
    }

    func moved() { tools.pointerMoved(to: Self.cursor) }

    func down() {
        moved()
        flags(NSEvent.modifierFlags)
        // A control-click is a right click.
        if NSEvent.modifierFlags.contains(.control) { exit() } else { tools.pointerDown() }
    }

    func up() { tools.pointerUp() }
    func exit() { onExit() }
    func flags(_ f: NSEvent.ModifierFlags) { tools.setBoost(f.contains(.shift)) }

    func scroll(_ e: NSEvent) {
        // Shift turns vertical wheel motion into horizontal on macOS; accept either axis.
        let raw = abs(e.scrollingDeltaY) >= abs(e.scrollingDeltaX) ? e.scrollingDeltaY : e.scrollingDeltaX
        let d = Float(raw) * (e.hasPreciseScrollingDeltas ? 1 : 8) * (e.isDirectionInvertedFromDevice ? -1 : 1)
        tools.scroll(d, option: e.modifierFlags.contains(.option))
    }

    func key(_ e: NSEvent) {
        if e.keyCode == 53 { exit(); return }
        guard !e.isARepeat, let c = e.charactersIgnoringModifiers?.lowercased() else { return }
        if let n = Int(c), let k = ToolKind.allCases.first(where: { $0.number == n }) { onSelect(k); return }
        switch c {
        case "m": tools.toggleMode()
        case "e": tools.secondaryAction()
        default: break
        }
    }
}
