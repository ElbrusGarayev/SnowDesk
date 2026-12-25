import simd

final class HairDryerTool: CleaningTool {
    let kind = ToolKind.hairDryer
    private(set) var readout = ToolReadout()
    private(set) var isHot = false
    private var warmth: Float = 0

    var modeName: String? { isHot ? "Hot" : "Cold" }
    func toggleMode() { isHot.toggle() }

    func step(_ s: ToolState, engine: SimulationEngine, dt: Float) {
        let p = s.effectivePower * s.activation
        readout.radius = 130 + 120 * s.effectivePower
        readout.contact = 0
        warmth = mix(warmth, isHot && s.isDown ? 1 : 0, 1 - exp(-dt * 3))
        readout.glow = warmth
        guard s.activation > 0.05 else { return }
        let f = AirFlow(origin: s.position, direction: s.aim, range: readout.radius * s.scale, halfAngle: 0.42,
                        speed: 170 + 330 * p, heat: warmth * (170 + 330 * p), swirl: 30)
        engine.flows.append(f)
        readout.contact = SurfaceAirInteraction.apply(f, lift: (8 + 32 * p) * (isHot ? 0.5 : 1), engine: engine, dt: dt)
        let fx = engine.effects
        for _ in 0..<fx.count(16 * dt) {
            fx.airStreak(origin: s.position, direction: s.aim, halfAngle: 0.35, speed: f.speed, range: f.range)
        }
        if warmth > 0.4, readout.contact > 0.1, fx.rng.chance(3 * dt) {
            fx.steam(at: s.position + s.aim * f.range * fx.rng.range(0.3, 0.7), amount: 0.7)
        }
    }
}
