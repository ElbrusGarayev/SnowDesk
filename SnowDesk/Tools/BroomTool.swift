import Foundation
import simd

/// Contact between a straight tool edge (bristles, blade) and settled snow.
struct EdgeContact {
    var surface: SnowSurface
    var lo: Int
    var hi: Int

    /// Surfaces whose snow lies within the horizontal path of the edge.
    static func find(_ s: ToolState, width: Float, engine: SimulationEngine, body: (EdgeContact) -> Void) {
        let x0 = min(s.previous.x, s.position.x) - width / 2, x1 = max(s.previous.x, s.position.x) + width / 2
        for surf in engine.registry.surfaces where surf.isActive && surf.hasSnow {
            guard surf.originX < x1, surf.maxX > x0 else { continue }
            // Below the edge, the tool is merely in front of the window.
            guard s.position.y < surf.topY + 26, s.position.y > surf.topY - surf.field.maximumHeight - 12 else { continue }
            body(EdgeContact(surface: surf, lo: surf.field.index(at: max(0, x0 - surf.originX)),
                             hi: surf.field.index(at: max(0, x1 - surf.originX))))
        }
    }

    /// Mass in cell `i` that is above the edge at height `y`.
    func reachable(_ i: Int, y: Float) -> Float {
        let h = surface.field.height[i]
        let x = surface.originX + surface.field.center(i)
        guard h > 0, surface.isVisible(x) else { return 0 }
        let depth = y - (surface.edgeY(x) - h)
        guard depth > 0 else { return 0 }
        // Within 4 pt of the edge everything is reached, so strokes leave a clean path.
        let part = depth > h - 4 ? 1 : depth / h
        return surface.field.mass[i] * part
    }
}

/// Pushes snow sideways into piles and over edges; quick strokes scatter it.
final class BroomTool: CleaningTool {
    let kind = ToolKind.broom
    private(set) var readout = ToolReadout()
    static let width: Float = 74

    func step(_ s: ToolState, engine: SimulationEngine, dt: Float) {
        readout.radius = Self.width / 2
        let dx = s.position.x - s.previous.x
        let vx = dx / dt
        var pushed: Float = 0
        defer {
            readout.contact = mix(readout.contact, min(1, pushed / 30), 0.35)
            let target = s.isDown ? clamp(-vx / 420, -1, 1) * (0.45 + 0.55 * readout.contact) : clamp(-vx / 2600, -0.25, 0.25)
            readout.bend = mix(readout.bend, target, 1 - exp(-dt * 16))
        }
        guard s.isDown, abs(dx) > 0.01 else { return }
        let dir: Float = dx > 0 ? 1 : -1
        let width = Self.width * s.scale
        let scatter = clamp((abs(vx) - 260) / 1500, 0, 0.5)

        EdgeContact.find(s, width: width, engine: engine) { c in
            let f = c.surface
            var load: Float = 0
            for i in c.lo...max(c.lo, c.hi) {
                load += f.field.take(c.reachable(i, y: s.position.y) * 0.92, from: i)
            }
            guard load > 0 else { return }
            pushed += load
            let front = s.position.x + dir * width / 2 - f.originX
            let at = V2(f.originX + clamp(front, 0, f.width), 0)
            let y = f.surfaceY(at.x)

            var airborne = load * scatter
            if airborne > 0.2 {
                airborne = engine.emitter.powder(mass: airborne, at: V2(at.x, y - 4), spread: V2(10, 5),
                                                 velocity: V2(vx * 0.55, -60 - abs(vx) * 0.22), jitter: 50, grain: 6)
                if engine.effects.rng.chance(scatter) {
                    engine.effects.dustPuff(at: V2(at.x, y - 4), velocity: V2(vx * 0.3, -40))
                }
            } else { airborne = 0 }
            var rest = load - airborne
            if front < 0 || front > f.width, !f.isFloor {
                // Over the edge it goes.
                let p = V2(f.originX + (front < 0 ? -4 : f.width + 4), f.topY - 4)
                let v = V2(clamp(vx * 0.6, -500, 500), 10)
                rest -= engine.emitter.chunks(mass: rest * 0.6, at: p, velocity: v, jitter: 25, ignoring: f.id, grain: 40)
                rest -= engine.emitter.powder(mass: rest, at: p, velocity: v, jitter: 30, ignoring: f.id)
            }
            if rest > 0 {
                // The higher the pile already is, the further its front rolls forward.
                let reach = 18 + min(60, f.field.height(at: clamp(front, 0, f.width)) * 0.9)
                f.field.deposit(rest, at: clamp(front + dir * reach * 0.6, 0, f.width), radius: reach, compaction: 0.28)
            }
        }
    }
}
