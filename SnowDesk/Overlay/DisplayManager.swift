import AppKit
import ColorSync

/// A connected display in *desktop space*: points, y down, origin at the top-left corner of
/// the primary display. This is the coordinate system of Core Graphics window lists, and the
/// single coordinate system used by the whole simulation.
struct DisplayInfo: Equatable, Identifiable {
    var id: CGDirectDisplayID
    var uuid: String
    var name: String
    var frame: CGRect
    var scale: CGFloat
    /// Lowest y of the menu bar on this display.
    var menuBarBottom: CGFloat
}

enum CoordinateSpace {
    /// AppKit (y up, origin bottom-left of the primary display) <-> desktop space. Its own inverse.
    static func flip(_ r: CGRect, primaryHeight: CGFloat) -> CGRect {
        CGRect(x: r.minX, y: primaryHeight - r.maxY, width: r.width, height: r.height)
    }
    static func flip(_ p: CGPoint, primaryHeight: CGFloat) -> CGPoint {
        CGPoint(x: p.x, y: primaryHeight - p.y)
    }
    /// The display showing the largest part of `r`.
    static func display(for r: CGRect, in displays: [DisplayInfo]) -> DisplayInfo? {
        displays.map { d -> (DisplayInfo, CGFloat) in
            let i = d.frame.intersection(r)
            return (d, i.isNull ? 0 : i.width * i.height)
        }.filter { $0.1 > 0 }.max { $0.1 < $1.1 }?.0
    }
}

@MainActor
final class DisplayManager {
    private(set) var displays: [DisplayInfo] = []
    var onChange: (() -> Void)?

    init() {
        refresh()
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                               object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                let old = self.displays
                self.refresh()
                if old != self.displays { self.onChange?() }
            }
        }
    }

    static var primaryHeight: CGFloat { NSScreen.screens.first?.frame.height ?? 0 }

    static var mouseLocation: CGPoint { CoordinateSpace.flip(NSEvent.mouseLocation, primaryHeight: primaryHeight) }

    func refresh() {
        let h = Self.primaryHeight
        displays = NSScreen.screens.compactMap { s in
            guard let id = s.displayID else { return nil }
            let uuid = CGDisplayCreateUUIDFromDisplayID(id).map { CFUUIDCreateString(nil, $0.takeRetainedValue()) as String }
            let frame = CoordinateSpace.flip(s.frame, primaryHeight: h)
            let visible = CoordinateSpace.flip(s.visibleFrame, primaryHeight: h)
            return DisplayInfo(id: id, uuid: uuid ?? "\(id)", name: s.localizedName, frame: frame,
                               scale: s.backingScaleFactor, menuBarBottom: visible.minY)
        }
    }

    static func screen(for id: CGDirectDisplayID) -> NSScreen? { NSScreen.screens.first { $0.displayID == id } }
}

extension NSScreen {
    var displayID: CGDirectDisplayID? {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
    }
}
