import Foundation

/// Damped wave equation on a coarse grid, limited to visible water. Sleeps while calm.
final class WaterSimulation {
    static let width = 256, height = 160
    private(set) var level = [Float](repeating: 0, count: width * height)
    private var previous = [Float](repeating: 0, count: width * height)
    private var water: [Bool]
    private(set) var isCalm = true
    private(set) var revision = 1

    init(isWater: (V2) -> Bool) {
        water = (0..<Self.width * Self.height).map { i in
            isWater(V2((Float(i % Self.width) + 0.5) / Float(Self.width), (Float(i / Self.width) + 0.5) / Float(Self.height)))
        }
    }

    func isWater(_ uv: V2) -> Bool { water[index(uv)] }
    private func index(_ uv: V2) -> Int {
        clamp(Int(uv.y * Float(Self.height)), 0, Self.height - 1) * Self.width + clamp(Int(uv.x * Float(Self.width)), 0, Self.width - 1)
    }

    func disturb(_ uv: V2, strength: Float, radius: Int = 2) {
        guard isWater(uv) else { return }
        let c = index(uv)
        for dy in -radius...radius { for dx in -radius...radius where dx * dx + dy * dy <= radius * radius {
            let i = c + dy * Self.width + dx
            if i >= 0, i < level.count, water[i] { level[i] -= strength * (1 - Float(dx * dx + dy * dy) / Float(radius * radius + 1)) }
        } }
        isCalm = false
    }

    /// One fixed step; call at about 30 Hz.
    func step() {
        guard !isCalm else { return }
        var energy: Float = 0
        let w = Self.width
        previous.withUnsafeMutableBufferPointer { p in
            level.withUnsafeBufferPointer { l in
                for y in 1..<(Self.height - 1) { for x in 1..<(w - 1) {
                    let i = y * w + x
                    guard water[i] else { continue }
                    func n(_ j: Int) -> Float { water[j] ? l[j] : l[i] }   // banks reflect
                    // Rows are foreshortened, so waves cross them more slowly.
                    let lap = (n(i - 1) + n(i + 1) - 2 * l[i]) * 0.3 + (n(i - w) + n(i + w) - 2 * l[i]) * 0.17
                    let v = (2 * l[i] - p[i] + lap) * 0.985
                    p[i] = clamp(v, -1, 1)
                    energy = max(energy, abs(p[i]))
                } }
            }
        }
        swap(&level, &previous)
        if energy < 0.002 {
            for i in 0..<level.count { level[i] = 0; previous[i] = 0 }
            isCalm = true
        }
        revision += 1
    }
}
