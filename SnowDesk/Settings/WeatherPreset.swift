import Foundation

enum WeatherPreset: String, Codable, CaseIterable, Identifiable {
    case gentleSnow, cozyWinter, christmasEvening, heavySnow, blizzard, arcticStorm, silentNight, custom

    var id: String { rawValue }

    var title: String {
        switch self {
        case .gentleSnow: return "Gentle Snow"
        case .cozyWinter: return "Cozy Winter"
        case .christmasEvening: return "Christmas Evening"
        case .heavySnow: return "Heavy Snow"
        case .blizzard: return "Blizzard"
        case .arcticStorm: return "Arctic Storm"
        case .silentNight: return "Silent Night"
        case .custom: return "Custom"
        }
    }

    var symbol: String {
        switch self {
        case .gentleSnow: return "cloud.snow"
        case .cozyWinter: return "house"
        case .christmasEvening: return "sparkles"
        case .heavySnow: return "cloud.snow.fill"
        case .blizzard: return "wind.snow"
        case .arcticStorm: return "tornado"
        case .silentNight: return "moon.stars"
        case .custom: return "slider.horizontal.3"
        }
    }

    /// Silent Night never makes a sound, whatever the sound settings say.
    var isSilent: Bool { self == .silentNight }

    /// Writes the preset's weather into the settings. Existing snow is untouched, and the
    /// engine eases its live parameters towards the new values, so transitions are smooth.
    func apply(to s: inout AppSettings) {
        s.preset = self
        guard self != .custom else { return }
        var f = AppSettings.Snowfall()
        f.opacity = s.snowfall.opacity
        f.depth = s.snowfall.depth
        f.gravity = s.snowfall.gravity
        f.rotation = s.snowfall.rotation
        f.style = s.snowfall.style == .crystalline ? .crystalline : .natural
        var w = AppSettings.Wind()
        w.direction = s.wind.direction
        var speed: Float = 1
        var erosion: Float = 0.6

        switch self {
        case .gentleSnow:
            f.density = 0.45; f.flakeSize = 0.9; f.fallSpeed = 0.85; f.turbulence = 0.7
            f.largeFlakes = 0.5; f.dust = 0.6; f.sparkle = 0.2
            w.strength = 0.15; w.gustFrequency = 0.1; w.gustIntensity = 0.2
            speed = 0.8
        case .cozyWinter:
            f.density = 1; f.turbulence = 1; f.sparkle = 0.3
            w.strength = 0.4; w.gustFrequency = 0.3; w.gustIntensity = 0.4
        case .christmasEvening:
            f.density = 0.8; f.flakeSize = 1.3; f.fallSpeed = 0.7; f.turbulence = 1.2
            f.largeFlakes = 2.4; f.dust = 0.5; f.sparkle = 1; f.style = .crystalline
            w.strength = 0.2; w.gustFrequency = 0.15; w.gustIntensity = 0.25
        case .heavySnow:
            f.density = 2.4; f.flakeSize = 1.1; f.fallSpeed = 1.15; f.turbulence = 1.2
            f.largeFlakes = 1.5; f.dust = 1.2
            w.strength = 0.7; w.gustFrequency = 0.4; w.gustIntensity = 0.6
            speed = 1.2; erosion = 0.8
        case .blizzard:
            f.density = 3.4; f.flakeSize = 0.95; f.fallSpeed = 1.5; f.turbulence = 1.9
            f.largeFlakes = 0.9; f.dust = 2.2; f.sparkle = 0.1
            w.strength = 3; w.gustFrequency = 0.9; w.gustIntensity = 1.4
            speed = 1.2; erosion = 1.6
        case .arcticStorm:
            f.density = 3; f.flakeSize = 0.8; f.fallSpeed = 1.3; f.turbulence = 3
            f.largeFlakes = 0.4; f.dust = 4; f.sparkle = 0.2
            w.strength = 2.4; w.gustFrequency = 1.6; w.gustIntensity = 1.8
            erosion = 1.8
        case .silentNight:
            f.density = 0.22; f.flakeSize = 0.95; f.fallSpeed = 0.5; f.turbulence = 0.5
            f.largeFlakes = 0.6; f.dust = 0.3; f.sparkle = 0.4
            w.strength = 0.05; w.gustFrequency = 0; w.gustIntensity = 0
            w.randomChanges = false
        case .custom:
            break
        }
        s.snowfall = f
        s.wind = w
        s.accumulation.speed = speed
        s.accumulation.windErosion = erosion
    }
}
