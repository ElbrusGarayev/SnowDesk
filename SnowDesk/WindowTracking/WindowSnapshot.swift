import CoreGraphics
import Foundation

/// Geometry of one on-screen window. Contains no titles or contents.
struct WindowSnapshot: Equatable {
    var id: CGWindowID
    var pid: pid_t
    var owner: String
    /// Desktop space.
    var frame: CGRect
    var layer: Int
    var alpha: Double

    init(id: CGWindowID, pid: pid_t = 0, owner: String = "", frame: CGRect, layer: Int = 0, alpha: Double = 1) {
        self.id = id; self.pid = pid; self.owner = owner; self.frame = frame; self.layer = layer; self.alpha = alpha
    }

    init?(_ d: [CFString: Any]) {
        guard let id = d[kCGWindowNumber] as? CGWindowID,
              let layer = d[kCGWindowLayer] as? Int,
              let b = d[kCGWindowBounds] as? NSDictionary,
              let frame = CGRect(dictionaryRepresentation: b) else { return nil }
        self.id = id
        self.layer = layer
        self.frame = frame
        pid = d[kCGWindowOwnerPID] as? pid_t ?? 0
        owner = d[kCGWindowOwnerName] as? String ?? ""
        alpha = d[kCGWindowAlpha] as? Double ?? 1
    }

    /// Front-to-back list of on-screen windows. Needs no permission: names of windows, which
    /// would require Screen Recording access, are never requested.
    static func current() -> [WindowSnapshot] {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[CFString: Any]]
        return (list ?? []).compactMap(WindowSnapshot.init)
    }

    static func exists(_ id: CGWindowID) -> Bool {
        var raw: UnsafeRawPointer? = UnsafeRawPointer(bitPattern: UInt(id))
        guard let ids = CFArrayCreate(nil, &raw, 1, nil),
              let list = CGWindowListCreateDescriptionFromArray(ids) as? [[CFString: Any]] else { return false }
        return !list.isEmpty
    }

    /// Ordinary application windows only: no menus, tooltips, panels of the system, or slivers.
    var isOrdinary: Bool { layer == 0 && alpha > 0.05 && frame.width >= 120 && frame.height >= 60 }
}
