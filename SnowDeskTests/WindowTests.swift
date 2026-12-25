import CoreGraphics
import XCTest
@testable import SnowDesk

final class WindowTests: XCTestCase {
    func testOcclusionSplitsEdge() {
        let front = [CGRect(x: 300, y: 50, width: 200, height: 400)]
        let s = WindowOcclusionResolver.visibleSegments(edge: 100...900, y: 200, front: front)
        XCTAssertEqual(s, [100...300, 500...900])
    }

    func testWindowBelowOrAboveDoesNotOcclude() {
        let front = [CGRect(x: 300, y: 250, width: 200, height: 400), CGRect(x: 300, y: 0, width: 200, height: 100)]
        XCTAssertEqual(WindowOcclusionResolver.visibleSegments(edge: 100...900, y: 200, front: front), [100...900])
    }

    func testFullyHiddenEdgeCollectsNothing() {
        let b = CollisionSurfaceBuilder(displays: [testDisplay])
        let d = b.build([window(1, 100, 100, 1200, 700), window(2, 300, 300, 400, 300)])
        XCTAssertEqual(d.first { $0.kind == .window(2) }?.visible, [])
        XCTAssertEqual(d.first { $0.kind == .window(1) }?.visible, [100...1300])
    }

    func testStackingOrderDecides() {
        let a = window(1, 100, 100, 600, 500), c = window(2, 400, 60, 600, 500)
        let b = CollisionSurfaceBuilder(displays: [testDisplay])
        XCTAssertEqual(b.build([a, c]).first { $0.kind == .window(1) }?.visible, [100...700])
        XCTAssertEqual(b.build([c, a]).first { $0.kind == .window(1) }?.visible, [100...400])
    }

    func testIrrelevantWindowsAreIgnored() {
        var menu = window(1, 100, 100, 300, 300); menu.layer = 101
        var ghost = window(2, 100, 100, 300, 300); ghost.alpha = 0
        let tiny = window(3, 100, 100, 40, 20), maximised = window(4, 0, 33, 1512, 949)
        XCTAssertTrue(CollisionSurfaceBuilder(displays: [testDisplay], useFloor: false).build([menu, ghost, tiny, maximised]).isEmpty)
    }

    func testCoordinateConversion() {
        // Secondary display to the left and above, in AppKit coordinates.
        let ns = CGRect(x: -1920, y: 300, width: 1920, height: 1080)
        let cg = CoordinateSpace.flip(ns, primaryHeight: 982)
        XCTAssertEqual(cg, CGRect(x: -1920, y: 982 - 1380, width: 1920, height: 1080))
        XCTAssertEqual(CoordinateSpace.flip(cg, primaryHeight: 982), ns)
        XCTAssertEqual(CoordinateSpace.flip(CGPoint(x: 5, y: 0), primaryHeight: 982), CGPoint(x: 5, y: 982))
    }

    func testMultipleDisplays() {
        let left = DisplayInfo(id: 2, uuid: "b", name: "Left", frame: CGRect(x: -1920, y: -98, width: 1920, height: 1080), scale: 1, menuBarBottom: -73)
        let b = CollisionSurfaceBuilder(displays: [testDisplay, left])
        let d = b.build([window(1, -400, 200, 800, 400)])
        XCTAssertEqual(d.filter { if case .floor = $0.kind { return true } else { return false } }.count, 2)
        // The edge spans both displays without a gap.
        XCTAssertEqual(d.first { $0.kind == .window(1) }?.visible.map { $0.upperBound - $0.lowerBound }.reduce(0, +), 800)
        XCTAssertEqual(CoordinateSpace.display(for: CGRect(x: -400, y: 200, width: 800, height: 400), in: [testDisplay, left])?.id, 1)
        XCTAssertEqual(CoordinateSpace.display(for: CGRect(x: -900, y: 200, width: 800, height: 400), in: [testDisplay, left])?.id, 2)
        XCTAssertEqual(d.first { $0.kind == .floor(2) }?.y, 982)
    }

    func testDisplayDisconnectionRemovesFloor() {
        let e = SimulationEngine.testing()
        let second = DisplayInfo(id: 2, uuid: "b", name: "B", frame: CGRect(x: 1512, y: 0, width: 1000, height: 800), scale: 1, menuBarBottom: 25)
        e.displays = [testDisplay, second]; e.place([])
        XCTAssertNotNil(e.registry.surface(.floor(2)))
        e.displays = [testDisplay]; e.place([])
        e.run(2)
        XCTAssertNil(e.registry.surface(.floor(2)))
        XCTAssertNotNil(e.registry.surface(.floor(1)))
    }

    /// Turning the pile at the bottom off drops it; nothing gathers there until it is turned on.
    func testPileAtTheBottomIsOptional() {
        let e = SimulationEngine.testing(windows: [window(1, 300, 400, 600, 300)], snowing: true)
        e.pile(e.floor, height: 30)
        e.pile(e.window(1), height: 10)
        func rebuild(floor: Bool) { e.registry.reconcile(CollisionSurfaceBuilder(displays: e.displays, useFloor: floor).build([window(1, 300, 400, 600, 300)]), now: e.time, emitter: e.emitter) }
        rebuild(floor: false)
        e.run(20)
        XCTAssertNil(e.registry.surface(.floor(1)))
        XCTAssertGreaterThan(e.window(1).field.totalMass, 1000, "windows keep their snow")
        rebuild(floor: true)
        e.run(20)
        XCTAssertGreaterThan(e.floor.field.totalMass, 0)
    }

    func testFullScreenAndExclusionRules() {
        let menuBar = { () -> WindowSnapshot in var w = window(9, 0, 0, 1512, 33); w.layer = 24; w.owner = "Window Server"; return w }()
        let full = window(1, 0, 33, 1512, 949)
        func hidden(_ w: [WindowSnapshot], front: String? = nil, support: Bool = false, change: (inout AppSettings.Exclusions) -> Void = { _ in }) -> Bool {
            var x = AppSettings.Exclusions(); change(&x)
            return !ExclusionPolicy.hiddenDisplays(.init(displays: [testDisplay], windows: w, frontmostBundle: front, bundle: { _ in "com.apple.iWork.Keynote" }, exclusions: x, fullScreenSupport: support)).isEmpty
        }
        XCTAssertFalse(hidden([full, menuBar]), "maximised is not full screen")
        XCTAssertTrue(hidden([full]))
        XCTAssertTrue(hidden([full], support: true), "presentation app")
        XCTAssertFalse(hidden([full], support: true) { $0.duringPresentations = false })
        XCTAssertTrue(hidden([full], support: true) { $0.duringPresentations = false; $0.fullScreenApps = ["com.apple.iWork.Keynote"] })
        XCTAssertTrue(AppSettings().general.fullScreenSupport)
        let browser = ExclusionPolicy.Input(displays: [testDisplay], windows: [full], frontmostBundle: "com.apple.Safari", bundle: { _ in "com.apple.Safari" },
                                            exclusions: AppSettings().exclusions, fullScreenSupport: AppSettings().general.fullScreenSupport)
        XCTAssertTrue(ExclusionPolicy.hiddenDisplays(browser).isEmpty, "snow over a full-screen browser")
        XCTAssertTrue(hidden([menuBar], front: "x") { $0.apps = ["x"] })
        var raised = window(2, 0, 0, 1512, 982); raised.layer = 19
        XCTAssertFalse(hidden([raised, menuBar], front: "com.apple.Safari"), "overlay of another utility")
        XCTAssertTrue(hidden([raised, menuBar], front: "com.apple.iWork.Keynote"), "slide show above the menu bar")
    }
}
