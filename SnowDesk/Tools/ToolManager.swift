import Combine
import Foundation
import simd

/// Turns pointer input into tool motion and runs the active tool inside the simulation.
final class ToolManager: ObservableObject, SimulationActor {
    @Published private(set) var active: ToolKind?
    /// 0...1, shown and edited in the floating control panel.
    @Published var power: Float = 0.6 { didSet { state.power = power } }
    @Published private(set) var modeName: String?

    private(set) var tool: CleaningTool?
    private(set) var state = ToolState()
    let engine: SimulationEngine
    /// Tells the app to switch overlays between passive and interactive.
    var onChange: ((ToolKind?) -> Void)?

    private var smoothVelocity = V2.zero
    private var modeRefresh: Float = 0
    private var powers: [ToolKind: Float] = [:]

    init(engine: SimulationEngine) { self.engine = engine }

    private static func make(_ k: ToolKind) -> CleaningTool {
        switch k {
        case .leafBlower: return LeafBlowerTool()
        case .flamethrower: return FlamethrowerTool()
        case .broom: return BroomTool()
        case .shovel: return ShovelTool()
        case .vacuum: return VacuumTool()
        case .hairDryer: return HairDryerTool()
        case .sprayer: return SnowSprayerTool()
        case .magicClean: return MagicCleanTool()
        }
    }

    func activate(_ kind: ToolKind, at cursor: V2, settings: AppSettings.Tools) {
        guard kind != active else { return }
        putAway()
        let t = Self.make(kind)
        (t as? MagicCleanTool)?.style = settings.magicStyle
        tool = t
        let facing = state.facing
        state = ToolState()
        state.facing = facing
        state.turn = facing
        state.cursor = cursor
        state.position = cursor
        state.previous = cursor
        state.scale = settings.size
        smoothVelocity = .zero
        power = powers[kind] ?? settings.defaultPower
        active = kind
        modeName = t.modeName
        engine.tool = self
        onChange?(kind)
    }

    func deactivate() {
        guard active != nil else { return }
        putAway()
        tool = nil
        active = nil
        modeName = nil
        engine.tool = nil
        engine.flows.removeAll()
        onChange?(nil)
    }

    private func putAway() {
        guard let t = tool else { return }
        if let k = active { powers[k] = power }
        if state.isDown { state.isDown = false; t.released(state, engine: engine) }
        t.deactivated(state, engine: engine)
    }

    func update(_ s: AppSettings.Tools) { state.scale = s.size }

    // MARK: Input

    func pointerMoved(to p: V2) { state.cursor = p }

    func pointerDown() {
        guard let tool, !state.isDown else { return }
        state.isDown = true
        tool.pressed(state, engine: engine)
    }

    func pointerUp() {
        guard let tool, state.isDown else { return }
        state.isDown = false
        tool.released(state, engine: engine)
    }

    func setBoost(_ on: Bool) { state.boost = on }

    func scroll(_ delta: Float, option: Bool) {
        guard let kind = active, delta != 0 else { return }
        if option {
            if kind == .sprayer { state.spread = clamp(state.spread + delta * 0.01, 0.06, 1.2) }
            else if kind.isAimed { state.manualPitch = clamp(state.manualPitch + delta * 0.012, -1.4, 1.4) }
        } else if kind.hasPower {
            power = clamp(power + delta * 0.006, 0.1, 1)
        }
    }

    func toggleMode() { tool?.toggleMode(); modeName = tool?.modeName }
    func secondaryAction() { tool?.secondaryAction(); modeName = tool?.modeName }

    // MARK: Simulation

    func step(_ engine: SimulationEngine, dt: Float) {
        guard let tool else { return }
        state.time += dt
        state.previous = state.position
        // Tight enough to feel attached to the hand, soft enough to remove jitter.
        state.position += (state.cursor - state.position) * (1 - exp(-dt * 38))
        state.velocity += ((state.position - state.previous) / dt - state.velocity) * (1 - exp(-dt * 28))
        state.activation += ((state.isDown ? 1 : 0) - state.activation) * (1 - exp(-dt * (state.isDown ? 10 : 7)))
        aim(dt)
        tool.step(state, engine: engine, dt: dt)

        modeRefresh += dt
        if modeRefresh > 0.25 {
            modeRefresh = 0
            if modeName != tool.modeName { modeName = tool.modeName }
        }
    }

    private func aim(_ dt: Float) {
        smoothVelocity += (state.velocity - smoothVelocity) * (1 - exp(-dt * 6))
        // While working, turning round takes a clearly deliberate movement.
        let threshold: Float = state.isDown ? 420 : 90
        if smoothVelocity.x * state.facing < -threshold { state.facing *= -1 }
        state.turn += (state.facing - state.turn) * (1 - exp(-dt * 14))
        let speed = simd_length(smoothVelocity)
        if speed > 60 {
            let wanted = clamp(atan2(smoothVelocity.y, max(40, abs(smoothVelocity.x))), -0.9, 0.9) * 0.75 + 0.08
            state.pitch += (wanted - state.pitch) * (1 - exp(-dt * (state.isDown ? 1.8 : 5)))
        }
    }
}
