import simd

enum EffectKind: UInt8 { case flame, ember, steam, droplet, sparkle, dust, streak }

/// A purely visual, massless particle.
struct EffectParticle {
    var position = V2.zero
    var previous = V2.zero
    var velocity = V2.zero
    var size: Float = 4
    var growth: Float = 0
    var age: Float = 0
    var lifetime: Float = 1
    var rotation: Float = 0
    var angularVelocity: Float = 0
    var drag: Float = 1
    /// Vertical acceleration; negative rises.
    var lift: Float = 0
    var turbulence: Float = 0
    var opacity: Float = 1
    var seed: Float = 0
    var kind: EffectKind = .dust
}

final class EffectSystem {
    let pool = ParticlePool<EffectParticle>(capacity: 2500, placeholder: EffectParticle())
    var rng = FastRandom(seed: 991)
    /// Scales how many decorative particles are produced (reduced at low quality).
    var amount: Float = 1

    func emit(_ e: EffectParticle) {
        var e = e
        e.previous = e.position
        e.seed = rng.unit()
        pool.add(e)
    }

    /// Turns a fractional count into a whole one without bias.
    func count(_ expected: Float) -> Int {
        let v = expected * amount
        let base = v.rounded(.down)
        return Int(base) + (rng.chance(v - base) ? 1 : 0)
    }

    func step(dt: Float, wind: V2, turbulence: TurbulenceField) {
        var i = 0
        while i < pool.count {
            let p = pool.items + i
            p.pointee.age += dt
            if p.pointee.age >= p.pointee.lifetime {
                pool.remove(at: i)
                continue
            }
            p.pointee.previous = p.pointee.position
            var air = wind * (p.pointee.turbulence > 0 ? 0.5 : 0)
            if p.pointee.turbulence > 0 { air += turbulence.sample(p.pointee.position) * p.pointee.turbulence }
            integrateParticle(position: &p.pointee.position, velocity: &p.pointee.velocity, air: air,
                              accel: V2(0, p.pointee.lift), k: max(0.01, p.pointee.drag), dt: dt)
            p.pointee.size += p.pointee.growth * dt
            p.pointee.rotation += p.pointee.angularVelocity * dt
            i += 1
        }
    }
}
