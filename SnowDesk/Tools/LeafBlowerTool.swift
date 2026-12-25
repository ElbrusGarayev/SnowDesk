import simd

/// Redistributes snow with a strong directional jet. Never deletes any.
final class LeafBlowerTool: CleaningTool {
    let kind = ToolKind.leafBlower
    private(set) var readout = ToolReadout()

    static func flow(_ s: ToolState) -> AirFlow {
        let p = s.effectivePower * s.activation
        return AirFlow(origin: s.position, direction: s.aim, range: (190 + 270 * s.effectivePower) * s.scale,
                       halfAngle: 0.36, speed: 380 + 1100 * p, swirl: 130 * p)
    }

    func step(_ s: ToolState, engine: SimulationEngine, dt: Float) {
        readout.radius = 190 + 270 * s.effectivePower
        readout.contact = 0
        guard s.activation > 0.05 else { return }
        let f = Self.flow(s)
        engine.flows.append(f)
        readout.contact = SurfaceAirInteraction.apply(f, lift: (35 + 170 * s.effectivePower) * s.activation, engine: engine, dt: dt)
        let fx = engine.effects
        for _ in 0..<fx.count(55 * s.effectivePower * dt) {
            fx.airStreak(origin: s.position, direction: s.aim, halfAngle: f.halfAngle, speed: f.speed * 0.8, range: f.range)
        }
    }
}
