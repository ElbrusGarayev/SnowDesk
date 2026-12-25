import Foundation
import simd

/// Mountain stream in a spruce forest as the morning sun comes through.
final class FrozenForestScene: WallpaperScene {
    static let id = "FrozenForest"
    private var birds: [Int] = [], flight: Float = -1, birdTimer: Float = 18, from = v3(0, 0, 0)
    private var deer = 0, deerX: Float = -40, deerTimer: Float = 30, deerSpeed: Float = 0, startled = false
    private var rabbit = 0, rabbitX: Float = 30, rabbitTimer: Float = 16, hop: Float = 0
    init() {}

    static func river(_ z: Float) -> Float { -0.9 + 2.5 * sin(z * 0.17 + 0.9) + z * 0.06 }
    static func half(_ z: Float) -> Float { 1.75 + 0.35 * sin(z * 0.6) }
    static func ground(_ x: Float, _ z: Float) -> Float {
        let d = abs(x - river(z)) - half(z)
        var h = 0.25 + 0.42 * Noise.fbm(v3(x * 0.24, 0, z * 0.24), octaves: 5) + 0.06 * Noise.fbm(v3(x * 1.4, 0, z * 1.4), octaves: 3)
        h += smoothstep(3, 20, abs(x - river(z))) * (1.7 - z * 0.05) + max(0, -z - 14) * 0.05
        return mix(-1.0, h, smoothstep(-0.55, 0.75, d))
    }

    func build(_ m: SceneModel) {
        m.waterLevel = -0.42; m.shadowCenter = v3(0, 4, -8); m.shadowRadius = 30
        var b = MeshBuilder(); b.material = .soil
        b.terrain(x: -42...42, z: -75...13, 340, 420, bias: 1.5, Self.ground); m.add(b)
        b = MeshBuilder(); b.material = .water
        b.surface(12, 160, uv: V2(5, 80)) { u, v in let z = mix(13, -75, v); return v3(Self.river(z) + (u - 0.5) * (Self.half(z) * 2 + 1.6), -0.42 + max(0, -z - 20) * 0.02, z) }; m.add(b)
        mountains(m); stones(m); wood(m); trees(m)
        let bird = m.movingMesh(Prototypes.bird()); birds = (0..<7).map { _ in m.mover(Mover(mesh: bird, visible: false)) }
        deer = m.mover(Mover(mesh: m.movingMesh(Prototypes.deer()), snow: 0.25, visible: false))
        rabbit = m.mover(Mover(mesh: m.movingMesh(Self.rabbitMesh()), visible: false))
        m.initialSnow = { _, mat in mat == .rock ? 0.7 : 0.85 }
    }

    private static func rabbitMesh() -> MeshBuilder {
        var b = MeshBuilder(); b.material = .bark; b.tint = v3(1.6, 1.5, 1.45)
        func ball(_ c: V3, _ r: V3) { b.surface(14, 10) { u, v in let a = -u * 2 * .pi, e = (v - 0.5) * .pi; return c + v3(cos(e) * cos(a), sin(e), cos(e) * sin(a)) * r } }
        ball(v3(0, 0.14, -0.04), v3(0.085, 0.105, 0.15)); ball(v3(0, 0.25, 0.13), v3(0.055, 0.06, 0.075)); ball(v3(0, 0.15, -0.2), v3(0.035, 0.035, 0.035))
        for s in [Float(-1), 1] { ball(v3(s * 0.025, 0.36, 0.1), v3(0.016, 0.075, 0.025)); ball(v3(s * 0.06, 0.04, -0.06), v3(0.035, 0.035, 0.09)) }
        return b
    }

    private func mountains(_ m: SceneModel) {
        var b = MeshBuilder(); b.material = .rock; b.tint = v3(0.27, 0.27, 0.29)
        b.surface(420, 120, uv: V2(80, 40)) { u, v in
            let x = (u - 0.5) * 460, z = -190 + (0.5 - v) * 130, r = Noise.ridged(v3(x * 0.0092 + 21, 5, z * 0.0092), octaves: 8)
            return v3(x, -8 + 92 * r * (0.55 + 0.5 * exp(-pow((x + 28) / 60, 2))) * sin(min(1, v * 1.25) * .pi * 0.62), z)
        }
        m.add(b)
    }

    private func stones(_ m: SceneModel) {
        var r = FastRandom(seed: 19), b = MeshBuilder(); b.material = .rock
        for _ in 0..<44 { let z = r.range(-34, 9.5), s = r.range(0.14, 0.5), x = Self.river(z) + r.signed() * (Self.half(z) + 0.35); b.tint = v3(0.23, 0.235, 0.235) * r.range(0.75, 1.2); b.rock(v3(x, -0.42 + s * 0.12, z), v3(s * 1.3, s * 0.85, s), seed: r.unit() * 70, detail: 20) }
        for (x, z, s) in [(Float(4.6), Float(5.6), Float(0.9)), (5.9, 4.7, 0.55), (-5.2, 2.4, 0.75), (-6.6, 6.2, 0.7), (3.0, -4.6, 0.6)] { b.tint = v3(0.27, 0.27, 0.265); b.rock(v3(x, Self.ground(x, z) + s * 0.2, z), v3(s * 1.3, s * 0.85, s), seed: x + z * 2, detail: 38) }
        m.add(b)
    }

    private func wood(_ m: SceneModel) {
        var r = FastRandom(seed: 23), b = MeshBuilder(); b.material = .bark
        // Fallen trunks: one across the stream, others on the banks.
        func log(_ a: V3, _ c: V3, _ w: Float) {
            b.material = .bark; b.tint = v3(1.05, 0.95, 0.85); b.tube(a, c, w, w * 0.72, sides: 20)
            for _ in 0..<7 { let t = r.range(0.1, 0.9), p = simd_mix(a, c, V3(repeating: t)), d = simd_normalize(v3(r.signed(), r.range(0.3, 1), r.signed())); b.tube(p, p + d * r.range(0.35, 0.8), 0.04, 0.012, sides: 6) }
            b.material = .wood; b.tint = v3(0.5, 0.35, 0.21); let d = simd_normalize(c - a); b.tube(a - d * 0.012, a, w * 0.9, w * 0.9, sides: 20)
        }
        log(v3(-4.2, 0.55, 1.4), v3(2.9, 0.25, -1.4), 0.27); log(v3(5.3, 0.6, 2.4), v3(9.8, 1.35, -0.6), 0.32); log(v3(-8.8, 1.0, 4.6), v3(-5.1, 0.55, 6.1), 0.24)
        m.add(b)
        // Footbridge further upstream.
        let z: Float = -9.5, c = Self.river(z), id = m.object("Footbridge", .solid); b = MeshBuilder(); b.object = UInt32(id); b.material = .wood; b.transform = Transform.place(v3(c, 0, z), yaw: 0.12)
        for k in 0..<30 { b.tint = v3(0.34, 0.25, 0.17) * r.range(0.75, 1.1); let x = (Float(k) - 14.5) * 0.205; b.box(v3(x, 0.72 + 0.16 * cos(x / 3.1 * 1.5), 0), v3(0.17, 0.07, 1.5)) }
        b.tint = v3(0.3, 0.21, 0.14)
        for s in [Float(-0.7), 0.7] {
            func rail(_ t: Float, _ h: Float) -> V3 { let x = (t - 0.5) * 6.2; return v3(x, h + 0.16 * cos(x / 3.1 * 1.5), s) }
            for k in 0..<8 { b.tube(rail(Float(k) / 8, 1.55), rail(Float(k + 1) / 8, 1.55), 0.05, 0.05, sides: 9); b.tube(rail(Float(k) / 8, 1.15), rail(Float(k + 1) / 8, 1.15), 0.035, 0.035, sides: 8); b.tube(rail(Float(k) / 8, 0.6), rail(Float(k + 1) / 8, 0.6), 0.1, 0.1, sides: 10) }
            for k in 0...5 { b.tube(rail(Float(k) / 5, 0.3), rail(Float(k) / 5, 1.62), 0.06, 0.055, sides: 10) }
        }
        m.add(b)
    }

    private func trees(_ m: SceneModel) {
        var r = FastRandom(seed: 57), used: [V2] = []
        func spot(_ z0: Float, _ z1: Float, _ gap: Float, _ spread: Float) -> V2? {
            for _ in 0..<60 { let z = r.range(z0, z1), x = r.signed() * spread, p = V2(x, z); if abs(x - Self.river(z)) > Self.half(z) + 1.9, !used.contains(where: { simd_length($0 - p) < gap }) { used.append(p); return p } }
            return nil
        }
        for k in 0..<5 {
            let h: Float = 11 + Float(k) * 1.3, bare: Float = k % 2 == 0 ? 0.07 : 0.24
            let near = (0..<7).compactMap { _ in spot(-22, 0.5, 2.5, 15) }.map { (v3($0.x, Self.ground($0.x, $0.y) - 0.12, $0.y), yaw: r.range(0, 6), scale: r.range(0.72, 1.12)) }
            m.plants(Prototypes.pine(seed: UInt64(120 + k), height: h, density: 0.95, bare: bare), "Spruce", stiffness: 1.1, height: h, at: near)
        }
        // Frame of close branches, moving more than anything else.
        m.plants(Prototypes.pine(seed: 131, height: 8, density: 1.5, bare: 0.1), "Foreground spruce", stiffness: 0.6, height: 8, at: [(v3(-6.4, Self.ground(-6.4, 7.6) - 0.6, 7.6), 0.4, 1), (v3(7.3, Self.ground(7.3, 6.8) - 0.3, 6.8), 2, 0.95)])
        m.plants(Prototypes.pine(seed: 132, height: 1.9, density: 2.6, bare: 0.03), "Sapling", stiffness: 0.35, height: 1.9, at: [(v3(3.6, Self.ground(3.6, 3.2) - 0.05, 3.2), 0, 1), (v3(-4.4, Self.ground(-4.4, -2.6), -2.6), 1, 1.2), (v3(4.9, Self.ground(4.9, -1.4), -1.4), 3, 1.4), (v3(-3.9, Self.ground(-3.9, 5.9), 5.9), 5, 0.7)])
        m.plants(Prototypes.maple(seed: 44, height: 1.5, leaves: 0, color: .zero), "Alder", stiffness: 0.3, height: 1.5, at: [(v3(2.5, Self.ground(2.5, 6.4), 6.4), 0, 0.9), (v3(-3.4, Self.ground(-3.4, 1.9), 1.9), 2, 1.1), (v3(1.9, Self.ground(1.9, -6), -6), 4, 1.3)])
        let far = Prototypes.pine(seed: 133, height: 13, density: 0.6); var list: [(V3, yaw: Float, scale: Float)] = []
        while list.count < 230 { let z = r.range(-74, -23), x = r.signed() * (13 - z * 0.62); if abs(x - Self.river(z)) < 3 { continue }; list.append((v3(x, Self.ground(clamp(x, -42, 42), z) - 0.2, z), r.range(0, 6), r.range(0.7, 1.25))) }
        m.plants(far, "Deep forest", stiffness: 1.6, height: 13, at: list, shared: true)
    }

    func update(_ e: EnvironmentEngine, dt: Float) {
        if e.rng.chance(dt * 5) { let z = e.rng.range(-8, 8), p = e.project(v3(Self.river(z) + e.rng.signed() * Self.half(z), -0.42, z)); e.water.disturb(p.uv, strength: 0.09, radius: 1) }
        fly(e, dt)
        // A deer crosses the clearing once in a while, stopping to look around.
        deerTimer -= dt
        if deerTimer < 0, deerX < -30 { deerX = -15; deerSpeed = 0.9; startled = false }
        if deerX > -30 {
            let pause = !startled && Noise.value(v3(e.time * 0.16, 3, 0)) > 0.12, goal: Float = startled ? 6.5 : pause ? 0 : 0.9
            deerSpeed += (goal - deerSpeed) * min(1, dt * 2.5); deerX += deerSpeed * dt
            let z: Float = -13.5, bound = startled ? abs(sin(e.time * 7)) * 0.45 : 0.015 * abs(sin(e.time * 4)) * deerSpeed
            e.movers[deer].visible = true
            e.movers[deer].transform = Transform.place(v3(deerX, max(Self.ground(deerX, z), 0) + bound + 0.12, z), yaw: .pi / 2 - (pause ? 0.35 : 0)) * Transform.rotate(startled ? 0.18 * cos(e.time * 7) : 0, v3(1, 0, 0))
            if deerX > 17 { deerX = -40; deerTimer = e.rng.range(70, 200); e.movers[deer].visible = false }
        }
        rabbitTimer -= dt
        if rabbitTimer < 0, rabbitX > 20 { rabbitX = 10; hop = 0 }
        if rabbitX <= 20 {
            let resting = Noise.value(v3(e.time * 0.4, 8, 0)) > 0.05
            if !resting || hop > 0 { hop += dt * 2.6; rabbitX -= dt * 1.7; if hop > 1 { hop = 0 } }
            let z: Float = -2.8; e.movers[rabbit].visible = true
            e.movers[rabbit].transform = Transform.place(v3(rabbitX, Self.ground(rabbitX, z) + 0.17 + 0.26 * sin(hop * .pi), z), yaw: -.pi / 2, scale: 1.25) * Transform.rotate(-0.35 * cos(hop * .pi) * (hop > 0 ? 1 : 0), v3(1, 0, 0))
            if rabbitX < Self.river(z) + 3.2 { rabbitX = 30; rabbitTimer = e.rng.range(40, 120); e.movers[rabbit].visible = false }
        }
        // Loud tools scare the animals away.
        if e.isTouched, deerX > -30, abs(e.project(v3(deerX, 1, -13.5)).uv.x - e.pointer.x) < 0.22 { startled = true }
    }

    private func fly(_ e: EnvironmentEngine, _ dt: Float) {
        birdTimer -= dt * (e.lighting.sunPower > 0.1 ? 1 : 0.2)
        if birdTimer < 0, flight < 0 { launch(v3(e.rng.range(-14, -6), 8, -17)); birdTimer = e.rng.range(40, 110) }
        guard flight >= 0 else { return }
        flight += dt; let done = flight > 9
        for (k, b) in birds.enumerated() {
            let f = Float(k), t = max(0, flight - f * 0.13), side: Float = from.x > 0 ? -1 : 1
            e.movers[b].visible = !done && t > 0
            e.movers[b].transform = Transform.place(from + v3(side * t * (3.4 + f * 0.17), t * (1.1 - f * 0.05) + sin(t * 1.7 + f) * 0.4, -t * (0.7 + 0.25 * sin(f))), yaw: side * .pi / 2, scale: 0.8) * Transform.rotate(-0.2, v3(1, 0, 0))
            e.movers[b].flap = sin(e.time * (13 + f) + f * 2)
        }
        if done { flight = -1 }
    }
    private func launch(_ p: V3) { from = p; flight = 0 }

    func clicked(_ e: EnvironmentEngine, uv: V2, hit: SurfaceHit?) -> Bool {
        guard flight < 0, let h = hit, h.depth > 14 else { return false }
        launch(h.position + v3(0, 1.5, 1)); startled = true; return true
    }
}
