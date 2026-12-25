import CoreGraphics
import XCTest
@testable import SnowDesk

let testDisplay = DisplayInfo(id: 1, uuid: "test-1", name: "Test", frame: CGRect(x: 0, y: 0, width: 1512, height: 982), scale: 2, menuBarBottom: 33)

func window(_ id: CGWindowID, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> WindowSnapshot {
    WindowSnapshot(id: id, pid: 100 + pid_t(id), owner: "App\(id)", frame: CGRect(x: x, y: y, width: w, height: h))
}

extension SimulationEngine {
    static func testing(_ change: (inout AppSettings) -> Void = { _ in }, windows: [WindowSnapshot] = [], snowing: Bool = false) -> SimulationEngine {
        let e = SimulationEngine()
        var s = AppSettings()
        s.wind.strength = 0
        s.wind.gustFrequency = 0
        s.wind.randomChanges = false
        change(&s)
        e.apply(s, immediately: true)
        e.displays = [testDisplay]
        e.isSnowing = snowing
        e.place(windows)
        return e
    }

    func place(_ windows: [WindowSnapshot]) {
        var b = CollisionSurfaceBuilder(displays: displays)
        b.cornerRadius = 10
        registry.reconcile(b.build(windows), now: time, emitter: emitter)
    }

    func run(_ seconds: Double, dt: Float = 1.0 / 60) {
        for _ in 0..<Int((seconds / Double(dt)).rounded()) {
            step(dt)
            _ = registry.releaseMissing(now: time, spaceChangedAt: -100, emitter: emitter, effects: effects)
        }
    }

    /// Adds settled snow and books it, so conservation can be checked.
    func pile(_ s: SnowSurface, height: Float) {
        for i in 0..<s.field.count { s.field.add(height * 4, to: i) }
        s.field.refreshAll()
        ledger.added += Double(height * 4 * Float(s.field.count))
    }

    var worldMass: Double { Double(registry.totalMass) + airborneMass }
    var floor: SnowSurface { registry.surface(.floor(1))! }
    func window(_ id: CGWindowID) -> SnowSurface { registry.surface(.window(id))! }
}
