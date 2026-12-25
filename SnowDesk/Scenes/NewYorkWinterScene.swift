import Foundation
import simd

/// Avenue in Manhattan at night, looking uptown across an intersection.
final class NewYorkWinterScene: WallpaperScene {
    static let id = "NewYorkWinter"
    private struct Car { var mover: Int; var away: Bool; var x: Float; var z: Float; var speed: Float; var cruise: Float }
    private struct Walker { var mover: Int; var x: Float; var z: Float; var speed: Float; var phase: Float }
    private var cars: [Car] = [], walkers: [Walker] = [], signals: [Int] = [], cycle: Float = 0
    private var slush: Float = 0
    init() {}

    static let curb: Float = 7.4, wall: Float = 11.6
    /// Cross street between these.
    static let crossNear: Float = 1.5, crossFar: Float = -8.5

    func build(_ m: SceneModel) {
        m.shadowCenter = v3(0, 6, -10); m.shadowRadius = 36
        street(m); buildings(m); furniture(m); parked(m); traffic(m)
        m.initialSnow = { p, mat in
            if mat == .asphalt {
                if abs(p.x) < Self.curb, p.y < 0.1 {
                    // Tyre tracks in each lane; crossings are trodden.
                    let lane = abs(abs(p.x) - 2.9), track = smoothstep(0.42, 0.12, abs(lane - 0.82))
                    return (p.z < Self.crossNear && p.z > Self.crossFar) ? 0.03 : max(0, 0.1 - 0.13 * track) * smoothstep(-0.12, 0.2, Noise.fbm(p * 0.5)) + smoothstep(5.3, 7.2, abs(p.x)) * 0.75
                }
                return p.y > 0.1 ? 0.3 + smoothstep(8.6, 7.6, abs(p.x)) * 0.6 - smoothstep(1.1, 0.3, abs(abs(p.x) - 9.9)) * 0.22 : 0.03
            }
            if mat == .paint, p.y < 0.05 { return 0.01 }
            return 0.62
        }
    }

    private func street(_ m: SceneModel) {
        var b = MeshBuilder(); b.material = .asphalt; b.tint = v3(0.075, 0.077, 0.085)
        b.surface(80, 260, uv: V2(80, 190)) { u, v in let z = mix(15, -190, pow(v, 1.7)), x = (u - 0.5) * 90; return v3(x, -0.012 * x * x / 8 * (abs(x) < 7.4 ? 1 : 0) + 0.01 * Noise.fbm(v3(x, 0, z)), z) }
        // Raised pavements on the four corners.
        b.tint = v3(0.24, 0.24, 0.25)
        for s in [Float(-1), 1] { for (z0, z1) in [(Float(15), Self.crossNear), (Self.crossFar, -190)] {
            b.box(v3(s * (Self.curb + 21), 0.02, (z0 + z1) / 2), v3(42, 0.3, z0 - z1))
            b.material = .stone; b.tint = v3(0.36, 0.36, 0.36); b.box(v3(s * (Self.curb + 0.1), 0.03, (z0 + z1) / 2), v3(0.24, 0.32, z0 - z1)); b.material = .asphalt; b.tint = v3(0.24, 0.24, 0.25)
        } }
        // Markings: crossings, lane dashes, stop lines.
        b.material = .paint; b.tint = v3(0.5, 0.5, 0.48)
        for z in [Self.crossNear + 1.5, Self.crossFar - 1.5] { for k in 0..<16 { b.box(v3(-6.6 + Float(k) * 0.88, 0.012, z), v3(0.42, 0.012, 2.3)) } }
        b.tint = v3(0.52, 0.36, 0.05)
        for x in [Float(-0.13), 0.13] { b.box(v3(x, 0.012, 9.6), v3(0.1, 0.012, 10)); b.box(v3(x, 0.012, -70), v3(0.1, 0.012, 116)) }
        m.add(b)
        // Steaming manholes and a vent stack.
        for (x, z, n) in [(Float(-1.0), Float(-13.5), 0), (1.2, 6.2, 1), (0.4, -41, 2)] {
            let id = m.object("Steam vent", .chimney, at: v3(x, 0.4, z), reach: 0.8); var g = MeshBuilder(); g.object = UInt32(id); g.material = .metal
            if n == 0 { g.material = .paint; for k in 0..<7 { g.tint = k % 2 == 0 ? v3(0.8, 0.2, 0.03) : v3(0.75, 0.75, 0.72); g.tube(v3(x, Float(k) * 0.36, z), v3(x, Float(k + 1) * 0.36, z), 0.3, 0.3, sides: 20, caps: k == 0) } } else { g.tint = v3(0.1, 0.1, 0.11); g.tube(v3(x, -0.02, z), v3(x, 0.03, z), 0.42, 0.42, sides: 26) }
            m.add(g)
            m.smoke.append(SmokeSource(position: v3(x, n == 0 ? 2.55 : 0.1, z), object: id, steam: true, rate: n == 2 ? 5 : 8, size: n == 0 ? 0.32 : 0.36))
            m.warm.append(WarmSpot(position: v3(x, 0, z), radius: 1.5, power: 9, object: id))
        }
    }

    private func buildings(_ m: SceneModel) {
        var r = FastRandom(seed: 1931)
        let tints = [v3(0.3, 0.13, 0.09), v3(0.35, 0.29, 0.23), v3(0.25, 0.115, 0.085), v3(0.3, 0.28, 0.27), v3(0.36, 0.2, 0.13), v3(0.22, 0.2, 0.2)]
        for s in [Float(-1), 1] {
            var z: Float = 21, n = s < 0 ? 0 : 3
            while z > -185 {
                if z <= Self.crossNear + 3.5, z > Self.crossFar { z = Self.crossFar - 4 }
                let deep = z < -100, w = deep ? r.range(18, 28) : r.range(8.5, 14)
                var end = z - w; if z > Self.crossNear + 3.5, end < Self.crossNear + 5 { end = Self.crossNear + 3.5 }
                let floors = z > -8 ? r.range(6, 8) : z > -45 ? r.range(7, 13) : r.range(12, 26)
                block(m, x: s * Self.wall, z0: z, z1: end, h: floors * 3.5 + 1.1, tint: tints[n % 6], side: s, seed: n, r: &r)
                z = end - 0.02; n += 1
            }
        }
        // Skyline closing the avenue.
        for (x, z, w, h) in [(Float(-46), Float(-330), Float(34), Float(96)), (56, -350, 38, 104), (40, -400, 24, 138), (-34, -420, 26, 122)] {
            let id = m.object("Tower", .facade); var b = MeshBuilder(); b.object = UInt32(id); b.material = .facade; b.tint = v3(0.2, 0.2, 0.22)
            b.box(v3(x, h / 2, z), v3(w, h, 24)); b.box(v3(x, h * 1.12, z), v3(w * 0.6, h * 0.26, 16)); m.add(b)
        }
        let id = m.object("Spire tower", .facade); var b = MeshBuilder(); b.object = UInt32(id); b.material = .facade; b.tint = v3(0.33, 0.31, 0.29)
        var y: Float = 0
        for (w, h) in [(Float(40), Float(30)), (31, 78), (25, 28), (18, 12), (11, 10)] { b.box(v3(2, y + h / 2, -440), v3(w, h, w * 0.7)); y += h }
        b.material = .metal; b.tint = v3(0.5, 0.5, 0.52); b.tube(v3(2, y, -440), v3(2, y + 15, -440), 3, 1.6, sides: 14); b.tube(v3(2, y + 15, -440), v3(2, y + 38, -440), 0.7, 0.12, sides: 8)
        b.material = .paper; b.light = 250; b.tint = v3(0.9, 0.93, 1)
        b.box(v3(2, y + 1, -436), v3(10, 1.4, 5)); b.box(v3(2, y - 10, -433.4), v3(17, 1.2, 1)); m.add(b)
    }

    private func block(_ m: SceneModel, x: Float, z0: Float, z1: Float, h: Float, tint: V3, side s: Float, seed: Int, r: inout FastRandom) {
        let id = m.object("Building", .facade, at: v3(x, h / 2, (z0 + z1) / 2)), d = z0 - z1, zc = (z0 + z1) / 2, ground: Float = 4.4
        var b = MeshBuilder(); b.object = UInt32(id)
        b.with(Transform.place(v3(x, 0, zc), yaw: s < 0 ? .pi / 2 : -.pi / 2)) { b in
            // Local: x along the street, z towards the street.
            b.material = .facade; b.tint = tint; let f = max(1, Float(Int(d / 2.35)) * 2.35) / d
            b.box(v3(0, ground + (h - ground) / 2, -9), v3(d, h - ground, 18)); _ = f
            // Ground floor: shops with bright windows, door, sign and awning.
            b.material = .stone; b.tint = tint * 0.9 + 0.05; b.box(v3(0, ground / 2, -9.2), v3(d, ground, 18)); b.box(v3(0, ground, 0.06), v3(d, 0.42, 0.4))
            let bays = max(1, Int(d / 4.4)), bw = d / Float(bays)
            for k in 0..<bays {
                let c = -d / 2 + (Float(k) + 0.5) * bw, lamp = UInt32(200 + k), warm = (seed + k) % 3
                b.material = .paper; b.light = lamp; b.tint = warm == 0 ? v3(1, 0.68, 0.36) : warm == 1 ? v3(1, 0.8, 0.56) : v3(0.75, 0.88, 1)
                b.quad(v3(c - bw * 0.42, 0.75, -0.12), v3(c + bw * 0.42, 0.75, -0.12), v3(c + bw * 0.42, 3.1, -0.12), v3(c - bw * 0.42, 3.1, -0.12), uv: 0.35); b.light = 0
                // Goods and frames in front of the light.
                b.material = .wood; b.tint = v3(0.09, 0.06, 0.05); for j in 0..<6 { let hh = r.range(0.25, 1.1); b.box(v3(c - bw * 0.36 + Float(j) * bw * 0.14, 0.85 + hh / 2, -0.05), v3(bw * 0.09, hh, 0.06)) }
                b.material = .metal; b.tint = v3(0.05, 0.05, 0.055); for j in 0...3 { b.box(v3(c - bw * 0.42 + Float(j) * bw * 0.28, 1.9, 0), v3(0.07, 2.45, 0.1)) }; b.box(v3(c, 0.62, 0.02), v3(bw * 0.88, 0.3, 0.2)); b.box(v3(c, 2.75, 0), v3(bw * 0.86, 0.06, 0.1))
                b.material = .paint; b.tint = [v3(0.35, 0.03, 0.03), v3(0.03, 0.12, 0.07), v3(0.04, 0.07, 0.2), v3(0.1, 0.1, 0.1)][(seed * 3 + k) % 4]
                if (seed + k) % 2 == 0 { b.surface(14, 5, uv: V2(bw, 1.4)) { u, v in v3(c + (u - 0.5) * bw * 0.9, 2.75 + 0.75 * v, 1.35 * (1 - v) + 0.05) }; b.box(v3(c, 2.66, 1.38), v3(bw * 0.9, 0.24, 0.03)) }
                else { b.box(v3(c, 3.55, 0.12), v3(bw * 0.86, 0.55, 0.12)); b.material = .paper; b.light = lamp; b.tint = (seed + k) % 5 == 1 ? v3(1, 0.12, 0.1) : v3(1, 0.86, 0.6); for j in 0..<6 { b.box(v3(c + (Float(j) - 2.5) * bw * 0.1, 3.55, 0.2), v3(bw * 0.055, 0.24 + 0.08 * Float(j % 3), 0.03)) }; b.light = 0 }
            }
            if abs(z0 - (Self.crossFar - 4)) < 0.1 {
                // The corner shop turns round the corner.
                for k in 0..<3 { let q = -2.4 - Float(k) * 4.6, e = s * (d / 2 + 0.05)
                    b.material = .paper; b.light = 210; b.tint = v3(1, 0.74, 0.44); b.box(v3(e, 2.0, q), v3(0.06, 2.5, 3.7)); b.light = 0
                    b.material = .metal; b.tint = v3(0.05, 0.05, 0.055); for j in 0...3 { b.box(v3(e + s * 0.05, 2.0, q - 1.85 + Float(j) * 1.233), v3(0.08, 2.6, 0.08)) }; b.box(v3(e + s * 0.05, 2.75, q), v3(0.08, 0.07, 3.7)); b.box(v3(e + s * 0.05, 0.6, q), v3(0.2, 0.3, 3.9))
                    b.material = .paint; b.tint = s < 0 ? v3(0.03, 0.12, 0.07) : v3(0.35, 0.03, 0.03); b.surface(5, 12, uv: V2(1.4, 4), flip: s < 0) { u, v in v3(e + s * (0.05 + 1.3 * u), 3.75 - 0.75 * u, q + (0.5 - v) * 3.9) }; b.box(v3(e + s * 1.37, 2.9, q), v3(0.03, 0.24, 3.9)) }
            }
            // Cornices.
            b.material = .plaster; b.tint = tint * 1.1 + 0.05
            for y in [h, h - 3.4] { b.box(v3(0, y, 0.18), v3(d + 0.2, 0.34, 0.7)); b.box(v3(0, y + 0.22, 0.24), v3(d + 0.3, 0.12, 0.95)) }
            // Fire escape on the older houses.
            if seed % 3 == 0, h < 55 {
                b.material = .metal; b.tint = v3(0.045, 0.045, 0.05); let c = -d * 0.12
                var y: Float = 7.6
                while y < h - 3 {
                    b.box(v3(c, y, 0.62), v3(3.5, 0.05, 1.1)); for e in [Float(0.45), 0.9] { b.box(v3(c, y + e, 1.16), v3(3.5, 0.035, 0.035)) }
                    for k in 0...10 { b.box(v3(c - 1.75 + Float(k) * 0.35, y + 0.45, 1.16), v3(0.022, 0.9, 0.022)) }
                    if y + 3.5 < h - 3 { for q in [Float(0.3), 0.85] { b.beam(v3(c - 1.4, y, q), v3(c + 1.2, y + 3.5, q), 0.04, 0.13) }; for k in 0..<11 { let t = Float(k) / 11; b.box(v3(c - 1.4 + 2.6 * t, y + 3.5 * t, 0.57), v3(0.2, 0.025, 0.55)) } }
                    y += 3.5
                }
            }
            if seed % 4 == 1, h < 60 {
                // Wooden water tank on the roof.
                b.material = .metal; b.tint = v3(0.06, 0.06, 0.06); for (a, c) in [(Float(-1), Float(-1)), (1, -1), (-1, 1), (1, 1)] { b.tube(v3(a, h, -4 + c), v3(a, h + 2.4, -4 + c), 0.08, 0.08, sides: 6) }
                b.material = .wood; b.tint = v3(0.2, 0.14, 0.1); b.tube(v3(0, h + 2.4, -4), v3(0, h + 5.6, -4), 1.6, 1.5, sides: 26); b.tube(v3(0, h + 5.6, -4), v3(0, h + 6.9, -4), 1.7, 0.05, sides: 26)
            }
        }
        m.add(b)
        if z0 > -60 { m.light(v3(x - s * 1.6, 2.2, zc), v3(1, 0.68, 0.4) * 2, radius: 8.5, object: shopLamp(m), light: 1, always: true) }
    }
    private var shop = 0
    private func shopLamp(_ m: SceneModel) -> Int { if shop == 0 { shop = m.object("Shops", .lamp([1])) }; return shop }

    private func furniture(_ m: SceneModel) {
        // Street lamps.
        for (i, z) in [Float(8), -11, -27, -43, -62, -84].enumerated() { for s in [Float(-1), 1] where !(i == 0 && s > 0) {
            let x = s * (Self.curb + 0.55), id = m.object("Street lamp", .lamp([1]), at: v3(x - s * 1.9, 7.4, z), reach: 0.6); var b = MeshBuilder(); b.object = UInt32(id); b.material = .metal; b.tint = v3(0.07, 0.08, 0.075)
            b.lathe(v3(x, 0.15, z), [V2(0.24, 0), V2(0.2, 0.3), V2(0.1, 0.55), V2(0.075, 1)], sides: 14); b.tube(v3(x, 1, z), v3(x, 6.6, z), 0.075, 0.055, sides: 12)
            func arm(_ t: Float) -> V3 { v3(x - s * 2 * (1 - cos(t * .pi / 2)), 6.6 + 1.05 * sin(t * .pi / 2), z) }
            for k in 0..<8 { b.tube(arm(Float(k) / 8), arm(Float(k + 1) / 8), 0.05, 0.045, sides: 9) }
            b.box(v3(x - s * 2.15, 7.62, z), v3(0.8, 0.13, 0.32)); b.material = .paper; b.light = 1; b.tint = v3(1, 0.8, 0.52); b.box(v3(x - s * 2.2, 7.54, z), v3(0.6, 0.06, 0.24)); m.add(b)
            m.light(v3(x - s * 2.1, 6.6, z), v3(1, 0.68, 0.36) * 6.5, radius: 15, object: id, light: 1)
        } }
        // Traffic signals over the intersection.
        for (x, z, arm) in [(Float(8.1), Self.crossFar - 0.8, Float(-4.6)), (-8.1, Self.crossFar - 0.8, 3.2)] {
            let id = m.object("Traffic light", .solid, at: v3(x + arm, 5.4, z)); signals.append(id); var b = MeshBuilder(); b.object = UInt32(id); b.material = .metal; b.tint = v3(0.09, 0.1, 0.1)
            b.tube(v3(x, 0, z), v3(x, 6.2, z), 0.11, 0.08, sides: 12); b.tube(v3(x, 5.9, z), v3(x + arm, 6.2, z), 0.06, 0.045, sides: 9)
            for q in [x + arm, x - (arm > 0 ? -0.3 : 0.3)] {
                let y: Float = q == x + arm ? 5.45 : 3.1; b.material = .paint; b.light = 0; b.tint = v3(0.6, 0.38, 0.02); b.box(v3(q, y, z), v3(0.36, 1.08, 0.26))
                for (k, c) in [v3(1, 0.05, 0.03), v3(1, 0.55, 0.05), v3(0.1, 1, 0.45)].enumerated() { let yy = y + 0.34 - Float(k) * 0.34; b.light = 0; b.material = .metal; b.tint = v3(0.03, 0.03, 0.03); b.tube(v3(q, yy, z + 0.13), v3(q, yy, z + 0.28), 0.15, 0.15, sides: 14, caps: false); b.material = .paper; b.light = UInt32(k + 1); b.tint = c; b.tube(v3(q, yy, z + 0.12), v3(q, yy, z + 0.16), 0.125, 0.125, sides: 16) }
            }
            b.light = 0; m.add(b)
        }
        var b = MeshBuilder(); b.material = .paint; b.tint = v3(0.5, 0.05, 0.03)
        for (x, z) in [(Float(8.6), Float(4.2)), (-8.5, -17)] { b.lathe(v3(x, 0.17, z), [V2(0.16, 0), V2(0.16, 0.06), V2(0.115, 0.1), V2(0.115, 0.5), V2(0.15, 0.54), V2(0.13, 0.64), V2(0.05, 0.75), V2(0.02, 0.8)], sides: 16); b.tube(v3(x - 0.2, 0.62, z), v3(x + 0.2, 0.62, z), 0.055, 0.055, sides: 10) }
        // Newspaper boxes and a post box.
        for (x, z, c) in [(Float(-8.4), Float(5.4), v3(0.04, 0.1, 0.35)), (-8.4, 4.8, v3(0.5, 0.05, 0.04)), (-8.4, 4.2, v3(0.6, 0.45, 0.05)), (8.5, -13, v3(0.03, 0.07, 0.25))] { b.tint = c; b.box(v3(x, 0.75, z), v3(0.46, 1.05, 0.46)) }
        m.add(b)
        // Bare street trees in iron guards.
        m.plants(Prototypes.maple(seed: 33, height: 6.4, leaves: 0, color: .zero), "Street tree", stiffness: 0.7, height: 6.4, at: [(v3(-8.5, 0.17, 0.5 + 8.8), 0, 0.9), (v3(8.5, 0.17, -20), 2, 1), (v3(-8.5, 0.17, -35), 4, 1), (v3(8.5, 0.17, -52), 1, 1.1)])
    }

    private func parked(_ m: SceneModel) {
        let paints = [v3(0.12, 0.13, 0.15), v3(0.35, 0.03, 0.03), v3(0.45, 0.46, 0.48), v3(0.04, 0.09, 0.2), v3(0.62, 0.62, 0.6), v3(0.05, 0.05, 0.055)]
        for (i, c) in [(Float(6.25), Float(9.2), Float(0)), (6.3, -13.5, 0), (6.2, -19.4, 0), (6.3, -31, 0), (6.25, -37, 0), (-6.3, -14.6, 1), (-6.2, -21, 1), (-6.3, -27.2, 1), (-6.2, -39, 1), (-6.25, 10.3, 1)].enumerated() {
            let id = m.object("Parked car", .solid, at: v3(c.0, 1, c.1), reach: 2); var b = Prototypes.car(taxi: false, tint: paints[i % 6])
            // Parked: lamps are off, so they are plain glass.
            for k in b.vertices.indices { b.vertices[k].attributes = (b.vertices[k].attributes & 0xFFFF00FF & 0xFF00FFFF) }
            m.add(b, instances: [MeshInstance(transform: Transform.place(v3(c.0, -0.03, c.1), yaw: c.2 > 0 ? 0 : .pi), data: SIMD4(Float(id), 0, 1, Float(i)))])
        }
    }

    private func traffic(_ m: SceneModel) {
        let taxi = m.movingMesh(Prototypes.car(taxi: true, tint: v3(0.85, 0.5, 0.02))), dark = m.movingMesh(Prototypes.car(taxi: false, tint: v3(0.06, 0.065, 0.08))), light = m.movingMesh(Prototypes.car(taxi: false, tint: v3(0.5, 0.5, 0.52)))
        for (i, c) in [(true, Float(4), taxi), (true, -30, dark), (true, -62, taxi), (true, -105, light), (false, -14, taxi), (false, -48, light), (false, -78, taxi), (false, -120, dark)].enumerated() {
            cars.append(Car(mover: m.mover(Mover(mesh: c.2, snow: 0.35, glow: 1)), away: c.0, x: c.0 ? 2.9 : -2.9, z: c.1, speed: 5, cruise: 6.5 + Float(i % 3) * 0.8))
        }
        let people = [v3(0.07, 0.08, 0.12), v3(0.25, 0.05, 0.05), v3(0.2, 0.17, 0.12), v3(0.06, 0.06, 0.06)].map { m.movingMesh(Prototypes.person(coat: $0)) }
        for i in 0..<11 { let s: Float = i % 2 == 0 ? 1 : -1; walkers.append(Walker(mover: m.mover(Mover(mesh: people[i % 4], snow: 0.5)), x: s * (9.4 + 0.35 * Float(i % 4)), z: -12 - Float(i) * 7.5, speed: (i % 3 == 0 ? -1 : 1) * (1.05 + 0.07 * Float(i % 5)), phase: Float(i))) }
    }

    func update(_ e: EnvironmentEngine, dt: Float) {
        cycle = (cycle + dt).truncatingRemainder(dividingBy: 44)
        let green = cycle < 24, yellow = cycle >= 24 && cycle < 27.5
        for id in signals { e.setLamp(object: id, light: 1, !green && !yellow ? 1 : 0.02); e.setLamp(object: id, light: 2, yellow ? 1 : 0.02); e.setLamp(object: id, light: 3, green ? 1 : 0.02) }
        e.movingLights.removeAll(keepingCapacity: true)
        slush += dt; let track = slush > 0.1; if track { slush = 0 }
        for i in cars.indices {
            var c = cars[i]; let dir: Float = c.away ? -1 : 1
            // Follow the car ahead and stop at red.
            var room: Float = 200
            for (j, o) in cars.enumerated() where j != i && o.away == c.away { let g = (o.z - c.z) * dir; if g > 0 { room = min(room, g - 7.2) } }
            let line: Float = c.away ? Self.crossNear + 5.6 : Self.crossFar - 5.6, g = (line - c.z) * dir
            if !green, g > -0.4, !(yellow && g < 5) { room = min(room, g) }
            let goal = min(c.cruise, max(0, room) * 0.75); c.speed += clamp(goal - c.speed, -5.5 * dt, 1.7 * dt); c.speed = max(0, c.speed)
            c.z += dir * c.speed * dt
            if c.away, c.z < -150 { c.z = max(30, (cars.filter { $0.away }.map(\.z).max() ?? 0) + 14) } else if !c.away, c.z > 26 { c.z = min(-140, (cars.filter { !$0.away }.map(\.z).min() ?? 0) - 14) }
            cars[i] = c
            e.movers[c.mover].transform = Transform.place(v3(c.x, 0.0, c.z), yaw: c.away ? .pi : 0)
            e.movers[c.mover].glow = max(0.25, e.lighting.lamps); e.movers[c.mover].visible = c.z < 13.4
            guard c.z < 14 else { continue }
            let lamps = e.lighting.lamps
            if lamps > 0.1, c.z > -70 { let p = v3(c.x, 0.7, c.z + dir * 6.8); e.movingLights.append((SIMD4(p, 7.5), SIMD4(v3(1, 0.93, 0.78) * 1.7 * lamps, 1))) ; if c.away { e.movingLights.append((SIMD4(c.x, 0.7, c.z + 2.9, 4.5), SIMD4(v3(1, 0.06, 0.03) * (c.speed < goal - 0.1 ? 0.7 : 1.5) * lamps, 1))) } }
            // Wheels press snow into slush and throw some of it aside.
            if track, c.speed > 0.6, c.z > -60 {
                for w in [Float(-0.82), 0.82] { for q in [Float(-1), 0, 1] {
                    let uv = e.project(v3(c.x + w, 0, c.z + q * 0.6)); guard let h = e.hit(uv.uv), abs(h.depth - uv.depth) < 1.5, e.snow.snow[h.cell] > 0.012 else { continue }
                    let v = e.snow.take(h.cell, e.snow.snow[h.cell] * 0.3), side = e.project(v3(c.x + (w > 0 ? 1.7 : -1.7), 0, c.z)).uv
                    if let to = e.hit(side), to.material == .asphalt { e.snow.arrive(to.cell, volume: v) } else { e.snow.lose(v) }
                    e.snow.moisten(h.cell, 0.12); if e.rng.chance(0.12 * c.speed / 7) { e.particles.powder(at: v3(c.x + w * 1.2, 0.15, c.z - dir * 1.9), velocity: v3(w * 0.8, 0.5, dir * c.speed * 0.3), size: 0.22, alpha: 0.18) }
                } }
            }
        }
        for i in walkers.indices {
            var w = walkers[i]; w.z += w.speed * dt; w.phase += dt * abs(w.speed) * 4.4
            if w.z > -9.5 { w.speed = -abs(w.speed) } else if w.z < -95 { w.speed = abs(w.speed) }
            walkers[i] = w
            e.movers[w.mover].transform = Transform.place(v3(w.x + 0.03 * sin(w.phase), 0.17 + 0.028 * abs(sin(w.phase)), w.z), yaw: w.speed > 0 ? 0 : .pi) * Transform.rotate(0.05 * sin(w.phase), v3(0, 1, 0))
        }
    }
}
