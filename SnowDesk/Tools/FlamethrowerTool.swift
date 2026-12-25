import simd

/// Melts snow by heating it. Thick snow takes proportionally longer.
final class FlamethrowerTool: CleaningTool {
    let kind = ToolKind.flamethrower
    private(set) var readout = ToolReadout()

    func step(_ s: ToolState, engine: SimulationEngine, dt: Float) {
        // Shift widens the flame instead of increasing its power.
        let half: Float = s.boost ? 0.52 : 0.24
        let range = (130 + 170 * s.power) * s.scale
        readout.radius = range
        readout.contact = 0
        readout.glow = s.activation * (0.6 + 0.4 * s.power)
        guard s.activation > 0.05 else { return }
        let f = AirFlow(origin: s.position, direction: s.aim, range: range * 1.15, halfAngle: half * 1.35,
                        speed: 150, heat: (380 + 900 * s.power) * s.activation)
        engine.flows.append(f)
        readout.contact = SurfaceAirInteraction.apply(f, lift: 0, engine: engine, dt: dt)
        let fx = engine.effects
        for _ in 0..<fx.count((150 + 170 * s.power) * (s.boost ? 1.4 : 1) * s.activation * dt) {
            fx.flame(origin: s.position, direction: s.aim, halfAngle: half, range: range, intensity: s.power)
        }
        for _ in 0..<fx.count(22 * s.activation * dt) { fx.ember(origin: s.position, direction: s.aim, speed: range * 1.6) }
        if readout.contact > 0.1, fx.rng.chance(6 * dt) {
            fx.steam(at: s.position + s.aim * range * fx.rng.range(0.5, 0.9))
        }
    }
}
