import Foundation
import simd

/// Makes snow react to its window being dragged: it lags behind, slides, breaks up when the
/// window is shaken and leaves a trail of powder at speed.
enum WindowInertiaSystem {
    /// Acceleration (pt/s²) that packed snow withstands without sliding.
    static let grip: Float = 1400

    /// Called with each new window position.
    static func moved(_ s: SnowSurface, x: Float, y: Float, now: Double) {
        let dt = Float(now - s.lastMoveTime)
        let delta = V2(x - s.originX, y - s.topY)
        s.lastMoveTime = now
        // After a pause (or a teleport, such as a tiling shortcut) there is no usable velocity.
        guard dt > 0.001, dt < 0.2, simd_length(delta) < 400 else {
            s.velocity = .zero
            s.acceleration = .zero
            s.place(x: x, y: y)
            return
        }
        let raw = delta / dt
        let v = s.velocity + (raw - s.velocity) * 0.6
        s.acceleration = (v - s.velocity) / dt
        // Quick reversals are what "shaking" means.
        if simd_dot(v, s.velocity) < 0, simd_length(v) > 150, simd_length(s.velocity) > 150 {
            s.shake = min(3, s.shake + 0.45)
        }
        s.velocity = v
        s.place(x: x, y: y)
    }

    static func isAnimating(_ s: SnowSurface) -> Bool {
        s.shake > 0.02 || abs(s.slideVelocity) > 1 || s.velocity != .zero
    }

    /// - Returns: mass released as a burst (for sound).
    static func step(_ s: SnowSurface, now: Double, emitter: SnowEmitter, effects: EffectSystem, dt: Float) -> Float {
        guard isAnimating(s) else { return 0 }
        if now - s.lastMoveTime > 0.09 {
            // The window has stopped: that deceleration also throws the snow forward.
            if s.velocity != .zero {
                s.acceleration = -s.velocity / 0.09
                s.slideVelocity += slideImpulse(s, dt: 0.09)
            }
            s.velocity = .zero
            s.acceleration = .zero
        }
        s.shake *= exp(-dt * 0.9)
        guard s.hasSnow else { s.slideVelocity = 0; return 0 }

        s.slideVelocity = clamp(s.slideVelocity + slideImpulse(s, dt: dt), -420, 420)
        s.slideVelocity *= exp(-dt * 7)
        var released: Float = 0

        if abs(s.slideVelocity) > 4 {
            let lost = s.field.slide(s.slideVelocity * dt)
            released += spill(s, lost, emitter: emitter)
        }

        let speed = simd_length(s.velocity)
        if speed > 380 {
            // Air resistance strips loose powder from a fast-moving window.
            let expected = (speed - 380) / 260 * s.width / 60 * dt * 4
            for _ in 0..<effects.count(expected) {
                let i = emitter.rng.int(s.field.count)
                let x = s.originX + s.field.center(i)
                guard s.field.height[i] > 0.8, s.isVisible(x) else { continue }
                let m = s.field.take(min(8, s.field.mass[i] * 0.12), from: i)
                let at = V2(x, s.surfaceY(x) - 1)
                let out = emitter.powder(mass: m, at: at, velocity: s.velocity * 0.25, jitter: 40, ignoring: s.id, grain: 1.6)
                if out < m { s.field.add(m - out, to: i) }
                if emitter.rng.chance(0.35) { effects.dustPuff(at: at, velocity: s.velocity * 0.2) }
            }
        }

        // Shaking, or yanking the window downwards, breaks chunks off.
        let lift = max(0, s.acceleration.y - 5000) / 9000
        if emitter.rng.chance((max(0, s.shake - 0.35) * 5 + lift * 4) * dt * max(1, s.width / 500)) {
            let i = emitter.rng.int(s.field.count)
            if s.field.height[i] > 1 {
                released += AvalancheSystem.detach(s, center: i, halfWidth: 4 + emitter.rng.int(9),
                                                   fraction: emitter.rng.range(0.4, 0.9), velocity: s.velocity * 0.35,
                                                   emitter: emitter)
                let x = s.originX + s.field.center(i)
                effects.dustPuff(at: V2(x, s.surfaceY(x)), velocity: s.velocity * 0.2)
            }
        }
        return released
    }

    /// Velocity gained relative to the window, opposite to its acceleration, once the grip
    /// of the snow is exceeded.
    private static func slideImpulse(_ s: SnowSurface, dt: Float) -> Float {
        let a = -s.acceleration.x
        let hold = grip * max(0.15, 1 - s.shake * 0.4)
        guard abs(a) > hold else { return 0 }
        return (abs(a) - hold) * (a > 0 ? 1 : -1) * 0.22 * dt
    }

    static func spill(_ s: SnowSurface, _ lost: (left: Float, right: Float), emitter: SnowEmitter) -> Float {
        var released: Float = 0
        for (mass, side) in [(lost.left, Float(-1)), (lost.right, Float(1))] where mass > 0 {
            let x = side < 0 ? s.originX - 2 : s.maxX + 2
            let cell = side < 0 ? 0 : s.field.count - 1
            let at = V2(x, s.topY - min(8, s.field.height[cell] * 0.5))
            let v = s.velocity * 0.4 + V2(side * 30 + s.slideVelocity * 0.5, 10)
            let chunk = mass > 40 ? mass * 0.6 : 0
            var out: Float = 0
            if chunk > 0 { out += emitter.chunks(mass: chunk, at: at, velocity: v, jitter: 30, ignoring: s.id) }
            out += emitter.powder(mass: mass - chunk, at: at, velocity: v, jitter: 30, ignoring: s.id)
            if out < mass { s.field.add(mass - out, to: cell) }
            released += out
        }
        return released
    }
}
