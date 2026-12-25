import Foundation

/// One wallpaper. A scene supplies geometry and its own behaviour; rendering, snow, wind,
/// water and tools are shared. To add a wallpaper, implement this protocol, add its folder
/// under Resources/Wallpapers and list it in `SceneCatalog`.
protocol WallpaperScene: AnyObject {
    static var id: String { get }
    init()
    func build(_ m: SceneModel)
    /// Scene-specific life, called every simulation step.
    func update(_ e: EnvironmentEngine, dt: Float)
    /// A click that hit no switchable object. Return true if the scene reacted.
    func clicked(_ e: EnvironmentEngine, uv: V2, hit: SurfaceHit?) -> Bool
}

extension WallpaperScene {
    func update(_ e: EnvironmentEngine, dt: Float) {}
    func clicked(_ e: EnvironmentEngine, uv: V2, hit: SurfaceHit?) -> Bool { false }
}

enum SceneCatalog {
    static let scenes: [WallpaperScene.Type] = [AlpineCabinScene.self, WinterKyotoScene.self, NordicAuroraScene.self, NewYorkWinterScene.self, FrozenForestScene.self]
    static var ids: [String] { scenes.map { $0.id } }
    static func make(_ id: String) -> WallpaperScene? { scenes.first { $0.id == id }?.init() }
}
