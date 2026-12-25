import Foundation
import simd

/// Scoops snow, carries it and throws it with the speed of the hand.
final class ShovelTool: CleaningTool {
    let kind = ToolKind.shovel
    private(set) var readout = ToolReadout()
    private(set) var load: Float = 0
    static let capacity: Float = 3200
    static let width: Float = 62

    func step(_ s: ToolState, engine: SimulationEngine, dt: Float) {
        readout.radius = Self.width / 2
        readout.level = mix(readout.level, load / Self.capacity, 1 - exp(-dt * 14))
        var scooped: Float = 0
        defer { readout.contact = mix(readout.contact, min(1, scooped / 40), 0.35) }
        guard s.isDown else {
            // Whatever did not fit into the particle pool on release follows now.
            if load > 0 { dump(s, engine) }
            return
        }
        let capacity = Self.capacity * s.scale
        guard load < capacity else { return }
        // Digging takes motion; holding still only picks up what trickles in.
        let effort = clamp(simd_length(s.position - s.previous) / 5, 0.06, 1)
        EdgeContact.find(s, width: Self.width * s.scale, engine: engine) { c in
            for i in c.lo...max(c.lo, c.hi) where self.load < capacity {
                let m = c.surface.field.take(min(c.reachable(i, y: s.position.y) * effort * 0.8, capacity - self.load), from: i)
                self.load += m
                scooped += m
            }
        }
        if scooped > 6, engine.effects.rng.chance(0.25) {
            engine.effects.dustPuff(at: s.position + V2(0, -6), velocity: s.velocity * 0.15, scale: 0.7)
        }
    }

    func released(_ s: ToolState, engine: SimulationEngine) { dump(s, engine) }
    func deactivated(_ s: ToolState, engine: SimulationEngine) { dump(s, engine) }

    private func dump(_ s: ToolState, _ engine: SimulationEngine) {
        guard load > 0 else { return }
        var v = s.velocity * 0.95
        let speed = simd_length(v)
        if speed > 1900 { v *= 1900 / speed }
        if speed > 120 { v.y -= speed * 0.12 }
        let at = s.position + V2(0, -14)
        let chunk = load * 0.7
        load -= engine.emitter.chunks(mass: chunk, at: at, spread: V2(24, 9), velocity: v, jitter: 24 + speed * 0.07,
                                      grain: max(90, chunk / 22))
        load -= engine.emitter.powder(mass: load, at: at, spread: V2(26, 10), velocity: v * 0.9, jitter: 40 + speed * 0.1,
                                      grain: max(8, load / 55))
        if load < 0.01 { load = 0 }
        for _ in 0..<engine.effects.count(5) {
            engine.effects.dustPuff(at: at, velocity: v * 0.35, scale: 1.2)
        }
    }

    /// Mass in the shovel, which still belongs to the world.
    var carriedMass: Float { load }
}
