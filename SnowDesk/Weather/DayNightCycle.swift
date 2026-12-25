import Foundation
import simd

enum TimeOfDayMode: String, Codable, CaseIterable, Identifiable {
    case signature, earlyMorning, sunrise, daytime, goldenHour, sunset, evening, midnight, localTime, cycle, fixed
    var id: String { rawValue }
    var title: String {
        switch self {
        case .signature: return "Wallpaper’s Own"
        case .earlyMorning: return "Early Morning"
        case .sunrise: return "Sunrise"
        case .daytime: return "Daytime"
        case .goldenHour: return "Golden Hour"
        case .sunset: return "Sunset"
        case .evening: return "Evening"
        case .midnight: return "Midnight"
        case .localTime: return "Real Local Time"
        case .cycle: return "Automatic Cycle"
        case .fixed: return "Fixed Time"
        }
    }
    var hour: Float? {
        switch self {
        case .earlyMorning: return 6.1
        case .sunrise: return 7.3
        case .daytime: return 12
        case .goldenHour: return 16.2
        case .sunset: return 17.2
        case .evening: return 19.3
        case .midnight: return 0
        default: return nil
        }
    }
}

/// The scene clock: decides the hour and moves there gradually.
struct DayNightCycle {
    private(set) var hour: Float
    private var started = false

    init(hour: Float = 20) { self.hour = hour }

    /// - Parameter cycleMinutes: real minutes for one whole day in cycle mode.
    mutating func step(mode: TimeOfDayMode, signature: Float, fixed: Float, cycleMinutes: Float, date: Date = Date(), dt: Float) {
        if mode == .cycle, started {
            hour = (hour + dt / max(1, cycleMinutes * 60) * 24).truncatingRemainder(dividingBy: 24)
            return
        }
        let target: Float
        switch mode {
        case .signature: target = signature
        case .fixed: target = fixed
        case .localTime:
            let c = Calendar.current.dateComponents([.hour, .minute, .second], from: date)
            target = Float(c.hour ?? 0) + Float(c.minute ?? 0) / 60 + Float(c.second ?? 0) / 3600
        case .cycle: target = signature
        default: target = mode.hour ?? signature
        }
        guard started else { hour = target; started = true; return }
        // Shortest way round the clock, about fifteen seconds for half a day.
        var d = (target - hour).truncatingRemainder(dividingBy: 24)
        if d > 12 { d -= 24 } else if d < -12 { d += 24 }
        let s = min(abs(d), (abs(d) * 0.35 + 0.12) * dt)
        hour = (hour + (d < 0 ? -s : s) + 24).truncatingRemainder(dividingBy: 24)
    }

    mutating func jump(to h: Float) { hour = h; started = true }

    /// Progress along the light's arc, 0...1; outside that range the body is below the horizon.
    static func sunProgress(_ h: Float) -> Float { (h - 6.2) / (17.9 - 6.2) }
    static func moonProgress(_ h: Float) -> Float { ((h < 12 ? h + 24 : h) - 16.5) / (31.2 - 16.5) }
}

/// Path of sun and moon chosen per scene, with four baked shadow directions along it.
struct LightArc: Codable, Equatable {
    /// Compass angle in degrees: 0 = away from the camera, 90 = right, 180 = behind the camera.
    var start: Float = -75, end: Float = 75
    var height: Float = 38
    static let samples: [Float] = [0.06, 0.34, 0.66, 0.94]

    func direction(_ t: Float) -> V3 {
        let t = clamp(t, 0, 1), a = mix(start, end, t) * .pi / 180, e = max(5, height * sin(t * .pi)) * .pi / 180
        return v3(sin(a) * cos(e), sin(e), -cos(a) * cos(e))
    }
    func weights(_ t: Float) -> SIMD4<Float> {
        var w = SIMD4<Float>.zero
        let s = Self.samples
        if t <= s[0] { w[0] = 1; return w }
        for i in 0..<3 where t <= s[i + 1] { let k = (t - s[i]) / (s[i + 1] - s[i]); w[i] = 1 - k; w[i + 1] = k; return w }
        w[3] = 1
        return w
    }
}
