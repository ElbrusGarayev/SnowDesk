import AppKit
import SwiftUI

/// Settings and onboarding windows, created when needed and released when closed.
@MainActor
final class AuxiliaryWindows: NSObject, NSWindowDelegate {
    private unowned let coordinator: AppCoordinator
    private var settings: NSWindow?
    private var onboarding: NSWindow?
    private var gallery: NSWindow?

    init(coordinator: AppCoordinator) { self.coordinator = coordinator }

    var isSettingsVisible: Bool { settings?.isVisible ?? false }

    func showSettings() {
        if settings == nil {
            let v = SettingsView().environmentObject(coordinator).environmentObject(coordinator.prefs)
                .environmentObject(coordinator.permissions).environmentObject(coordinator.hotKeys)
            let w = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 760, height: 560),
                             styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
            w.contentViewController = NSHostingController(rootView: v)
            w.title = "SnowDesk Settings"
            w.setContentSize(CGSize(width: 760, height: 560))
            settings = prepare(w)
        }
        present(settings)
    }

    var isGalleryVisible: Bool { gallery?.isVisible ?? false }

    func showGallery() {
        if gallery == nil {
            let v = WallpaperGalleryView().environmentObject(coordinator).environmentObject(coordinator.prefs)
                .environmentObject(coordinator.wallpapers).environmentObject(coordinator.tools)
            let size = CGSize(width: 1060, height: 720)
            let w = NSWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
            w.contentViewController = NSHostingController(rootView: v)
            w.title = "Wallpapers"
            w.setContentSize(size)
            gallery = prepare(w)
        }
        present(gallery)
    }

    func showOnboarding() {
        if onboarding == nil {
            let v = OnboardingView { [weak self] in self?.onboarding?.close() }
                .environmentObject(coordinator).environmentObject(coordinator.prefs).environmentObject(coordinator.permissions)
            let host = NSHostingController(rootView: v)
            let w = NSWindow(contentViewController: host)
            w.styleMask = [.titled, .closable, .fullSizeContentView]
            w.titlebarAppearsTransparent = true
            w.titleVisibility = .hidden
            w.isMovableByWindowBackground = true
            w.title = "Welcome to SnowDesk"
            onboarding = prepare(w)
        }
        present(onboarding)
    }

    private func prepare(_ w: NSWindow) -> NSWindow {
        w.isReleasedWhenClosed = false
        w.delegate = self
        w.center()
        return w
    }

    private func present(_ w: NSWindow?) {
        NSApp.activate(ignoringOtherApps: true)
        w?.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ n: Notification) {
        guard let w = n.object as? NSWindow else { return }
        if w === onboarding { coordinator.prefs.settings.general.onboardingDone = true }
        // Let AppKit finish closing before the views go away.
        DispatchQueue.main.async { [self] in
            if w === settings { settings = nil }
            if w === onboarding { onboarding = nil }
            if w === gallery { gallery = nil; PreviewCache.empty() }
        }
    }
}
