import Foundation

enum ToolKind: String, Codable, CaseIterable, Identifiable {
    case leafBlower, flamethrower, broom, shovel, vacuum, hairDryer, sprayer, magicClean

    var id: String { rawValue }
    /// Number key in tool mode.
    var number: Int { Self.allCases.firstIndex(of: self)! + 1 }

    var title: String {
        switch self {
        case .leafBlower: return "Leaf Blower"
        case .flamethrower: return "Flamethrower"
        case .broom: return "Broom"
        case .shovel: return "Snow Shovel"
        case .vacuum: return "Vacuum Cleaner"
        case .hairDryer: return "Hair Dryer"
        case .sprayer: return "Snow Sprayer"
        case .magicClean: return "Magic Clean"
        }
    }

    var instructions: String {
        switch self {
        case .leafBlower: return "Hold to blow · Scroll: power · ⇧ Turbo · ⌥ Scroll: aim"
        case .flamethrower: return "Hold to melt · Scroll: intensity · ⇧ Wider flame · ⌥ Scroll: aim"
        case .broom: return "Hold and sweep. Slow strokes pile up, fast strokes scatter"
        case .shovel: return "Hold to scoop and carry · Release to dump or throw"
        case .vacuum: return "Hold to suck up snow · Scroll: power · E: empty container"
        case .hairDryer: return "Hold to blow · M: cold / hot · Scroll: power · ⌥ Scroll: aim"
        case .sprayer: return "Hold to spray · Scroll: density · ⌥ Scroll: spread"
        case .magicClean: return "Click a window or the desktop bottom to clean it"
        }
    }

    var hasPower: Bool { self != .broom && self != .shovel && self != .magicClean }
    /// Tools that point somewhere, as opposed to those held upright.
    var isAimed: Bool { hasPower }
}

enum MagicCleanStyle: String, Codable, CaseIterable, Identifiable {
    case instant, gust, melt, sparkle, wave, fall
    var id: String { rawValue }
    var title: String {
        switch self {
        case .instant: return "Instant clear"
        case .gust: return "Wind gust"
        case .melt: return "Global melting"
        case .sparkle: return "Sparkle dissolve"
        case .wave: return "Sweeping wave"
        case .fall: return "Fall off everything"
        }
    }
}
