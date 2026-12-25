import simd

/// Fine airborne powder clouds, airflow streaks and glints. Visual only.
extension EffectSystem {
    func dustPuff(at p: V2, velocity: V2, scale: Float = 1) {
        var e = EffectParticle()
        e.kind = .dust
        e.position = p + V2(rng.signed(), rng.signed()) * 5 * scale
        e.velocity = velocity + V2(rng.signed(), rng.signed()) * 28
        e.size = rng.range(9, 20) * scale
        e.growth = rng.range(14, 38) * scale
        e.lifetime = rng.range(0.5, 1.2)
        e.rotation = rng.range(0, 6.28)
        e.angularVelocity = rng.signed() * 1.5
        e.drag = 2.2
        e.lift = 10
        e.turbulence = 26
        e.opacity = rng.range(0.16, 0.34)
        emit(e)
    }

    func airStreak(origin: V2, direction: V2, halfAngle: Float, speed: Float, range: Float) {
        var e = EffectParticle()
        e.kind = .streak
        let d = rotated(direction, by: rng.signed() * halfAngle * 0.8)
        e.position = origin + d * rng.range(4, 30)
        e.velocity = d * speed * rng.range(0.8, 1.15)
        e.size = rng.range(12, 30)
        e.lifetime = min(0.5, range / max(120, speed) * rng.range(0.5, 1))
        e.drag = 1.6
        e.turbulence = 18
        e.opacity = rng.range(0.08, 0.2)
        emit(e)
    }

    func sparkle(at p: V2, velocity: V2 = .zero, size: Float = 6) {
        var e = EffectParticle()
        e.kind = .sparkle
        e.position = p
        e.velocity = velocity
        e.size = size * rng.range(0.6, 1.4)
        e.lifetime = rng.range(0.4, 1.3)
        e.rotation = rng.range(0, 0.6)
        e.drag = 1.4
        e.lift = -14
        e.turbulence = 20
        emit(e)
    }
}
