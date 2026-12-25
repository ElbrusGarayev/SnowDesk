import simd
import XCTest
@testable import SnowDesk

final class ToolTests: XCTestCase {
    /// Drives a real ToolManager along a path with the button held.
    private func use(_ k: ToolKind, _ e: SimulationEngine, from a: V2, to b: V2, seconds: Float, power: Float = 0.8,
                     prepare: (ToolManager) -> Void = { _ in }) -> ToolManager {
        let m = ToolManager(engine: e)
        m.activate(k, at: a, settings: AppSettings.Tools())
        m.power = power
        prepare(m)
        m.pointerDown()
        let n = Int(seconds * 60)
        for i in 0..<n { m.pointerMoved(to: a + (b - a) * (Float(i) / Float(n))); e.step(1 / 60) }
        m.pointerUp()
        return m
    }

    func testAirflowWeakensWithDistanceAndAngle() {
        let f = AirFlow(origin: .zero, direction: V2(1, 0), range: 300, halfAngle: 0.4, speed: 1000)
        XCTAssertGreaterThan(f.strength(at: V2(60, 0)), f.strength(at: V2(200, 0)))
        XCTAssertGreaterThan(f.strength(at: V2(150, 0)), f.strength(at: V2(150, 50)))
        XCTAssertEqual(f.strength(at: V2(-100, 0)), 0)
        XCTAssertEqual(f.strength(at: V2(301, 0)), 0)
        XCTAssertGreaterThan(f.velocity(at: V2(100, 0), strength: 0.5).x, 300)
        var s = f; s.speed = -1000
        XCTAssertLessThan(s.velocity(at: V2(100, 0), strength: 0.5).x, -300, "suction pulls towards the nozzle")
    }

    func testBlowerMovesButNeverDeletesSnow() {
        let e = SimulationEngine.testing()
        e.pile(e.floor, height: 15)
        let left = e.floor.field.height[0..<150].reduce(0, +)
        let m = use(.leafBlower, e, from: V2(200, 960), to: V2(500, 960), seconds: 4)
        m.deactivate()
        e.run(8)
        XCTAssertLessThan(e.floor.field.height[0..<150].reduce(0, +), left * 0.8)
        XCTAssertEqual(e.ledger.removed, 0, accuracy: 0.001)
        XCTAssertEqual(e.ledger.melted, 0, accuracy: 0.001)
        XCTAssertEqual(e.worldMass, e.ledger.expected, accuracy: 40)
    }

    func testBlowerPowerMatters() {
        func moved(_ p: Float) -> Float {
            let e = SimulationEngine.testing()
            e.pile(e.floor, height: 20)
            _ = use(.leafBlower, e, from: V2(400, 960), to: V2(420, 960), seconds: 1, power: p)
            return Float(e.airborneMass)
        }
        XCTAssertGreaterThan(moved(1), moved(0.2) * 1.5)
    }

    func testFlamethrowerMeltsGradually() {
        let e = SimulationEngine.testing()
        e.pile(e.floor, height: 20)
        _ = use(.flamethrower, e, from: V2(400, 965), to: V2(400, 965), seconds: 0.25)
        let early = e.ledger.melted
        XCTAssertLessThan(early, 1500, "no instant disappearance")
        _ = use(.flamethrower, e, from: V2(400, 965), to: V2(420, 965), seconds: 4)
        XCTAssertGreaterThan(e.ledger.melted, 2500)
        XCTAssertEqual(e.worldMass, e.ledger.expected, accuracy: 40)
        XCTAssertGreaterThan(e.floor.field.height[300], 15, "distant snow is untouched")
    }

    func testBroomPushesSnowAheadAndLeavesAPath() {
        let e = SimulationEngine.testing()
        e.pile(e.floor, height: 10)
        _ = use(.broom, e, from: V2(400, 981), to: V2(800, 981), seconds: 3)
        let h = e.floor.field.height
        XCTAssertLessThan(h[125], 4, "swept")
        XCTAssertGreaterThan(h[205...225].max()!, 18, "piled up in front")
        XCTAssertEqual(e.worldMass, e.ledger.expected, accuracy: 40)
    }

    func testBroomSweepsOverTheEdge() {
        let e = SimulationEngine.testing(windows: [window(1, 300, 300, 500, 300)])
        e.pile(e.window(1), height: 12)
        _ = use(.broom, e, from: V2(500, 302), to: V2(860, 302), seconds: 1.5)
        e.run(8)
        XCTAssertGreaterThan(e.floor.field.totalMass, 1500)
        XCTAssertEqual(e.worldMass, e.ledger.expected, accuracy: 40)
    }

    func testShovelCarriesAndThrows() {
        let e = SimulationEngine.testing()
        e.pile(e.floor, height: 40)
        let m = ToolManager(engine: e)
        m.activate(.shovel, at: V2(300, 975), settings: AppSettings.Tools())
        m.pointerDown()
        for i in 0..<60 { m.pointerMoved(to: V2(300 + Float(i) * 2, 975)); e.step(1 / 60) }
        let load = (m.tool as! ShovelTool).carriedMass
        XCTAssertGreaterThan(load, 1000)
        XCTAssertEqual(e.worldMass + Double(load), e.ledger.expected, accuracy: 40)
        for i in 0..<30 { m.pointerMoved(to: V2(420 + Float(i) * 14, 975 - Float(i) * 12)); e.step(1 / 60) }
        m.pointerUp()
        e.step(1 / 60)
        XCTAssertEqual((m.tool as! ShovelTool).carriedMass, 0, accuracy: 0.5)
        var vx: Float = 0
        for i in 0..<e.snow.count { vx += e.snow.items[i].velocity.x / Float(e.snow.count) }
        XCTAssertGreaterThan(vx, 200, "thrown in the direction of the hand")
        e.run(8)
        XCTAssertEqual(e.worldMass, e.ledger.expected, accuracy: 60)
    }

    func testVacuumRemovesSnow() {
        let e = SimulationEngine.testing()
        e.pile(e.floor, height: 12)
        _ = use(.vacuum, e, from: V2(400, 965), to: V2(650, 965), seconds: 4)
        XCTAssertGreaterThan(e.ledger.removed, 2000)
        XCTAssertEqual(e.worldMass, e.ledger.expected, accuracy: 40)
    }

    func testHairDryerModes() {
        func melted(hot: Bool) -> Double {
            let e = SimulationEngine.testing()
            e.pile(e.floor, height: 8)
            _ = use(.hairDryer, e, from: V2(400, 965), to: V2(420, 965), seconds: 4) { if hot { $0.toggleMode() } }
            return e.ledger.melted
        }
        XCTAssertEqual(melted(hot: false), 0)
        XCTAssertGreaterThan(melted(hot: true), 300)
    }

    func testSprayerBuildsAPile() {
        let e = SimulationEngine.testing(windows: [window(1, 500, 500, 600, 300)])
        _ = use(.sprayer, e, from: V2(500, 420), to: V2(520, 420), seconds: 4)
        e.run(6)
        XCTAssertGreaterThan(e.window(1).field.totalMass, 500)
        XCTAssertEqual(e.worldMass, e.ledger.expected, accuracy: 40)
    }

    func testEveryMagicCleanStyleFinishes() {
        for style in MagicCleanStyle.allCases {
            let e = SimulationEngine.testing(windows: [window(1, 300, 300, 800, 300)])
            e.pile(e.floor, height: 40)
            e.pile(e.window(1), height: 20)
            e.startMagic(MagicCleanJob(style: style, targets: e.registry.surfaces, bounds: testDisplay.frame, clearsAir: true))
            e.run(15)
            XCTAssertNil(e.magic, "\(style)")
            XCTAssertLessThan(e.registry.totalMass, 60, "\(style) leaves the desktop clean")
            XCTAssertEqual(e.worldMass, e.ledger.expected, accuracy: 60, "\(style)")
        }
    }

    func testMagicCleanScopes() {
        let e = SimulationEngine.testing(windows: [window(1, 300, 300, 800, 300), window(2, 100, 500, 800, 300)])
        func kinds(_ s: MagicCleanScope, _ w: CGWindowID? = nil) -> Set<SurfaceKind> {
            Set(MagicCleanJob.targets(s, in: e.registry, display: testDisplay.frame, window: w).map(\.kind))
        }
        XCTAssertEqual(kinds(.everything), [.window(1), .window(2), .floor(1)])
        XCTAssertEqual(kinds(.windows), [.window(1), .window(2)])
        XCTAssertEqual(kinds(.floor), [.floor(1)])
        XCTAssertEqual(kinds(.selectedWindow, 2), [.window(2)])
        XCTAssertEqual(kinds(.selectedWindow), [.window(1)])
        XCTAssertEqual(kinds(.currentDisplay), [.window(1), .window(2), .floor(1)])
    }

    func testDeactivatingShovelReturnsTheSnow() {
        let e = SimulationEngine.testing()
        e.pile(e.floor, height: 40)
        let m = ToolManager(engine: e)
        m.activate(.shovel, at: V2(300, 975), settings: AppSettings.Tools())
        m.pointerDown()
        for i in 0..<60 { m.pointerMoved(to: V2(300 + Float(i) * 2, 975)); e.step(1 / 60) }
        m.deactivate()
        XCTAssertEqual(e.worldMass, e.ledger.expected, accuracy: 40)
    }
}
