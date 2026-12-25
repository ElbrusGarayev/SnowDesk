import simd

extension EffectSystem {
    /// A tongue of flame. Colour is derived from age in the shader: white-yellow core,
    /// orange body, dark red tips.
    func flame(origin: V2, direction: V2, halfAngle: Float, range: Float, intensity: Float) {
        var e = EffectParticle()
        e.kind = .flame
        let spread = rng.signed() * rng.unit()
        let d = rotated(direction, by: spread * halfAngle)
        e.lifetime = rng.range(0.42, 0.78)
        let speed = range / 0.36 * rng.range(0.7, 1.1)
        e.position = origin + d * rng.range(0, 8)
        e.velocity = d * speed
        e.size = rng.range(13, 19)
        e.growth = rng.range(110, 185) * (0.7 + intensity * 0.5)
        e.rotation = rng.range(0, 6.28)
        e.angularVelocity = rng.signed() * 5
        e.drag = 1.7
        e.lift = -190
        e.turbulence = 34
        e.opacity = rng.range(0.6, 0.95)
        emit(e)
    }

    func ember(origin: V2, direction: V2, speed: Float) {
        var e = EffectParticle()
        e.kind = .ember
        let d = rotated(direction, by: rng.signed() * 0.45)
        e.position = origin + d * rng.range(20, 90)
        e.velocity = d * speed * rng.range(0.4, 1)
        e.size = rng.range(1.6, 3.6)
        e.lifetime = rng.range(0.6, 1.5)
        e.drag = 1.8
        e.lift = -90
        e.turbulence = 70
        emit(e)
    }
}
