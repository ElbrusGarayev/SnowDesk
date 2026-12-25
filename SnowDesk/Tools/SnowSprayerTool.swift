import simd

/// Adds fresh snow, using the same particles and surfaces as natural snowfall.
final class SnowSprayerTool: CleaningTool {
    let kind = ToolKind.sprayer
    private(set) var readout = ToolReadout()
    private var spread: Float = 0.35

    var modeName: String? { "Spread \(Int(spread * 2 * 180 / .pi))°" }

    func step(_ s: ToolState, engine: SimulationEngine, dt: Float) {
        spread = s.spread
        readout.radius = 150 + 120 * s.effectivePower
        readout.contact = s.activation
        guard s.activation > 0.1 else { return }
        let rng = engine.effects.rng.range(-1, 1)
        for _ in 0..<engine.effects.count(170 * s.effectivePower * dt / max(0.2, engine.effects.amount)) {
            let d = rotated(s.aim, by: engine.effects.rng.signed() * s.spread)
            let v = d * (260 + 420 * s.effectivePower) * engine.effects.rng.range(0.7, 1.1)
            engine.spray(mass: engine.effects.rng.range(4, 13), at: s.position + d * 6, velocity: v, jitter: 26)
        }
        if engine.effects.rng.chance(14 * dt * s.effectivePower) {
            engine.effects.dustPuff(at: s.position + s.aim * 18, velocity: rotated(s.aim, by: rng * s.spread) * 230)
        }
    }
}
