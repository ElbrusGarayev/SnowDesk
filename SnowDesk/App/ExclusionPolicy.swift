import CoreGraphics
import Foundation

/// Decides on which displays the overlay must be hidden. Pure logic.
enum ExclusionPolicy {
    static let presentationApps: Set<String> = [
        "com.apple.iWork.Keynote", "com.apple.Keynote", "com.microsoft.Powerpoint", "org.libreoffice.script",
        "com.google.android.apps.docs.editors.slides", "com.prezi.desktop"
    ]

    struct Input {
        var displays: [DisplayInfo]
        /// Front to back, including menu bars and large windows on higher levels.
        var windows: [WindowSnapshot]
        var frontmostBundle: String?
        var bundle: (pid_t) -> String?
        var exclusions: AppSettings.Exclusions
        var fullScreenSupport: Bool
    }

    /// The window that fills a display in a full-screen Space. macOS shows no menu bar window
    /// there, which tells full screen apart from a merely maximised window.
    /// Slide shows and some games instead raise a window above everything else. Transparent
    /// overlays of other utilities look the same, but never belong to the frontmost app.
    static func fullScreenWindow(on d: DisplayInfo, windows: [WindowSnapshot], isFrontmost: (pid_t) -> Bool) -> WindowSnapshot? {
        let hasMenuBar = windows.contains { $0.isMenuBar && $0.frame.intersects(d.frame) }
        return windows.first { w in
            guard !w.isMenuBar, w.alpha > 0.5, !w.isSystemOwned else { return false }
            let fills = w.frame.width >= d.frame.width - 1 && w.frame.minX <= d.frame.minX + 1
                && w.frame.maxY >= d.frame.maxY - 1 && w.frame.minY <= d.frame.minY + 45 && w.frame.intersects(d.frame)
            return fills && (w.layer == 0 ? !hasMenuBar : isFrontmost(w.pid))
        }
    }

    static func hiddenDisplays(_ i: Input) -> Set<CGDirectDisplayID> {
        if let f = i.frontmostBundle, i.exclusions.apps.contains(f) { return Set(i.displays.map(\.id)) }
        var out = Set<CGDirectDisplayID>()
        for d in i.displays {
            let front: (pid_t) -> Bool = { i.frontmostBundle != nil && i.bundle($0) == i.frontmostBundle }
            guard let w = fullScreenWindow(on: d, windows: i.windows, isFrontmost: front) else { continue }
            let b = i.bundle(w.pid) ?? ""
            if !i.fullScreenSupport || i.exclusions.fullScreenApps.contains(b)
                || (i.exclusions.duringPresentations && presentationApps.contains(b)) { out.insert(d.id) }
        }
        return out
    }
}

extension WindowSnapshot {
    var isSystemOwned: Bool { ["Dock", "Window Server", "WindowManager", "Control Center", "Notification Center", "Spotlight", "loginwindow"].contains(owner) }
    var isMenuBar: Bool { layer == 24 && owner == "Window Server" && frame.height < 80 }
    /// Windows SnowDesk cares about at all.
    var isRelevant: Bool { layer == 0 || isMenuBar || (layer > 0 && layer < 2000 && !isSystemOwned && frame.width > 900 && frame.height > 500) }
}
