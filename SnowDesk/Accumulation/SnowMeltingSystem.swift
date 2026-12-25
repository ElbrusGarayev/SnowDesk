import Foundation
import simd

enum SnowMeltingSystem {
    static let hottest: Float = 12
    /// Height melted per second for each degree above zero.
    static let meltRate: Float = 1.7

    /// Warms one cell. Thick, dense snow has more thermal mass and warms more slowly.
    @inline(__always)
    static func heat(_ s: SnowSurface, cell i: Int, power: Float, dt: Float) {
        guard s.field.mass[i] > 0 else { return }
        let thermalMass = max(3, s.field.height[i]) * s.field.density[i]
        s.field.temperature[i] = min(hottest, s.field.temperature[i] + power * dt / thermalMass)
    }

    /// Melts warm cells, produces water and steam, and lets everything cool down again.
    /// - Returns: melted mass.
    static func step(_ s: SnowSurface, naturalRate: Float, effects: EffectSystem, dt: Float) -> Float {
        var melted: Float = 0
        let cooling = 1 - exp(-dt * 0.55)
        for i in 0..<s.field.count {
            guard s.field.mass[i] > 0 else { continue }
            var dh = naturalRate * dt
            let t = s.field.temperature[i]
            if t > 0 {
                dh += meltRate * t * dt
                s.field.moisture[i] = min(1, s.field.moisture[i] + dt * 0.5)
            }
            if dh > 0 {
                let m = s.field.take(dh * SnowHeightField.cellWidth * s.field.density[i], from: i)
                melted += m
                if t > 0 {
                    let x = s.originX + s.field.center(i)
                    if s.isVisible(x) {
                        if effects.rng.chance(m * 0.03) { effects.droplet(at: V2(x, s.edgeY(x) + 1)) }
                        if effects.rng.chance(m * 0.02) { effects.steam(at: V2(x, s.surfaceY(x))) }
                    }
                }
            }
            s.field.temperature[i] += (SnowHeightField.ambient - s.field.temperature[i]) * cooling
        }
        return melted
    }
}
