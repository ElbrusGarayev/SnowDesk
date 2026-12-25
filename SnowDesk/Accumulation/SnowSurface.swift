import CoreGraphics
import Foundation
import simd

enum SurfaceKind: Hashable {
    case window(CGWindowID)
    case floor(CGDirectDisplayID)
    case dock
}

/// A front window that hides part of the snow behind it.
struct Occluder: Equatable {
    var rect: SIMD4<Float>   // minX, minY, maxX, maxY
    var radius: Float
}

/// Something snow can rest on: a window's top edge, the bottom of a display or the Dock.
final class SnowSurface {
    private static var nextID: UInt32 = 1

    let id: UInt32
    let kind: SurfaceKind
    var ownerName = ""
    var ownerPID: pid_t = 0

    /// Left end and height of the supporting edge, in desktop coordinates.
    private(set) var originX: Float
    private(set) var topY: Float
    private(set) var width: Float
    var field: SnowHeightField

    var cornerRadius: Float = 0
    /// Height limit from the settings, already reduced by the room above the window.
    var maxHeight: Float = 35
    /// Parts of the edge that are not behind other windows, in desktop x.
    var visible: [ClosedRange<Float>] = []
    var occluders: [Occluder] = []
    /// 0 is frontmost.
    var order = 0

    // Motion state, see WindowInertiaSystem.
    var velocity = V2.zero
    var acceleration = V2.zero
    var slideVelocity: Float = 0
    var shake: Float = 0
    var lastMoveTime: Double = 0

    /// Set while the window is missing from the screen but its fate is not yet known.
    var missingSince: Double?
    /// The window is on another Space: keep the snow, but neither draw nor simulate it.
    var isDormant = false

    init(kind: SurfaceKind, originX: Float, topY: Float, width: Float) {
        id = Self.nextID
        Self.nextID &+= 1
        self.kind = kind
        self.originX = originX
        self.topY = topY
        self.width = width
        field = SnowHeightField(count: Self.cells(width))
        visible = [originX...(originX + width)]
    }

    static func cells(_ width: Float) -> Int { max(4, Int((width / SnowHeightField.cellWidth).rounded(.up))) }

    var isFloor: Bool { if case .floor = kind { return true } else { return false } }
    var isWindow: Bool { if case .window = kind { return true } else { return false } }
    var maxX: Float { originX + width }
    var isActive: Bool { !isDormant && missingSince == nil }
    var hasSnow: Bool { field.maximumHeight > 0.05 }

    func place(x: Float, y: Float) { originX = x; topY = y }

    /// Changes the width, keeping snow at its world position. Returns unsupported mass.
    func resize(x: Float, y: Float, width w: Float) -> (left: Float, right: Float) {
        let lost = field.remap(offset: originX - x, newCount: Self.cells(w))
        originX = x; topY = y; width = w
        return lost
    }

    /// How far a rounded corner drops below the straight edge at a local x.
    @inline(__always)
    func cornerDrop(_ lx: Float) -> Float {
        guard cornerRadius > 0 else { return 0 }
        let d = min(lx, width - lx)
        guard d < cornerRadius else { return 0 }
        let k = cornerRadius - max(0, d)
        return cornerRadius - sqrt(max(0, cornerRadius * cornerRadius - k * k))
    }

    /// y of the bare edge.
    @inline(__always) func edgeY(_ x: Float) -> Float { topY + cornerDrop(x - originX) }
    /// y of the snow surface.
    @inline(__always) func surfaceY(_ x: Float) -> Float { edgeY(x) - field.height(at: x - originX) }

    func isVisible(_ x: Float) -> Bool {
        for r in visible where r.contains(x) { return true }
        return false
    }

    /// Height the snow may reach at a local x. Near the ends of a window the limit follows
    /// a rounded cap, so excess snow rolls over the edge instead of forming a wall.
    @inline(__always)
    func allowedHeight(_ lx: Float) -> Float {
        guard !isFloor else { return maxHeight }
        let r = max(16, maxHeight * 0.9)
        let d = min(lx, width - lx) + 1
        guard d < r else { return maxHeight }
        let k = 1 - max(0, d) / r
        return maxHeight * sqrt(max(0, 1 - k * k))
    }
}
