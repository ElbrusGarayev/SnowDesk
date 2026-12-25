import Foundation
import simd

/// Pulls snow into a transparent container. The only motorised tool that removes snow.
final class VacuumTool: CleaningTool {
    let kind = ToolKind.vacuum
    private(set) var readout = ToolReadout()
    private(set) var collected: Float = 0
    static let capacity: Float = 26000
    private var emptying: Float = 0

    var modeName: String? { emptying > 0 ? "Emptying…" : "Container \(Int(min(1, collected / Self.capacity) * 100))%" }

    func step(_ s: ToolState, engine: SimulationEngine, dt: Float) {
        readout.radius = 130 + 150 * s.effectivePower
        readout.level = mix(readout.level, collected / Self.capacity, 1 - exp(-dt * 8))
        readout.contact = 0
        if emptying > 0 {
            emptying -= dt
            collected = max(0, collected - Self.capacity * dt / 0.9)
            if emptying <= 0 { collected = 0 }
            return
        }
        guard s.activation > 0.05 else { return }
        let p = s.effectivePower * s.activation
        let f = AirFlow(origin: s.position, direction: s.aim, range: readout.radius * s.scale, halfAngle: 0.85,
                        speed: -(320 + 620 * p), swirl: 260 * p)
        engine.flows.append(f)
        readout.contact = SurfaceAirInteraction.apply(f, lift: 40 + 190 * p, engine: engine, dt: dt)

        let r = 20 * s.scale
        var i = 0
        while i < engine.snow.count {
            let d = simd_distance(engine.snow.items[i].position, s.position)
            if d < r {
                collected += engine.snow.items[i].mass
                engine.ledger.removed += Double(engine.snow.items[i].mass)
                engine.snow.remove(at: i)
                continue
            }
            // Snow is squeezed as it nears the nozzle.
            if d < r * 3.5 { engine.snow.items[i].size *= exp(-dt * 5) }
            i += 1
        }
        if collected >= Self.capacity { secondaryAction() }
    }

    /// Empties the container.
    func secondaryAction() { if collected > 0, emptying <= 0 { emptying = 0.9 } }
}
