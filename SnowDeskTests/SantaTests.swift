import simd
import XCTest
@testable import SnowDesk

final class SantaTests: XCTestCase {
    func testEveryVisitStartsElsewhereAndCrossesTheScreen() {
        var s = SantaSystem(seed: 5), starts: [V2] = [], entries = Set<SantaFlight.Entry>(), sides = Set<Bool>()
        let fx = EffectSystem(), w = Float(testDisplay.frame.width)
        let seen = testDisplay.frame.insetBy(dx: -80, dy: -40)
        func inside(_ p: V2) -> Bool { seen.contains(CGPoint(x: CGFloat(p.x), y: CGFloat(p.y))) }
        for _ in 0..<60 {
            s.launch(on: testDisplay)
            let f = s.flight!
            XCTAssertFalse(inside(f.position(at: 0)), "appears out of sight")
            XCTAssertFalse(inside(f.position(at: f.duration)), "leaves completely")
            XCTAssertTrue(inside(f.position(at: f.duration / 2)))
            XCTAssertGreaterThan(abs(f.end.x - f.start.x), w * 0.6, "goes to the other side")
            XCTAssertTrue((5...20).contains(f.duration))
            if let l = starts.last { XCTAssertGreaterThan(simd_distance(l, f.start), 200) }
            starts.append(f.start); entries.insert(f.entry); sides.insert(f.facesRight)
            while s.flight != nil { s.step(dt: 1 / 30, displays: [testDisplay], isWelcome: false, effects: fx); fx.step(dt: 1 / 30, wind: .zero, turbulence: TurbulenceField()) }
        }
        XCTAssertEqual(entries.count, 3); XCTAssertEqual(sides.count, 2)
    }

    func testVisitsAreOccasionalAndCanBeTurnedOff() {
        func visits(_ on: Bool, displays: [DisplayInfo] = [testDisplay]) -> Int {
            let e = SimulationEngine.testing({ $0.general.santa = on; $0.snowfall.density = 0 }, snowing: true)
            e.displays = displays
            var n = 0, flying = false
            for _ in 0..<(30 * 1800) {      // half an hour
                e.step(1 / 30)
                let f = e.santa.flight != nil
                if f, !flying { n += 1 }
                flying = f
            }
            return n
        }
        XCTAssertTrue((7...19).contains(visits(true)))
        XCTAssertEqual(visits(false), 0)
        XCTAssertEqual(visits(true, displays: []), 0)
    }

    func testHeLeavesWithHisDisplayAndKeepsTheOverlayAwake() {
        let e = SimulationEngine.testing()
        XCTAssertTrue(e.isIdle)
        e.santa.launch(on: testDisplay)
        XCTAssertFalse(e.isIdle)
        e.displays = []
        e.step(1 / 60)
        XCTAssertNil(e.santa.flight)
    }
}
