import Foundation
import simd

/// Frozen fjord lake below the northern lights.
final class NordicAuroraScene: WallpaperScene {
    static let id = "NordicAurora"
    private var meteorTimer: Float = 14
    init() {}

    /// Below 1 inside the lake.
    static func lake(_ x: Float, _ z: Float) -> Float {
        let a = atan2(z + 24, x), wobble = 0.09 * sin(a * 5 + 1) + 0.06 * sin(a * 9 + 2)
        return simd_length(V2((x + 2) / 36, (z + 24) / 30.5)) + wobble
    }
    static func ground(_ x: Float, _ z: Float) -> Float {
        let l = lake(x, z), shore = smoothstep(0.97, 1.12, l)
        let hills = max(0, l - 1.1) * 6 + max(0, l - 1.6) * 9
        return -0.5 + shore * (0.72 + 0.5 * Noise.fbm(v3(x * 0.22, 0, z * 0.22), octaves: 5)) + min(hills, 3.2) * (z > 0 ? 0.25 : 1)
    }

    func build(_ m: SceneModel) {
        m.shadowCenter = v3(0, 2, -14); m.shadowRadius = 40
        var b = MeshBuilder(); b.material = .soil
        b.terrain(x: -95...95, z: -110...13, 340, 400, bias: 1.8, Self.ground)
        m.add(b)
        b = MeshBuilder(); b.material = .ice; b.tint = v3(0.5, 0.6, 0.7)
        b.surface(120, 120, uv: V2(90, 80)) { u, v in v3((u - 0.5) * 92, 0, mix(9, -58, v)) }
        m.add(b)
        mountains(m); shoreline(m); jetty(m); cabins(m); forest(m)
        m.initialSnow = { p, mat in
            guard mat == .ice else { return 0.8 }
            // The wind has swept lanes of clear ice between drifts.
            let drift = Noise.fbm(v3(p.x * 0.11 + p.z * 0.05, 4, p.z * 0.2), octaves: 5) + 0.5 * Noise.fbm(v3(p.x * 0.5, 9, p.z * 0.9), octaves: 3)
            return smoothstep(0.12, 0.34, drift) * 0.5 + smoothstep(0.9, 0.98, Self.lake(p.x, p.z)) * 0.5
        }
    }

    private func mountains(_ m: SceneModel) {
        for (k, d) in [(Float(0), Float(-190)), (1, -420)] {
            var b = MeshBuilder(); b.material = .rock; b.tint = v3(0.17, 0.18, 0.21)
            let w: Float = 560 + 620 * k
            b.surface(460, 130, uv: V2(80, 40)) { u, v in
                let x = (u - 0.5) * w, z = d + (0.5 - v) * 150 * (1 + k)
                let r = Noise.ridged(v3(x * 0.0068 + 11 + k * 5, 2 + k, z * 0.0068), octaves: 8)
                // Steep walls on both sides leave the sky open in the middle.
                let valley = 0.32 + 0.75 * smoothstep(0.05, 0.42, abs(u - 0.5 + 0.03 * k)) + 0.32 * exp(-pow((x - 40) / 46, 2))
                return v3(x, -8 + (66 + 80 * k) * r * valley * sin(min(1, v * 1.25) * .pi * 0.62), z)
            }
            m.add(b)
        }
    }

    private func shoreline(_ m: SceneModel) {
        var b = MeshBuilder(), r = FastRandom(seed: 31); b.material = .rock
        for (x, z, s) in [(Float(5.6), Float(5.6), Float(1.0)), (7.2, 5.0, 0.62), (4.3, 6.3, 0.42), (-8.8, 4.9, 0.8), (8.9, 3.2, 1.25), (6.1, 3.7, 0.34), (-1.2, 6.8, 0.26)] {
            b.tint = v3(0.24, 0.245, 0.26) * r.range(0.8, 1.15); b.rock(v3(x, max(0, Self.ground(x, z)) + s * 0.18, z), v3(s * 1.35, s * 0.78, s), seed: x * 3 + z, detail: 36)
        }
        for _ in 0..<44 {
            let a = r.range(0, 6.28), k = r.range(0.94, 1.05), x = -2 + cos(a) * 36 * k, z = -24 + sin(a) * 30.5 * k, s = r.range(0.35, 1.3)
            if z > 2 { continue }
            b.tint = v3(0.22, 0.225, 0.24); b.rock(v3(x, max(0, Self.ground(x, z)), z), v3(s * 1.3, s * 0.7, s), seed: r.unit() * 60, detail: 14)
        }
        m.add(b)
        // Pressure ridges where the ice has broken and refrozen.
        b = MeshBuilder(); b.material = .ice; b.tint = v3(0.6, 0.75, 0.85)
        for i in 0..<46 {
            let t = Float(i) / 46, x = mix(-24, 17, t), z = -13 + 5 * sin(t * 5) + r.signed() * 0.7
            b.with(Transform.place(v3(x, 0.02, z), yaw: r.range(0, 6)) * Transform.rotate(r.range(-0.7, 0.7), v3(1, 0, 0))) { $0.box(.zero, v3(r.range(0.5, 1.4), r.range(0.1, 0.2), r.range(0.4, 0.9))) }
        }
        m.add(b)
    }

    private func jetty(_ m: SceneModel) {
        var b = MeshBuilder(), r = FastRandom(seed: 5); b.material = .wood
        b.with(Transform.place(v3(-4.9, 0, 3.4), yaw: 0.42)) { b in
            for k in 0..<30 { b.tint = v3(0.3, 0.25, 0.2) * r.range(0.7, 1.1); b.box(v3(r.signed() * 0.03, 0.62, 2.2 - Float(k) * 0.235), v3(1.5, 0.06, 0.2)) }
            b.tint = v3(0.24, 0.19, 0.15)
            for x in [Float(-0.62), 0.62] { b.box(v3(x, 0.52, -1.2), v3(0.12, 0.14, 7)); for k in 0..<4 { let z = 1.6 - Float(k) * 2.05; b.tube(v3(x * 1.12, -0.3, z), v3(x * 1.12, k == 3 ? 1.35 : 0.9, z), 0.085, 0.08, sides: 11) } }
        }
        m.add(b)
        // Rowing boat, frozen in.
        b = MeshBuilder(); b.material = .wood; b.transform = Transform.place(v3(-1.7, 0.05, -1.2), yaw: 1.1)
        func hull(_ u: Float, _ v: Float, _ inset: Float) -> V3 {
            let a = (u - 0.5) * .pi, l = (v - 0.5) * 2, w = (0.62 - inset) * sqrt(max(0, 1 - pow(abs(l), 2.6)))
            return v3(sin(a) * w, 0.44 - cos(a) * (0.42 - inset) * (1 - 0.35 * l * l) + 0.16 * l * l, l * (1.75 - inset))
        }
        b.tint = v3(0.33, 0.1, 0.07); b.surface(18, 30, uv: V2(1.6, 3.5)) { u, v in hull(u, v, 0) }
        b.tint = v3(0.36, 0.28, 0.2); b.surface(18, 30, uv: V2(1.6, 3.5), flip: true) { u, v in hull(u, v, 0.035) }
        for z in [Float(-0.75), 0.1, 0.9] { b.box(v3(0, 0.36, z), v3(1.0, 0.045, 0.22)) }
        m.add(b)
        // Storm lantern at the head of the jetty.
        var g = MeshBuilder(); g.material = .metal; g.tint = v3(0.09, 0.09, 0.1); g.tube(v3(0, 0, 0), v3(0, -0.15, 0), 0.01, 0.01, sides: 5); g.lathe(v3(0, -0.3, 0), [V2(0.11, 0), V2(0.08, 0.08), V2(0.02, 0.16)], sides: 12); g.lathe(v3(0, -0.62, 0), [V2(0.1, 0), V2(0.1, 0.05)], sides: 12)
        g.material = .paper; g.light = 1; g.tint = v3(1, 0.62, 0.25); g.lathe(v3(0, -0.57, 0), [V2(0.05, 0), V2(0.08, 0.1), V2(0.05, 0.26)], sides: 12)
        let lamp = m.movingMesh(g); var p = MeshBuilder(); p.material = .wood; p.tint = v3(0.22, 0.17, 0.13)
        let c = Transform.place(v3(-4.9, 0, 3.4), yaw: 0.42) * SIMD4<Float>(0.7, 0, -4.5, 1)
        p.tube(v3(c.x, -0.2, c.z), v3(c.x, 2.0, c.z), 0.06, 0.05, sides: 10); p.beam(v3(c.x, 1.92, c.z), v3(c.x + 0.45, 1.92, c.z), 0.05, 0.05); m.add(p)
        m.lantern(mesh: lamp, pivot: v3(c.x + 0.4, 1.9, c.z), color: v3(1, 0.5, 0.18) * 1.2, radius: 6, name: "Storm lantern")
    }

    private func cabins(_ m: SceneModel) {
        for (i, c) in [(Float(15.6), Float(-19), Float(-0.5)), (23, -25, -0.7), (28.5, -31, -1.1), (-30, -31, 0.8)].enumerated() {
            let (x, z, yaw) = c, y = max(0.95, Self.ground(x, z)), id = m.object("Cabin", .lamp([1]), at: v3(x, y + 1, z), reach: 2), t = Transform.place(v3(x, y, z), yaw: yaw)
            var b = MeshBuilder(); b.transform = t; b.object = UInt32(id); b.material = .wood; b.tint = i % 2 == 0 ? v3(0.46, 0.07, 0.045) : v3(0.5, 0.33, 0.1)
            b.box(v3(0, 1.35, 0), v3(5, 2.7, 3.8))
            // Fishermen's cabins stand on posts above the ice.
            b.tint = v3(0.2, 0.15, 0.11); for px in [Float(-2.2), 0, 2.2] { for pz in [Float(-1.5), 1.5, 2.8] { b.tube(v3(px, -1.3, pz), v3(px, 0, pz), 0.1, 0.1, sides: 8) } }; b.box(v3(0, -0.04, 1.0), v3(5.4, 0.12, 4.4))
            for s in [Float(-1), 1] { let k = b.vertex(v3(s * 2.5, 2.7, 1.9), v3(s, 0, 0), V2(0, 0)); b.vertex(v3(s * 2.5, 2.7, -1.9), v3(s, 0, 0), V2(3.8, 0)); b.vertex(v3(s * 2.5, 4.4, 0), v3(s, 0, 0), V2(1.9, 1.7)); b.triangle(k, k + 1, k + 2) }
            b.material = .tile; b.tint = v3(0.12, 0.12, 0.13)
            for s in [Float(-1), 1] { b.surface(12, 10, uv: V2(5, 2.6), flip: s < 0) { u, v in v3((u - 0.5) * 5.7, mix(2.45, 4.5, v), s * 2.25 * (1 - v)) } }
            b.material = .stone; b.tint = v3(0.3, 0.3, 0.3); b.box(v3(1.3, 4.3, -0.5), v3(0.6, 1.5, 0.6))
            b.material = .plaster; b.tint = v3(0.8, 0.8, 0.78)
            for x in [Float(-1.4), 0.2, 1.6] { b.box(v3(x, 1.5, 1.91), v3(0.95, 1.2, 0.05)) }
            b.material = .paper; b.light = 1; b.tint = v3(1, 0.58, 0.22); for x in [Float(-1.4), 0.2, 1.6] { b.box(v3(x, 1.5, 1.95), v3(0.72, 0.96, 0.03)) }
            m.add(b)
            let q = t * SIMD4<Float>(0, 1.5, 3.4, 1), s = t * SIMD4<Float>(1.3, 5.2, -0.5, 1)
            m.light(v3(q.x, q.y, q.z), v3(1, 0.5, 0.2) * 3, radius: 11, object: id, light: 1, flicker: 0.2)
            m.smoke.append(SmokeSource(position: v3(s.x, s.y, s.z), object: id, rate: 2.2, size: 0.3))
        }
    }

    private func forest(_ m: SceneModel) {
        var r = FastRandom(seed: 77)
        let far = Prototypes.pine(seed: 81, height: 8, density: 0.75)
        var list: [(V3, yaw: Float, scale: Float)] = []
        while list.count < 330 {
            let a = r.range(0, 6.28), k = r.range(1.1, 1.75), x = -2 + cos(a) * 36 * k, z = -24 + sin(a) * 30.5 * k
            if z > -2 && abs(x) < 24 { continue }
            if [(Float(15.6), Float(-19)), (23, -25), (28.5, -31), (-30, -31)].contains(where: { simd_length(V2(x - $0.0, z - $0.1)) < 4.5 }) { continue }
            list.append((v3(x, Self.ground(x, z) - 0.15, z), r.range(0, 6), r.range(0.55, 1.25)))
        }
        m.plants(far, "Dark forest", stiffness: 1.6, height: 8, at: list, shared: true)
        m.plants(Prototypes.pine(seed: 82, height: 9, density: 1.3, bare: 0.1), "Shore pine", stiffness: 1, height: 9, at: [(v3(-10.5, Self.ground(-10.5, 3), 3), 0, 1), (v3(12.6, Self.ground(12.6, 2.4), 2.4), 2, 0.9)])
        m.plants(Prototypes.maple(seed: 14, height: 1.7, leaves: 0, color: .zero), "Dwarf birch", stiffness: 0.4, height: 1.7, at: [(v3(3.3, Self.ground(3.3, 7.4), 7.4), 0, 1), (v3(-7.3, Self.ground(-7.3, 6.6), 6.6), 2, 1.1), (v3(8.2, Self.ground(8.2, 6.2), 6.2), 4, 1.2)])
    }

    func update(_ e: EnvironmentEngine, dt: Float) {
        meteorTimer -= dt
        if meteorTimer < 0, e.lighting.stars > 0.3 { meteorTimer = e.rng.range(25, 80); launch(e, V2(e.rng.range(0.15, 0.85), e.rng.range(0.04, 0.25))) }
    }
    private func launch(_ e: EnvironmentEngine, _ uv: V2) { e.meteor = SIMD4(uv.x, uv.y, e.rng.chance(0.5) ? e.rng.range(0.25, 0.7) : .pi - e.rng.range(0.25, 0.7), 0) }
    func clicked(_ e: EnvironmentEngine, uv: V2, hit: SurfaceHit?) -> Bool {
        guard hit == nil else { return false }
        launch(e, uv); return true
    }
}
