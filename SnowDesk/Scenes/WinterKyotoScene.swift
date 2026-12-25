import Foundation
import simd

/// Lane of wooden houses leading over a stream to a torii and a small shrine.
final class WinterKyotoScene: WallpaperScene {
    static let id = "WinterKyoto"
    private var leafTimer: Float = 2
    init() {}

    /// Middle of the stream, which crosses the lane at an angle.
    static func streamZ(_ x: Float) -> Float { 2.9 + x * 0.16 + 0.35 * sin(x * 0.55) }
    static func ground(_ x: Float, _ z: Float) -> Float {
        var h = 0.07 * Noise.fbm(v3(x * 0.7, 0, z * 0.7), octaves: 4) + smoothstep(-13, -24, z) * 0.9
        h += smoothstep(9, 24, abs(x)) * 2.2 * smoothstep(-6, -26, z)
        let d = abs(z - streamZ(x))
        h -= 1.15 * smoothstep(2.35, 1.9, d) - 0.08 * smoothstep(0.5, 0, abs(d - 2.5))
        return h
    }

    func build(_ m: SceneModel) {
        m.waterLevel = -0.34
        m.shadowCenter = v3(0, 2, -5); m.shadowRadius = 23
        land(m); bridge(m); lane(m)
        // Rows of townhouses on both sides, each with its own proportions.
        house(m, v3(-6.6, 0, -2.6), yaw: .pi / 2 - 0.05, w: 5.2, d: 4.2, floors: 2, seed: 1)
        house(m, v3(-6.9, 0, -8.6), yaw: .pi / 2, w: 5.0, d: 4.2, floors: 2, seed: 2)
        house(m, v3(-7.1, 0.1, -14.4), yaw: .pi / 2 + 0.05, w: 5.4, d: 4.2, floors: 1, seed: 3)
        house(m, v3(6.5, 0, -4.2), yaw: -.pi / 2 + 0.04, w: 5.6, d: 4.2, floors: 1, seed: 4)
        house(m, v3(6.9, 0, -10.2), yaw: -.pi / 2, w: 5.2, d: 4.2, floors: 2, seed: 5)
        house(m, v3(7.2, 0.1, -16), yaw: -.pi / 2 - 0.05, w: 5, d: 4.2, floors: 2, seed: 6)
        torii(m, v3(0, 0.15, -11.5), 1)
        shrine(m, v3(0.1, 0.95, -20.5))
        garden(m)
        m.initialSnow = { p, mat in
            if mat == .stone && abs(p.x) < 1.7 && p.y < 1 { return 0.1 }
            return mat == .tile ? 0.7 : 0.6
        }
    }

    private func land(_ m: SceneModel) {
        var b = MeshBuilder(); b.material = .soil
        b.terrain(x: -30...30, z: -40...13, 280, 400, bias: 1.3, Self.ground)
        // Dressed stone banks.
        b.material = .stone; b.tint = v3(0.3, 0.3, 0.31)
        for s in [Float(-1), 1] {
            b.surface(150, 6, uv: V2(34, 1.2), flip: s > 0) { u, v in let x = mix(-17, 17, u); return v3(x, mix(-1.2, 0.06, v), Self.streamZ(x) + s * (2.05 + 0.1 * v + 0.05 * Noise.value(v3(x * 2.3, v * 3, s)))) }
        }
        m.add(b)
        var r = FastRandom(seed: 6)
        b = MeshBuilder(); b.material = .rock; b.tint = v3(0.27, 0.28, 0.29)
        for _ in 0..<30 { let x = r.signed() * 9, s = r.range(0.12, 0.36); if abs(x) < 1.2 { continue }; b.rock(v3(x, -0.4, Self.streamZ(x) + r.signed() * 1.6), v3(s * 1.25, s * 0.75, s), seed: r.unit() * 40, detail: 18) }
        m.add(b)
        b = MeshBuilder(); b.material = .water
        b.surface(40, 6, uv: V2(30, 3)) { u, v in let x = mix(-18, 18, u); return v3(x, -0.34, Self.streamZ(x) + (0.5 - v) * 4.4) }
        m.add(b)
        // Wooded hills.
        for (k, d) in [(Float(0), Float(-60)), (1, -130)] {
            b = MeshBuilder(); b.material = k == 0 ? .soil : .rock; b.tint = v3(0.32, 0.38, 0.36)
            b.surface(300, 60, uv: V2(80, 20)) { u, v in
                let x = (u - 0.5) * (190 + 260 * k), z = d + (0.5 - v) * 60
                return v3(x, -3 + (18 + 30 * k) * (0.55 + 0.9 * Noise.fbm(v3(x * 0.02 + k * 7, 0, z * 0.02), octaves: 6)) * sin(min(1, v * 1.3) * .pi * 0.6) * (1 + 0.35 * abs(u - 0.5)), z)
            }
            m.add(b)
        }
    }

    private func bridge(_ m: SceneModel) {
        let id = m.object("Bridge", .solid)
        var b = MeshBuilder(); b.object = UInt32(id); b.material = .wood
        let z0 = Self.streamZ(0)
        func arch(_ t: Float) -> V3 { v3(0, 0.1 + 0.62 * sin(t * .pi), z0 + (0.5 - t) * 6.2) }
        for k in 0..<34 {
            let p = arch((Float(k) + 0.5) / 34), q = arch((Float(k) + 1.4) / 34)
            b.tint = v3(0.36, 0.23, 0.14) * (0.8 + 0.1 * Float(k * 7 % 5))
            b.with(Transform.move(p) * Transform.rotate(atan2(q.y - p.y, p.z - q.z), v3(1, 0, 0))) { $0.box(.zero, v3(2.5, 0.07, 0.135)) }
        }
        b.tint = v3(0.5, 0.09, 0.045); b.material = .paint
        for x in [Float(-1.24), 1.24] {
            for k in 0..<12 { let a = arch(Float(k) / 12), c = arch(Float(k + 1) / 12); b.beam(a + v3(x, -0.12, 0), c + v3(x, -0.12, 0), 0.13, 0.2); b.tube(a + v3(x, 0.74, 0), c + v3(x, 0.74, 0), 0.055, 0.055, sides: 9); b.beam(a + v3(x, 0.4, 0), c + v3(x, 0.4, 0), 0.05, 0.06) }
            for k in 0...4 { let p = arch(Float(k) / 4); b.tube(p + v3(x, -0.1, 0), p + v3(x, 0.92, 0), 0.075, 0.07, sides: 12); b.material = .metal; b.tint = v3(0.09, 0.08, 0.06); b.lathe(p + v3(x, 0.92, 0), [V2(0.085, 0), V2(0.095, 0.05), V2(0.06, 0.12), V2(0.012, 0.19)], sides: 12); b.material = .paint; b.tint = v3(0.5, 0.09, 0.045) }
        }
        m.add(b)
    }

    private func lane(_ m: SceneModel) {
        var b = MeshBuilder(); b.material = .stone; b.tint = v3(0.34, 0.34, 0.36)
        for (z0, z1) in [(Float(12.5), Float(5.9)), (-0.1, -13.6)] {
            b.surface(20, 90, uv: V2(3, abs(z1 - z0))) { u, v in let z = mix(z0, z1, v), x = (u - 0.5) * 3; return v3(x, max(Self.ground(x, z), -0.02) + 0.045 + 0.02 * Noise.value(v3(x * 4, 0, z * 4)), z) }
        }
        for k in 0..<7 { b.box(v3(0.1, 0.1 + Float(k) * 0.135, -14 - Float(k) * 0.42), v3(3.6, 0.2, 0.5)) }
        m.add(b)
        // Stone lanterns by the bridge and the steps.
        for (x, z, s) in [(Float(-2.3), Float(-0.6), Float(1)), (2.35, -0.3, 1), (-2.5, -13.2, 1.1), (2.6, -13.2, 1.1), (2.9, 6.5, 0.95)] {
            let y = Self.ground(x, z), id = m.object("Stone lantern", .lamp([1]), at: v3(x, y + 1.2 * s, z), reach: 0.5)
            var c = MeshBuilder(); c.transform = Transform.place(v3(x, y, z), yaw: x, scale: s); c.object = UInt32(id); c.material = .rock; c.tint = v3(0.36, 0.36, 0.37)
            c.lathe(.zero, [V2(0.3, 0), V2(0.29, 0.13), V2(0.15, 0.2), V2(0.125, 0.4), V2(0.125, 0.78), V2(0.17, 0.84), V2(0.27, 0.92), V2(0.27, 1)], sides: 18)
            for a in 0..<4 { let g = Float(a) * .pi / 2 + .pi / 4; c.tube(v3(cos(g) * 0.18, 1, sin(g) * 0.18), v3(cos(g) * 0.18, 1.27, sin(g) * 0.18), 0.045, 0.045, sides: 6) }
            c.lathe(.zero, [V2(0.4, 1.27), V2(0.38, 1.33), V2(0.2, 1.46), V2(0.08, 1.54), V2(0.1, 1.62), V2(0.01, 1.72)], sides: 6)
            c.material = .paper; c.light = 1; c.tint = v3(1, 0.6, 0.22); c.box(v3(0, 1.13, 0), v3(0.22, 0.24, 0.22))
            m.add(c)
            m.light(v3(x, y + 1.15 * s, z + 0.35), v3(1, 0.5, 0.18) * 1.3, radius: 4, object: id, light: 1, flicker: 0.6)
        }
    }

    /// Hipped-gable tiled roof with the characteristic lifted eaves.
    static func roof(_ b: inout MeshBuilder, _ c: V3, w: Float, d: Float, rise: Float, curve: Float = 0.42, tint: V3 = v3(0.13, 0.135, 0.15)) {
        for s in [Float(-1), 1] {
            func at(_ u: Float, _ v: Float) -> V3 {
                let x = (u - 0.5) * w * (1 - 0.1 * v), sag = pow(v, 1 + curve * 1.4), corner = pow(abs(u - 0.5) * 2, 4) * (1 - v) * rise * 0.2
                return c + v3(x, rise * (0.32 * v + 0.68 * sag) + corner, s * d / 2 * (1 - v))
            }
            b.material = .tile; b.tint = tint
            b.surface(70, 26, uv: V2(w, d * 0.62), flip: s < 0, at)
            b.material = .wood; b.tint = v3(0.17, 0.11, 0.075)
            b.surface(30, 8, uv: V2(w, 2), flip: s > 0) { u, v in at(u, v) - v3(0, 0.1, 0) }
            for k in 0..<30 { b.tube(at(Float(k) / 30, 0) - v3(0, 0.04, 0), at(Float(k + 1) / 30, 0) - v3(0, 0.04, 0), 0.07, 0.07, sides: 7, caps: false) }
            for k in stride(from: Float(0.03), to: 1, by: 0.055) { b.beam(at(k, 0) - v3(0, 0.13, s * 0.05), at(k, 0.3) - v3(0, 0.13, 0), 0.05, 0.06) }
        }
        b.material = .tile; b.tint = tint * 0.8
        for k in 0..<3 { b.tube(c + v3(-w * 0.46, rise + 0.06 + Float(k) * 0.09, 0), c + v3(w * 0.46, rise + 0.06 + Float(k) * 0.09, 0), 0.12 - Float(k) * 0.02, 0.12 - Float(k) * 0.02, sides: 10) }
        for s in [Float(-1), 1] { b.box(c + v3(s * w * 0.46, rise + 0.2, 0), v3(0.12, 0.42, 0.3)) }
    }

    private func house(_ m: SceneModel, _ p: V3, yaw: Float, w: Float, d: Float, floors: Int, seed: Float) {
        let t = Transform.place(p, yaw: yaw), id = m.object("House", .lamp([1, 2, 3]), at: p + v3(0, 2, 0), reach: 3)
        var b = MeshBuilder(); b.transform = t; b.object = UInt32(id)
        func world(_ q: V3) -> V3 { let r = t * SIMD4(q, 1); return v3(r.x, r.y, r.z) }
        let dark = v3(0.17, 0.105, 0.065)
        b.material = .stone; b.tint = v3(0.3, 0.3, 0.31); b.box(v3(0, 0.12, 0), v3(w + 0.2, 0.34, d + 0.2))
        for f in 0..<floors {
            let y0 = 0.28 + Float(f) * 2.45, inset = Float(f) * 0.35, hh: Float = 2.35, ww = w - inset, front = d / 2 - inset
            b.material = .plaster; b.tint = v3(0.6, 0.53, 0.42); b.box(v3(0, y0 + hh / 2, 0), v3(ww - 0.1, hh, front * 2 - 0.1))
            b.material = .wood; b.tint = dark
            for x in [-ww / 2, -ww / 6, ww / 6, ww / 2] { b.box(v3(x, y0 + hh / 2, front), v3(0.15, hh, 0.15)) }
            for z in [-front, 0, front] { for s in [Float(-1), 1] { b.box(v3(s * ww / 2, y0 + hh / 2, z), v3(0.14, hh, 0.14)) } }
            for y in [y0 + 0.06, y0 + 1.86, y0 + hh - 0.05] { b.box(v3(0, y, front), v3(ww, 0.13, 0.17)); for s in [Float(-1), 1] { b.box(v3(s * ww / 2, y, 0), v3(0.12, 0.12, front * 2)) } }
            for k in 0..<3 {
                let x = (Float(k) - 1) * ww / 3, bay = ww / 3 - 0.16, lamp = UInt32(1 + (k + f + Int(seed)) % 3)
                b.material = .paper; b.light = lamp; b.tint = v3(1, 0.62, 0.3) * (0.8 + 0.2 * sin(seed * 3 + Float(k)))
                let top = y0 + 1.8, low = y0 + (k == 1 || f > 0 ? 0.14 : 0.75)
                b.quad(v3(x - bay / 2, low, front + 0.03), v3(x + bay / 2, low, front + 0.03), v3(x + bay / 2, top, front + 0.03), v3(x - bay / 2, top, front + 0.03), uv: 0.4)
                b.light = 0; b.material = .wood; b.tint = dark * 0.9
                if low > y0 + 0.3 { for j in 0..<9 { b.box(v3(x - bay / 2 + bay * (Float(j) + 0.5) / 9, y0 + 0.42, front + 0.05), v3(bay / 9 - 0.012, 0.66, 0.05)) } }
                if (k + Int(seed) + f) % 2 == 0 { for j in 0...13 { b.box(v3(x - bay / 2 + bay * Float(j) / 13, (low + top) / 2, front + 0.1), v3(0.032, top - low, 0.05)) } }
                else { for j in 0...4 { b.box(v3(x - bay / 2 + bay * Float(j) / 4, (low + top) / 2, front + 0.06), v3(0.026, top - low, 0.03)) }; for j in 0...4 { b.box(v3(x, mix(low, top, Float(j) / 4), front + 0.06), v3(bay, 0.024, 0.03)) } }
                // Transom above the door lintel.
                b.material = .paper; b.light = lamp; b.tint = v3(0.7, 0.4, 0.17); b.quad(v3(x - bay / 2, y0 + 1.95, front + 0.02), v3(x + bay / 2, y0 + 1.95, front + 0.02), v3(x + bay / 2, y0 + 2.24, front + 0.02), v3(x - bay / 2, y0 + 2.24, front + 0.02))
                b.light = 0; b.material = .wood; b.tint = dark; for j in 0...7 { b.box(v3(x - bay / 2 + bay * Float(j) / 7, y0 + 2.1, front + 0.05), v3(0.02, 0.3, 0.03)) }
                m.light(world(v3(x, y0 + 1.1, front + 0.9)), v3(1, 0.5, 0.2) * 0.9, radius: 4.2, object: id, light: Int(lamp), flicker: 0.12)
            }
            if f == 0 {
                // Skirt roof between the floors.
                if floors > 1 {
                    b.material = .tile; b.tint = v3(0.13, 0.135, 0.15)
                    b.surface(60, 10, uv: V2(w + 0.8, 1.2)) { u, v in v3((u - 0.5) * (w + 0.8), 2.52 + 0.48 * pow(v, 1.3) + 0.12 * pow(abs(u - 0.5) * 2, 5) * (1 - v), d / 2 + 0.95 - v * 1.25) }
                    b.material = .wood; b.tint = dark; b.surface(20, 3, uv: V2(w, 1), flip: true) { u, v in v3((u - 0.5) * (w + 0.8), 2.43 + 0.48 * pow(v, 1.3), d / 2 + 0.95 - v * 1.25) }
                }
            }
        }
        let top = 0.28 + Float(floors) * 2.45 - 0.1
        Self.roof(&b, v3(0, top, 0), w: w + 1.1, d: d + (floors > 1 ? 1.2 : 2.1), rise: 1.55)
        for s in [Float(-1), 1] { b.material = .plaster; b.tint = v3(0.6, 0.53, 0.42); let i = b.vertex(v3(s * w * 0.46, top + 0.1, d * 0.42), v3(s, 0, 0), V2(0, 0)); b.vertex(v3(s * w * 0.46, top + 0.1, -d * 0.42), v3(s, 0, 0), V2(d, 0)); b.vertex(v3(s * w * 0.46, top + 1.4, 0), v3(s, 0, 0), V2(d / 2, 1.5)); b.triangle(i, i + 1, i + 2) }
        m.add(b)
        // Paper lanterns under the eaves.
        let red = lanternMesh(m, red: Int(seed) % 2 == 0)
        for x in Int(seed) % 3 == 0 ? [Float(-1.6), 1.6] : [Float(-1.7)] { m.lantern(mesh: red, pivot: world(v3(x, 2.4, d / 2 + 0.72)), scale: 1.05, color: (Int(seed) % 2 == 0 ? v3(1, 0.28, 0.1) : v3(1, 0.55, 0.22)) * 1.5, radius: 4.5, name: "Paper lantern") }
    }

    private var meshes: [Bool: Int] = [:]
    private func lanternMesh(_ m: SceneModel, red: Bool) -> Int { if let i = meshes[red] { return i }; let i = m.movingMesh(Prototypes.lantern(red: red)); meshes[red] = i; return i }

    private func torii(_ m: SceneModel, _ p: V3, _ s: Float) {
        var b = MeshBuilder(); b.transform = Transform.place(p, scale: s); b.material = .paint; b.tint = v3(0.62, 0.075, 0.03)
        for x in [Float(-1.95), 1.95] {
            b.tube(v3(x, 0, 0), v3(x * 0.94, 4.1, 0), 0.2, 0.17, sides: 20)
            b.material = .rock; b.tint = v3(0.09, 0.09, 0.1); b.tube(v3(x, -0.3, 0), v3(x, 0.42, 0), 0.25, 0.24, sides: 20); b.material = .paint; b.tint = v3(0.62, 0.075, 0.03)
        }
        b.beam(v3(-2.45, 3.15, 0), v3(2.45, 3.15, 0), 0.16, 0.3); b.box(v3(0, 3.62, 0), v3(0.3, 0.7, 0.14))
        func top(_ u: Float) -> V3 { v3((u - 0.5) * 6, 4.12 + 0.34 * pow(abs(u - 0.5) * 2, 2.4), 0) }
        for k in 0..<20 { b.tint = v3(0.62, 0.075, 0.03); b.beam(top(Float(k) / 20), top(Float(k + 1) / 20), 0.32, 0.26); b.tint = v3(0.05, 0.05, 0.055); b.beam(top(Float(k) / 20) + v3(0, 0.21, 0), top(Float(k + 1) / 20) + v3(0, 0.21, 0), 0.46, 0.13) }
        // Sacred rope with paper streamers.
        b.material = .bark; b.tint = v3(1.9, 1.6, 0.95)
        func rope(_ u: Float) -> V3 { v3((u - 0.5) * 3.5, 2.98 - 0.32 * sin(u * .pi), 0.12) }
        for k in 0..<16 { b.tube(rope(Float(k) / 16), rope(Float(k + 1) / 16), 0.055, 0.055, sides: 8) }
        b.material = .plaster; b.tint = v3(0.85, 0.85, 0.85)
        for k in [Float(0.2), 0.4, 0.6, 0.8] { let q = rope(k); for j in 0..<3 { b.box(q + v3(Float(j % 2) * 0.05, -0.12 - Float(j) * 0.12, 0), v3(0.09, 0.12, 0.012)) } }
        m.add(b)
    }

    private func shrine(_ m: SceneModel, _ p: V3) {
        let id = m.object("Shrine", .lamp([1]), at: p + v3(0, 2, 0), reach: 3)
        var b = MeshBuilder(); b.transform = Transform.move(p); b.object = UInt32(id)
        b.material = .stone; b.tint = v3(0.34, 0.34, 0.35); b.box(v3(0, 0, 0), v3(6.4, 0.6, 4.6))
        b.material = .wood; b.tint = v3(0.4, 0.13, 0.07); b.box(v3(0, 0.5, 0), v3(5.4, 0.42, 3.9))
        for x in [Float(-2.4), -0.95, 0.95, 2.4] { b.tube(v3(x, 0.6, 1.75), v3(x, 3.2, 1.75), 0.14, 0.13, sides: 14) }
        b.box(v3(0, 3.1, 1.75), v3(5.3, 0.24, 0.2)); b.box(v3(0, 2.75, 1.75), v3(5.1, 0.12, 0.12))
        b.material = .plaster; b.tint = v3(0.62, 0.56, 0.46); b.box(v3(0, 1.95, -0.6), v3(4.8, 2.5, 2.6))
        b.material = .paper; b.light = 1; b.tint = v3(1, 0.6, 0.27); b.quad(v3(-1.5, 0.75, 0.72), v3(1.5, 0.75, 0.72), v3(1.5, 2.75, 0.72), v3(-1.5, 2.75, 0.72)); b.light = 0
        b.material = .wood; b.tint = v3(0.2, 0.08, 0.05); for k in 0...16 { b.box(v3(-1.5 + 3 * Float(k) / 16, 1.75, 0.76), v3(0.045, 2, 0.05)) }; for y in [Float(0.8), 1.4, 2.1, 2.72] { b.box(v3(0, y, 0.77), v3(3.1, 0.06, 0.06)) }
        Self.roof(&b, v3(0, 3.2, 0.1), w: 7.8, d: 6.2, rise: 2.5, curve: 0.7, tint: v3(0.15, 0.2, 0.185))
        m.add(b)
        m.light(p + v3(0, 1.7, 2.2), v3(1, 0.5, 0.2) * 2.6, radius: 8, object: id, light: 1, flicker: 0.3)
        let mesh = lanternMesh(m, red: true)
        for x in [Float(-1.7), 1.7] { m.lantern(mesh: mesh, pivot: p + v3(x, 3, 2), scale: 1.5, color: v3(1, 0.3, 0.12) * 2, radius: 6, name: "Shrine lantern") }
    }

    private func garden(_ m: SceneModel) {
        var r = FastRandom(seed: 15)
        for k in 0..<3 {
            let spots = [[V2(-4.3, 6.6), V2(-3.7, -12.9)], [V2(-5.3, 5.9), V2(9.8, -0.6)], [V2(-7.6, 5.4), V2(-10.5, -19)]][k]
            m.plants(Prototypes.bamboo(seed: UInt64(50 + k), height: 6.6), "Bamboo", stiffness: 0.35, height: 6.6, at: spots.map { (v3($0.x, Self.ground($0.x, $0.y), $0.y), r.range(0, 6), r.range(0.85, 1.1)) })
        }
        m.plants(Prototypes.pine(seed: 62, height: 7, density: 1.2, bare: 0.2), "Pine", stiffness: 1, height: 7, at: [(v3(8.6, Self.ground(8.6, 2.2) + 0.1, -0.4), 1, 1), (v3(-3.8, 0.7, -19.5), 2, 1.25), (v3(4.6, 0.8, -21), 3, 1.35)])
        m.plants(Prototypes.maple(seed: 9, height: 5.4, leaves: 620, color: v3(0.62, 0.055, 0.02)), "Maple", stiffness: 0.6, height: 5.4, at: [(v3(4.7, 0, 5.7), 0.6, 1.05), (v3(-3.7, 0.4, -15.6), 2, 0.95)])
        let far = Prototypes.pine(seed: 63, height: 9, density: 0.8)
        var list: [(V3, yaw: Float, scale: Float)] = []
        for _ in 0..<190 { let z = r.range(-58, -27), x = r.signed() * (12 - z * 0.7); list.append((v3(x, 0.4 + (-z - 26) * 0.17 + abs(x) * 0.05, z), r.range(0, 6), r.range(0.7, 1.25))) }
        m.plants(far, "Hillside forest", stiffness: 1.6, height: 9, at: list, shared: true)
    }

    func update(_ e: EnvironmentEngine, dt: Float) {
        leafTimer -= dt * (1 + abs(e.wind.velocity) * 0.5)
        if leafTimer < 0 {
            leafTimer = e.rng.range(1.6, 5)
            e.particles.leaf(at: v3(4.4 + e.rng.signed() * 1.6, e.rng.range(3, 5), 5.6 + e.rng.signed()), color: v3(0.72, 0.09, 0.03) * e.rng.range(0.7, 1.3), groundY: 0.1)
        }
        // The stream itself never quite rests.
        if e.rng.chance(dt * 2.5) { let x = e.rng.signed() * 7, p = e.project(v3(x, -0.34, Self.streamZ(x) + e.rng.signed() * 0.8)); e.water.disturb(p.uv, strength: 0.08, radius: 1) }
    }
}
