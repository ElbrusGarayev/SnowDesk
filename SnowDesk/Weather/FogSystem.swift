import Foundation

/// Turns humidity, storm and time of day into haze density and ground mist.
enum FogSystem {
    /// - Returns: haze density per metre and strength of the drifting mist layer.
    static func evaluate(_ air: AirState, snowfall: Float, hour: Float, base: Float) -> (density: Float, mist: Float) {
        // Mist forms when cold, damp air settles around dawn.
        let dawn = max(0, 1 - abs(hour - 7) / 2.5), dusk = max(0, 1 - abs(hour - 18.5) / 2.5) * 0.5
        let mist = clamp(air.fog * (0.55 + 0.5 * dawn + 0.3 * dusk) * (0.4 + 0.6 * air.humidity), 0, 1)
        let density = base * (0.45 + 1.9 * air.fog * air.fog + 0.35 * min(snowfall, 4) + 2.2 * air.storm * air.storm)
        return (density, mist)
    }
}
