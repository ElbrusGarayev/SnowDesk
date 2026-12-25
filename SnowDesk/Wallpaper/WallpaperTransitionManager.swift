import Foundation

/// Progress of a crossfade between two wallpapers.
struct WallpaperTransitionManager {
    static let duration: Float = 1.6
    private(set) var progress: Float = 1
    var isRunning: Bool { progress < 1 }

    mutating func begin() { progress = 0 }
    mutating func finish() { progress = 1 }
    mutating func step(_ dt: Float) { progress = min(1, progress + dt / Self.duration) }

    /// Opacity of the incoming picture. Smooth at both ends.
    var opacity: Float { progress * progress * (3 - 2 * progress) }
}
