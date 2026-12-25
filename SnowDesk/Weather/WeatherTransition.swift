import Foundation

/// Physical state of the environment's air. All values ease towards their targets, so changing
/// the weather never resets what has already happened.
struct AirState: Equatable {
    /// Degrees Celsius.
    var temperature: Float = -4
    var humidity: Float = 0.75
    var fog: Float = 0.25
    var cloud: Float = 0.45
    var storm: Float = 0

    mutating func ease(to t: AirState, _ k: Float) {
        temperature += (t.temperature - temperature) * k
        humidity += (t.humidity - humidity) * k
        fog += (t.fog - fog) * k
        cloud += (t.cloud - cloud) * k
        storm += (t.storm - storm) * k
    }
}

enum EnvironmentWeather: String, Codable, CaseIterable, Identifiable {
    case followDesktop, clear, lightSnow, gentleSnow, heavySnow, blizzard, snowstorm, foggyMorning, freezingNight, windyWinter, automatic

    var id: String { rawValue }
    var title: String {
        switch self {
        case .followDesktop: return "Follow Desktop Snow"
        case .clear: return "Clear Winter"
        case .lightSnow: return "Light Snow"
        case .gentleSnow: return "Gentle Snow"
        case .heavySnow: return "Heavy Snow"
        case .blizzard: return "Blizzard"
        case .snowstorm: return "Snowstorm"
        case .foggyMorning: return "Foggy Morning"
        case .freezingNight: return "Freezing Night"
        case .windyWinter: return "Windy Winter"
        case .automatic: return "Automatic Weather"
        }
    }
    var symbol: String {
        switch self {
        case .followDesktop: return "link"
        case .clear: return "sun.max"
        case .lightSnow: return "cloud.snow"
        case .gentleSnow: return "snowflake"
        case .heavySnow: return "cloud.snow.fill"
        case .blizzard: return "wind.snow"
        case .snowstorm: return "tornado"
        case .foggyMorning: return "cloud.fog"
        case .freezingNight: return "thermometer.snowflake"
        case .windyWinter: return "wind"
        case .automatic: return "clock.arrow.2.circlepath"
        }
    }

    /// Order of the weather timeline.
    static let timeline: [EnvironmentWeather] = [.clear, .lightSnow, .heavySnow, .blizzard, .gentleSnow, .freezingNight]

    struct Values {
        var air: AirState
        /// Snowfall and wind on the same scales as the desktop settings.
        var density: Float, strength: Float, gustFrequency: Float, gustIntensity: Float, turbulence: Float, fallSpeed: Float
    }

    /// nil for the two options that take their values from elsewhere.
    var values: Values? {
        func v(_ temp: Float, _ hum: Float, _ fog: Float, _ cloud: Float, _ storm: Float, _ d: Float, _ w: Float, _ gf: Float, _ gi: Float, _ tb: Float, _ fs: Float = 1) -> Values {
            Values(air: AirState(temperature: temp, humidity: hum, fog: fog, cloud: cloud, storm: storm), density: d, strength: w, gustFrequency: gf, gustIntensity: gi, turbulence: tb, fallSpeed: fs)
        }
        switch self {
        case .followDesktop, .automatic: return nil
        case .clear: return v(-3, 0.45, 0.08, 0.12, 0, 0, 0.3, 0.2, 0.3, 0.7)
        case .lightSnow: return v(-3, 0.7, 0.22, 0.5, 0, 0.45, 0.3, 0.2, 0.3, 0.8, 0.9)
        case .gentleSnow: return v(-2, 0.75, 0.28, 0.6, 0, 0.9, 0.2, 0.1, 0.2, 0.7, 0.75)
        case .heavySnow: return v(-4, 0.9, 0.5, 0.85, 0.3, 2.4, 0.7, 0.4, 0.6, 1.2, 1.15)
        case .blizzard: return v(-9, 0.95, 0.85, 1, 1, 3.6, 3, 0.9, 1.4, 1.9, 1.5)
        case .snowstorm: return v(-7, 0.95, 0.7, 1, 0.8, 3, 2.2, 1.3, 1.6, 2.4, 1.3)
        case .foggyMorning: return v(-1, 1, 0.95, 0.7, 0, 0.12, 0.12, 0.05, 0.1, 0.5, 0.7)
        case .freezingNight: return v(-18, 0.4, 0.12, 0.08, 0, 0.05, 0.15, 0.1, 0.2, 0.5, 0.8)
        case .windyWinter: return v(-5, 0.55, 0.2, 0.45, 0.35, 0.5, 2.2, 1.4, 1.2, 1.7)
        }
    }

    static func blend(_ a: Values, _ b: Values, _ t: Float) -> Values {
        var r = a
        r.air.ease(to: b.air, t)
        r.density = mix(a.density, b.density, t); r.strength = mix(a.strength, b.strength, t)
        r.gustFrequency = mix(a.gustFrequency, b.gustFrequency, t); r.gustIntensity = mix(a.gustIntensity, b.gustIntensity, t)
        r.turbulence = mix(a.turbulence, b.turbulence, t); r.fallSpeed = mix(a.fallSpeed, b.fallSpeed, t)
        return r
    }
}
