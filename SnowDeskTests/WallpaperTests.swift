import AppKit
import Metal
import XCTest
@testable import SnowDesk

/// A small, real bake of a scene, shared by the tests of one process.
private enum Baked {
    static let device = MTLCreateSystemDefaultDevice()
    static let gpu: EnvironmentGPU? = device.flatMap { d in d.makeCommandQueue().flatMap { try? EnvironmentGPU(device: d, queue: $0) } }
    static var budget: WallpaperQuality.Budget {
        var b = WallpaperQuality.eco.budget
        b.shadowSize = 1024; b.skyDirections = 12
        return b
    }
    private static var renderers: [String: (WallpaperRenderer, SceneModel, WallpaperScene)] = [:]

    /// A fresh engine every time; the surface maps are reused.
    static func scene(_ id: String) throws -> (WallpaperRenderer, EnvironmentEngine) {
        guard let gpu else { throw XCTSkip("no Metal device") }
        let c = try SceneConfiguration.load(id)
        if renderers[id] == nil {
            let s = try XCTUnwrap(SceneCatalog.make(id)), m = SceneModel()
            s.build(m)
            renderers[id] = (try WallpaperRenderer(gpu: gpu, model: m, configuration: c, aspect: 1.54, pixelWidth: 900, budget: budget), m, s)
        }
        let r = renderers[id]!
        // Scenes keep running state, so every engine gets its own, built from the same geometry.
        let s = SceneCatalog.make(id)!, m = SceneModel()
        s.build(m)
        return (r.0, EnvironmentEngine(scene: s, configuration: c, model: m, analysis: r.0.analysis, aspect: 1.54))
    }

    static func picture(_ r: WallpaperRenderer, _ e: EnvironmentEngine) throws -> [UInt8] {
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: EnvironmentGPU.output, width: 320, height: 208, mipmapped: false)
        d.usage = [.renderTarget, .shaderRead]; d.storageMode = .shared
        let t = try XCTUnwrap(r.gpu.device.makeTexture(descriptor: d)), cb = try XCTUnwrap(r.gpu.queue.makeCommandBuffer())
        try r.encode(e, to: t, into: cb)
        cb.commit(); cb.waitUntilCompleted()
        XCTAssertNil(cb.error)
        var out = [UInt8](repeating: 0, count: 320 * 208 * 4)
        t.getBytes(&out, bytesPerRow: 1280, from: MTLRegionMake2D(0, 0, 320, 208), mipmapLevel: 0)
        return out
    }
    static func difference(_ a: [UInt8], _ b: [UInt8]) -> Double { zip(a, b).reduce(0.0) { $0 + abs(Double($1.0) - Double($1.1)) } / Double(a.count) }
}

private let calm = SharedWeather(wind: .zero, gust: 0, turbulence: 0, snowfall: 0, air: AirState(temperature: -6, humidity: 0.5, fog: 0.1, cloud: 0.3, storm: 0))

private extension EnvironmentEngine {
    func run(_ seconds: Float, _ w: SharedWeather = calm, dt: Float = 1 / 30, _ each: () -> Void = {}) {
        for _ in 0..<Int(seconds / dt) { each(); step(w, time: TimeSettings(), dt: dt) }
    }
    /// A cell with plenty of snow on a material, not on a plant.
    func snowy(_ m: Set<SurfaceMaterial>? = nil) -> Int? {
        snow.active.map(Int.init).filter { i in
            let uv = analysis.size.uv(i)
            return !analysis.mask.plant[i] && uv.x > 0.15 && uv.x < 0.85 && uv.y < 0.92 && (m?.contains(analysis.mask.surface(i)) ?? true)
        }.max { snow.snow[$0] < snow.snow[$1] }
    }
}

final class WallpaperSceneTests: XCTestCase {
    func testAllFiveScenesAreCompleteAndDifferent() throws {
        XCTAssertEqual(SceneCatalog.ids, ["AlpineCabin", "WinterKyoto", "NordicAurora", "NewYorkWinter", "FrozenForest"])
        var pictures: [(String, [UInt8])] = [], shapes = Set<Int>()
        for id in SceneCatalog.ids {
            let (r, e) = try Baked.scene(id)
            XCTAssertFalse(e.configuration.title.isEmpty)
            for f in ["preview.jpg", "motion.jpg"] { XCTAssertNotNil(SceneConfiguration.url(id, f), "\(id)/\(f)") }
            XCTAssertLessThanOrEqual(e.model.objects.count, 126, id)
            XCTAssertGreaterThan(Set(e.analysis.mask.material).count, 4, "\(id) shows several materials")
            XCTAssertGreaterThan(e.snow.volume, 1, "\(id) starts with snow")
            shapes.insert(e.model.batches.reduce(0) { $0 + $1.mesh.indices.count * $1.instances.count })
            e.run(1)
            let p = try Baked.picture(r, e)
            let mean = p.reduce(0.0) { $0 + Double($1) } / Double(p.count)
            XCTAssertGreaterThan(mean, 25, "\(id) is not black"); XCTAssertLessThan(mean, 235, "\(id) is not white")
            for (other, q) in pictures { XCTAssertGreaterThan(Baked.difference(p, q), 15, "\(id) is not a variant of \(other)") }
            pictures.append((id, p))
        }
        XCTAssertEqual(shapes.count, 5, "every scene has its own geometry")
    }

    func testScenesMoveWithoutMovingAsAWhole() throws {
        for id in SceneCatalog.ids {
            let (r, e) = try Baked.scene(id)
            e.run(1)
            let a = try Baked.picture(r, e)
            e.run(3, SharedWeather(wind: V2(45, 0), gust: 0.4, snowfall: 0, air: e.configuration.weather.values!.air))
            let b = try Baked.picture(r, e)
            var moved = 0, still = 0
            for i in stride(from: 0, to: a.count, by: 4) {
                let d = (0..<3).map { abs(Int(a[i + $0]) - Int(b[i + $0])) }.max()!
                if d > 12 { moved += 1 }
                if d < 5 { still += 1 }
            }
            XCTAssertGreaterThan(moved, 60, "\(id) is alive")
            XCTAssertGreaterThan(Double(still) / Double(a.count / 4), 0.3, "\(id): rigid things stay where they are")
        }
    }

    func testSnowIsConserved() throws {
        let (_, e) = try Baked.scene("AlpineCabin")
        let hand = EnvironmentInteractionManager(engine: e)
        var w = calm
        w.snowfall = 2; w.wind = V2(40, 0); w.gust = 0.5
        let at = e.analysis.size.uv(try XCTUnwrap(e.snowy()))
        e.isTouched = true
        e.run(6, w) {
            var t = EnvironmentInteractionManager.ToolStep(kind: .leafBlower, uv: at)
            t.isDown = true; t.activation = 1
            hand.step(t, dt: 1 / 30)
        }
        let s = e.snow
        XCTAssertEqual(e.worldVolume, s.added - s.melted - s.removed, accuracy: max(1, s.added) * 0.01)
        XCTAssertGreaterThan(s.removed + s.melted, 0)
    }

    /// A slab of snow leaving a slope must not drag along what lies on level ground.
    func testSnowOnLevelGroundStaysInCalmWeather() throws {
        for id in SceneCatalog.ids {
            let (_, e) = try Baked.scene(id), a = e.analysis
            let level = e.snow.active.map(Int.init).filter { !a.mask.plant[$0] && a.depth.up[$0] > 0.985 && a.depth.depth[$0] < 60 && e.snow.snow[$0] > 0.02 }
            XCTAssertGreaterThan(level.count, 500, id)
            let before = level.map { e.snow.snow[$0] }
            let c = EnvironmentalSnowSystem.Conditions(snowfall: 0, speed: 1, air: calm.air, wind: 0, gust: 0)
            for _ in 0..<1200 {     // ten minutes at the resting rate
                e.snow.step(c, dt: 0.5)
                for f in e.snow.falling { e.snow.lose(f.volume) }
                e.snow.falling.removeAll()
            }
            let bare = zip(level, before).filter { e.snow.snow[$0] < $1 * 0.5 }.count
            print("LEVEL \(id): \(bare) of \(level.count) level cells lost their snow")
            XCTAssertLessThan(Double(bare), Double(level.count) * 0.005, id)
        }
    }

    func testSprayerAndMagicClean() throws {
        let (_, e) = try Baked.scene("FrozenForest")
        let hand = EnvironmentInteractionManager(engine: e), cell = try XCTUnwrap(e.snowy()), at = e.analysis.size.uv(cell)
        hand.startMagic(.wave)
        e.run(4) { hand.stepMagic(1 / 30) }
        XCTAssertFalse(hand.isMagicRunning)
        XCTAssertLessThan(e.snow.snow[cell], 0.002)
        e.run(3) {
            var t = EnvironmentInteractionManager.ToolStep(kind: .sprayer, uv: at - V2(0.05, 0))
            t.isDown = true; t.activation = 1; t.power = 1
            hand.step(t, dt: 1 / 30)
        }
        XCTAssertGreaterThan(e.snow.snow[cell], 0.02)
    }

    func testMaterialsHoldSnowDifferently() throws {
        let (_, e) = try Baked.scene("NewYorkWinter")
        var best: [UInt8: Float] = [:]
        for i in 0..<e.analysis.size.count where e.analysis.depth.depth[i] > 0 { best[e.analysis.mask.material[i]] = max(best[e.analysis.mask.material[i]] ?? 0, e.snow.capacity[i]) }
        XCTAssertGreaterThan(Set(best.values.map { Int($0 * 1000) }).count, 3)
        if let w = best[UInt8(SurfaceMaterial.water.rawValue)] { XCTAssertEqual(w, 0, accuracy: 0.001, "open water carries no snow") }
    }

    func testLampsAreSwitchedOneByOne() throws {
        let (_, e) = try Baked.scene("AlpineCabin")
        let lamp = try XCTUnwrap(e.model.objects.first { if case .lamp = $0.kind { return true } else { return false } })
        guard case .lamp(let l) = lamp.kind, let light = l.first else { return XCTFail() }
        e.run(1)
        XCTAssertGreaterThan(e.level(object: lamp.id, light: light), 0.3)
        e.toggle(object: lamp.id, light: light)
        e.run(2)
        XCTAssertLessThan(e.level(object: lamp.id, light: light), 0.05)
    }

    func testClickingTheSkySendsAMeteor() throws {
        let (_, e) = try Baked.scene("NordicAurora")
        EnvironmentInteractionManager(engine: e).click(V2(0.4, 0.2))
        XCTAssertGreaterThanOrEqual(e.meteor.w, 0)
        e.run(3)
        XCTAssertLessThan(e.meteor.w, 0)
    }

    func testStateSurvivesARelaunchAndAbsenceIsBounded() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("SnowDeskState-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = WallpaperStateStore(directory: dir), (_, e) = try Baked.scene("AlpineCabin"), cell = try XCTUnwrap(e.snowy())
        e.snow.forEach(around: e.analysis.size.uv(cell), radius: 8) { i, _ in e.snow.melt(i, 10) }
        e.toggle(object: 1, light: 1)
        store.save(WallpaperStateStore.capture(e), wallpaper: "AlpineCabin", display: "A/B")
        XCTAssertNil(store.load(wallpaper: "AlpineCabin", display: "other"))
        var s = try XCTUnwrap(store.load(wallpaper: "AlpineCabin", display: "A/B"))

        let (_, again) = try Baked.scene("AlpineCabin")
        WallpaperStateStore.restore(s, into: again, offline: (1, 1))
        XCTAssertLessThan(again.snow.snow[cell], 0.001, "a quick restart shows the cleared place")
        XCTAssertEqual(again.snow.volume, e.snow.volume, accuracy: e.snow.volume * 0.02)
        XCTAssertEqual(again.switches, e.switches)

        // A year away costs one step and never overfills anything.
        s.savedAt = Date().addingTimeInterval(-365 * 86400)
        let (_, late) = try Baked.scene("AlpineCabin"), began = Date()
        WallpaperStateStore.restore(s, into: late, offline: (1, 1))
        XCTAssertLessThan(Date().timeIntervalSince(began), 0.5)
        XCTAssertGreaterThan(late.snow.snow[cell], 0.01)
        XCTAssertLessThanOrEqual(late.snow.snow[cell], late.snow.capacity[cell])
        store.forgetAll()
        XCTAssertNil(store.load(wallpaper: "AlpineCabin", display: "A/B"))
    }
}

final class WallpaperToolTests: XCTestCase {
    func testEveryToolRevealsTheSurfaceAndSnowReturns() throws {
        for kind in ToolKind.allCases where kind != .sprayer && kind != .magicClean {
            let (_, e) = try Baked.scene("WinterKyoto")
            let hand = EnvironmentInteractionManager(engine: e), cell = try XCTUnwrap(e.snowy([.soil, .stone, .wood])), at = e.analysis.size.uv(cell)
            let before = e.snow.snow[cell]
            XCTAssertGreaterThan(before, 0.02)
            e.isTouched = true
            var time: Float = 0
            e.run(5) {
                time += 1 / 30
                var t = EnvironmentInteractionManager.ToolStep(kind: kind, uv: at - V2(0.03, 0))
                if kind == .broom || kind == .shovel || kind == .vacuum { t.uv = at + V2(sin(time * 4) * 0.02, 0); t.velocity = V2(cos(time * 4) * 0.13, 0) }
                t.isDown = true; t.activation = 1; t.power = 1
                hand.step(t, dt: 1 / 30)
            }
            let after = e.snow.snow[cell]
            XCTAssertLessThan(after, before * 0.5, "\(kind) uncovers what is below")
            e.isTouched = false
            hand.putAway()
            var w = calm
            w.snowfall = 3; w.accumulationSpeed = 16
            // Heated ground has to cool down first, so give it time.
            for _ in 0..<40 where e.snow.snow[cell] <= after + 0.004 { e.run(7.5, w, dt: 0.25) }
            XCTAssertGreaterThan(e.snow.snow[cell], after + 0.004, "snow returns after \(kind)")
        }
    }
}

final class WallpaperLogicTests: XCTestCase {
    func testWeatherIsSharedWithTheDesktopAndKeepsSnow() {
        let e = SimulationEngine.testing({ $0.snowfall.density = 0.5; $0.wind.strength = 0.2 }, snowing: true), m = WeatherManager()
        e.pile(e.floor, height: 20)
        let mass = e.floor.field.totalMass, c = try! SceneConfiguration.load("WinterKyoto")
        _ = m.shared(for: c, engine: e, isSnowing: true, dt: 1 / 60)
        m.select(.blizzard)
        e.weatherOverride = m.override
        var air: Float = 0
        for i in 0..<600 {
            e.step(1 / 60)
            let s = m.shared(for: c, engine: e, isSnowing: true, dt: 1 / 60)
            if i == 1 { XCTAssertLessThan(s.air.storm, 0.99); air = s.air.storm }
            XCTAssertEqual(s.wind, e.wind.velocity, "one wind for both worlds")
        }
        XCTAssertGreaterThan(air, 0)
        XCTAssertGreaterThan(e.weather.density, 3)
        XCTAssertGreaterThan(e.floor.field.totalMass, mass * 0.9, "changing the weather removes no snow")
        e.weatherOverride = nil
        e.run(15)
        XCTAssertEqual(e.weather.density, 0.5, accuracy: 0.05, "the user's settings are untouched")
    }

    func testAirChangesGradually() {
        let e = SimulationEngine.testing(), m = WeatherManager(), c = try! SceneConfiguration.load("NordicAurora")
        m.select(.clear)
        let a = m.shared(for: c, engine: e, isSnowing: true, dt: 1 / 30).air.fog
        m.select(.foggyMorning)
        let b = m.shared(for: c, engine: e, isSnowing: true, dt: 1 / 30).air.fog
        XCTAssertLessThan(b - a, 0.05)
        var last = b
        for _ in 0..<900 { last = m.shared(for: c, engine: e, isSnowing: true, dt: 1 / 30).air.fog }
        XCTAssertGreaterThan(last, 0.85)
    }

    func testAutomaticWeatherWalksItsTimeline() {
        let m = WeatherManager()
        m.stageMinutes = 1
        m.select(.automatic)
        var seen = [m.current]
        for _ in 0..<(60 * 7) { m.step(dt: 1); if seen.last != m.current { seen.append(m.current) } }
        XCTAssertEqual(Array(seen.prefix(6)), EnvironmentWeather.timeline)
    }

    func testDayCycle() {
        var c = DayNightCycle()
        c.step(mode: .cycle, signature: 20, fixed: 0, cycleMinutes: 10, dt: 1)
        for _ in 0..<600 { c.step(mode: .cycle, signature: 20, fixed: 0, cycleMinutes: 10, dt: 1) }
        XCTAssertEqual(c.hour, 20, accuracy: 0.1, "one day in ten minutes")
        c.step(mode: .midnight, signature: 20, fixed: 0, cycleMinutes: 10, dt: 1)
        XCTAssertGreaterThan(c.hour, 19, "time moves, it does not jump")
        for _ in 0..<60 { c.step(mode: .midnight, signature: 20, fixed: 0, cycleMinutes: 10, dt: 1) }
        XCTAssertLessThan(min(c.hour, 24 - c.hour), 0.1)
        let air = AirState(), noon = AtmosphericLighting.at(hour: 12, air: air), night = AtmosphericLighting.at(hour: 0, air: air)
        XCTAssertGreaterThan(noon.sunPower, night.sunPower)
        XCTAssertGreaterThan(night.lamps, noon.lamps)
        XCTAssertGreaterThan(night.stars, noon.stars)
        for h in stride(from: Float(0), to: 24, by: 0.05) {
            let a = AtmosphericLighting.at(hour: h, air: air), b = AtmosphericLighting.at(hour: (h + 0.05).truncatingRemainder(dividingBy: 24), air: air)
            XCTAssertLessThan(abs(a.exposure - b.exposure), 0.05, "no jump at \(h)")
        }
    }

    func testVisibilityAndBudgets() {
        let f = testDisplay.frame
        XCTAssertEqual(WallpaperVisibilityManager.coverage(of: f, windows: []), 0)
        XCTAssertEqual(WallpaperVisibilityManager.coverage(of: f, windows: [window(1, 0, 0, 756, 982)]), 0.5, accuracy: 0.03)
        XCTAssertEqual(WallpaperVisibilityManager.coverage(of: f, windows: [window(1, -10, -10, 1600, 1100)]), 1)
        XCTAssertTrue(WallpaperVisibilityManager.isCovered(CGPoint(x: 50, y: 50), windows: [window(1, 0, 0, 200, 200)]))
        XCTAssertFalse(WallpaperVisibilityManager.isCovered(CGPoint(x: 500, y: 50), windows: [window(1, 0, 0, 200, 200)]))

        var i = WallpaperVisibilityManager.Input()
        XCTAssertEqual(WallpaperVisibilityManager.activity(i), .animated)
        XCTAssertEqual(WallpaperVisibilityManager.budget(i).fps, 30)
        i.isInteracting = true
        XCTAssertEqual(WallpaperVisibilityManager.budget(i).fps, 60)
        i.isInteracting = false; i.coverage = 1
        XCTAssertEqual(WallpaperVisibilityManager.activity(i), .covered)
        i.coverage = 0; i.power.onBattery = true; i.settings.staticOnBattery = true
        XCTAssertEqual(WallpaperVisibilityManager.activity(i), .still)
        i.power.locked = true
        XCTAssertEqual(WallpaperVisibilityManager.activity(i), .covered)
        i = .init()
        for (q, fps) in [(WallpaperQuality.eco, Float(15)), (.balanced, 30), (.ultra, 60)] { i.settings.quality = q; XCTAssertEqual(WallpaperVisibilityManager.budget(i).fps, fps) }
        i.settings.quality = .automatic; i.isThrottled = true
        XCTAssertLessThan(WallpaperVisibilityManager.budget(i).scale, 2)
        i.power.lowPowerMode = true
        XCTAssertEqual(WallpaperVisibilityManager.tier(i.settings, power: i.power), .eco)
    }

    func testScheduleRotationAndDisplays() {
        var w = WallpaperSettings()
        XCTAssertEqual(w.mode, .desktopSnow, "nothing changes for existing users")
        XCTAssertNil(w.scheduled(hour: 9))
        w.scheduleEnabled = true
        w.schedule = [.init(hour: 18, wallpaper: "NewYorkWinter"), .init(hour: 7, wallpaper: "FrozenForest")]
        XCTAssertEqual(w.scheduled(hour: 9), "FrozenForest")
        XCTAssertEqual(w.scheduled(hour: 18), "NewYorkWinter")
        XCTAssertEqual(w.scheduled(hour: 3), "NewYorkWinter", "still last evening's")
        for r in 0..<4 { XCTAssertNotEqual(w.next(after: "AlpineCabin", random: { _ in r }), "AlpineCabin") }
        w.rotateRandomly = false
        XCTAssertEqual(w.next(after: "FrozenForest"), "AlpineCabin")
        w.favorites = ["NordicAurora", "WinterKyoto"]; w.rotateFavoritesOnly = true
        XCTAssertEqual(w.next(after: "WinterKyoto"), "NordicAurora")
        w.perDisplay = ["a": "NordicAurora", "b": ""]
        XCTAssertEqual(w.wallpaper(on: "a"), "NordicAurora"); XCTAssertNil(w.wallpaper(on: "b")); XCTAssertEqual(w.wallpaper(on: "c"), "AlpineCabin")
    }

    func testSettingsPersistAndOldOnesStillLoad() throws {
        let name = "SnowDeskTests.wallpaper", d = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { d.removePersistentDomain(forName: name) }
        // Written by version 1, which knew nothing about wallpapers.
        d.set(Data(#"{"snowfall":{"density":2.5},"preset":"custom"}"#.utf8), forKey: PreferencesStore.key)
        let old = PreferencesStore(defaults: d)
        XCTAssertEqual(old.settings.snowfall.density, 2.5)
        XCTAssertEqual(old.settings.wallpaper, WallpaperSettings())
        XCTAssertEqual(old.settings.shortcut(.interact)?.keyCode, 13)
        old.settings.wallpaper.mode = .immersive
        old.settings.wallpaper.selected = "NordicAurora"
        old.settings.wallpaper.environments["NordicAurora"] = { var e = SceneEnvironment(); e.weather = .freezingNight; e.time = .cycle; return e }()
        old.save()
        XCTAssertEqual(PreferencesStore(defaults: d).settings.wallpaper, old.settings.wallpaper)
        // A condition from a future version falls back instead of discarding everything.
        let e = try JSONDecoder().decode(SceneEnvironment.self, from: Data(#"{"weather":"volcano","time":"sunset"}"#.utf8))
        XCTAssertEqual(e.weather, .followDesktop); XCTAssertEqual(e.time, .sunset)
    }

    @MainActor func testWindowsStayBelowIconsAndTakeNoInput() throws {
        let screen = try XCTUnwrap(NSScreen.main), w = WallpaperWindow(screen: screen)
        XCTAssertTrue(w.ignoresMouseEvents)
        XCTAssertFalse(w.canBecomeKey)
        XCTAssertLessThan(w.level.rawValue, Int(CGWindowLevelForKey(.desktopIconWindow)))
        XCTAssertEqual(w.level.rawValue, Int(CGWindowLevelForKey(.desktopWindow)))
        let c = InteractionWindow(screen: screen, view: InteractionView())
        XCTAssertGreaterThan(c.level.rawValue, Int(CGWindowLevelForKey(.desktopIconWindow)))
        XCTAssertLessThan(c.level.rawValue, NSWindow.Level.normal.rawValue, "application windows stay in front")
        w.close(); c.close()
    }

    /// Without snow in front, windows hold none and no new flakes appear.
    func testWeatherOverrideCanClearTheSky() {
        let e = SimulationEngine.testing({ $0.snowfall.density = 1 }, snowing: true)
        e.weatherOverride = EnvironmentWeather.clear.values
        e.run(90)
        XCTAssertLessThan(e.weather.density, 0.01)
        XCTAssertLessThanOrEqual(e.snow.count, 2, "only a last hovering flake")
    }
}
