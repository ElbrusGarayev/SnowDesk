import simd
import XCTest
@testable import SnowDesk

final class SimulationTests: XCTestCase {
    private func fall(dt: Float, seconds: Float) -> (V2, V2) {
        var p = V2.zero, v = V2(40, -100)
        for _ in 0..<Int((seconds / dt).rounded()) {
            integrateParticle(position: &p, velocity: &v, air: V2(25, 0), accel: V2(0, 400), k: 8, dt: dt)
        }
        return (p, v)
    }

    func testParticleReachesTerminalVelocity() {
        let (_, v) = fall(dt: 1.0 / 60, seconds: 5)
        XCTAssertEqual(v.y, 400 / 8, accuracy: 0.01)
        XCTAssertEqual(v.x, 25, accuracy: 0.01)
    }

    func testMovementIsIndependentOfFrameRate() {
        let a = fall(dt: 1.0 / 15, seconds: 2), b = fall(dt: 1.0 / 60, seconds: 2), c = fall(dt: 1.0 / 240, seconds: 2)
        XCTAssertEqual(simd_distance(a.0, c.0), 0, accuracy: 0.05)
        XCTAssertEqual(simd_distance(b.0, c.0), 0, accuracy: 0.05)
    }

    func testClockRunsFixedStepsAndInterpolates() {
        var c = SimulationClock()
        XCTAssertEqual(c.advance(to: 10), 0)
        var steps = 0
        for i in 1...144 { steps += c.advance(to: 10 + Double(i) / 144) }
        XCTAssertEqual(steps, 60, accuracy: 1)
        XCTAssertTrue((0...1).contains(c.alpha))
        XCTAssertEqual(c.advance(to: 9), 0, "time never runs backwards")
        XCTAssertLessThanOrEqual(c.advance(to: 5000), 8, "a long sleep is skipped, not simulated")
    }

    func testWindFollowsDirectionAndStrength() {
        var calm = WindSystem(), right = WindSystem(), left = WindSystem()
        var sumR: Float = 0, sumL: Float = 0
        for _ in 0..<1200 {
            calm.step(WindParameters(direction: 1, strength: 0, gustFrequency: 0, gustIntensity: 0, randomChanges: false), dt: 1 / 60)
            right.step(WindParameters(direction: 1, strength: 2, gustFrequency: 0.5, gustIntensity: 0.5, randomChanges: false), dt: 1 / 60)
            left.step(WindParameters(direction: -1, strength: 2, gustFrequency: 0.5, gustIntensity: 0.5, randomChanges: false), dt: 1 / 60)
            sumR += right.velocity.x; sumL += left.velocity.x
        }
        XCTAssertEqual(simd_length(calm.velocity), 0, accuracy: 0.001)
        XCTAssertGreaterThan(sumR / 1200, 30)
        XCTAssertLessThan(sumL / 1200, -30)
    }

    func testTurbulenceIsBoundedAndSmooth() {
        let t = TurbulenceField()
        var previous = t.sample(V2(0, 300))
        for x in stride(from: Float(1), to: 3000, by: 1) {
            let v = t.sample(V2(x, 300))
            XCTAssertLessThan(simd_length(v), 6)
            XCTAssertLessThan(simd_distance(v, previous), 0.4)
            previous = v
        }
    }

    func testSnowfallIsVariedAndLimited() {
        let e = SimulationEngine.testing({ $0.performance.maxParticles = 300; $0.snowfall.density = 4 }, snowing: true)
        e.run(20)
        XCTAssertLessThanOrEqual(e.snow.count, 300)
        XCTAssertGreaterThan(e.snow.count, 250)
        var speeds = Set<Int>(), kinds = Set<SnowKind>()
        for i in 0..<e.snow.count { speeds.insert(Int(e.snow.items[i].velocity.y * 10)); kinds.insert(e.snow.items[i].kind) }
        XCTAssertGreaterThan(speeds.count, 80)
        XCTAssertGreaterThanOrEqual(kinds.count, 5)
    }

    func testPresetTransitionKeepsSnow() {
        let e = SimulationEngine.testing(snowing: true)
        e.pile(e.floor, height: 10)
        e.run(3)
        let mass = e.registry.totalMass
        var s = AppSettings()
        WeatherPreset.blizzard.apply(to: &s)
        e.apply(s)
        XCTAssertLessThan(e.weather.density, 1.5, "weather eases in, it does not jump")
        XCTAssertGreaterThanOrEqual(e.registry.totalMass, mass * 0.99)
        e.run(15)
        XCTAssertEqual(e.weather.density, 3.4, accuracy: 0.05)
    }

    func testSpatialIndexFindsExactlyTheRightSegments() {
        var rng = FastRandom(seed: 3)
        let segs = (0..<60).map { i -> CollisionSegment in
            let x = rng.range(-1500, 3000)
            return CollisionSegment(x0: x, x1: x + rng.range(5, 900), surface: i)
        }
        var index = SpatialIndex()
        index.rebuild(segs)
        for _ in 0..<2000 {
            let x = rng.range(-1800, 4200)
            var found = Set<Int>()
            index.forEach(at: x) { XCTAssertTrue(found.insert($0.surface).inserted) }
            XCTAssertEqual(found, Set(segs.filter { x >= $0.x0 && x <= $0.x1 }.map(\.surface)))
        }
    }

    func testFlakeLandsOnWindowAndOthersPass() {
        let e = SimulationEngine.testing(windows: [window(1, 400, 400, 600, 300)])
        var p = SnowParticle()
        p.position = V2(700, 300); p.previous = p.position; p.airResistance = 4; p.mass = 5; p.flags = .hitsWindows
        e.snow.add(p); e.ledger.added += 5
        p.position.x = 200; e.snow.add(p); e.ledger.added += 5
        e.run(12)
        XCTAssertEqual(e.window(1).field.totalMass, 5, accuracy: 0.01)
        XCTAssertEqual(e.floor.field.totalMass, 5, accuracy: 0.01)
        XCTAssertEqual(e.snow.count, 0)
    }

    func testCategoriesHaveDifferentDepthBehaviour() {
        var s = SnowfallSystem()
        var speed: [DepthLayer: (Float, Int)] = [:]
        for _ in 0..<4000 {
            let p = s.make(WeatherParameters(), style: .natural, massScale: 1)
            guard p.kind != .dust else { continue }
            let old = speed[p.layer] ?? (0, 0)
            speed[p.layer] = (old.0 + SimulationEngine.gravity / p.airResistance, old.1 + 1)
        }
        func mean(_ l: DepthLayer) -> Float { speed[l]!.0 / Float(speed[l]!.1) }
        XCTAssertLessThan(mean(.background), mean(.midground))
        XCTAssertLessThan(mean(.midground), mean(.foreground))
    }
}
