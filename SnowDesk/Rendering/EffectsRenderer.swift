import Metal
import simd

/// Turns effect particles into sprites: flames, embers, steam, water, glints and dust.
enum EffectsRenderer {
    static func write(_ pool: ParticlePool<EffectParticle>, alpha: Float, view: CGRect, into out: UnsafeMutablePointer<SpriteInstance>,
                      limit: Int) -> Int {
        let lo = V2(Float(view.minX) - 160, Float(view.minY) - 160), hi = V2(Float(view.maxX) + 160, Float(view.maxY) + 160)
        var n = 0
        // Soft clouds first, flames over them, bright points last.
        for pass in 0..<3 {
            for i in 0..<pool.count {
                let p = pool.items[i]
                let order = p.kind == .steam || p.kind == .dust || p.kind == .streak ? 0 : p.kind == .flame ? 1 : 2
                guard order == pass, n < limit else { continue }
                let pos = p.previous + (p.position - p.previous) * alpha
                guard pos.x > lo.x, pos.y > lo.y, pos.x < hi.x, pos.y < hi.y else { continue }
                let t = p.age / p.lifetime
                var s = SpriteInstance()
                s.position = pos
                s.param = t
                s.seed = p.seed
                s.opacity = p.opacity
                var half = p.size * 0.5
                var axis = V2(cos(p.rotation), sin(p.rotation))
                let puff = UInt32(Sprite.puffs.lowerBound) + UInt32(p.seed * 2.99)
                s.halfHeight = half
                switch p.kind {
                case .flame:
                    s.mode = 1; s.sprite = puff
                case .steam:
                    s.mode = 2; s.sprite = puff
                    s.color = SIMD4(0.93, 0.96, 1, 1)
                    s.opacity *= smoothstep(0, 0.2, t) * (1 - t)
                case .dust:
                    s.mode = 2; s.sprite = puff
                    s.color = SIMD4(0.93, 0.965, 1, 1)
                    s.opacity *= smoothstep(0, 0.1, t) * (1 - t) * (1 - t)
                case .ember:
                    s.mode = 3; s.sprite = UInt32(Sprite.dot)
                    s.color = SIMD4(1, mix(0.75, 0.25, t), mix(0.35, 0.05, t), 0.55)
                    s.opacity = 1 - t * t
                case .sparkle:
                    s.mode = 3; s.sprite = UInt32(Sprite.glint)
                    s.color = SIMD4(0.9, 0.96, 1, 0.75)
                    s.opacity = sin(t * .pi) * (0.65 + 0.35 * sin(p.age * 21 + p.seed * 30))
                case .streak:
                    s.mode = 2; s.sprite = UInt32(Sprite.streak)
                    s.color = SIMD4(0.95, 0.98, 1, 1)
                    axis = safeNormalize(p.velocity)
                    half = p.size
                    s.halfHeight = p.size * 0.5
                    s.opacity *= sin(t * .pi)
                case .droplet:
                    s.mode = 4; s.sprite = UInt32(Sprite.droplet)
                    axis = V2(1, 0)
                    s.halfHeight = half * (1.15 + min(0.6, abs(p.velocity.y) / 260))
                    s.opacity *= 1 - smoothstep(0.6, 1, t)
                }
                s.axis = axis * half
                out[n] = s
                n += 1
            }
        }
        return n
    }
}
