import simd

extension EffectSystem {
    func steam(at p: V2, amount: Float = 1) {
        var e = EffectParticle()
        e.kind = .steam
        e.position = p + V2(rng.signed() * 8, rng.range(-8, 0))
        e.velocity = V2(rng.signed() * 14, rng.range(-40, -16))
        e.size = rng.range(12, 22)
        e.growth = rng.range(20, 40)
        e.lifetime = rng.range(1, 2.1)
        e.rotation = rng.range(0, 6.28)
        e.angularVelocity = rng.signed() * 0.7
        e.drag = 0.9
        e.lift = -26
        e.turbulence = 16
        e.opacity = rng.range(0.14, 0.28) * amount
        emit(e)
    }
}
