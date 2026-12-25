import CoreGraphics
import Foundation
import simd

/// Where all snow mass came from and went. Used for statistics and to verify conservation.
struct MassLedger {
    var added: Double = 0
    var melted: Double = 0
    var removed: Double = 0     // vacuumed, cleared, or compacted away at the height limit
    var escaped: Double = 0     // fell or blew off the desktop
    var expected: Double { added - melted - removed - escaped }
}

/// One-shot happenings since the audio system last looked.
struct SimulationEvents {
    var landing: Float = 0
    var avalanche: Float = 0
    var melting: Float = 0
}

/// Something that acts on the simulation every fixed step (tools, Magic Clean).
protocol SimulationActor: AnyObject {
    func step(_ engine: SimulationEngine, dt: Float)
}

/// Orchestrates the subsystems. Contains no UI, window-server or rendering code, and runs
/// headless in the tests.
final class SimulationEngine {
    static let gravity: Float = 400

    let snow: ParticlePool<SnowParticle>
    let emitter: SnowEmitter
    let effects = EffectSystem()
    let registry = SurfaceRegistry()

    private(set) var settings = AppSettings()
    private(set) var weather: WeatherParameters
    private var weatherTarget: WeatherParameters
    /// Condition chosen for a live wallpaper; replaces snowfall and wind of the settings.
    var weatherOverride: EnvironmentWeather.Values?
    /// What the live weather is easing towards.
    private var goal: WeatherParameters {
        guard let o = weatherOverride else { return weatherTarget }
        var w = weatherTarget
        w.density = o.density; w.fallSpeed = o.fallSpeed; w.turbulence = o.turbulence
        w.windStrength = o.strength; w.gustFrequency = o.gustFrequency; w.gustIntensity = o.gustIntensity
        return w
    }
    var wind = WindSystem()
    var turbulence = TurbulenceField()
    var snowfall = SnowfallSystem()
    var santa = SantaSystem()

    var displays: [DisplayInfo] = []
    var clock = SimulationClock()
    private(set) var time: Double = 0

    /// Natural snowfall on/off. Snow already in the air keeps falling.
    var isSnowing = true
    /// 0...1 share of the normal particle count, set by the performance system.
    var quality: Float = 1
    /// Rebuilt by tools on every step.
    var flows: [AirFlow] = []
    var tool: SimulationActor?
    var magic: MagicCleanJob?
    var ledger = MassLedger()
    var events = SimulationEvents()

    private var surfaceTime: Float = 0

    init(capacity: Int = 7000) {
        snow = ParticlePool(capacity: capacity, placeholder: SnowParticle())
        emitter = SnowEmitter(pool: snow)
        weather = WeatherParameters(settings)
        weatherTarget = weather
        registry.maxWindowHeight = settings.accumulation.maxWindowHeight
    }

    // MARK: Configuration

    func apply(_ s: AppSettings, immediately: Bool = false) {
        settings = s
        weatherTarget = WeatherParameters(s)
        if immediately { weather = weatherTarget }
        let a = s.accumulation
        // "Unlimited" still has a ceiling, so geometry and memory stay bounded.
        registry.maxWindowHeight = a.unlimited ? 160 : a.maxWindowHeight
        registry.maxFloorHeight = a.unlimited ? 420 : a.maxFloorHeight
        registry.forEachStored { surface in
            surface.field.baseDensity = a.snowDensity
            surface.field.refreshAll()
        }
    }

    var airborneMass: Double {
        var m: Double = 0
        for i in 0..<snow.count { m += Double(snow.items[i].mass) }
        return m
    }

    // MARK: Stepping

    /// Runs as many fixed steps as needed to reach `now`. Safe to call once per display.
    func advance(to now: Double) {
        let n = clock.advance(to: now)
        for _ in 0..<n { step(Float(clock.step)) }
    }

    func step(_ dt: Float) {
        time += Double(dt)
        weather.ease(to: goal, 1 - exp(-dt / 2.2))
        wind.step(WindParameters(direction: weather.windDirection, strength: weather.windStrength,
                                 gustFrequency: weather.gustFrequency, gustIntensity: weather.gustIntensity,
                                 randomChanges: settings.wind.randomChanges), dt: dt)
        turbulence.advance(dt * (0.6 + 0.4 * weather.turbulence))

        let maximum = min(settings.performance.maxParticles, snow.capacity)
        if isSnowing {
            ledger.added += Double(snowfall.spawn(displays: displays, weather: weather, style: settings.snowfall.style,
                                                  wind: wind.velocity, quality: max(0.1, quality),
                                                  massScale: settings.accumulation.speed, maximum: maximum, pool: snow, dt: dt))
        }

        flows.removeAll(keepingCapacity: true)
        tool?.step(self, dt: dt)
        if let job = magic {
            job.step(self, dt: dt)
            if job.isFinished { magic = nil; wind.override = .zero }
        }

        moveParticles(dt)
        santa.step(dt: dt, displays: displays, isWelcome: isSnowing && settings.general.santa, effects: effects)
        effects.step(dt: dt, wind: wind.velocity, turbulence: turbulence)

        for s in registry.surfaces where s.isActive {
            events.avalanche += WindowInertiaSystem.step(s, now: time, emitter: emitter, effects: effects, dt: dt)
        }
        surfaceTime += dt
        // Settled snow changes slowly; it needs the full rate only while a tool touches it.
        if surfaceTime >= (tool != nil || magic != nil ? 1.0 / 60 : 1.0 / 15) - 1e-4 {
            stepSurfaces(surfaceTime)
            surfaceTime = 0
        }
    }

    private func moveParticles(_ dt: Float) {
        guard let world = displays.map(\.frame).reduce(nil as CGRect?, { $0?.union($1) ?? $1 }) else { snow.removeAll(); return }
        let bottom = Float(world.maxY) + 60
        let minX = Float(world.minX) - Float(world.width) * 1.3, maxX = Float(world.maxX) + Float(world.width) * 1.3
        let accel = V2(0, Self.gravity * weather.gravity)
        let turb = 15 * weather.turbulence * (1 + wind.gust * 0.6)
        let accumulate = settings.accumulation.enabled
        let base = wind.velocity

        var i = 0
        while i < snow.count {
            let p = snow.items + i
            p.pointee.age += dt
            p.pointee.previous = p.pointee.position
            let pos = p.pointee.position

            var air = base * p.pointee.windSensitivity
            if p.pointee.kind != .chunk {
                air += turbulence.sample(pos) * (turb * p.pointee.turbulenceSensitivity)
            }
            for f in flows {
                let s = f.strength(at: pos)
                guard s > 0 else { continue }
                air += f.velocity(at: pos, strength: s) * (p.pointee.kind == .chunk ? 0.75 : 1)
                    + turbulence.sample(pos * 3) * (abs(f.speed) * s * 0.12)
                if f.heat > 0 {
                    let melt = min(p.pointee.mass, f.heat * s * dt * 0.06 * (1 + p.pointee.mass * 0.05))
                    let left = p.pointee.mass - melt
                    ledger.melted += Double(melt)
                    p.pointee.size *= sqrt(max(0, left / max(p.pointee.mass, 1e-5)))
                    p.pointee.mass = left
                    if effects.rng.chance(melt * 0.05) { effects.droplet(at: pos, velocity: p.pointee.velocity * 0.4) }
                }
            }
            if p.pointee.mass <= 1e-4 || p.pointee.size < 0.3 {
                ledger.melted += Double(p.pointee.mass)
                snow.remove(at: i)
                continue
            }

            let v0 = p.pointee.velocity
            integrateParticle(position: &p.pointee.position, velocity: &p.pointee.velocity, air: air, accel: accel,
                              k: p.pointee.airResistance, dt: dt)
            p.pointee.acceleration = (p.pointee.velocity - v0) / dt
            p.pointee.rotation += p.pointee.angularVelocity * dt

            let q = p.pointee.position
            if q.y > bottom || q.x < minX || q.x > maxX || p.pointee.age > p.pointee.lifetime {
                ledger.escaped += Double(p.pointee.mass)
                snow.remove(at: i)
                continue
            }
            if accumulate, !p.pointee.flags.contains(.ghost),
               let s = CollisionSystem.landing(of: p.pointee, in: registry, dt: dt) {
                land(p.pointee, on: s)
                snow.remove(at: i)
                continue
            }
            i += 1
        }
    }

    private func land(_ particle: SnowParticle, on s: SnowSurface) {
        var p = particle
        if p.kind == .chunk {
            events.landing += p.mass
            // A heavy lump bursts: some of it splashes back up as powder.
            let impact = simd_length(p.velocity)
            if impact > 160 {
                let splash = p.mass * min(0.3, impact / 2500)
                let at = V2(p.position.x, s.surfaceY(p.position.x) - 3)
                let out = emitter.powder(mass: splash, at: at, spread: V2(p.size * 0.5, 1),
                                         velocity: V2(p.velocity.x * 0.3, -impact * 0.18), jitter: 45, grain: 5)
                p.mass -= out
                effects.dustPuff(at: at, velocity: V2(p.velocity.x * 0.2, -20), scale: clamp(p.size / 14, 0.5, 1.6))
            }
        } else if p.kind == .powder {
            events.landing += p.mass * 0.1
        }
        SnowDepositSystem.land(p, on: s)
    }

    private func stepSurfaces(_ dt: Float) {
        let a = settings.accumulation
        let p = AvalancheParameters(sensitivity: a.avalancheSensitivity, wind: wind.velocity.x, erosion: a.windErosion)
        for s in registry.surfaces where s.isActive && s.field.maximumHeight > 0 {
            let melted = SnowMeltingSystem.step(s, naturalRate: a.naturalMelting / 60, effects: effects, dt: dt)
            ledger.melted += Double(melted)
            events.melting += melted
            let ev = AvalancheSystem.step(s, p, emitter: emitter, dt: dt)
            ledger.removed += Double(ev.removed)
            events.avalanche += ev.avalancheMass
            SnowCompactionSystem.step(s, rate: a.compaction, dt: dt)
        }
    }

    // MARK: Operations used by tools and the app

    /// Adds new snow to the world (sprayer).
    func spray(mass: Float, at p: V2, velocity: V2, jitter: Float) {
        ledger.added += Double(emitter.powder(mass: mass, at: p, spread: V2(4, 4), velocity: velocity, jitter: jitter, grain: 2.6))
    }

    /// Removes a surface's remaining snow from the world.
    func erase(_ s: SnowSurface) {
        ledger.removed += Double(s.field.totalMass)
        s.field.clear()
    }

    func forgetClosedWindows(exists: (CGWindowID) -> Bool) {
        ledger.removed += Double(registry.pruneDormant(exists: exists))
    }

    func startMagic(_ job: MagicCleanJob) {
        wind.override = .zero
        magic = job
    }

    /// True when nothing on screen moves, so rendering can stop.
    var isIdle: Bool {
        snow.count == 0 && effects.pool.count == 0 && tool == nil && magic == nil && santa.flight == nil
            && (!isSnowing || goal.density <= 0.001)
            && !registry.surfaces.contains { $0.hasSnow }
    }
}
