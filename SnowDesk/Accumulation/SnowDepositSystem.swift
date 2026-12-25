import Foundation
import simd

/// Adds a landing particle's mass to a surface.
enum SnowDepositSystem {
    /// Slowly varying sideways offset. Because it depends on the position only, some spots
    /// always catch a little more snow than others, which grows hills and valleys.
    @inline(__always)
    static func catchOffset(_ x: Float, seed: UInt32) -> Float {
        let s = Float(seed % 97)
        return 9 * sin(x * 0.0173 + s) + 3.6 * sin(x * 0.0437 + s * 1.3) + 1.7 * sin(x * 0.097 + s * 1.7) + 0.55 * sin(x * 0.29 + s * 0.6)
    }

    static func land(_ p: SnowParticle, on s: SnowSurface) {
        let lx = p.position.x - s.originX
        // Heavy deposits (fast accumulation settings) spread further instead of forming spikes.
        let radius = max(7, p.size * 0.75, sqrt(p.mass) * 1.8)
        let packed: Float = p.kind == .chunk ? 0.35 : 0.02
        let x = p.kind == .chunk ? lx : lx + catchOffset(lx, seed: s.id)
        s.field.deposit(p.mass, at: clamp(x, 0, s.width), radius: radius, compaction: packed)
    }
}
