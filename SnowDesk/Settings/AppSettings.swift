import Foundation

enum FlakeStyle: String, Codable, CaseIterable, Identifiable {
    case natural, soft, crystalline
    var id: String { rawValue }
    var title: String {
        switch self {
        case .natural: return "Natural mix"
        case .soft: return "Soft & round"
        case .crystalline: return "Crystalline"
        }
    }
}

enum RenderQuality: String, Codable, CaseIterable, Identifiable {
    case low, balanced, high
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
}

enum CursorBehavior: String, Codable, CaseIterable, Identifiable {
    case hide, show
    var id: String { rawValue }
    var title: String { self == .hide ? "Hide pointer while using a tool" : "Keep pointer visible" }
}

enum ShortcutAction: String, Codable, CaseIterable, Identifiable {
    case toggleSnow, openPalette, clearSnow, pause, interact
    var id: String { rawValue }
    var title: String {
        switch self {
        case .toggleSnow: return "Toggle snowfall"
        case .openPalette: return "Open tool palette"
        case .clearSnow: return "Clear snow"
        case .pause: return "Pause simulation"
        case .interact: return "Interact with wallpaper"
        }
    }
}

/// A key plus modifiers. `modifiers` uses Carbon masks (cmdKey, optionKey, ...).
struct KeyCombo: Codable, Equatable, Hashable {
    var keyCode: UInt32
    var modifiers: UInt32
}

/// All user preferences. Plain value type: the simulation reads a copy and never writes back.
struct AppSettings: Codable, Equatable {
    struct General: Codable, Equatable {
        var launchAtLogin = false
        var startAutomatically = true
        var showMenuBarIcon = true
        var showDockIcon = false
        var fullScreenSupport = true
        /// Santa crosses the screen now and then.
        var santa = true
        var allSpaces = true
        var restoreSnow = true
        var showStatistics = false
        var onboardingDone = false
    }

    struct Snowfall: Codable, Equatable {
        var density: Float = 1
        var flakeSize: Float = 1
        var fallSpeed: Float = 1
        var opacity: Float = 0.9
        var rotation: Float = 1
        var depth: Float = 1
        var gravity: Float = 1
        var turbulence: Float = 1
        var largeFlakes: Float = 1
        var dust: Float = 1
        var sparkle: Float = 0.3
        var style: FlakeStyle = .natural
    }

    struct Wind: Codable, Equatable {
        /// -1 = blowing left, +1 = blowing right.
        var direction: Float = 0.6
        var strength: Float = 0.5
        var gustFrequency: Float = 0.4
        var gustIntensity: Float = 0.5
        var randomChanges = true
    }

    struct Accumulation: Codable, Equatable {
        var enabled = true
        var onWindows = true
        var atBottom = true
        var aroundDock = true
        var speed: Float = 1
        var maxWindowHeight: Float = 35
        var maxFloorHeight: Float = 100
        var unlimited = false
        var snowDensity: Float = 1
        var compaction: Float = 1
        var avalancheSensitivity: Float = 1
        var naturalMelting: Float = 0
        var windErosion: Float = 1
    }

    struct Tools: Codable, Equatable {
        var defaultTool: ToolKind = .leafBlower
        var size: Float = 1
        var opacity: Float = 1
        var defaultPower: Float = 0.6
        var cursor: CursorBehavior = .hide
        var showRadius = true
        var paletteTools: [ToolKind] = ToolKind.allCases
        var autoHidePalette = false
        var magicStyle: MagicCleanStyle = .gust
        var magicScope: MagicCleanScope = .everything
    }

    struct Sound: Codable, Equatable {
        var enabled = false
        var master: Float = 0.6
        var wind: Float = 0.5
        var effects: Float = 0.6
        var toolVolumes: [String: Float] = [:]
        var muteWhenInactive = false

        func volume(for tool: ToolKind) -> Float { toolVolumes[tool.rawValue] ?? 0.8 }
    }

    struct Performance: Codable, Equatable {
        var automaticQuality = true
        var lowPowerMode = false
        var targetFPS = 60
        var maxParticles = 4000
        var quality: RenderQuality = .high
        var reduceOnBattery = true
        /// 0 disables the battery cut-off.
        var pauseBelowBattery = 15
    }

    struct Exclusions: Codable, Equatable {
        var apps: [String] = []
        var fullScreenApps: [String] = []
        var duringPresentations = true
        /// Display UUIDs on which SnowDesk is disabled.
        var displays: [String] = []
    }

    /// Raised when a stored value has to be adapted, see `PreferencesStore.load`.
    var revision = 2
    var preset: WeatherPreset = .cozyWinter
    var general = General()
    var snowfall = Snowfall()
    var wind = Wind()
    var accumulation = Accumulation()
    var tools = Tools()
    var sound = Sound()
    var performance = Performance()
    var exclusions = Exclusions()
    var wallpaper = WallpaperSettings()
    var shortcuts: [String: KeyCombo] = AppSettings.defaultShortcuts

    /// Control + Option + S / T / C / P / W (virtual key codes of an ANSI layout).
    static let defaultShortcuts: [String: KeyCombo] = {
        let ctrlOpt: UInt32 = 0x1000 | 0x0800
        return [
            ShortcutAction.toggleSnow.rawValue: KeyCombo(keyCode: 1, modifiers: ctrlOpt),
            ShortcutAction.openPalette.rawValue: KeyCombo(keyCode: 17, modifiers: ctrlOpt),
            ShortcutAction.clearSnow.rawValue: KeyCombo(keyCode: 8, modifiers: ctrlOpt),
            ShortcutAction.pause.rawValue: KeyCombo(keyCode: 35, modifiers: ctrlOpt),
            ShortcutAction.interact.rawValue: KeyCombo(keyCode: 13, modifiers: ctrlOpt)
        ]
    }()

    init() { WeatherPreset.cozyWinter.apply(to: &self) }

    func shortcut(_ action: ShortcutAction) -> KeyCombo? { shortcuts[action.rawValue] }
}
