import Foundation
import simd

/// One damped spring per plant. Heavy plants answer slowly and little, light ones quickly; the
/// shader spreads the result along each branch by its flexibility.
final class VegetationSimulation {
    struct Plant {
        var object: Int
        var position: V3
        var stiffness: Float
        /// Small plants move by centimetres, tall ones by decimetres.
        var span: Float
        var sway: Float = 0, swaySpeed: Float = 0
        var sag: Float = 0, sagSpeed: Float = 0
        var shake: Float = 0
    }
    private(set) var plants: [Plant] = []
    /// x: sway, y: sag, z: shake, w: stiffness. Indexed by object, as the shader reads it.
    private(set) var motion = [SIMD4<Float>](repeating: SIMD4(0, 0, 0, 1), count: 128)

    init(_ objects: [EnvironmentalObject]) {
        for o in objects { if case .plant(let s) = o.kind { plants.append(Plant(object: o.id, position: o.position, stiffness: s, span: clamp(o.reach / 2.6, 0.12, 1))) } }
    }

    func push(_ object: Int, sway: Float, shake: Float) {
        guard let i = plants.firstIndex(where: { $0.object == object }) else { return }
        plants[i].swaySpeed += sway / plants[i].stiffness
        plants[i].shake = min(1, plants[i].shake + shake)
        plants[i].sagSpeed += shake * 0.25
    }
    func shake(of object: Int) -> Float { plants.first { $0.object == object }?.shake ?? 0 }

    func step(_ wind: WindField, load: [Float], dt: Float) {
        for i in plants.indices {
            var p = plants[i]
            let w = wind.sample(p.position), force = w * abs(w) * 0.05 + w * 0.1
            let k = 3 + 9 * p.stiffness, damping = 1.1 + 1.5 * p.stiffness, h = dt / 2
            for _ in 0..<2 {
                p.swaySpeed += (force / p.stiffness - p.sway * k - p.swaySpeed * damping) * h
                p.sway = clamp(p.sway + p.swaySpeed * h, -1.4, 1.4)
                let target = -0.34 * min(1.3, load[p.object]) / (0.5 + p.stiffness)
                p.sagSpeed += ((target - p.sag) * 14 - p.sagSpeed * 2.6) * h
                p.sag += p.sagSpeed * h
            }
            p.shake *= exp(-dt * 1.7)
            plants[i] = p
            motion[p.object] = SIMD4(p.sway * p.span, p.sag * p.span, p.shake * p.span, p.stiffness / max(0.3, p.span))
        }
    }
}
