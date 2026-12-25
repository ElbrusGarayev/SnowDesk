import Foundation
import simd

/// Layout shared with Smoke.metal (`EnvParticle`).
struct EnvParticleInstance {
    var px: Float, py: Float, pz: Float, size: Float
    var r: Float, g: Float, b: Float, alpha: Float
    var kind: Float, rotation: Float, seed: Float, stretch: Float
}

/// Airborne things with a history: smoke, steam, loose powder, falling lumps, drops, leaves.
struct EnvironmentParticles {
    enum Kind: Float { case smoke = 1, clump = 2, drop = 3, leaf = 4 }
    struct Particle {
        var kind: Kind
        var p: V3, v: V3
        var size: Float, growth: Float
        var color: V3, alpha: Float
        var age: Float = 0, life: Float
        /// How strongly the air carries it, 1/s, and its weight, m/s².
        var drag: Float, gravity: Float
        var rotation: Float = 0, spin: Float = 0, seed: Float
        /// Cell that receives `volume` on arrival.
        var landing: Int32 = -1, volume: Float = 0, groundY: Float = -1000
        /// Position in the picture, refreshed only while a tool blows.
        var uv = V2(-1, -1)
    }
    static let limit = 2200
    private(set) var items: [Particle] = []
    var rng = FastRandom(seed: 4242)
    /// Share of effects to show, from the performance budget.
    var amount: Float = 1

    mutating func add(_ p: Particle) {
        // A lump that carries snow always gets through; decoration waits for room.
        if items.count < Self.limit || p.volume > 0 { items.append(p) }
    }

    mutating func smoke(at p: V3, steam: Bool, size: Float, wind: Float) {
        guard rng.unit() < 0.35 + 0.65 * amount else { return }
        let c = steam ? v3(0.95, 0.97, 1) : v3(0.62, 0.62, 0.66)
        add(Particle(kind: .smoke, p: p + v3(rng.signed(), 0, rng.signed()) * size * 0.3, v: v3(wind * 0.2, steam ? 1.5 : 1.1, 0) * rng.range(0.8, 1.2), size: size, growth: steam ? 0.62 : 0.42,
                     color: c, alpha: steam ? 0.22 : 0.27, life: steam ? rng.range(2.6, 4.5) : rng.range(6, 10), drag: 1.1, gravity: steam ? -0.35 : -0.22,
                     rotation: rng.range(0, 6.28), spin: rng.signed() * 0.25, seed: rng.unit()))
    }
    mutating func powder(at p: V3, velocity: V3, size: Float, alpha: Float = 0.4) {
        guard rng.unit() < 0.3 + 0.7 * amount else { return }
        add(Particle(kind: .smoke, p: p, v: velocity + v3(rng.signed(), rng.signed(), rng.signed()) * 0.35, size: size * rng.range(0.6, 1.3), growth: size * 1.1, color: v3(1, 1, 1), alpha: alpha,
                     life: rng.range(0.9, 2.2), drag: 1.6, gravity: 0.7, rotation: rng.range(0, 6.28), spin: rng.signed() * 0.5, seed: rng.unit()))
    }
    mutating func clump(at p: V3, velocity: V3, volume: Float, landing: Int?, groundY: Float, size: Float) {
        add(Particle(kind: .clump, p: p, v: velocity, size: size, growth: 0, color: v3(0.95, 0.97, 1), alpha: 0.95, life: 6, drag: 0.35, gravity: 9.8, rotation: rng.range(0, 6.28),
                     spin: rng.signed() * 3, seed: rng.unit(), landing: Int32(landing ?? -1), volume: volume, groundY: groundY))
    }
    mutating func drop(at p: V3, velocity: V3, size: Float = 0.018) {
        add(Particle(kind: .drop, p: p, v: velocity, size: size, growth: 0, color: v3(0.75, 0.85, 0.95), alpha: 0.75, life: 1.1, drag: 0.2, gravity: 9.8, seed: rng.unit()))
    }
    mutating func leaf(at p: V3, color: V3, groundY: Float) {
        add(Particle(kind: .leaf, p: p, v: .zero, size: 0.055, growth: 0, color: color, alpha: 1, life: 22, drag: 2.4, gravity: 1.7, rotation: rng.range(0, 6.28), spin: rng.signed() * 2.4, seed: rng.unit(), groundY: groundY))
    }

    /// - Parameter jet: extra air velocity from a tool at a picture position.
    mutating func step(_ wind: WindField, time: Float, dt: Float, jet: ((V3) -> V3)?, landed: (Particle) -> Void) {
        var i = 0
        while i < items.count {
            var q = items[i]
            q.age += dt
            var air = v3(wind.velocity * (0.75 + 0.5 * q.seed), 0, 0)
            let turn = v3(Noise.value(v3(q.p.x * 0.7, q.p.y * 0.7, time * 0.5 + q.seed * 9)), Noise.value(v3(q.p.y * 0.7, q.p.x * 0.7 + 30, time * 0.5)), Noise.value(v3(q.p.x, time * 0.4, q.seed * 50)))
            air += turn * (0.5 + abs(wind.velocity) * 0.22 + wind.gust * 0.6)
            if q.kind == .leaf { air += v3(sin(q.age * 2.7 + q.seed * 9) * 1.1, cos(q.age * 3.9 + q.seed * 5) * 0.35, 0) }
            if let jet { air += jet(q.p) * (q.kind == .clump ? 0.4 : 1) }
            let k = 1 - exp(-q.drag * dt)
            q.v += (air - q.v) * k
            q.v.y -= q.gravity * dt
            q.p += q.v * dt
            q.size += q.growth * dt
            q.rotation += q.spin * dt
            let done = q.age > q.life || q.p.y < q.groundY
            if done { landed(q); items.swapAt(i, items.count - 1); items.removeLast() } else { items[i] = q; i += 1 }
        }
    }

    /// Drops everything; airborne snow is handed back.
    mutating func removeAll(_ landed: (Particle) -> Void) { items.forEach(landed); items.removeAll() }
    var airborne: Double { items.reduce(0) { $0 + Double($1.volume) } }

    /// Far to near, for correct blending.
    func write(to out: UnsafeMutablePointer<EnvParticleInstance>, limit: Int, eye: V3, forward: V3) -> Int {
        let order = items.indices.map { ($0, simd_dot(items[$0].p - eye, forward)) }.filter { $0.1 > 0.2 }.sorted { $0.1 > $1.1 }
        var n = 0
        for (i, _) in order.prefix(limit) {
            let q = items[i], t = q.age / q.life
            let fade = q.kind == .smoke ? smoothstep(0, 0.12, t) * (1 - t) * (1 - t * 0.4) : min(1, (1 - t) * 6)
            out[n] = EnvParticleInstance(px: q.p.x, py: q.p.y, pz: q.p.z, size: q.size, r: q.color.x, g: q.color.y, b: q.color.z, alpha: q.alpha * fade, kind: q.kind.rawValue, rotation: q.rotation,
                                         seed: q.seed, stretch: q.kind == .leaf ? 0.35 + 0.65 * abs(sin(q.age * 2.2 + q.seed * 6)) : q.kind == .drop ? 1.8 : 1)
            n += 1
        }
        return n
    }
}
