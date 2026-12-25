import CoreGraphics
import Foundation

/// Saves accumulated snow between launches, in Application Support, on this Mac only.
struct SavedSnow: Codable, Equatable {
    struct Surface: Codable, Equatable {
        /// Display UUID for floors, "dock", or a window number.
        var key: String
        var pid: Int32
        var width: Float
        var mass: [Float]
        var compaction: [Float]
    }
    var savedAt = Date()
    var surfaces: [Surface] = []
}

final class PersistenceManager {
    let url: URL

    init(directory: URL? = nil) {
        let base = directory ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(Bundle.main.bundleIdentifier ?? "app.snowdesk.SnowDesk", isDirectory: true)
        url = base.appendingPathComponent("snow.json")
    }

    func save(_ registry: SurfaceRegistry, displays: [DisplayInfo]) {
        var out = SavedSnow()
        registry.forEachStored { s in
            guard s.field.totalMass > 1, let key = Self.key(s.kind, displays) else { return }
            out.surfaces.append(.init(key: key, pid: s.ownerPID, width: s.width, mass: s.field.mass, compaction: s.field.compaction))
        }
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(out).write(to: url, options: .atomic)
        } catch { NSLog("SnowDesk: could not save snow: \(error.localizedDescription)") }
    }

    func load() -> SavedSnow? {
        guard let d = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(SavedSnow.self, from: d)
    }

    func clear() { try? FileManager.default.removeItem(at: url) }

    /// Puts saved snow back onto matching surfaces.
    /// Window numbers stay valid while a window is open, so they also match after a relaunch.
    /// - Returns: restored mass and the entries that have no surface yet.
    static func restore(_ saved: SavedSnow, into registry: SurfaceRegistry, displays: [DisplayInfo]) -> (mass: Float, rest: SavedSnow) {
        var mass: Float = 0
        var rest = saved
        rest.surfaces.removeAll { e in
            guard let s = registry.surfaces.first(where: { key($0.kind, displays) == e.key }) else { return false }
            guard !s.isWindow || (s.ownerPID == e.pid && abs(s.width - e.width) < 1) else { return true }
            let before = s.field.totalMass
            s.field.restore(mass: e.mass, compaction: e.compaction)
            mass += s.field.totalMass - before
            return true
        }
        return (mass, rest)
    }

    private static func key(_ k: SurfaceKind, _ displays: [DisplayInfo]) -> String? {
        switch k {
        case .window(let id): return "w\(id)"
        case .floor(let id): return displays.first { $0.id == id }.map { "f" + $0.uuid }
        case .dock: return "dock"
        }
    }
}
