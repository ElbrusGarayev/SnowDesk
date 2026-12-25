import Foundation
import simd

/// Maps a tool's state to its voice: which one, how loud and how high.
enum ToolAudioController {
    struct Output: Equatable { var voice: Voice; var level: Float; var pitch: Float }

    static func voice(for kind: ToolKind, state s: ToolState, readout r: ToolReadout) -> Output? {
        let run = s.activation
        let speed = simd_length(s.velocity)
        switch kind {
        case .leafBlower: return Output(voice: .blower, level: run * (0.45 + 0.4 * s.effectivePower), pitch: 0.7 + 0.5 * s.effectivePower * run)
        case .flamethrower: return Output(voice: .flame, level: run * (0.5 + 0.4 * s.power), pitch: 1)
        case .broom: return Output(voice: .brush, level: s.isDown ? min(1, speed / 700) * (0.25 + 0.75 * r.contact) : 0, pitch: 0.75 + min(0.6, speed / 1600))
        case .shovel: return Output(voice: .scrape, level: s.isDown ? min(1, speed / 500) * r.contact : 0, pitch: 0.8 + min(0.5, speed / 1500))
        case .vacuum: return Output(voice: .vacuum, level: run * (0.45 + 0.35 * s.effectivePower), pitch: (0.75 + 0.4 * s.effectivePower) * (1 - 0.12 * r.contact))
        case .hairDryer: return Output(voice: .dryer, level: run * (0.35 + 0.4 * s.effectivePower), pitch: 0.8 + 0.35 * s.effectivePower)
        case .sprayer: return Output(voice: .spray, level: run * (0.35 + 0.4 * s.effectivePower), pitch: 1)
        case .magicClean: return nil
        }
    }
}
