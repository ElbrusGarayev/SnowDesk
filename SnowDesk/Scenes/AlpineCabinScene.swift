import Foundation
import simd

/// Log cabin above a valley, with a fire inside.
final class AlpineCabinScene: WallpaperScene {
    static let id = "AlpineCabin"
    private var birds: [Int] = [], birdTime: Float = 24, chimney = 0
    init() {}

    static func pathX(_ z: Float) -> Float { 0.9 * sin(z * 0.32 + 0.4) + 1.1 - max(0, z) * 0.13 }
    static func ground(_ x: Float, _ z: Float) -> Float {
        let far = smoothstep(-14, -60, z)
        var h = 0.34 * Noise.fbm(v3(x * 0.16, 0, z * 0.16), octaves: 5) + 0.05 * Noise.fbm(v3(x * 1.1, 3, z * 1.1), octaves: 3)
        h += smoothstep(5, 14, abs(x)) * 1.3 - max(0, z - 8) * 0.03 - far * 9 + 0.35 * smoothstep(6, -4, z)
        // Level terrace for the house, trodden path in front of it.
        let house = smoothstep(7.5, 4.6, simd_length(V2(x - 3.4, (z + 6.6) * 1.05)))
        h = mix(h, 0.32, house)
        let path = smoothstep(1.15, 0.5, abs(x - pathX(z))) * smoothstep(-4.5, -2.5, z)
        return h - 0.11 * path
    }

    func build(_ m: SceneModel) {
        terrain(m)
        cabin(m)
        details(m)
        trees(m)
        let bird = m.movingMesh(Prototypes.bird())
        birds = (0..<5).map { _ in m.mover(Mover(mesh: bird, visible: false)) }
        m.shadowCenter = v3(0, 3, -4); m.shadowRadius = 24
        m.initialSnow = { p, mat in
            let path = smoothstep(1.2, 0.5, abs(p.x - Self.pathX(p.z))) * smoothstep(-4.5, -3, p.z)
            return mat == .stone && p.y < 1.5 ? 0.12 : 0.72 - 0.5 * path
        }
    }

    private func terrain(_ m: SceneModel) {
        var b = MeshBuilder()
        b.material = .soil
        b.terrain(x: -34...34, z: -46...14, 300, 340, bias: 1.35, Self.ground)
        m.add(b)
        b = MeshBuilder(); b.material = .stone; b.tint = v3(0.3, 0.29, 0.28)
        b.surface(12, 130, uv: V2(1.5, 18)) { u, v in
            let z = mix(13, -2.6, v), x = Self.pathX(z) + (u - 0.5) * 1.35
            return v3(x, Self.ground(x, z) + 0.035 + 0.02 * Noise.value(v3(x * 5, 0, z * 5)), z)
        }
        m.add(b)
        // Two mountain chains behind the valley.
        for (k, d) in [(Float(0), Float(-150)), (1, -330)] {
            b = MeshBuilder(); b.material = .rock; b.tint = v3(0.2, 0.21, 0.24)
            let w: Float = 420 + 420 * k, top: Float = 62 + 92 * k
            b.surface(420, 130, uv: V2(80, 40)) { u, v in
                let x = (u - 0.5) * w, z = d + (0.5 - v) * 130 * (1 + k * 0.6)
                let ridge = Noise.ridged(v3(x * 0.0085 + 4 + k * 9, k * 3, z * 0.0085), octaves: 8), peak = exp(-pow((x - (k == 0 ? -72 : 60)) / (92 + 70 * k), 2)) * 0.75 + 0.42
                return v3(x, -18 + top * ridge * peak * sin(min(1, v * 1.25) * .pi * 0.62), z)
            }
            m.add(b)
        }
        // Forest carpet on the slopes between valley and rock.
        let far = Prototypes.pine(seed: 71, height: 9, density: 0.8)
        var r = FastRandom(seed: 41), list: [(V3, yaw: Float, scale: Float)] = []
        for _ in 0..<330 {
            let z = r.range(-110, -26), x = r.signed() * (22 + abs(z) * 0.72)
            if abs(x - 2) < 7, z > -40 { continue }
            list.append((v3(x, -2.5 + min(0, (z + 26) * 0.09) + Noise.fbm(v3(x * 0.03, 0, z * 0.03)) * 5, z), r.range(0, 6), r.range(0.8, 1.5)))
        }
        m.plants(far, "Distant forest", stiffness: 1.6, height: 9, at: list, shared: true)
    }

    private func cabin(_ m: SceneModel) {
        let w: Float = 6.4, d: Float = 5, wall: Float = 2.5, ridge: Float = 5.0
        let t = Transform.place(v3(3.6, 0.34, -6.6), yaw: 0.34)
        func world(_ p: V3) -> V3 { let q = t * SIMD4(p, 1); return v3(q.x, q.y, q.z) }
        var b = MeshBuilder(); b.transform = t
        b.material = .stone; b.tint = v3(0.32, 0.31, 0.3)
        b.box(v3(0, 0, 0), v3(w + 0.3, 0.7, d + 0.3))
        b.material = .wood
        // Round logs, crossing at the corners.
        let n = 9, dia = (wall - 0.3) / Float(n)
        var r = FastRandom(seed: 3)
        for i in 0..<n {
            let y = 0.35 + dia * (Float(i) + 0.5)
            b.tint = v3(0.42, 0.25, 0.135) * r.range(0.8, 1.15)
            for z in [d / 2, -d / 2] { b.tube(v3(-w / 2 - 0.28, y, z), v3(w / 2 + 0.28, y, z), dia * 0.56, dia * 0.54, sides: 12) }
            b.tint = v3(0.42, 0.25, 0.135) * r.range(0.8, 1.15)
            for x in [w / 2, -w / 2] { b.tube(v3(x, y + dia * 0.4, -d / 2 - 0.28), v3(x, y + dia * 0.4, d / 2 + 0.28), dia * 0.54, dia * 0.56, sides: 12) }
        }
        // Boarded gables.
        b.tint = v3(0.36, 0.21, 0.11)
        for s in [Float(-1), 1] {
            for k in 0..<20 {
                let z = (Float(k) + 0.5) / 20 * d - d / 2, top = max(wall + 0.25, wall + (ridge - wall) * (1 - abs(z) / (d / 2)) - 0.04)
                b.box(v3(s * (w / 2), (wall + 0.2 + top) / 2, z), v3(0.09 + 0.02 * Float(k % 2), top - wall - 0.2, d / 20 - 0.012))
            }
        }
        // Roof: boards, rafters and fascia.
        let over: Float = 0.85, half = d / 2 + over, slope = (ridge - wall) / (d / 2), eave = ridge - slope * half
        for s in [Float(-1), 1] {
            b.tint = v3(0.2, 0.145, 0.11); b.material = .tile
            b.surface(60, 40, uv: V2(w + 1.6, 4.4), flip: s < 0) { u, v in v3((u - 0.5) * (w + 1.7), mix(eave, ridge, v) + 0.14, s * half * (1 - v)) }
            b.material = .wood; b.tint = v3(0.3, 0.18, 0.1)
            b.surface(4, 4, uv: V2(w, 4), flip: s > 0) { u, v in v3((u - 0.5) * (w + 1.7), mix(eave, ridge, v) + 0.02, s * half * (1 - v)) }
            for x in stride(from: -w / 2 - 0.7, through: w / 2 + 0.7, by: 0.72) { b.beam(v3(x, eave - 0.05, s * half), v3(x, ridge - 0.08, 0), 0.11, 0.15) }
            b.beam(v3(-w / 2 - 0.86, eave + 0.05, s * half), v3(w / 2 + 0.86, eave + 0.05, s * half), 0.05, 0.2)
            for x in [-w / 2 - 0.86, w / 2 + 0.86] { b.beam(v3(x, eave + 0.02, s * half), v3(x, ridge + 0.02, 0), 0.22, 0.06) }
        }
        b.tube(v3(-w / 2 - 0.86, ridge + 0.13, 0), v3(w / 2 + 0.86, ridge + 0.13, 0), 0.08, 0.08, sides: 10)
        m.add(b)

        // Windows and door: glowing panes, frames, sills, shutters.
        func window(_ name: String, _ c: V3, _ ww: Float, _ hh: Float, side: Bool, shutters: Bool = true) {
            let id = m.object(name, .lamp([1]), at: world(c), reach: ww)
            var g = MeshBuilder(); g.transform = t * Transform.move(c) * Transform.rotate(side ? -.pi / 2 : 0, v3(0, 1, 0)); g.object = UInt32(id)
            g.material = .paper; g.light = 1; g.tint = v3(1, 0.56, 0.2); g.quad(v3(-ww / 2, -hh / 2, 0.13), v3(ww / 2, -hh / 2, 0.13), v3(ww / 2, hh / 2, 0.13), v3(-ww / 2, hh / 2, 0.13), uv: 0.3)
            // Curtains and a table lamp inside.
            g.tint = v3(0.62, 0.17, 0.07)
            for s in [Float(-1), 1] { g.surface(10, 4, uv: V2(1, 1)) { u, v in v3(s * (ww / 2 - u * ww * (0.2 + 0.1 * (1 - v))), (v - 0.5) * hh, 0.15 + 0.012 * sin(u * 25)) } }
            g.light = 0; g.material = .wood; g.tint = v3(0.24, 0.14, 0.08)
            for y in [-hh / 2, hh / 2] { g.box(v3(0, y, 0.17), v3(ww + 0.18, 0.1, 0.14)) }
            for x in [-ww / 2, ww / 2] { g.box(v3(x, 0, 0.17), v3(0.1, hh + 0.1, 0.14)) }
            g.box(v3(0, 0, 0.18), v3(0.045, hh, 0.05)); g.box(v3(0, hh * 0.12, 0.18), v3(ww, 0.04, 0.05))
            g.box(v3(0, -hh / 2 - 0.09, 0.27), v3(ww + 0.34, 0.06, 0.26))
            if shutters { g.tint = v3(0.16, 0.24, 0.17); for s in [Float(-1), 1] { for k in 0..<4 { g.box(v3(s * (ww / 2 + 0.13 + Float(k) * ww * 0.12), 0, 0.15), v3(ww * 0.115, hh + 0.06, 0.05)) }; for y in [-hh * 0.3, hh * 0.3] { g.box(v3(s * (ww / 2 + 0.13 + ww * 0.18), y, 0.185), v3(ww * 0.46, 0.08, 0.03)) } } }
            m.add(g)
            let out = side ? v3(1, 0, 0) : v3(0, 0, 1)
            m.light(world(c + out * 0.75 + v3(0, -0.1, 0)), v3(1, 0.47, 0.15) * 1.9, radius: 5.5, object: id, light: 1, flicker: 0.4)
        }
        window("Window", v3(-1.9, 1.62, d / 2), 1.15, 1.1, side: false)
        window("Window", v3(2.0, 1.62, d / 2), 1.15, 1.1, side: false)
        window("Gable window", v3(-w / 2 + 0, 3.45, 0), 0.8, 0.75, side: false, shutters: false)
        window("Side window", v3(w / 2, 1.62, 0.2), 1.1, 1.05, side: true)
        var g = MeshBuilder(); g.transform = t; g.material = .wood; g.tint = v3(0.3, 0.155, 0.07)
        for k in 0..<6 { g.box(v3(-0.26 + Float(k) * 0.165, 1.35, d / 2 + 0.16), v3(0.158, 2, 0.08)) }
        g.tint = v3(0.2, 0.12, 0.07)
        g.box(v3(0.15, 2.42, d / 2 + 0.17), v3(1.25, 0.14, 0.18)); for x in [Float(-0.43), 0.73] { g.box(v3(x, 1.38, d / 2 + 0.17), v3(0.13, 2.05, 0.18)) }
        // Porch deck, posts, rail and steps.
        for k in 0..<9 { g.tint = v3(0.3, 0.2, 0.13) * (0.85 + 0.05 * Float(k % 4)); g.box(v3(0, 0.33, d / 2 + 0.32 + Float(k) * 0.17), v3(w + 0.2, 0.07, 0.16)) }
        g.tint = v3(0.33, 0.2, 0.115)
        for x in [-w / 2, -1.05, 1.25, w / 2] { g.tube(v3(x, 0.3, d / 2 + 1.72), v3(x, 2.35, d / 2 + 1.72), 0.085, 0.075, sides: 12) }
        for (a, c) in [(-w / 2, Float(-1.05)), (Float(1.25), w / 2)] {
            for y in [Float(0.72), 1.18] { g.tube(v3(a, y, d / 2 + 1.72), v3(c, y, d / 2 + 1.72), 0.045, 0.045, sides: 8) }
            for k in 1..<8 { let x = mix(a, c, Float(k) / 8); g.tube(v3(x, 0.72, d / 2 + 1.72), v3(x, 1.18, d / 2 + 1.72), 0.024, 0.024, sides: 6) }
        }
        g.beam(v3(-w / 2 - 0.4, 2.36, d / 2 + 1.72), v3(w / 2 + 0.4, 2.36, d / 2 + 1.72), 0.14, 0.14)
        for k in 0..<2 { g.box(v3(0.1, 0.2 - Float(k) * 0.16, d / 2 + 1.98 + Float(k) * 0.3), v3(1.7, 0.08, 0.32)) }
        g.material = .tile; g.tint = v3(0.2, 0.145, 0.11)
        g.surface(50, 14, uv: V2(7, 1.4)) { u, v in v3((u - 0.5) * (w + 1.2), mix(2.42, 2.86, v), mix(d / 2 + 2.15, d / 2 + 0.6, v)) }
        m.add(g)

        chimney = m.object("Chimney", .chimney, at: world(v3(-1.6, 5.4, -0.7)), reach: 1)
        var c = MeshBuilder(); c.transform = t; c.object = UInt32(chimney); c.material = .stone; c.tint = v3(0.36, 0.34, 0.32)
        c.box(v3(-1.6, 4.5, -0.75), v3(0.92, 2.7, 0.92)); c.box(v3(-1.6, 5.85, -0.75), v3(1.1, 0.16, 1.1))
        c.tint = v3(0.03, 0.03, 0.03); c.box(v3(-1.6, 5.94, -0.75), v3(0.55, 0.06, 0.55))
        m.add(c)
        m.smoke.append(SmokeSource(position: world(v3(-1.6, 6.05, -0.75)), object: chimney, rate: 8, size: 0.26))
        m.warm.append(WarmSpot(position: world(v3(-1.6, 5.2, -0.4)), radius: 1.35, power: 9, object: chimney))
        m.warm.append(WarmSpot(position: world(v3(-1.6, 6, -0.75)), radius: 0.9, power: 16, object: chimney))
    }

    private func details(_ m: SceneModel) {
        var b = MeshBuilder(); b.material = .wood
        var r = FastRandom(seed: 12)
        // Split-rail fence on both sides of the path.
        for s in [Float(-1), 1] {
            var last: V3?
            for k in 0..<9 {
                let z = 9.6 - Float(k) * 1.75, x = Self.pathX(z) + s * (1.75 + 0.1 * r.signed()) - (s < 0 ? 0.5 : 0)
                if s > 0, z < 1.5 { break }
                let y = Self.ground(x, z), p = v3(x, y, z), lean = v3(r.signed() * 0.05, 0, r.signed() * 0.05)
                b.tint = v3(0.3, 0.235, 0.18) * r.range(0.8, 1.15)
                b.tube(p - v3(0, 0.3, 0), p + v3(0, 1.08, 0) + lean, 0.07, 0.058, sides: 9)
                if let l = last { for h in [Float(0.42), 0.84] { b.tint = v3(0.31, 0.24, 0.18) * r.range(0.75, 1.15); b.tube(l + v3(0, h + r.signed() * 0.05, 0.05), p + v3(0, h + r.signed() * 0.05, 0.05), 0.046, 0.04, sides: 7) } }
                last = p
            }
        }
        // Firewood under the eaves, a bench, a sled.
        let t = Transform.place(v3(3.6, 0.34, -6.6), yaw: 0.34); b.transform = t
        for row in 0..<7 { for k in 0..<(15 - row % 2) {
            let z = 0.75 + Float(k) * 0.12 + Float(row % 2) * 0.06 - 2.6, y = 0.42 + Float(row) * 0.106
            b.material = .wood; b.tint = v3(0.5, 0.35, 0.2) * r.range(0.65, 1.2); b.tube(v3(3.35, y, z), v3(3.78 + r.signed() * 0.03, y, z), 0.056, 0.056, sides: 7)
        } }
        b.tint = v3(0.34, 0.21, 0.12)
        b.box(v3(2.2, 0.82, 2.98), v3(1.5, 0.06, 0.42)); b.box(v3(2.2, 1.15, 2.79), v3(1.5, 0.3, 0.05)); for x in [Float(1.55), 2.85] { b.box(v3(x, 0.58, 2.98), v3(0.07, 0.46, 0.38)) }
        b.transform = matrix_identity_float4x4
        b.material = .rock; b.tint = v3(0.3, 0.3, 0.31)
        for (x, z, s) in [(Float(-4.6), Float(6.6), Float(0.62)), (-5.6, 7.4, 0.4), (4.9, 5.6, 0.55), (5.8, 4.9, 0.32), (-7.5, 1, 0.9), (3.2, 8.6, 0.3)] {
            b.rock(v3(x, Self.ground(x, z) + s * 0.2, z), v3(s * 1.2, s * 0.8, s), seed: x + z, detail: 34)
        }
        m.add(b)
        // Lamp posts along the path, with swinging lanterns.
        var mesh = MeshBuilder(); mesh.material = .metal; mesh.tint = v3(0.06, 0.055, 0.05)
        mesh.tube(v3(0, 0, 0), v3(0, -0.18, 0), 0.012, 0.012, sides: 5); mesh.lathe(v3(0, -0.36, 0), [V2(0.15, 0), V2(0.1, 0.1), V2(0.02, 0.18)], sides: 4)
        mesh.box(v3(0, -0.72, 0), v3(0.2, 0.03, 0.2)); for x in [Float(-1), 1] { for z in [Float(-1), 1] { mesh.tube(v3(x * 0.09, -0.36, z * 0.09), v3(x * 0.09, -0.72, z * 0.09), 0.01, 0.01, sides: 5) } }
        mesh.material = .paper; mesh.light = 1; mesh.tint = v3(1, 0.62, 0.24); mesh.box(v3(0, -0.54, 0), v3(0.15, 0.32, 0.15))
        let lamp = m.movingMesh(mesh)
        var p = MeshBuilder(); p.material = .wood; p.tint = v3(0.26, 0.18, 0.12)
        for (z, s) in [(Float(6.2), Float(-1)), (2.4, 1), (-1.4, -1)] {
            let x = Self.pathX(z) + s * 1.35, y = Self.ground(x, z)
            p.tube(v3(x, y - 0.2, z), v3(x, y + 2.05, z), 0.065, 0.055, sides: 10); p.beam(v3(x, y + 1.95, z), v3(x - s * 0.5, y + 1.95, z), 0.06, 0.06); p.beam(v3(x, y + 1.6, z), v3(x - s * 0.32, y + 1.93, z), 0.04, 0.04)
            m.lantern(mesh: lamp, pivot: v3(x - s * 0.43, y + 1.92, z), color: v3(1, 0.5, 0.17) * 1.7, radius: 6)
        }
        m.add(p)
    }

    private func trees(_ m: SceneModel) {
        var r = FastRandom(seed: 8)
        for k in 0..<4 {
            let h: Float = 9 + Float(k) * 1.4
            var list: [(V3, yaw: Float, scale: Float)] = []
            let spots: [[V2]] = [[V2(-7.4, -3), V2(9.6, -9.5), V2(-13, -14), V2(13.5, -4)], [V2(-10.4, -7.5), V2(8.6, -14), V2(-4.6, -15), V2(17, -11)],
                                 [V2(-6, -10.6), V2(11.8, -15.5), V2(-16.5, -7), V2(0.6, -17)], [V2(-10.8, 1), V2(12.2, -8), V2(-9, -18), V2(5, -19)]]
            for s in spots[k] { list.append((v3(s.x, Self.ground(s.x, s.y) - 0.1, s.y), r.range(0, 6), r.range(0.75, 1.15))) }
            m.plants(Prototypes.pine(seed: UInt64(20 + k), height: h, density: 1.05), "Pine", stiffness: 1.1, height: h, at: list)
        }
        // Framing trees close to the camera.
        m.plants(Prototypes.pine(seed: 91, height: 8.5, density: 1.5, bare: 0.12), "Foreground pine", stiffness: 0.8, height: 8.5, at: [(v3(-7.3, Self.ground(-7.3, 5.6), 5.6), 1, 1)])
        m.plants(Prototypes.pine(seed: 92, height: 2.4, density: 2.2, bare: 0.03), "Young pine", stiffness: 0.5, height: 2.4,
                 at: [(v3(5.7, Self.ground(5.7, 3.4) - 0.05, 3.4), 0, 1), (v3(-3.9, Self.ground(-3.9, -1.8), -1.8), 2, 0.8), (v3(7.4, Self.ground(7.4, 0.5), 0.5), 4, 1.35)])
    }

    func update(_ e: EnvironmentEngine, dt: Float) {
        // A small flock crosses the valley now and then, by day more often.
        birdTime -= dt * (e.lighting.lamps < 0.6 ? 1.6 : 0.6)
        if birdTime < -26 { birdTime = e.rng.range(50, 130) }
        let on = birdTime < 0, s = -birdTime / 26
        for (k, b) in birds.enumerated() {
            e.movers[b].visible = on
            guard on else { continue }
            let f = Float(k), x = mix(-34, 36, s) - abs(f - 2) * 1.5, y = 11 + 2 * sin(s * 5) + f.truncatingRemainder(dividingBy: 3) * 0.6 + sin(e.time * 0.8 + f) * 0.3
            e.movers[b].transform = Transform.place(v3(x, y, -34 - f * 1.1), yaw: .pi / 2, scale: 1.25)
            e.movers[b].flap = sin(e.time * (8 + f * 0.6) + f) * (sin(e.time * 0.7 + f) > -0.3 ? 1 : 0.15)
        }
    }
}
