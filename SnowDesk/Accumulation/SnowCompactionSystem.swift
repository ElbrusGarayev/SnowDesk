import Foundation

/// Slow internal changes: snow packs under its own weight, dries, cools and smooths out.
enum SnowCompactionSystem {
    static func step(_ s: SnowSurface, rate: Float, dt: Float) {
        for i in 0..<s.field.count {
            let h = s.field.height[i]
            guard h > 0 else { continue }
            let c = s.field.compaction[i]
            // Deeper snow packs faster; it never becomes ice.
            s.field.compaction[i] = min(0.85, c + (0.75 - min(c, 0.75)) * h * 0.000012 * rate * dt)
            s.field.moisture[i] *= exp(-dt * 0.08)
            s.field.stability[i] = clamp(0.55 + 0.6 * c + 0.25 * s.field.moisture[i] - s.shake * 0.35, 0.05, 1.3)
        }
        s.field.refreshAll()
    }
}
