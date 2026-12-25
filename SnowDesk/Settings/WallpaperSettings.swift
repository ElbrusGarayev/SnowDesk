import Foundation

enum WallpaperMode: String, Codable, CaseIterable, Identifiable {
    case desktopSnow, interactiveWallpaper, immersive
    var id: String { rawValue }
    var title: String {
        switch self {
        case .desktopSnow: return "Desktop Snow"
        case .interactiveWallpaper: return "Interactive Wallpaper"
        case .immersive: return "Immersive Winter"
        }
    }
    var summary: String {
        switch self {
        case .desktopSnow: return "Snow falls over your windows. Your own wallpaper stays."
        case .interactiveWallpaper: return "A living scene behind icons and windows, without snow in front."
        case .immersive: return "The living scene and the desktop snow share one weather."
        }
    }
    var symbol: String {
        switch self {
        case .desktopSnow: return "snowflake"
        case .interactiveWallpaper: return "photo"
        case .immersive: return "mountain.2"
        }
    }
    var showsWallpaper: Bool { self != .desktopSnow }
    var showsDesktopSnow: Bool { self != .interactiveWallpaper }
}

/// Weather and time chosen for one wallpaper.
struct SceneEnvironment: Codable, Equatable {
    var weather = EnvironmentWeather.followDesktop
    var time = TimeOfDayMode.signature
    var fixedHour: Float = 20
    var cycleMinutes: Float = 60

    init() {}
    /// Tolerates missing or unknown values, so a later version can never lose all settings.
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        weather = (try? c.decode(EnvironmentWeather.self, forKey: .weather)) ?? .followDesktop
        time = (try? c.decode(TimeOfDayMode.self, forKey: .time)) ?? .signature
        fixedHour = clamp((try? c.decode(Float.self, forKey: .fixedHour)) ?? 20, 0, 24)
        cycleMinutes = clamp((try? c.decode(Float.self, forKey: .cycleMinutes)) ?? 60, 1, 1440)
    }
    var timeSettings: TimeSettings { TimeSettings(mode: time, fixedHour: fixedHour, cycleMinutes: cycleMinutes) }
}

struct WallpaperScheduleEntry: Codable, Equatable, Identifiable {
    var id = UUID()
    /// Hour of the day from which the wallpaper is shown.
    var hour: Int
    var wallpaper: String
}

enum WallpaperRotation: Int, Codable, CaseIterable, Identifiable {
    case off = 0, halfHour = 1800, hour = 3600, sixHours = 21600, daily = 86400
    var id: Int { rawValue }
    var title: String {
        switch self {
        case .off: return "Off"
        case .halfHour: return "Every 30 minutes"
        case .hour: return "Every hour"
        case .sixHours: return "Every 6 hours"
        case .daily: return "Every day"
        }
    }
}

struct WallpaperSettings: Codable, Equatable {
    var mode = WallpaperMode.desktopSnow
    /// Shown on displays without a choice of their own.
    var selected = "AlpineCabin"
    /// Display UUID to wallpaper; an empty string keeps the user's own wallpaper there.
    var perDisplay: [String: String] = [:]
    var favorites: [String] = []
    var environments: [String: SceneEnvironment] = [:]
    var quality = WallpaperQuality.automatic
    var staticOnBattery = false
    /// Seconds without input before interaction mode ends; 0 = never.
    var inactivityExit = 60
    var rotation = WallpaperRotation.off
    var rotateFavoritesOnly = false
    var rotateRandomly = true
    /// Moment of the last automatic change, seconds since 1970.
    var rotatedAt: Double = 0
    var scheduleEnabled = false
    var schedule: [WallpaperScheduleEntry] = []
    var saveState = true
    var offlineAccumulation = true
    /// Minutes per stage of the automatic weather.
    var weatherStageMinutes: Float = 12

    func wallpaper(on display: String) -> String? {
        let id = perDisplay[display] ?? selected
        return id.isEmpty ? nil : id
    }
    func environment(_ id: String) -> SceneEnvironment { environments[id] ?? SceneEnvironment() }

    /// The scheduled wallpaper for an hour; before the first entry of the day the last one of
    /// the previous day still applies.
    func scheduled(hour: Int) -> String? {
        guard scheduleEnabled, !schedule.isEmpty else { return nil }
        let s = schedule.sorted { $0.hour < $1.hour }
        return (s.last { $0.hour <= hour } ?? s.last)?.wallpaper
    }
    /// Next wallpaper of the rotation, never the current one.
    func next(after current: String, random: (Int) -> Int = { Int.random(in: 0..<$0) }) -> String? {
        let pool = rotateFavoritesOnly && favorites.count > 1 ? SceneCatalog.ids.filter(favorites.contains) : SceneCatalog.ids
        let others = pool.filter { $0 != current }
        guard !others.isEmpty else { return nil }
        if rotateRandomly { return others[random(others.count)] }
        let i = pool.firstIndex(of: current) ?? -1
        return pool[(i + 1) % pool.count]
    }
}
