import Foundation
import simd

/// One weather for wallpaper and desktop snow. The desktop's simulation stays the source of
/// wind and snowfall; this adds the state of the air and, when the user picks a condition for
/// the environment, steers the desktop's weather towards it.
final class WeatherManager {
    private(set) var condition = EnvironmentWeather.followDesktop
    /// Condition in force right now; differs from `condition` only for automatic weather.
    private(set) var current = EnvironmentWeather.followDesktop
    private(set) var stage = 0
    private var stageTime: Float = 0
    private var airs: [String: AirState] = [:]
    var stageMinutes: Float = 12

    /// Seconds in which most of a change has happened.
    static let easing: Float = 6

    func select(_ c: EnvironmentWeather) {
        guard c != condition else { return }
        condition = c; stage = 0; stageTime = 0
        current = c == .automatic ? EnvironmentWeather.timeline[0] : c
    }

    /// Advances automatic weather through its timeline.
    func step(dt: Float) {
        guard condition == .automatic else { return }
        stageTime += dt
        if stageTime >= max(1, stageMinutes) * 60 {
            stageTime = 0
            stage = (stage + 1) % EnvironmentWeather.timeline.count
            current = EnvironmentWeather.timeline[stage]
        }
    }

    /// What the desktop simulation should aim for; nil leaves it to the user's settings.
    var override: EnvironmentWeather.Values? { current.values }

    /// Air a wallpaper should move towards. While following the desktop, a scene keeps its
    /// own air in calm weather and is drawn into the storm as snowfall and wind increase.
    static func air(signature: AirState, density: Float, strength: Float) -> AirState {
        let storm = EnvironmentWeather.blizzard.values!.air, k = smoothstep(0.8, 3.4, density * 0.75 + strength * 0.4)
        var a = signature
        a.ease(to: storm, k)
        return a
    }

    /// Weather as one wallpaper feels it, eased from step to step.
    func shared(for c: SceneConfiguration, engine e: SimulationEngine, isSnowing: Bool, dt: Float) -> SharedWeather {
        let w = e.weather, signature = (c.weather.values ?? EnvironmentWeather.gentleSnow.values!).air
        let goal = current.values?.air ?? Self.air(signature: signature, density: isSnowing ? w.density : 0, strength: w.windStrength)
        var a = airs[c.id] ?? goal
        a.ease(to: goal, 1 - exp(-dt / Self.easing))
        airs[c.id] = a
        let s = e.settings.accumulation
        return SharedWeather(wind: e.wind.velocity, gust: e.wind.gust, turbulence: w.turbulence, snowfall: isSnowing ? w.density : 0, air: a, sparkle: w.sparkle,
                             accumulationSpeed: s.enabled ? s.speed : 0, naturalMelting: s.naturalMelting)
    }
}
