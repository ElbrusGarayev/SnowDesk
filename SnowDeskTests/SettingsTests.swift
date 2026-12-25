import XCTest
@testable import SnowDesk

final class SettingsTests: XCTestCase {
    private var defaults: UserDefaults!
    private let suite = "SnowDeskTests.settings"

    override func setUp() { UserDefaults().removePersistentDomain(forName: suite); defaults = UserDefaults(suiteName: suite) }
    override func tearDown() { UserDefaults().removePersistentDomain(forName: suite) }

    func testSettingsSurviveRelaunch() {
        let a = PreferencesStore(defaults: defaults)
        a.apply(.blizzard)
        a.settings.accumulation.maxWindowHeight = 77
        a.settings.exclusions.apps = ["com.example.app"]
        a.settings.shortcuts[ShortcutAction.pause.rawValue] = KeyCombo(keyCode: 5, modifiers: 0x100)
        a.save()
        XCTAssertEqual(PreferencesStore(defaults: defaults).settings, a.settings)
    }

    func testPartialOrBrokenDataFallsBackToDefaults() {
        defaults.set(Data(#"{"accumulation":{"speed":3}}"#.utf8), forKey: PreferencesStore.key)
        let s = PreferencesStore.load(from: defaults)
        XCTAssertEqual(s.accumulation.speed, 3)
        XCTAssertEqual(s.accumulation.maxFloorHeight, 100)
        defaults.set(Data("nonsense".utf8), forKey: PreferencesStore.key)
        XCTAssertEqual(PreferencesStore.load(from: defaults), AppSettings())
    }

    func testSnowOverFullScreenIsTurnedOnOnceForExistingUsers() {
        defaults.set(Data(#"{"general":{"fullScreenSupport":false,"santa":false}}"#.utf8), forKey: PreferencesStore.key)
        let p = PreferencesStore(defaults: defaults)
        XCTAssertTrue(p.settings.general.fullScreenSupport)
        XCTAssertFalse(p.settings.general.santa)
        p.settings.general.fullScreenSupport = false
        p.save()
        XCTAssertFalse(PreferencesStore.load(from: defaults).general.fullScreenSupport, "a later choice is kept")
    }

    func testEditingWeatherSwitchesToCustom() {
        let p = PreferencesStore(defaults: defaults)
        p.customize { $0.snowfall.density = 2.2 }
        XCTAssertEqual(p.settings.preset, .custom)
    }

    func testDefaults() {
        let s = AppSettings()
        XCTAssertFalse(s.sound.enabled)
        XCTAssertFalse(s.general.showDockIcon)
        XCTAssertEqual(s.accumulation.maxWindowHeight, 35)
        XCTAssertEqual(s.accumulation.maxFloorHeight, 100)
        XCTAssertEqual(s.preset, .cozyWinter)
    }

    func testSnowSurvivesRelaunch() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = PersistenceManager(directory: dir)
        let w = window(1, 300, 300, 800, 300), a = SimulationEngine.testing(windows: [w])
        a.pile(a.floor, height: 12); a.pile(a.window(1), height: 7)
        store.save(a.registry, displays: [testDisplay])
        let b = SimulationEngine.testing(windows: [w])
        let r = PersistenceManager.restore(try XCTUnwrap(store.load()), into: b.registry, displays: [testDisplay])
        XCTAssertEqual(b.registry.totalMass, a.registry.totalMass, accuracy: 1)
        XCTAssertEqual(r.mass, a.registry.totalMass, accuracy: 1)
        XCTAssertTrue(r.rest.surfaces.isEmpty)
    }

    func testPerformancePolicy() {
        let s = AppSettings.Performance()
        var p = PowerManager.State()
        XCTAssertEqual(PerformancePolicy.budget(s, power: p, toolActive: false, load: 0), PerformanceBudget())
        p.onBattery = true
        XCTAssertEqual(PerformancePolicy.budget(s, power: p, toolActive: false, load: 0).fps, 30)
        XCTAssertEqual(PerformancePolicy.budget(s, power: p, toolActive: true, load: 0).fps, 60)
        p.batteryLevel = 10
        XCTAssertTrue(PerformancePolicy.budget(s, power: p, toolActive: false, load: 0).isPaused)
        p = PowerManager.State(); p.lowPowerMode = true
        let low = PerformancePolicy.budget(s, power: p, toolActive: false, load: 0)
        XCTAssertTrue((15...30).contains(low.fps)); XCTAssertLessThan(low.particles, 0.6)
        p = PowerManager.State(); p.locked = true
        XCTAssertTrue(PerformancePolicy.budget(s, power: p, toolActive: false, load: 0).isPaused)
    }

    func testSynthesizerIsSilentWhenOffAndNeverClips() {
        let s = SoundSynthesizer(sampleRate: 48000)
        let l = UnsafeMutablePointer<Float>.allocate(capacity: 4800), r = UnsafeMutablePointer<Float>.allocate(capacity: 4800)
        defer { l.deallocate(); r.deallocate() }
        s.render(frames: 4800, left: l, right: r)
        XCTAssertTrue((0..<4800).allSatisfy { l[$0] == 0 })
        s.setMaster(1)
        for v in Voice.allCases {
            for o in Voice.allCases { s.set(o, level: o == v ? 1 : 0) }
            var peak: Float = 0, sum: Float = 0
            for _ in 0..<20 {
                s.render(frames: 4800, left: l, right: r)
                for i in 0..<4800 { peak = max(peak, abs(l[i])); sum += l[i] * l[i]; XCTAssertTrue(l[i].isFinite) }
            }
            print("VOICE \(v): peak \(peak) rms \(sqrt(sum / 96000))")
            XCTAssertGreaterThan(peak, 0.01, "\(v) is audible")
            XCTAssertLessThanOrEqual(peak, 1)
        }
    }
}
