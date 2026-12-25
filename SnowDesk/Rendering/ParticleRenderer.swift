import Metal
import simd

/// Per-instance data; layout matches `SpriteInstance` in Particles.metal.
struct SpriteInstance {
    var position = V2.zero
    var axis = V2.zero
    var halfHeight: Float = 0
    var opacity: Float = 1
    var param: Float = 0
    var seed: Float = 0
    var color = SIMD4<Float>(1, 1, 1, 1)
    var sprite: UInt32 = 0
    var mode: UInt32 = 0
    var pad = SIMD2<UInt32>.zero
}

/// Writes all airborne snow into an instance buffer. One draw call for everything.
enum ParticleRenderer {
    /// - Returns: number of instances written.
    static func write(_ pool: ParticlePool<SnowParticle>, alpha: Float, view: CGRect, into out: UnsafeMutablePointer<SpriteInstance>,
                      limit: Int) -> Int {
        let lo = V2(Float(view.minX) - 40, Float(view.minY) - 40), hi = V2(Float(view.maxX) + 40, Float(view.maxY) + 40)
        var n = 0
        // Back to front: large foreground flakes are drawn over small distant ones.
        for layer in [DepthLayer.background, .midground, .foreground] {
            for i in 0..<pool.count {
                let p = pool.items + i
                guard p.pointee.layer == layer else { continue }
                let pos = p.pointee.previous + (p.pointee.position - p.pointee.previous) * alpha
                guard pos.x > lo.x, pos.y > lo.y, pos.x < hi.x, pos.y < hi.y, n < limit else { continue }
                var s = SpriteInstance()
                s.position = pos
                s.opacity = p.pointee.opacity
                s.seed = p.pointee.seed
                // Sprites have a soft margin, so the quad is a little larger than the flake.
                var half = p.pointee.size * 0.72
                switch p.pointee.kind {
                case .powder: s.sprite = UInt32(p.pointee.sprite == 0 ? Sprite.dot : Sprite.flakes.lowerBound + (p.pointee.sprite - 1) % 3)
                case .chunk: s.sprite = UInt32(Sprite.chunks.lowerBound + p.pointee.sprite % 4); half = p.pointee.size * 0.6
                default: s.sprite = UInt32(p.pointee.sprite)
                }
                let speed = simd_length(p.pointee.velocity)
                if p.pointee.kind == .powder, speed > 260 {
                    // Motion blur for fast powder.
                    let d = p.pointee.velocity / speed
                    let stretch = min(2.6, speed / 260)
                    s.axis = d * half * stretch
                    s.halfHeight = half / sqrt(stretch)
                    s.opacity *= 0.85
                } else {
                    s.axis = V2(cos(p.pointee.rotation), sin(p.pointee.rotation)) * half
                    s.halfHeight = half
                }
                // Tiny variations of cool white.
                let c = p.pointee.seed
                s.color = SIMD4(0.955 + 0.045 * c, 0.975 + 0.025 * c, 1, 1)
                out[n] = s
                n += 1
            }
        }
        return n
    }
}
