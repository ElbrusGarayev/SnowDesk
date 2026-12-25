import simd

extension EffectSystem {
    /// Meltwater that slides down the front of a window (or off a tool) and fades.
    func droplet(at p: V2, velocity: V2 = .zero) {
        var e = EffectParticle()
        e.kind = .droplet
        e.position = p + V2(rng.signed() * 3, rng.range(0, 3))
        e.velocity = velocity + V2(0, rng.range(2, 20))
        e.size = rng.range(2.4, 5)
        e.lifetime = rng.range(1, 2.3)
        // Drag against gravity gives a slow, uneven slide instead of free fall.
        e.drag = rng.range(1.6, 4)
        e.lift = rng.range(110, 230)
        e.opacity = rng.range(0.6, 0.95)
        emit(e)
    }
}
