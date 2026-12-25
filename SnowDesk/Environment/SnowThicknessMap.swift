import Foundation

/// Settled snow per cell, in metres, with its volume bookkeeping. Cells further away cover more
/// ground, so moving snow between them converts by area.
struct SnowThicknessMap {
    private(set) var value: [Float]
    /// Relative ground area of each cell.
    let area: [Float]

    init(area: [Float]) { self.area = area; value = .init(repeating: 0, count: area.count) }

    subscript(i: Int) -> Float { value[i] }
    mutating func set(_ i: Int, _ v: Float) { value[i] = max(0, v) }
    mutating func replace(_ v: [Float]) { if v.count == value.count { value = v } }

    /// Removes up to `t` metres; returns the volume.
    mutating func take(_ i: Int, _ t: Float) -> Float {
        let k = min(value[i], max(0, t))
        value[i] -= k
        return k * area[i]
    }
    /// Adds a volume, as far as `capacity` allows; returns what did not fit.
    mutating func put(_ i: Int, volume v: Float, capacity: Float) -> Float {
        guard v > 0 else { return 0 }
        let t = min(v / area[i], max(0, capacity - value[i]))
        value[i] += t
        return v - t * area[i]
    }
    var volume: Double {
        var s = 0.0
        for i in 0..<value.count { s += Double(value[i] * area[i]) }
        return s
    }
}
