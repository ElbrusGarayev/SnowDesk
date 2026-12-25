import CoreGraphics
import Foundation
import simd

enum MagicCleanScope: String, Codable, CaseIterable, Identifiable {
    case everything, windows, floor, currentDisplay, selectedWindow
    var id: String { rawValue }
    var title: String {
        switch self {
        case .everything: return "All snow"
        case .windows: return "Windows only"
        case .floor: return "Desktop bottom only"
        case .currentDisplay: return "Current display"
        case .selectedWindow: return "Front window"
        }
    }
}

/// An animated clean-up of a set of surfaces. Runs inside the simulation.
final class MagicCleanJob {
    let style: MagicCleanStyle
    private let targets: [SnowSurface]
    /// Also clear snow that is still in the air (only when everything is being cleaned).
    private let clearsAir: Bool
    private var elapsed: Float = 0
    private var order: [ObjectIdentifier: [Int]] = [:]
    private var progress: [ObjectIdentifier: Int] = [:]
    private var bounds: CGRect
    private(set) var isFinished = false
    private var windBase: Float = 1

    init(style: MagicCleanStyle, targets: [SnowSurface], bounds: CGRect, clearsAir: Bool) {
        self.style = style
        self.targets = targets
        self.bounds = bounds
        self.clearsAir = clearsAir
    }

    static func targets(_ scope: MagicCleanScope, in r: SurfaceRegistry, display: CGRect?, window: CGWindowID?) -> [SnowSurface] {
        r.surfaces.filter { s in
            switch scope {
            case .everything: return true
            case .windows: return !s.isFloor
            case .floor: return s.isFloor
            case .currentDisplay:
                guard let d = display else { return true }
                return CGFloat(s.originX) < d.maxX && CGFloat(s.maxX) > d.minX && CGFloat(s.topY) > d.minY && CGFloat(s.topY) <= d.maxY + 1
            case .selectedWindow:
                if let window { return s.kind == .window(window) }
                return s.isWindow && s.order == (r.surfaces.filter(\.isWindow).map(\.order).min() ?? 0)
            }
        }
    }

    func step(_ e: SimulationEngine, dt: Float) {
        if elapsed == 0 { begin(e) }
        elapsed += dt
        switch style {
        case .instant: finish(e)
        case .gust: gust(e, dt)
        case .melt: melt(e, dt)
        case .sparkle: sparkle(e, dt)
        case .wave: wave(e, dt)
        case .fall: fall(e, dt)
        }
        if elapsed > 14 { finish(e) }
    }

    private func begin(_ e: SimulationEngine) {
        windBase = e.wind.velocity.x >= 0 ? 1 : -1
        for s in targets { order[ObjectIdentifier(s)] = Array(0..<s.field.count).shuffled() }
        if style == .instant, clearsAir {
            var i = 0
            while i < e.snow.count {
                if e.snow.items[i].kind.isReleased { e.ledger.removed += Double(e.snow.items[i].mass); e.snow.remove(at: i) } else { i += 1 }
            }
        }
    }

    private func finish(_ e: SimulationEngine) {
        targets.forEach(e.erase)
        isFinished = true
    }

    private var remaining: Bool { targets.contains { $0.field.totalMass > 1 } }

    /// Launches part of a cell off the desktop.
    private func launch(_ e: SimulationEngine, _ s: SnowSurface, _ i: Int, fraction: Float, velocity: V2, flags: ParticleFlags = .ghost) {
        let m = s.field.take(s.field.mass[i] * fraction + 0.4, from: i)
        guard m > 0 else { return }
        let x = s.originX + s.field.center(i)
        let at = V2(x, s.surfaceY(x) - 2)
        let chunk = m > 60 ? m * 0.4 : 0
        var out: Float = 0
        if chunk > 0 { out += e.emitter.chunks(mass: chunk, at: at, velocity: velocity * 0.8, jitter: 50, ignoring: s.id, flags: flags) }
        out += e.emitter.powder(mass: m - chunk, at: at, spread: V2(4, 4), velocity: velocity, jitter: 60, ignoring: s.id, flags: flags,
                                grain: max(8, m / 6))
        // With a full pool the remainder is simply cleared; this is a clean-up after all.
        e.ledger.removed += Double(m - out)
        if e.effects.rng.chance(0.12) { e.effects.dustPuff(at: at, velocity: velocity * 0.4, scale: 1.3) }
    }

    private func gust(_ e: SimulationEngine, _ dt: Float) {
        let envelope = smoothstep(0, 0.7, elapsed) * (1 - smoothstep(3.4, 4.6, elapsed))
        if clearsAir { e.wind.override = V2(windBase * 1300 * envelope, -70 * envelope) }
        let dirV = V2(windBase * 1000, -190)
        for s in targets {
            for i in 0..<s.field.count where s.field.mass[i] > 0 {
                // Turbulent patches of wind rather than one uniform fade.
                let patch = 0.5 + 0.5 * sin(Float(i) * 0.11 - elapsed * 7 * windBase)
                if e.emitter.rng.chance(envelope * patch * 5 * dt) {
                    launch(e, s, i, fraction: 0.45 + 0.3 * envelope, velocity: dirV * e.emitter.rng.range(0.5, 1.1))
                }
            }
        }
        if elapsed > 4.7 || (!remaining && elapsed > 2.5) { finish(e) }
    }

    private func melt(_ e: SimulationEngine, _ dt: Float) {
        for s in targets {
            for i in 0..<s.field.count { SnowMeltingSystem.heat(s, cell: i, power: 190 + s.field.height[i] * 14, dt: dt) }
        }
        if !remaining { finish(e) }
    }

    private func sparkle(_ e: SimulationEngine, _ dt: Float) {
        for s in targets {
            let key = ObjectIdentifier(s)
            guard let list = order[key], list.count == s.field.count else { e.erase(s); continue }
            let goal = min(list.count, Int(Float(list.count) * elapsed / 2.6))
            var k = progress[key] ?? 0
            while k < goal {
                // Dissolve a small neighbourhood so no single-cell spikes are left standing.
                for i in max(0, list[k] - 2)...min(s.field.count - 1, list[k] + 2) {
                    let h = s.field.height[i]
                    guard h > 0 else { continue }
                    e.ledger.removed += Double(s.field.take(s.field.mass[i] * 0.7 + 0.5, from: i))
                    let x = s.originX + s.field.center(i)
                    if e.effects.rng.chance(0.5) {
                        e.effects.sparkle(at: V2(x, s.edgeY(x) - e.effects.rng.range(0, h)),
                                          velocity: V2(e.effects.rng.signed() * 30, e.effects.rng.range(-70, -15)), size: 8)
                    }
                }
                k += 1
            }
            progress[key] = k
        }
        if elapsed > 2.7 { finish(e) }
    }

    private func wave(_ e: SimulationEngine, _ dt: Float) {
        let duration: Float = 1.9
        let t = elapsed / duration
        let front = Float(bounds.minX) - 60 + (Float(bounds.width) + 200) * t
        for s in targets {
            for i in 0..<s.field.count where s.field.mass[i] > 0 {
                let d = front - (s.originX + s.field.center(i))
                guard d > 0 else { continue }
                // The crest lifts the snow and throws it ahead of itself.
                launch(e, s, i, fraction: d > 90 ? 1 : min(1, dt * 14), velocity: V2(620, -320) * e.emitter.rng.range(0.6, 1.1))
            }
        }
        if t > 1.1 { finish(e) }
    }

    private func fall(_ e: SimulationEngine, _ dt: Float) {
        for s in targets {
            if s.isFloor {
                // The bottom layer sinks out of the screen.
                for i in 0..<s.field.count {
                    e.ledger.removed += Double(s.field.take((s.maxHeight * 0.6 + 20) * dt * 4 * (0.5 + elapsed), from: i))
                }
            } else {
                _ = e.registry.drop(s, emitter: e.emitter, effects: e.effects, flags: clearsAir ? .ghost : .hitsWindows)
            }
        }
        if !remaining { finish(e) }
    }
}

extension SnowKind {
    var isReleased: Bool { self == .powder || self == .chunk }
}

/// The wand: click a window's snow (or the bottom of the screen) to clean just that surface.
final class MagicCleanTool: CleaningTool {
    let kind = ToolKind.magicClean
    private(set) var readout = ToolReadout()
    var style: MagicCleanStyle = .sparkle

    var modeName: String? { style.title }

    func toggleMode() {
        let all = MagicCleanStyle.allCases
        style = all[(all.firstIndex(of: style)! + 1) % all.count]
    }

    func step(_ s: ToolState, engine: SimulationEngine, dt: Float) {
        readout.radius = 26
        readout.glow = mix(readout.glow, engine.magic != nil ? 1 : 0.35, 1 - exp(-dt * 5))
        for _ in 0..<engine.effects.count((engine.magic != nil ? 50 : 12) * dt) {
            engine.effects.sparkle(at: s.position + V2(engine.effects.rng.signed(), engine.effects.rng.signed()) * 10,
                                   velocity: V2(engine.effects.rng.signed() * 24, 20), size: 5)
        }
    }

    func pressed(_ s: ToolState, engine: SimulationEngine) {
        guard engine.magic == nil, let target = Self.pick(s.cursor, engine) else { return }
        let b = CGRect(x: CGFloat(target.originX), y: 0, width: CGFloat(target.width), height: 1)
        engine.startMagic(MagicCleanJob(style: style, targets: [target], bounds: b, clearsAir: false))
    }

    /// The frontmost window under the pointer, including the snow on top of it. Clicking
    /// anywhere else picks the bottom of that display.
    static func pick(_ p: V2, _ engine: SimulationEngine) -> SnowSurface? {
        let windows = engine.registry.surfaces.filter { !$0.isFloor && $0.isActive }.sorted { $0.order < $1.order }
        for s in windows where p.x > s.originX - 6 && p.x < s.maxX + 6 {
            let inSnow = p.y > s.topY - s.field.maximumHeight - 12 && p.y < s.topY + 44
            if inSnow && s.isVisible(clamp(p.x, s.originX, s.maxX)) { return s }
        }
        return engine.registry.surfaces.first { $0.isFloor && p.x >= $0.originX && p.x <= $0.maxX }
    }
}
