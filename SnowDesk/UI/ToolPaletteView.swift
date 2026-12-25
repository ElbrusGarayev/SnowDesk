import AppKit
import SwiftUI

@MainActor
final class PaletteModel: ObservableObject {
    @Published var isCollapsed = false
    @Published var isVisible = false
}

/// Floating panels: the tool palette and the controls of the active tool.
@MainActor
final class ToolPaletteController {
    private unowned let coordinator: AppCoordinator
    private let model = PaletteModel()
    private var palette: NSPanel?
    private var controls: NSPanel?
    private static let originKey = "palette.origin"

    init(coordinator: AppCoordinator) { self.coordinator = coordinator }

    func toggle() { model.isVisible ? hide() : show() }

    func show() {
        if palette == nil {
            let v = ToolPaletteView(close: { [weak self] in self?.hide() }).environmentObject(coordinator)
                .environmentObject(coordinator.prefs).environmentObject(coordinator.tools).environmentObject(model)
            let p = makePanel(v)
            palette = p
            p.layoutIfNeeded()
            place(p)
        }
        guard let p = palette else { return }
        model.isVisible = true
        p.alphaValue = 0
        p.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { $0.duration = 0.18; p.animator().alphaValue = 1 }
    }

    func hide() {
        guard let p = palette else { return }
        model.isVisible = false
        UserDefaults.standard.set(NSStringFromPoint(p.frame.origin), forKey: Self.originKey)
        NSAnimationContext.runAnimationGroup({ $0.duration = 0.15; p.animator().alphaValue = 0 }, completionHandler: { [weak self] in
            MainActor.assumeIsolated {
                guard let self, !self.model.isVisible else { return }
                p.orderOut(nil)
                self.palette = nil
            }
        })
    }

    func toolChanged(_ k: ToolKind?) {
        if k != nil {
            if prefs.autoHidePalette, model.isVisible { hide() }
            showControls()
        } else {
            controls?.orderOut(nil)
            controls = nil
        }
    }

    func settingsChanged() {}

    private var prefs: AppSettings.Tools { coordinator.prefs.settings.tools }

    private func showControls() {
        if controls == nil {
            controls = makePanel(ToolControlsView().environmentObject(coordinator).environmentObject(coordinator.prefs).environmentObject(coordinator.tools))
        }
        guard let c = controls else { return }
        c.layoutIfNeeded()
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        if let v = screen?.visibleFrame { c.setFrameOrigin(CGPoint(x: v.midX - c.frame.width / 2, y: v.maxY - c.frame.height - 10)) }
        c.orderFrontRegardless()
    }

    private func place(_ p: NSPanel) {
        guard let v = (NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main)?.visibleFrame else { return }
        if let s = UserDefaults.standard.string(forKey: Self.originKey) {
            let r = CGRect(origin: NSPointFromString(s), size: p.frame.size)
            // Only if that place still exists; the display may have been unplugged.
            if NSScreen.screens.contains(where: { $0.frame.insetBy(dx: -8, dy: -8).contains(r) }) { p.setFrameOrigin(r.origin); return }
        }
        p.setFrameOrigin(CGPoint(x: v.midX - p.frame.width / 2, y: v.minY + 130))
    }

    /// Non-activating, above the overlay, draggable by its background. Being an own window,
    /// it never collects snow.
    private func makePanel<V: View>(_ view: V) -> NSPanel {
        let host = NSHostingController(rootView: view)
        host.sizingOptions = .preferredContentSize
        let p = PalettePanel(contentRect: CGRect(x: 0, y: 0, width: 100, height: 60), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.contentViewController = host
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.dockWindow)) + 1)
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        p.isMovableByWindowBackground = true
        p.hidesOnDeactivate = false
        p.isReleasedWhenClosed = false
        p.animationBehavior = .none
        return p
    }

    private final class PalettePanel: NSPanel { override var canBecomeKey: Bool { false } }
}

struct ToolPaletteView: View {
    var close: () -> Void
    @EnvironmentObject private var app: AppCoordinator
    @EnvironmentObject private var prefs: PreferencesStore
    @EnvironmentObject private var tools: ToolManager
    @EnvironmentObject private var model: PaletteModel

    private var kinds: [ToolKind] { ToolKind.allCases.filter { prefs.settings.tools.paletteTools.contains($0) } }

    var body: some View {
        HStack(spacing: 4) {
            Button { withAnimation(.spring(duration: 0.35, bounce: 0.2)) { model.isCollapsed.toggle() } } label: {
                Image(systemName: model.isCollapsed ? "chevron.right" : "chevron.left").font(.caption.weight(.bold)).frame(width: 18, height: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain).foregroundStyle(.secondary)
            .help(model.isCollapsed ? "Expand" : "Collapse")
            .accessibilityLabel(model.isCollapsed ? "Expand palette" : "Collapse palette")

            // Collapsed, the palette keeps the active (or default) tool within reach.
            ForEach(model.isCollapsed ? [tools.active ?? prefs.settings.tools.defaultTool] : kinds) { k in
                ToolButton(kind: k, isSelected: tools.active == k) {
                    if tools.active == k { app.deactivateTool() } else { app.activate(k) }
                }
            }

            Button(action: close) {
                Image(systemName: "xmark").font(.caption2.weight(.bold)).frame(width: 18, height: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain).foregroundStyle(.secondary).help("Close").accessibilityLabel("Close palette")
        }
        .padding(.horizontal, 6).padding(.vertical, 7)
        .paletteBackground(18)
        .fixedSize()
    }
}

private struct ToolButton: View {
    var kind: ToolKind
    var isSelected: Bool
    var action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 1) {
                Image(nsImage: ToolIconCache.image(kind, 46))
                    .frame(width: 46, height: 46)
                    .scaleEffect(hovering ? 1.14 : 1)
                    .rotationEffect(.degrees(hovering ? -5 : 0))
                Text("\(kind.number)").font(.system(size: 9, weight: .semibold).monospacedDigit())
                    .foregroundStyle(isSelected ? Color.accentColor : .secondary)
            }
            .padding(.horizontal, 5).padding(.top, 3).padding(.bottom, 2)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(isSelected ? Color.accentColor.opacity(0.24) : Color.primary.opacity(hovering ? 0.08 : 0)))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.accentColor.opacity(isSelected ? 0.75 : 0), lineWidth: 1.5))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { h in withAnimation(.spring(duration: 0.28, bounce: 0.45)) { hovering = h } }
        .help("\(kind.title) (\(kind.number))\n\(kind.instructions)")
        .accessibilityLabel(kind.title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

extension View {
    /// Translucent, blurred, softly bordered panel background.
    func paletteBackground(_ radius: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        return background(BlurView().clipShape(shape))
            .overlay(shape.strokeBorder(Color.primary.opacity(0.14), lineWidth: 1))
            .clipShape(shape)
    }
}

/// Behind-window blur that stays active although the panel never becomes key.
struct BlurView: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = .popover
        v.blendingMode = .behindWindow
        v.state = .active
        return v
    }
    func updateNSView(_ v: NSVisualEffectView, context: Context) {}
}
