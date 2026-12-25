import AppKit
import ApplicationServices
import Combine

/// SnowDesk needs no permission at all. Accessibility is optional and only improves
/// responsiveness and Dock detection.
@MainActor
final class PermissionManager: ObservableObject {
    @Published private(set) var accessibility = AXIsProcessTrusted()
    var onChange: (() -> Void)?
    private var token: NSObjectProtocol?

    init() {
        // Posted when the user edits the Accessibility list. The new value arrives a moment later.
        token = DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("com.apple.accessibility.api"), object: nil, queue: .main) { [weak self] _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { MainActor.assumeIsolated { self?.refresh() } }
        }
    }

    func refresh() {
        let now = AXIsProcessTrusted()
        guard now != accessibility else { return }
        accessibility = now
        onChange?()
    }

    func requestAccessibility() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
    }

    func openSettings() {
        if let u = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") { NSWorkspace.shared.open(u) }
    }
}
