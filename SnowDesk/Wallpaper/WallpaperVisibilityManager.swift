import CoreGraphics
import Foundation

/// Decides how much of a wallpaper can be seen and what it may cost. Pure logic.
enum WallpaperVisibilityManager {
    /// Share of a display hidden behind ordinary windows, 0...1, sampled on a coarse grid.
    static func coverage(of display: CGRect, windows: [WindowSnapshot], own: pid_t = getpid()) -> Float {
        let list = windows.filter { $0.isOrdinary && $0.alpha > 0.95 && $0.pid != own && $0.frame.intersects(display) }.map(\.frame)
        guard !list.isEmpty else { return 0 }
        let nx = 48, ny = 30
        var hidden = 0
        for y in 0..<ny { for x in 0..<nx {
            let p = CGPoint(x: display.minX + (CGFloat(x) + 0.5) / CGFloat(nx) * display.width, y: display.minY + (CGFloat(y) + 0.5) / CGFloat(ny) * display.height)
            if list.contains(where: { $0.contains(p) }) { hidden += 1 }
        } }
        return Float(hidden) / Float(nx * ny)
    }

    /// True if an application's window lies over a point, so tools must not reach the wallpaper.
    static func isCovered(_ p: CGPoint, windows: [WindowSnapshot]) -> Bool {
        windows.contains { $0.isOrdinary && $0.frame.contains(p) }
    }

    enum Activity: Equatable {
        /// Full frame rate.
        case animated
        /// Drawn once, then left alone.
        case still
        /// Not drawn; snow, weather and time go on in large, cheap steps.
        case covered
    }

    struct Input {
        var settings = WallpaperSettings()
        var power = PowerManager.State()
        var coverage: Float = 0
        /// What macOS says about the window; false when nothing of it is on screen.
        var isOnScreen = true
        var isInteracting = false
        var isPaused = false
        /// The Mac was too slow for the full resolution. Stays set until something changes, so the
        /// picture does not switch back and forth.
        var isThrottled = false
    }

    static func activity(_ i: Input) -> Activity {
        if i.power.isAway || !i.isOnScreen || (i.coverage > 0.985 && !i.isInteracting) { return .covered }
        if i.isPaused || (i.settings.staticOnBattery && i.power.onBattery && !i.isInteracting) { return .still }
        return .animated
    }

    /// The quality at which surface maps are built. It changes only with the settings or when
    /// the Mac saves power, because building them takes a moment.
    static func tier(_ s: WallpaperSettings, power: PowerManager.State) -> WallpaperQuality {
        guard s.quality == .automatic else { return s.quality }
        if power.lowPowerMode || power.thermal == .critical { return .eco }
        return power.onBattery || power.thermal == .serious ? .balanced : .ultra
    }

    static func budget(_ i: Input) -> WallpaperQuality.Budget {
        let t = tier(i.settings, power: i.power)
        var b = t.budget
        if i.settings.quality == .automatic {
            // Scenery moves gently: 30 fps look the same from a normal distance.
            b.fps = min(b.fps, 30)
            if i.isThrottled { b.scale = min(b.scale, 1.5); b.flakes /= 2 }
        }
        // Little to see: spend less, but stay fluid enough not to be noticed.
        if i.coverage > 0.8 { b.fps = min(b.fps, 15); b.reflectionSteps = min(b.reflectionSteps, 12) }
        if i.isInteracting { b.fps = max(b.fps, i.power.lowPowerMode ? 30 : 60) }
        return b
    }
}
