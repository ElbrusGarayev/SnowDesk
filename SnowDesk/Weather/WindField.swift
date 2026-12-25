import Foundation
import simd

/// Spatial view of the shared wind, in metres per second. The global velocity comes from the
/// desktop's `WindSystem`, so both worlds always feel the same gust; this adds the variation
/// between places that keeps trees and lanterns from moving in step.
struct WindField {
    /// Horizontal wind, + is to the right.
    private(set) var velocity: Float = 0
    private(set) var gust: Float = 0
    private(set) var turbulence: Float = 1
    /// Distance the air has travelled, for scrolling clouds, mist and snow without jumps.
    private(set) var travelled: Float = 0
    private var time: Float = 0

    /// Desktop points per second for one metre per second.
    static let pointsPerMetre: Float = 26

    mutating func step(desktop v: V2, gust g: Float, turbulence t: Float, dt: Float) {
        time += dt
        velocity = clamp(v.x / Self.pointsPerMetre, -16, 16)
        gust = g; turbulence = t
        // Wrapped far away from anything visible, to keep float precision over days.
        travelled = (travelled + velocity * dt).truncatingRemainder(dividingBy: 20_000)
    }

    /// Wind at a place: gust fronts travel with the wind and sheltered places feel less.
    func sample(_ p: V3, exposure: Float = 1) -> Float {
        let n = Noise.value(v3(p.x * 0.09 - travelled * 0.08, p.y * 0.05, p.z * 0.09 + time * 0.11))
        let ripple = Noise.value(v3(p.x * 0.4 - travelled * 0.3, time * 0.5, p.z * 0.4)) * 0.25 * turbulence
        return velocity * (1 + 0.45 * n + ripple) * exposure
    }
}
