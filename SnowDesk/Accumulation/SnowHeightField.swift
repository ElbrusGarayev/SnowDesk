import Foundation

/// One-dimensional snow profile. Each cell is 4 pt wide and stores physical state;
/// the height is always derived from mass and density.
struct SnowHeightField {
    static let cellWidth: Float = 4
    static let ambient: Float = -5

    /// User-controlled density of snow (1 = default). Denser snow makes thinner layers.
    var baseDensity: Float = 1

    private(set) var count: Int
    private(set) var mass: [Float]          // square points of fresh snow
    private(set) var height: [Float]        // points
    private(set) var density: [Float]
    var compaction: [Float]                 // 0 fluffy ... 1 packed
    var temperature: [Float]                // °C
    var moisture: [Float]                   // 0 dry ... 1 wet
    var stability: [Float]
    private(set) var slope: [Float]         // dh/dx, positive when rising to the right

    init(count: Int) {
        self.count = count
        mass = Array(repeating: 0, count: count)
        height = mass
        density = Array(repeating: 1, count: count)
        compaction = mass
        temperature = Array(repeating: Self.ambient, count: count)
        moisture = mass
        stability = Array(repeating: 0.7, count: count)
        slope = mass
    }

    var totalMass: Float { mass.reduce(0, +) }
    var maximumHeight: Float { height.max() ?? 0 }
    var averageHeight: Float { count == 0 ? 0 : height.reduce(0, +) / Float(count) }

    @inline(__always) func index(at x: Float) -> Int { clamp(Int(x / Self.cellWidth), 0, max(0, count - 1)) }
    @inline(__always) func center(_ i: Int) -> Float { (Float(i) + 0.5) * Self.cellWidth }

    @inline(__always)
    mutating func refresh(_ i: Int) {
        density[i] = baseDensity * (1 + 1.4 * compaction[i] + 0.6 * moisture[i])
        height[i] = mass[i] / (Self.cellWidth * density[i])
    }

    mutating func refreshAll() {
        for i in 0..<count { refresh(i) }
        guard count > 1 else { return }
        for i in 0..<count {
            let a = max(0, i - 1), b = min(count - 1, i + 1)
            slope[i] = (height[b] - height[a]) / (Float(b - a) * Self.cellWidth)
        }
    }

    /// Linearly interpolated height at a local x.
    @inline(__always)
    func height(at x: Float) -> Float {
        guard count > 0 else { return 0 }
        let f = clamp(x / Self.cellWidth - 0.5, 0, Float(count - 1))
        let i = Int(f), j = min(i + 1, count - 1)
        return mix(height[i], height[j], f - Float(i))
    }

    @inline(__always)
    mutating func add(_ m: Float, to i: Int, compaction c: Float = 0, moisture w: Float = 0, temperature t: Float = ambient) {
        guard m > 0 else { return }
        let total = mass[i] + m
        let f = m / total
        compaction[i] = mix(compaction[i], c, f)
        moisture[i] = mix(moisture[i], w, f)
        temperature[i] = mix(temperature[i], t, f)
        mass[i] = total
        refresh(i)
    }

    /// Removes up to `m` and returns what was actually taken.
    @discardableResult @inline(__always)
    mutating func take(_ m: Float, from i: Int) -> Float {
        let r = min(max(m, 0), mass[i])
        mass[i] -= r
        if mass[i] < 1e-4 {
            compaction[i] = 0; moisture[i] = 0; temperature[i] = Self.ambient
        }
        refresh(i)
        return r
    }

    @inline(__always)
    mutating func move(_ m: Float, from i: Int, to j: Int) {
        let c = compaction[i], w = moisture[i], t = temperature[i]
        let r = take(m, from: i)
        add(r, to: j, compaction: c, moisture: w, temperature: t)
    }

    /// Spreads `m` around `x` with a smooth kernel. Mass is conserved exactly: whatever part
    /// of the kernel lies outside the surface is given to the cells inside.
    mutating func deposit(_ m: Float, at x: Float, radius: Float, compaction c: Float = 0, moisture w: Float = 0) {
        guard count > 0, m > 0 else { return }
        let r = max(radius, Self.cellWidth)
        let lo = index(at: x - r), hi = index(at: x + r)
        let cx = clamp(x, Self.cellWidth * 0.5, (Float(count) - 0.5) * Self.cellWidth)
        var sum: Float = 0
        for i in lo...hi { sum += kernel(center(i) - cx, r) }
        guard sum > 0 else { add(m, to: index(at: cx), compaction: c, moisture: w); return }
        for i in lo...hi { add(m * kernel(center(i) - cx, r) / sum, to: i, compaction: c, moisture: w) }
    }

    @inline(__always)
    private func kernel(_ d: Float, _ r: Float) -> Float {
        let q = 1 - (d / r) * (d / r)
        return q > 0 ? q * q : 0
    }

    /// Rebuilds the grid when a window is resized. `offset` is how far, in points, existing
    /// snow moves to the right in local coordinates. Snow keeps its world position.
    /// - Returns: mass that no longer has anything underneath it, per side.
    mutating func remap(offset: Float, newCount: Int) -> (left: Float, right: Float) {
        var f = SnowHeightField(count: newCount)
        f.baseDensity = baseDensity
        var left: Float = 0, right: Float = 0
        let shift = offset / Self.cellWidth
        for i in 0..<count where mass[i] > 0 {
            let p = Float(i) + shift
            let base = p.rounded(.down), t = p - base
            for (j, m) in [(Int(base), mass[i] * (1 - t)), (Int(base) + 1, mass[i] * t)] where m > 0 {
                if j < 0 { left += m } else if j >= newCount { right += m } else {
                    f.add(m, to: j, compaction: compaction[i], moisture: moisture[i], temperature: temperature[i])
                }
            }
        }
        f.refreshAll()
        self = f
        return (left, right)
    }

    /// Conservative upwind advection by `distance` points.
    /// - Returns: mass pushed past either end.
    mutating func slide(_ distance: Float, looseOnly: Bool = true) -> (left: Float, right: Float) {
        guard count > 0, distance != 0 else { return (0, 0) }
        var remaining = abs(distance) / Self.cellWidth
        let right = distance > 0
        var out: Float = 0
        while remaining > 0 {
            let c = min(remaining, 0.8)
            remaining -= c
            func moving(_ i: Int) -> Float { mass[i] * c * (looseOnly ? 1 - 0.7 * compaction[i] : 1) }
            if right {
                out += take(moving(count - 1), from: count - 1)
                for i in stride(from: count - 2, through: 0, by: -1) { move(moving(i), from: i, to: i + 1) }
            } else {
                out += take(moving(0), from: 0)
                for i in 1..<max(1, count) { move(moving(i), from: i, to: i - 1) }
            }
        }
        return right ? (0, out) : (out, 0)
    }

    mutating func clear() { self = { var f = SnowHeightField(count: count); f.baseDensity = baseDensity; return f }() }

    mutating func restore(mass m: [Float], compaction c: [Float]) {
        for i in 0..<min(count, min(m.count, c.count)) where m[i].isFinite && c[i].isFinite {
            mass[i] = clamp(m[i], 0, 4000)
            compaction[i] = clamp(c[i], 0, 1)
        }
        refreshAll()
    }
}
