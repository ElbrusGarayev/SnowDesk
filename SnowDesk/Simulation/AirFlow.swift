import Foundation
import simd

/// A cone of moving air leaving (or, with a negative speed, entering) a tool's nozzle.
struct AirFlow {
    var origin: V2
    var direction: V2
    var range: Float
    var halfAngle: Float
    /// Air speed at the nozzle, pt/s. Negative values pull towards the origin.
    var speed: Float
    /// Heating power, degree-points per second.
    var heat: Float = 0
    /// Sideways component that makes particles spiral.
    var swirl: Float = 0

    /// 0...1: how strongly a point is inside the cone. Falls off with distance and angle.
    @inline(__always)
    func strength(at p: V2) -> Float {
        let d = p - origin
        let dist = simd_length(d)
        guard dist < range else { return 0 }
        // Right at the nozzle every direction counts, so nothing hides in a blind spot.
        let near = 1 - smoothstep(6, 26, dist)
        let cosA = dist > 0.01 ? simd_dot(d, direction) / dist : 1
        let angle = acos(clamp(cosA, -1, 1))
        let angular = max(1 - smoothstep(halfAngle * 0.55, halfAngle, angle), near)
        let f = 1 - dist / range
        return angular * f * sqrt(f)
    }

    @inline(__always)
    func velocity(at p: V2, strength s: Float) -> V2 {
        let d = p - origin
        let out = safeNormalize(d, fallback: direction)
        // Blowing follows the jet axis with some spread; suction converges on the nozzle.
        let dir = speed >= 0 ? safeNormalize(direction * 0.72 + out * 0.28) : out
        return dir * (speed * s) + V2(-out.y, out.x) * (swirl * s)
    }

    var bounds: (min: V2, max: V2) { (origin - range, origin + range) }
}
