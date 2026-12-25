import Foundation
import simd

/// Air and light shared by all displays and by the desktop snowfall, one value per step.
struct SharedWeather {
    var wind = V2.zero
    var gust: Float = 0
    var turbulence: Float = 1
    var snowfall: Float = 1
    var air = AirState()
    var sparkle: Float = 0.3
    var accumulationSpeed: Float = 1
    var naturalMelting: Float = 0
}

struct TimeSettings {
    var mode = TimeOfDayMode.signature
    var fixedHour: Float = 20
    var cycleMinutes: Float = 60
}

/// Cell data read back from the rendered surface maps.
struct SceneAnalysis {
    var size: GridSize
    var depth: DepthMap
    var mask: ObjectMask
    /// Flexibility of plants, light table entry of everything else.
    var detail: [Float]
}

/// The living part of one wallpaper on one display. No window or GPU code.
final class EnvironmentEngine {
    let configuration: SceneConfiguration
    let model: SceneModel
    let scene: WallpaperScene
    let aspect: Float
    let analysis: SceneAnalysis
    let snow: EnvironmentalSnowSystem
    let water: WaterSimulation
    let vegetation: VegetationSimulation
    var particles = EnvironmentParticles()
    private(set) var wind = WindField()
    private(set) var clock: DayNightCycle
    private(set) var lighting = AtmosphericLighting()
    private(set) var weather = SharedWeather()
    private(set) var time: Float = 0
    var rng = FastRandom(seed: 99)

    /// Brightness per (object, light), 0...255, as the shader reads it.
    private(set) var lightTable = [UInt8](repeating: 0, count: 128 * 256)
    /// Entries switched by the user; true = on.
    private(set) var switches: [Int: Bool] = [:]
    private var levels: [Int: Float] = [:]
    private var facadeEntries: [(entry: Int, seed: Float)] = []
    private var facadeCursor = 0
    /// Lights as the shader needs them: position + radius, colour + moving flag.
    private(set) var lights: [(SIMD4<Float>, SIMD4<Float>)] = []
    /// Added by scenes every step, e.g. car lamps.
    var movingLights: [(SIMD4<Float>, SIMD4<Float>)] = []

    var movers: [Mover]
    var pendulums: [Pendulum]
    /// Shooting star: picture position, angle, progress. Progress < 0 = none.
    var meteor = SIMD4<Float>(0, 0, 0, -1)
    /// Pointer influence on the sky.
    var pointer = V2(0.5, 0.5), pointerStrength: Float = 0, pointerTarget: Float = 0
    var hovered = 0
    /// Air pushed by a tool, in world space.
    var jet: ((V3) -> V3)?
    /// True while someone works on the scene: snow is simulated at full rate.
    var isTouched = false

    private var snowTime: Float = 0, waterTime: Float = 0, plantTime: Float = 0, fxCarry: [Float]
    private let warmCells: [(cell: Int, power: Float, object: Int)]
    private let basis: (right: V3, up: V3, forward: V3)

    init(scene: WallpaperScene, configuration: SceneConfiguration, model: SceneModel, analysis: SceneAnalysis, aspect: Float) {
        self.scene = scene; self.configuration = configuration; self.model = model; self.analysis = analysis; self.aspect = aspect
        basis = configuration.camera.basis(aspect: aspect)
        snow = EnvironmentalSnowSystem(size: analysis.size, depth: analysis.depth, mask: analysis.mask)
        let a = analysis
        water = WaterSimulation { uv in
            let i = a.size.index(uv), m = a.mask.surface(i)
            return a.depth.depth[i] > 0 && (m == .water || m == .ice)
        }
        vegetation = VegetationSimulation(model.objects)
        clock = DayNightCycle(hour: configuration.hour)
        movers = model.movers; pendulums = model.pendulums
        fxCarry = .init(repeating: 0, count: model.smoke.count)
        warmCells = model.warm.flatMap { w in
            (0..<a.size.count).compactMap { i in
                guard a.depth.depth[i] > 0 else { return nil }
                let d = simd_length(a.depth.position[i] - w.position)
                return d < w.radius ? (i, w.power * (1 - d / w.radius), w.object) : nil
            }
        }
        var seen = Set<Int>()
        for i in 0..<a.size.count where !a.mask.plant[i] && a.detail[i] >= 1 {
            let o = Int(a.mask.object[i])
            guard o > 0, o <= model.objects.count, model.objects[o - 1].kind == .facade else { continue }
            let e = o * 256 + Int(a.detail[i])
            if seen.insert(e).inserted { facadeEntries.append((e, Noise.hash(Int32(e), 7, 3) * 0.5 + 0.5)) }
        }
        snow.seed(model.initialSnow)
        lighting = AtmosphericLighting.at(hour: clock.hour, air: weather.air)
        updateLamps(dt: 100)
    }

    // MARK: Step

    func step(_ w: SharedWeather, time settings: TimeSettings, date: Date = Date(), dt: Float) {
        time += dt
        weather = w
        wind.step(desktop: w.wind, gust: w.gust, turbulence: w.turbulence, dt: dt)
        clock.step(mode: settings.mode, signature: configuration.hour, fixed: settings.fixedHour, cycleMinutes: settings.cycleMinutes, date: date, dt: dt)
        lighting = AtmosphericLighting.at(hour: clock.hour, air: w.air)
        pointerStrength += (pointerTarget - pointerStrength) * (1 - exp(-dt * 1.6))
        if meteor.w >= 0 { meteor.w += dt / 1.1; if meteor.w > 1.4 { meteor.w = -1 } }

        updateLamps(dt: dt)
        smoke(dt)
        plantTime += dt
        if plantTime >= 1 / 31 { vegetation.step(wind, load: snow.load, dt: plantTime); swing(plantTime); plantTime = 0 }
        scene.update(self, dt: dt)
        particles.step(wind, time: time, dt: dt, jet: jet) { p in self.landed(p) }
        waterTime += dt
        if waterTime >= 1 / 31 { water.step(); waterTime = 0 }

        snowTime += dt
        if snowTime >= (isTouched ? 1.0 / 20 : 0.5) {
            let c = EnvironmentalSnowSystem.Conditions(snowfall: w.snowfall, speed: w.accumulationSpeed, air: w.air, wind: wind.velocity, gust: w.gust)
            snow.step(c, warm: warmCells.compactMap { isOn(object: $0.object) ? ($0.cell, $0.power) : nil }, dt: snowTime)
            snowTime = 0
            shed()
        }
    }

    /// Turns released snow into falling lumps, and splashes into ripples.
    func shed() {
        for f in snow.falling {
            let p = analysis.depth.position[f.cell], land = snow.landingCell(f.cell)
            let ground = land.map { analysis.depth.position[$0].y } ?? p.y - 3
            let windy = v3(wind.velocity * 0.4, 0, 0)
            // Volume to a believable lump size.
            let size = clamp(pow(f.volume, 1 / 3) * 0.2, 0.015, 0.09)
            particles.clump(at: p + v3(0, 0.02, 0.05), velocity: windy * 0.3 + v3(rng.signed() * 0.2, 0, rng.range(0, 0.4)), volume: f.volume, landing: land, groundY: ground, size: size)
            if rng.chance(0.35) { particles.powder(at: p, velocity: windy + v3(0, -0.3, 0.1), size: size * 2.4, alpha: 0.3) }
        }
        snow.falling.removeAll(keepingCapacity: true)
        for s in snow.splashes { splash(s.cell, s.volume) }
        snow.splashes.removeAll(keepingCapacity: true)
    }

    private func splash(_ cell: Int, _ volume: Float) {
        let uv = analysis.size.uv(cell), p = analysis.depth.position[cell], k = clamp(volume * 6, 0.05, 0.7)
        water.disturb(uv, strength: k, radius: k > 0.3 ? 3 : 2)
        for _ in 0..<Int(1 + k * 9) { particles.drop(at: p, velocity: v3(rng.signed() * 0.7, rng.range(0.8, 2.6) * (0.5 + k), rng.signed() * 0.7)) }
    }

    private func landed(_ p: EnvironmentParticles.Particle) {
        guard p.volume > 0 else { return }
        if p.landing >= 0 { snow.arrive(Int(p.landing), volume: p.volume); if p.size > 0.05 { particlesLater.append((p.p, p.size)) } } else { snow.lose(p.volume) }
    }
    private var particlesLater: [(V3, Float)] = [] { didSet { if particlesLater.count > 40 { particlesLater.removeFirst(20) } } }

    private func smoke(_ dt: Float) {
        for (p, s) in particlesLater { particles.powder(at: p + v3(0, 0.05, 0), velocity: v3(0, 0.5, 0), size: s * 2.6, alpha: 0.35) }
        particlesLater.removeAll()
        for (i, s) in model.smoke.enumerated() where isOn(object: s.object) {
            fxCarry[i] += s.rate * dt
            while fxCarry[i] >= 1 { fxCarry[i] -= 1; particles.smoke(at: s.position, steam: s.steam, size: s.size, wind: wind.velocity) }
        }
        // Gusts lift powder from open snow.
        let k = max(0, wind.gust * abs(wind.velocity) - 1.2) * dt * 5 * particles.amount
        if rng.chance(min(0.5, k)), !snow.active.isEmpty {
            let c = Int(snow.active[rng.int(snow.active.count)])
            if snow.snow[c] > 0.04, analysis.depth.depth[c] < 40 {
                particles.powder(at: analysis.depth.position[c] + v3(0, 0.05, 0), velocity: v3(wind.velocity * 0.8, 0.35, 0), size: 0.35 + analysis.depth.depth[c] * 0.015, alpha: 0.22)
            }
        }
    }

    private func swing(_ dt: Float) {
        for i in pendulums.indices {
            var p = pendulums[i]
            let w = wind.sample(p.pivot, exposure: 0.8), h = dt / 2
            for _ in 0..<2 {
                p.speed += (-9.8 / p.length * sin(p.angle) + (w * abs(w) * 0.07 + w * 0.22) / p.length * cos(p.angle) * 0.6 - p.speed * 0.7) * h
                p.angle = clamp(p.angle + p.speed * h, -1.1, 1.1)
            }
            pendulums[i] = p
            movers[p.mover].transform = Transform.move(p.pivot) * Transform.rotate(p.angle, v3(0, 0, 1)) * Transform.rotate(p.yaw, v3(0, 1, 0)) * Transform.scale(V3(repeating: p.scale))
            movers[p.mover].glow = level(object: p.object, light: 1) * (0.94 + 0.06 * Noise.value(v3(time * 5, Float(p.object), 1)))
            movers[p.mover].snow = min(1, movers[p.mover].snow + dt * weather.snowfall * 0.004) * (abs(p.speed) > 2.2 ? 0.9 : 1)
        }
    }

    // MARK: Lamps

    func entry(_ object: Int, _ light: Int) -> Int { object * 256 + light }
    func isOn(object: Int) -> Bool { switches[entry(object, 1)] ?? true }
    func level(object: Int, light: Int) -> Float { levels[entry(object, light)] ?? 0 }
    func toggle(object: Int, light: Int) {
        let e = entry(object, light)
        let facade = self.object(object)?.kind == .facade
        switches[e] = !(switches[e] ?? (facade ? (levels[e] ?? 0) > 0.02 : true))
    }
    func setSwitches(_ s: [Int: Bool]) { switches = s }
    /// Continues a running day cycle after a relaunch.
    func resume(hour: Float) { clock.jump(to: hour) }
    /// Fresh, untouched snow as on the first day.
    func resetSnow() { snow.clearAll(); snow.seed(model.initialSnow) }
    /// Scenes drive some lamps directly, e.g. traffic lights.
    func setLamp(object: Int, light: Int, _ v: Float) { let e = entry(object, light); levels[e] = v; lightTable[e] = UInt8(clamp(v * 255, 0, 255)) }

    private func updateLamps(dt: Float) {
        let k = 1 - exp(-dt * 5)
        let lamps = lighting.lamps
        lights.removeAll(keepingCapacity: true)
        for o in model.objects {
            let list: [Int]
            switch o.kind { case .lamp(let l): list = l; case .chimney: list = [1]; default: continue }
            for l in list {
                let e = entry(o.id, l)
                let goal: Float = (switches[e] ?? true) ? (o.kind == .chimney ? 1 : max(0.06, lamps)) : 0
                levels[e, default: 0] += (goal - levels[e, default: 0]) * k
                let calm = 0.93 + 0.07 * Noise.value(v3(time * 2.3, Float(e), 0))
                lightTable[e] = UInt8(clamp(levels[e]! * calm * 220, 0, 255))
            }
        }
        for l in model.lights {
            let v = (levels[entry(l.object, l.light)] ?? 0)
            guard v > 0.004 else { continue }
            let f = 1 + l.flicker * (0.6 * Noise.value(v3(time * 3.1, l.position.x, l.position.z)) + 0.4 * Noise.value(v3(time * 9, l.position.z, 5)))
            var p = l.position
            if let q = pendulums.first(where: { $0.object == l.object }) { p = q.pivot + v3(sin(q.angle), -cos(q.angle), 0) * q.length }
            lights.append((SIMD4(p, l.radius), SIMD4(l.color * v * f, 0)))
        }
        lights += movingLights
        guard !facadeEntries.isEmpty else { return }
        // Fewer lit windows late at night; now and then somebody flips a switch.
        let h = clock.hour, late = h < 5 ? 0.16 : h < 7 ? 0.3 : h < 16 ? 0.12 : h < 22 ? 0.5 : 0.34
        let slice = dt > 10 ? facadeEntries.count : max(1, Int(Float(facadeEntries.count) * min(1, dt * 0.7)))
        for _ in 0..<slice {
            facadeCursor = (facadeCursor + 1) % facadeEntries.count
            let (e, s) = facadeEntries[facadeCursor]
            let wobble = Noise.value(v3(time / 90 + s * 40, s * 77, 0)) * 0.12
            let shop = e % 256 >= 200 && model.objects[e / 256 - 1].name == "Building"   // shop windows stay lit
            let on = switches[e] ?? (shop || s + wobble < Float(late))
            let goal: Float = on ? (0.35 + 0.65 * (s * 7).truncatingRemainder(dividingBy: 1)) * max(0.25, lamps) : 0
            let old = levels[e] ?? 0, v = old + (goal - old) * (dt > 10 ? 1 : 0.6)
            levels[e] = v
            lightTable[e] = UInt8(clamp(v * 230, 0, 255))
        }
    }

    // MARK: Picture geometry

    func hit(_ uv: V2) -> SurfaceHit? {
        guard uv.x >= 0, uv.x < 1, uv.y >= 0, uv.y < 1 else { return nil }
        let i = analysis.size.index(uv)
        guard analysis.depth.depth[i] > 0 else { return nil }
        return SurfaceHit(cell: i, uv: uv, object: Int(analysis.mask.object[i]), material: analysis.mask.surface(i), position: analysis.depth.position[i], depth: analysis.depth.depth[i])
    }
    func object(_ id: Int) -> EnvironmentalObject? { id > 0 && id <= model.objects.count ? model.objects[id - 1] : nil }

    /// Picture position and depth of a world point.
    func project(_ p: V3) -> (uv: V2, depth: Float) {
        let d = p - configuration.camera.position, z = max(0.05, simd_dot(d, basis.forward))
        let x = simd_dot(d, basis.right) / simd_length_squared(basis.right) / z, y = simd_dot(d, basis.up) / simd_length_squared(basis.up) / z
        return (V2(x * 0.5 + 0.5, 0.5 - y * 0.5), z)
    }
    /// Metres covered by the picture's height at a depth.
    func metres(at depth: Float) -> Float { 2 * simd_length(basis.up) * depth }
    /// World direction of a picture direction (y down).
    func direction(_ v: V2) -> V3 { simd_normalize(basis.right) * v.x - simd_normalize(basis.up) * v.y }

    /// Volume that is lying, falling or being carried; used to check the ledger.
    var worldVolume: Double { snow.volume + particles.airborne }
}
