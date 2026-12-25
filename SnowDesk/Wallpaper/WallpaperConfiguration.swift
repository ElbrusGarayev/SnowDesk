import Foundation
import simd

struct SceneCamera: Codable, Equatable {
    var eye: [Float] = [0, 2, 10]
    var target: [Float] = [0, 2, 0]
    /// Vertical field of view in degrees at 16:10; wider displays see more at the sides.
    var fov: Float = 40

    var position: V3 { v3(eye[0], eye[1], eye[2]) }
    var forward: V3 { simd_normalize(v3(target[0], target[1], target[2]) - position) }

    /// Image-plane half extents for a display shape. Narrow displays keep the picture's height
    /// and lose its sides; nothing is stretched.
    func basis(aspect: Float) -> (right: V3, up: V3, forward: V3) {
        let f = forward, r = simd_normalize(simd_cross(f, v3(0, 1, 0))), u = simd_cross(r, f)
        let t = tan(fov * .pi / 360)
        return (r * t * aspect, u * t, f)
    }
}

/// `scene.json` in each wallpaper's resource folder: identity, camera, mood and defaults.
struct SceneConfiguration: Codable, Equatable {
    var id: String
    var title: String
    var summary: String
    /// Signature hour of the day.
    var hour: Float
    var weather: EnvironmentWeather
    var camera: SceneCamera
    var arc: LightArc
    var fog: Float
    var exposure: Float
    var saturation: Float
    var vignette: Float
    var warmth: Float
    var aurora: Float = 0
    var shafts: Float = 0

    static func load(_ id: String, bundle: Bundle = .main) throws -> SceneConfiguration {
        guard let u = url(id, "scene.json", bundle: bundle) else { throw RendererError.shader("Wallpaper \(id) has no scene.json") }
        return try JSONDecoder().decode(SceneConfiguration.self, from: Data(contentsOf: u))
    }
    static func url(_ id: String, _ file: String, bundle: Bundle = .main) -> URL? {
        let u = (bundle.resourceURL ?? bundle.bundleURL).appendingPathComponent("Wallpapers/\(id)/\(file)")
        return FileManager.default.fileExists(atPath: u.path) ? u : nil
    }
}

enum WallpaperQuality: String, Codable, CaseIterable, Identifiable {
    case automatic, eco, balanced, ultra
    var id: String { rawValue }
    var title: String { rawValue.capitalized }

    struct Budget: Equatable {
        var fps: Float
        /// Longest side of the baked surface maps, pixels.
        var mapSize: Int
        /// Output pixels per point.
        var scale: Float
        var flakes: Int
        var reflectionSteps: Float
        var snowSteps: Float
        var shadowSize: Int
        var skyDirections: Int
        /// Seconds between refreshes of the lit layers while nobody touches the scene.
        var relight: Float
    }
    /// `automatic` is resolved by `WallpaperVisibilityManager.budget`.
    var budget: Budget {
        switch self {
        case .eco: return Budget(fps: 15, mapSize: 1440, scale: 1, flakes: 1200, reflectionSteps: 10, snowSteps: 8, shadowSize: 2048, skyDirections: 32, relight: 0.6)
        case .balanced, .automatic: return Budget(fps: 30, mapSize: 2048, scale: 1.5, flakes: 3000, reflectionSteps: 18, snowSteps: 14, shadowSize: 3072, skyDirections: 48, relight: 0.3)
        case .ultra: return Budget(fps: 60, mapSize: 3072, scale: 2, flakes: 6000, reflectionSteps: 28, snowSteps: 20, shadowSize: 4096, skyDirections: 64, relight: 0.15)
        }
    }
}
