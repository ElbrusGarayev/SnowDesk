import simd
import XCTest
@testable import SnowDesk

final class AccumulationTests: XCTestCase {
    func testDepositConservesMassEverywhere() {
        var f = SnowHeightField(count: 50)
        var rng = FastRandom()
        var total: Float = 0
        for _ in 0..<500 {
            let m = rng.range(0.1, 40)
            total += m
            f.deposit(m, at: rng.range(-20, 220), radius: rng.range(1, 60))
        }
        XCTAssertEqual(f.totalMass, total, accuracy: total * 1e-4)
        XCTAssertTrue(f.mass.allSatisfy { $0 >= 0 })
    }

    func testDepositSpreadsToNeighbours() {
        var f = SnowHeightField(count: 40)
        f.deposit(100, at: 80, radius: 16)
        XCTAssertGreaterThan(f.height[20], f.height[17])
        XCTAssertGreaterThan(f.height[17], 0)
        XCTAssertEqual(f.height[5], 0)
    }

    func testSlideAndRemapConserveMass() {
        var f = SnowHeightField(count: 60)
        for i in 0..<60 { f.add(Float(i % 7) * 3 + 1, to: i, compaction: 0.2) }
        let before = f.totalMass
        let a = f.slide(37), b = f.slide(-81)
        XCTAssertEqual(f.totalMass + a.right + b.left, before, accuracy: 0.05)
        XCTAssertGreaterThan(a.right, 0)
        let mid = f.totalMass
        let lost = f.remap(offset: -50.5, newCount: 30)
        XCTAssertEqual(f.totalMass + lost.left + lost.right, mid, accuracy: 0.05)
        XCTAssertGreaterThan(lost.left, 0)
    }

    func testRemapKeepsWorldPosition() {
        let s = SnowSurface(kind: .window(1), originX: 100, topY: 300, width: 400)
        s.field.add(400, to: 50)
        let x = s.originX + s.field.center(50)
        _ = s.resize(x: 60, y: 300, width: 440)
        let peak = s.field.height.indices.max { s.field.height[$0] < s.field.height[$1] }!
        XCTAssertEqual(s.originX + s.field.center(peak), x, accuracy: 4.1)
    }

    func testSteepSlopeRelaxesAndConservesMass() {
        let s = SnowSurface(kind: .floor(1), originX: 0, topY: 900, width: 800)
        for i in 95..<105 { s.field.add(80 * 4, to: i) }
        s.field.refreshAll()
        let before = s.field.totalMass
        for _ in 0..<600 { AvalancheSystem.relax(s, sensitivity: 1, dt: 1 / 15); s.field.refreshAll() }
        XCTAssertEqual(s.field.totalMass, before, accuracy: before * 0.001)
        XCTAssertLessThan(s.field.maximumHeight, 50)
        XCTAssertLessThan(s.field.slope.map(abs).max()!, 1.4)
    }

    func testAvalancheReleasesSnowAndConservesMass() {
        let e = SimulationEngine.testing(windows: [window(1, 300, 300, 800, 400)])
        let s = e.window(1)
        e.pile(s, height: 30)
        let released = AvalancheSystem.detach(s, center: 100, halfWidth: 10, fraction: 0.6, velocity: .zero, emitter: e.emitter)
        XCTAssertGreaterThan(released, 200)
        XCTAssertGreaterThan(e.snow.count, 5)
        XCTAssertEqual(e.worldMass, e.ledger.expected, accuracy: 1)
    }

    func testOverfullWindowSpillsToTheFloor() {
        let e = SimulationEngine.testing(windows: [window(1, 300, 300, 800, 400)])
        e.pile(e.window(1), height: 90)
        e.run(40)
        XCTAssertLessThan(e.window(1).field.averageHeight, 42)
        XCTAssertGreaterThan(e.floor.field.totalMass, 5000)
        XCTAssertEqual(e.worldMass, e.ledger.expected, accuracy: e.ledger.added * 0.002)
    }

    func testMassIsConservedDuringALongStorm() {
        let e = SimulationEngine.testing({ WeatherPreset.blizzard.apply(to: &$0) }, windows: [window(1, 200, 250, 700, 500), window(2, 600, 500, 700, 300)], snowing: true)
        e.run(240)
        XCTAssertGreaterThan(e.registry.totalMass, 500)
        XCTAssertEqual(e.worldMass, e.ledger.expected, accuracy: max(5, e.ledger.added * 0.002))
    }

    func testThickSnowMeltsSlowerThanThin() {
        func time(_ h: Float) -> Float {
            let s = SnowSurface(kind: .floor(1), originX: 0, topY: 900, width: 200)
            for i in 0..<s.field.count { s.field.add(h * 4, to: i) }
            let fx = EffectSystem()
            var t: Float = 0
            while s.field.totalMass > 1, t < 60 {
                for i in 0..<s.field.count { SnowMeltingSystem.heat(s, cell: i, power: 500, dt: 1 / 60) }
                _ = SnowMeltingSystem.step(s, naturalRate: 0, effects: fx, dt: 1 / 60)
                t += 1 / 60
            }
            return t
        }
        let thin = time(4), thick = time(40)
        XCTAssertGreaterThan(thin, 0.1, "never instant")
        XCTAssertGreaterThan(thick, thin * 3)
        XCTAssertLessThan(thick, 15)
    }

    func testMeltedMassIsBooked() {
        let e = SimulationEngine.testing({ $0.accumulation.naturalMelting = 5 })
        e.pile(e.floor, height: 10)
        e.run(30)
        XCTAssertGreaterThan(e.ledger.melted, 1000)
        XCTAssertEqual(e.worldMass, e.ledger.expected, accuracy: 20)
    }

    func testCompactionThickensDensityNotMass() {
        let s = SnowSurface(kind: .floor(1), originX: 0, topY: 900, width: 200)
        for i in 0..<s.field.count { s.field.add(60 * 4, to: i) }
        let m = s.field.totalMass, h = s.field.averageHeight
        for _ in 0..<3600 { SnowCompactionSystem.step(s, rate: 1, dt: 1) }
        XCTAssertEqual(s.field.totalMass, m)
        XCTAssertLessThan(s.field.averageHeight, h * 0.95)
    }

    // MARK: Moving windows

    func testSlowMoveKeepsSnow() {
        var w = window(1, 300, 300, 600, 400)
        let e = SimulationEngine.testing(windows: [w])
        e.pile(e.window(1), height: 12)
        e.run(1)
        let before = e.window(1).field.totalMass
        for _ in 0..<180 { w.frame.origin.x += 1; e.place([w]); e.run(1.0 / 60) }
        XCTAssertEqual(e.window(1).originX, 480)
        XCTAssertGreaterThan(e.window(1).field.totalMass, before * 0.95)
    }

    func testShakingShedsSnowAndConservesMass() {
        var w = window(1, 300, 300, 600, 400)
        let e = SimulationEngine.testing(windows: [w])
        e.pile(e.window(1), height: 20)
        let before = e.window(1).field.totalMass
        for i in 0..<240 {
            w.frame.origin.x = 300 + 110 * sin(CGFloat(i) * 0.35)
            e.place([w]); e.run(1.0 / 60)
        }
        XCTAssertLessThan(e.window(1).field.totalMass, before * 0.8)
        XCTAssertGreaterThan(e.window(1).field.totalMass, 0)
        XCTAssertEqual(e.worldMass, e.ledger.expected, accuracy: 25)
    }

    func testShrinkingReleasesUnsupportedSnow() {
        var w = window(1, 300, 300, 800, 400)
        let e = SimulationEngine.testing(windows: [w])
        e.pile(e.window(1), height: 15)
        w.frame.size.width = 400
        e.place([w])
        XCTAssertEqual(e.window(1).field.count, 100)
        // 400 pt × 15 pt lose their support; 40 % is pushed inwards, the rest falls.
        XCTAssertEqual(e.airborneMass, 3600, accuracy: 100)
        XCTAssertEqual(e.worldMass, e.ledger.expected, accuracy: 20)
    }

    func testClosedWindowDropsItsSnow() {
        let e = SimulationEngine.testing(windows: [window(1, 300, 300, 800, 200), window(2, 200, 700, 1000, 200)])
        e.pile(e.window(1), height: 12)
        e.place([window(2, 200, 700, 1000, 200)])
        e.run(15)
        XCTAssertNil(e.registry.surface(.window(1)))
        XCTAssertGreaterThan(e.window(2).field.totalMass, 5000, "released snow lands on the window below")
        XCTAssertEqual(e.worldMass, e.ledger.expected, accuracy: 40)
    }

    func testSpaceSwitchKeepsSnow() {
        let w = window(1, 300, 300, 800, 200)
        let e = SimulationEngine.testing(windows: [w])
        e.pile(e.window(1), height: 12)
        let m = e.window(1).field.totalMass
        e.place([])
        e.step(1 / 60)
        _ = e.registry.releaseMissing(now: e.time, spaceChangedAt: e.time, emitter: e.emitter, effects: e.effects)
        XCTAssertTrue(e.registry.surface(.window(1))!.isDormant)
        e.place([w])
        XCTAssertFalse(e.window(1).isDormant)
        XCTAssertEqual(e.window(1).field.totalMass, m, accuracy: 1)
    }

    /// Prints the default accumulation curve; the bounds follow the specification.
    func testDefaultAccumulationProgression() {
        let e = SimulationEngine.testing({ $0 = AppSettings() }, windows: [window(1, 100, 250, 640, 380), window(2, 850, 420, 560, 400)], snowing: true)
        var log: [Int: (Float, Float)] = [:]
        for minute in 1...60 {
            e.run(60, dt: 1.0 / 30)
            log[minute] = (e.window(1).field.averageHeight, e.floor.field.averageHeight)
        }
        for m in [1, 5, 15, 30, 60] { print(String(format: "ACCUMULATION %2d min: window %.1f pt, floor %.1f pt", m, log[m]!.0, log[m]!.1)) }
        XCTAssertTrue((0.2...2).contains(log[1]!.0), "very thin visible layer")
        XCTAssertTrue((2...7).contains(log[5]!.0), "small recognisable caps")
        XCTAssertTrue((6...16).contains(log[15]!.0), "clearly visible")
        XCTAssertTrue((11...30).contains(log[30]!.0), "noticeable piles")
        XCTAssertGreaterThan(log[60]!.0, 18)
        XCTAssertGreaterThan(log[60]!.1, 40)
        XCTAssertLessThanOrEqual(e.window(1).field.maximumHeight, 45)
    }

    func testAccumulationSpeedDoesNotDependOnQuality() {
        func mass(_ q: Float) -> Float {
            let e = SimulationEngine.testing(snowing: true)
            e.quality = q
            e.run(300, dt: 1.0 / 30)
            return e.registry.totalMass
        }
        XCTAssertEqual(mass(0.4) / mass(1), 1, accuracy: 0.15)
    }
}
