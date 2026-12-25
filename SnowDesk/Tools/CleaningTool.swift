import Foundation
import simd

/// Everything a tool needs to know about the user's hand. Pure data: no events, no drawing.
struct ToolState {
    var cursor = V2.zero
    /// Smoothed position of the tool's working point (nozzle, bristles, blade).
    var position = V2.zero
    var previous = V2.zero
    var velocity = V2.zero
    /// Aim below (positive) or above the horizontal, radians.
    var pitch: Float = 0.12
    var manualPitch: Float = 0
    /// +1 right, -1 left.
    var facing: Float = 1
    /// Animated version of `facing`, for the turning animation.
    var turn: Float = 1
    var isDown = false
    var boost = false
    var power: Float = 0.6
    var spread: Float = 0.35
    var scale: Float = 1
    /// Smooth 0...1 spin-up of the motor.
    var activation: Float = 0
    var time: Float = 0

    var aim: V2 {
        let p = clamp(pitch + manualPitch, -1.4, 1.4)
        return V2(facing * cos(p), sin(p))
    }
    var effectivePower: Float { power * (boost ? 1.6 : 1) }
}

/// Values the renderer and the sound system read back from a tool.
struct ToolReadout {
    /// Bristle deflection, -1...1.
    var bend: Float = 0
    /// Shovel load or vacuum container level, 0...1.
    var level: Float = 0
    /// Contact with snow this step, 0...1.
    var contact: Float = 0
    var radius: Float = 0
    var glow: Float = 0
}

protocol CleaningTool: AnyObject {
    var kind: ToolKind { get }
    var readout: ToolReadout { get }
    var modeName: String? { get }
    func step(_ state: ToolState, engine: SimulationEngine, dt: Float)
    func pressed(_ state: ToolState, engine: SimulationEngine)
    func released(_ state: ToolState, engine: SimulationEngine)
    /// Called when the tool is put away; must return any snow it carries to the world.
    func deactivated(_ state: ToolState, engine: SimulationEngine)
    func toggleMode()
    func secondaryAction()
}

extension CleaningTool {
    var modeName: String? { nil }
    func pressed(_ state: ToolState, engine: SimulationEngine) {}
    func released(_ state: ToolState, engine: SimulationEngine) {}
    func deactivated(_ state: ToolState, engine: SimulationEngine) {}
    func toggleMode() {}
    func secondaryAction() {}
}

/// Effects of moving air and heat on settled snow, shared by all nozzle tools.
enum SurfaceAirInteraction {
    /// - Parameter lift: height (pt/s) torn off fresh snow at full strength.
    /// - Returns: 0...1 measure of how much snow was touched.
    @discardableResult
    static func apply(_ f: AirFlow, lift: Float, engine: SimulationEngine, dt: Float, grain: Float = 14) -> Float {
        let b = f.bounds
        let cw = SnowHeightField.cellWidth
        var touched: Float = 0
        for s in engine.registry.surfaces where s.isActive && s.hasSnow {
            guard s.originX < b.max.x, s.maxX > b.min.x, s.topY > b.min.y, s.topY - s.field.maximumHeight < b.max.y else { continue }
            let lo = s.field.index(at: max(0, b.min.x - s.originX)), hi = s.field.index(at: max(0, b.max.x - s.originX))
            var binMass: Float = 0, binX: Float = 0, binN = 0
            func flush() {
                defer { binMass = 0; binX = 0; binN = 0 }
                guard binMass > 0.01 else { return }
                let x = binX / binMass
                let y = clamp(f.origin.y, s.surfaceY(x) - 2, s.edgeY(x))
                let p = V2(x, min(y, s.surfaceY(x) + 4))
                var v = f.velocity(at: p, strength: max(0.15, f.strength(at: p))) * 0.6
                if f.speed > 0 { v.y -= f.speed * engine.emitter.rng.range(0.06, 0.24) }
                let out = engine.emitter.powder(mass: binMass, at: p, spread: V2(10, 3), velocity: v, jitter: abs(f.speed) * 0.07 + 12,
                                                ignoring: 0, flags: f.speed > 0 ? .hitsWindows : [], grain: grain)
                if out < binMass { s.field.add(binMass - out, to: s.field.index(at: x - s.originX)) }
                if engine.effects.rng.chance(min(0.6, binMass * 0.012)) {
                    engine.effects.dustPuff(at: p, velocity: v * 0.45, scale: 1.1)
                }
            }
            for i in lo...max(lo, hi) {
                let h = s.field.height[i]
                guard h > 0.02 else { continue }
                let x = s.originX + s.field.center(i)
                guard s.isVisible(x) else { continue }
                let edge = s.edgeY(x)
                let k = f.strength(at: V2(x, clamp(f.origin.y, edge - h, edge)))
                guard k > 0.01 else { continue }
                touched += k
                if f.heat > 0 { SnowMeltingSystem.heat(s, cell: i, power: f.heat * k, dt: dt) }
                guard lift > 0 else { continue }
                // Packed or wet snow needs a stronger, longer blast.
                let hold = 0.03 + 0.2 * s.field.compaction[i] + 0.12 * s.field.moisture[i]
                let e = k - hold
                guard e > 0 else { continue }
                let m = min(s.field.mass[i], e * lift * dt * cw * s.field.density[i])
                if f.speed > 0 {
                    // Part of the snow creeps along the surface instead of taking off.
                    let j = i + (x >= f.origin.x ? 1 : -1)
                    if j >= 0, j < s.field.count { s.field.move(m * 0.3, from: i, to: j) }
                }
                let taken = s.field.take(m * 0.7, from: i)
                binMass += taken
                binX += taken * x
                binN += 1
                if binN >= 6 { flush() }
            }
            flush()
        }
        return min(1, touched / 12)
    }
}
