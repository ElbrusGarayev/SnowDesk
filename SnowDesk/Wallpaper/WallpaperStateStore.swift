import Foundation

/// Remembers each wallpaper's snow, melted places and switches, per display shape and display.
/// Files stay in Application Support on this Mac.
final class WallpaperStateStore {
    struct State: Codable, Equatable {
        var version = 1
        var savedAt = Date()
        var snow: EnvironmentalSnowSystem.Saved
        /// Switched lamps and windows by light table entry.
        var switches: [Int: Bool]
        var hour: Float
    }

    let folder: URL
    /// The absence that is simulated at most, whatever the clock says.
    static let longestAbsence: Double = 12 * 3600

    init(directory: URL? = nil) {
        let base = directory ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(Bundle.main.bundleIdentifier ?? "app.snowdesk.SnowDesk", isDirectory: true)
        folder = base.appendingPathComponent("Wallpapers", isDirectory: true)
    }

    private func url(_ id: String, _ display: String) -> URL {
        let safe = "\(id)-\(display)".map { $0.isLetter || $0.isNumber || $0 == "-" ? $0 : "_" }
        return folder.appendingPathComponent(String(safe) + ".json")
    }

    static func capture(_ e: EnvironmentEngine) -> State { State(snow: e.snow.save(), switches: e.switches, hour: e.clock.hour) }

    func save(_ s: State, wallpaper: String, display: String) {
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try JSONEncoder().encode(s).write(to: url(wallpaper, display), options: .atomic)
        } catch { NSLog("SnowDesk: could not save wallpaper state: \(error.localizedDescription)") }
    }

    func load(wallpaper: String, display: String) -> State? {
        guard let d = try? Data(contentsOf: url(wallpaper, display)) else { return nil }
        return try? JSONDecoder().decode(State.self, from: d)
    }

    /// Puts a state back and adds the snow that fell in the meantime, in one step.
    static func restore(_ s: State, into e: EnvironmentEngine, offline: (density: Float, speed: Float)?, now: Date = Date()) {
        guard e.snow.restore(s.snow) else { return }
        e.setSwitches(s.switches)
        if let o = offline {
            let away = min(max(0, now.timeIntervalSince(s.savedAt)), longestAbsence)
            // A minute's restart should show exactly what was left behind.
            if away > 60 { e.snow.accumulateOffline(seconds: away, snowfall: min(1, o.density), speed: min(2, o.speed)) }
        }
    }

    func forget(wallpaper: String, display: String) { try? FileManager.default.removeItem(at: url(wallpaper, display)) }
    /// Deletes only files this store has written.
    func forgetAll() {
        for f in (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [] where f.pathExtension == "json" { try? FileManager.default.removeItem(at: f) }
    }
}
