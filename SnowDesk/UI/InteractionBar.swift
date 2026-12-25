import AppKit
import SwiftUI

/// Small panel with the way out of interaction mode.
@MainActor
final class InteractionBarController {
    private unowned let coordinator: AppCoordinator
    private var panel: NSPanel?

    init(coordinator: AppCoordinator) { self.coordinator = coordinator }

    /// Hidden while a tool is out: the tool's own panel takes its place.
    func update() {
        guard coordinator.wallpapers.isInteracting, coordinator.tools.active == nil else { panel?.orderOut(nil); panel = nil; return }
        guard panel == nil else { return }
        let host = NSHostingController(rootView: InteractionBar().environmentObject(coordinator).environmentObject(coordinator.wallpapers))
        host.sizingOptions = .preferredContentSize
        let p = BarPanel(contentRect: CGRect(x: 0, y: 0, width: 100, height: 60), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.contentViewController = host
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.dockWindow)) + 1)
        p.collectionBehavior = [.canJoinAllSpaces, .ignoresCycle]
        p.isMovableByWindowBackground = true
        p.hidesOnDeactivate = false
        p.isReleasedWhenClosed = false
        p.animationBehavior = .none
        p.layoutIfNeeded()
        if let v = (NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main)?.visibleFrame {
            p.setFrameOrigin(CGPoint(x: v.midX - p.frame.width / 2, y: v.maxY - p.frame.height - 10))
        }
        panel = p
        p.orderFrontRegardless()
    }

    private final class BarPanel: NSPanel { override var canBecomeKey: Bool { false } }
}

struct InteractionBar: View {
    @EnvironmentObject private var app: AppCoordinator
    @EnvironmentObject private var wallpapers: WallpaperManager

    static func hint(_ id: String) -> String {
        switch id {
        case "AlpineCabin": return "Click windows, lanterns and the chimney · Drag branches · Drag over snow to walk"
        case "WinterKyoto": return "Click or push the lanterns · Shake bamboo and trees · Touch the stream"
        case "NordicAurora": return "Move through the aurora · Click the sky for a shooting star · Walk on the lake"
        case "NewYorkWinter": return "Click single windows and street lamps · Drag over snow to walk"
        case "FrozenForest": return "Drag branches to shake off snow · Touch the river · Click near the birds"
        default: return "Click and drag anything"
        }
    }

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 12) {
                Image(systemName: "hand.point.up.left.fill").foregroundStyle(.tint)
                Text(PreviewCache.configurations.first { $0.id == wallpapers.leading }?.title ?? "Wallpaper").font(.headline)
                Button { app.togglePalette() } label: { Label("Tools", systemImage: "wand.and.stars") }
                Button { app.toggleInteraction() } label: { Label("Exit", systemImage: "xmark.circle.fill") }.help("Exit interaction mode (Esc or right-click)")
            }
            Text(Self.hint(wallpapers.leading) + " · Esc: exit").font(.caption).foregroundStyle(.secondary)
        }
        .padding(.horizontal, 14).padding(.vertical, 9)
        .paletteBackground(16)
        .fixedSize()
    }
}
