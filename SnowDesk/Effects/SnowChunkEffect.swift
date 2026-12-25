import Foundation
import simd

/// Turns mass taken from a surface or a tool into airborne powder and tumbling chunks.
/// Every function returns the mass actually launched, so callers never lose snow when the
/// particle pool is full.
final class SnowEmitter {
    let pool: ParticlePool<SnowParticle>
    var rng = FastRandom(seed: 4242)
    /// Slots kept free for natural snowfall.
    var reserve = 0

    init(pool: ParticlePool<SnowParticle>) { self.pool = pool }

    private func slots(for mass: Float, each: Float, limit: Int) -> Int {
        let available = max(0, pool.free - reserve)
        guard available > 0, mass > 0 else { return 0 }
        // As the pool fills up, fewer but heavier particles carry the same mass.
        let pressure = min(1, Float(available) / Float(max(1, pool.capacity / 3)))
        return clamp(Int((mass / each * pressure).rounded(.up)), 1, min(limit, available))
    }

    @discardableResult
    func powder(mass: Float, at p: V2, spread: V2 = V2(3, 2), velocity: V2 = .zero, jitter: Float = 30,
                ignoring surface: UInt32 = 0, flags: ParticleFlags = .hitsWindows, grain: Float = 3) -> Float {
        let n = slots(for: mass, each: grain, limit: 60)
        guard n > 0 else { return 0 }
        let m = mass / Float(n)
        for _ in 0..<n {
            var s = SnowParticle()
            s.kind = .powder
            s.mass = m
            s.size = clamp(sqrt(m) * rng.range(1.1, 1.8), 1.4, 9)
            s.opacity = rng.range(0.7, 1)
            s.position = p + V2(rng.signed(), rng.signed()) * spread
            s.velocity = velocity * rng.range(0.7, 1.15) + V2(rng.signed(), rng.signed()) * jitter
            s.airResistance = SimulationEngine.gravity / rng.range(70, 150)
            s.turbulenceSensitivity = rng.range(0.6, 1.2)
            s.windSensitivity = rng.range(0.6, 1)
            s.angularVelocity = rng.signed() * 3
            s.sprite = UInt8(rng.int(4))
            launch(&s, surface, flags)
        }
        return mass
    }

    @discardableResult
    func chunks(mass: Float, at p: V2, spread: V2 = V2(8, 3), velocity: V2 = .zero, jitter: Float = 40,
                ignoring surface: UInt32 = 0, flags: ParticleFlags = .hitsWindows, grain: Float = 70) -> Float {
        let n = slots(for: mass, each: grain, limit: 24)
        guard n > 0 else { return 0 }
        // Random partition of the mass: no two chunks are alike.
        var weights: Float = 0
        let base = rng
        for _ in 0..<n { weights += rng.range(0.35, 1.8) }
        var weightRNG = base
        for _ in 0..<n {
            var s = SnowParticle()
            s.kind = .chunk
            s.mass = mass * weightRNG.range(0.35, 1.8) / weights
            s.size = clamp(sqrt(s.mass) * 1.25, 3, 34)
            s.position = p + V2(rng.signed(), rng.signed()) * spread
            s.velocity = velocity * rng.range(0.8, 1.1) + V2(rng.signed(), rng.signed()) * jitter
            s.airResistance = SimulationEngine.gravity / rng.range(480, 760)
            s.windSensitivity = 0.35
            s.turbulenceSensitivity = 0.05
            s.rotation = rng.range(0, 6.28)
            s.angularVelocity = rng.signed() * 6
            s.sprite = UInt8(rng.int(4))
            launch(&s, surface, flags)
        }
        return mass
    }

    private func launch(_ s: inout SnowParticle, _ surface: UInt32, _ flags: ParticleFlags) {
        s.previous = s.position
        s.layer = .foreground
        s.flags = flags
        s.ignoredSurface = surface
        s.seed = rng.unit()
        pool.add(s)
    }
}
