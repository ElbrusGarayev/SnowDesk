/// A visible stretch of a surface's upper edge, in desktop coordinates.
struct CollisionSegment: Equatable {
    var x0: Float
    var x1: Float
    var surface: Int
}

/// Buckets segments into vertical columns, so a particle is tested only against the few
/// surfaces that exist above or below it.
struct SpatialIndex {
    static let columnWidth: Float = 48
    private var origin: Float = 0
    private var columns = 0
    private var starts: [Int32] = []
    private var items: [Int32] = []
    private(set) var segments: [CollisionSegment] = []

    mutating func rebuild(_ segs: [CollisionSegment]) {
        segments = segs
        items.removeAll(keepingCapacity: true)
        starts.removeAll(keepingCapacity: true)
        guard let lo = segs.map(\.x0).min(), let hi = segs.map(\.x1).max(), hi > lo else {
            columns = 0
            return
        }
        origin = lo
        columns = Int((hi - lo) / Self.columnWidth) + 1
        for c in 0..<columns {
            starts.append(Int32(items.count))
            let a = lo + Float(c) * Self.columnWidth, b = a + Self.columnWidth
            for (i, s) in segs.enumerated() where s.x0 < b && s.x1 >= a { items.append(Int32(i)) }
        }
        starts.append(Int32(items.count))
    }

    /// Calls `body` for each segment whose x-range contains `x`.
    @inline(__always)
    func forEach(at x: Float, _ body: (CollisionSegment) -> Void) {
        let c = Int(((x - origin) / Self.columnWidth).rounded(.down))
        guard c >= 0, c < columns else { return }
        for k in Int(starts[c])..<Int(starts[c + 1]) {
            let s = segments[Int(items[k])]
            if x >= s.x0 && x <= s.x1 { body(s) }
        }
    }
}
