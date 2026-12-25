import Foundation
import simd

/// Light and colour of the air at one moment.
struct AtmosphericLighting {
    var sun = V3.zero, sunPower: Float = 0
    var moon = V3.zero, moonPower: Float = 0
    var skyTop = V3.zero, horizon = V3.zero, ambient = V3.zero
    var ambientPower: Float = 1
    var stars: Float = 0
    var exposure: Float = 1
    /// 0 by day, 1 at night: lamps and windows.
    var lamps: Float = 0

    private struct Key { var hour: Float; var v: AtmosphericLighting }

    private static func key(_ h: Float, sun: V3, _ sp: Float, moon mp: Float, top: V3, horizon: V3, ambient: V3, _ ap: Float, stars: Float, exposure: Float, lamps: Float) -> Key {
        Key(hour: h, v: AtmosphericLighting(sun: sun, sunPower: sp, moon: v3(0.55, 0.7, 1), moonPower: mp, skyTop: top, horizon: horizon, ambient: ambient,
                                            ambientPower: ap, stars: stars, exposure: exposure, lamps: lamps))
    }

    /// Hand-graded sky through the day, linear light.
    private static let keys: [Key] = [
        key(0, sun: v3(1, 0.5, 0.25), 0, moon: 0.62, top: v3(0.006, 0.013, 0.042), horizon: v3(0.026, 0.05, 0.105), ambient: v3(0.05, 0.085, 0.17), 1, stars: 1, exposure: 1.5, lamps: 1),
        key(4.8, sun: v3(1, 0.4, 0.2), 0, moon: 0.45, top: v3(0.009, 0.02, 0.06), horizon: v3(0.05, 0.07, 0.13), ambient: v3(0.06, 0.09, 0.17), 1, stars: 0.8, exposure: 1.45, lamps: 1),
        key(6.3, sun: v3(1, 0.42, 0.2), 0.25, moon: 0.08, top: v3(0.05, 0.1, 0.24), horizon: v3(0.62, 0.32, 0.27), ambient: v3(0.2, 0.2, 0.3), 1, stars: 0.1, exposure: 1.2, lamps: 0.85),
        key(7.4, sun: v3(1, 0.56, 0.28), 2, moon: 0, top: v3(0.13, 0.25, 0.5), horizon: v3(1.0, 0.62, 0.42), ambient: v3(0.36, 0.38, 0.5), 1, stars: 0, exposure: 0.8, lamps: 0.35),
        key(9.5, sun: v3(1, 0.84, 0.64), 3, moon: 0, top: v3(0.16, 0.36, 0.76), horizon: v3(0.72, 0.8, 0.9), ambient: v3(0.44, 0.53, 0.7), 1, stars: 0, exposure: 0.5, lamps: 0.05),
        key(12.5, sun: v3(1, 0.93, 0.82), 3.3, moon: 0, top: v3(0.14, 0.36, 0.82), horizon: v3(0.66, 0.8, 0.95), ambient: v3(0.46, 0.57, 0.76), 1, stars: 0, exposure: 0.46, lamps: 0),
        key(15.6, sun: v3(1, 0.76, 0.48), 2.8, moon: 0, top: v3(0.15, 0.32, 0.68), horizon: v3(0.86, 0.72, 0.6), ambient: v3(0.42, 0.46, 0.6), 1, stars: 0, exposure: 0.58, lamps: 0.15),
        key(16.9, sun: v3(1, 0.5, 0.2), 2, moon: 0, top: v3(0.12, 0.19, 0.42), horizon: v3(1.1, 0.5, 0.26), ambient: v3(0.34, 0.31, 0.42), 1, stars: 0, exposure: 0.85, lamps: 0.6),
        key(17.9, sun: v3(1, 0.32, 0.13), 0.3, moon: 0.06, top: v3(0.04, 0.075, 0.2), horizon: v3(0.52, 0.23, 0.21), ambient: v3(0.15, 0.16, 0.28), 1, stars: 0.15, exposure: 1.2, lamps: 1),
        key(19.2, sun: v3(1, 0.4, 0.2), 0, moon: 0.4, top: v3(0.008, 0.026, 0.095), horizon: v3(0.05, 0.095, 0.22), ambient: v3(0.075, 0.115, 0.22), 1, stars: 0.6, exposure: 1.42, lamps: 1),
        key(21.5, sun: v3(1, 0.4, 0.2), 0, moon: 0.62, top: v3(0.006, 0.015, 0.048), horizon: v3(0.03, 0.055, 0.115), ambient: v3(0.05, 0.088, 0.175), 1, stars: 1, exposure: 1.5, lamps: 1)
    ]

    static func at(hour h: Float, air: AirState) -> AtmosphericLighting {
        let h = (h.truncatingRemainder(dividingBy: 24) + 24).truncatingRemainder(dividingBy: 24)
        let j = keys.firstIndex { $0.hour > h } ?? keys.count
        let a = keys[j - 1], b = j < keys.count ? keys[j] : Key(hour: 24, v: keys[0].v)
        var t = (h - a.hour) / (b.hour - a.hour)
        t = t * t * (3 - 2 * t)
        func l(_ k: KeyPath<AtmosphericLighting, Float>) -> Float { mix(a.v[keyPath: k], b.v[keyPath: k], t) }
        func c(_ k: KeyPath<AtmosphericLighting, V3>) -> V3 { simd_mix(a.v[keyPath: k], b.v[keyPath: k], V3(repeating: t)) }
        var r = AtmosphericLighting(sun: c(\.sun), sunPower: l(\.sunPower), moon: c(\.moon), moonPower: l(\.moonPower), skyTop: c(\.skyTop), horizon: c(\.horizon),
                                    ambient: c(\.ambient), ambientPower: 1, stars: l(\.stars), exposure: l(\.exposure), lamps: l(\.lamps))
        // Clouds and storms take direct light away and turn the sky into one large soft lamp.
        let cover = clamp(air.cloud * 0.75 + air.storm * 0.35, 0, 1)
        r.sunPower *= 1 - 0.88 * cover * cover
        r.moonPower *= 1 - 0.7 * cover * cover
        r.stars *= max(0, 1 - cover * 1.35)
        let grey = simd_dot(r.horizon, v3(0.3, 0.5, 0.2))
        let k = V3(repeating: cover * 0.7)
        r.skyTop = simd_mix(r.skyTop, v3(0.8, 0.88, 1) * grey * 0.75, k)
        r.horizon = simd_mix(r.horizon, v3(0.9, 0.95, 1.04) * grey * 0.9, k)
        r.ambientPower = 1 + 0.18 * cover
        r.lamps = max(r.lamps, air.storm * 0.6)
        return r
    }
}
