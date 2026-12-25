import AppKit
import ApplicationServices

/// Optional: with Accessibility permission, the frontmost application reports window changes
/// as they happen, so polling can be slower. Also locates the Dock.
@MainActor
final class AccessibilityObserver {
    var onEvent: (() -> Void)?
    private var observer: AXObserver?
    private var observedPID: pid_t = 0

    static var isTrusted: Bool { AXIsProcessTrusted() }

    func observe(_ app: NSRunningApplication?) {
        let pid = Self.isTrusted ? (app?.processIdentifier ?? 0) : 0
        guard pid != observedPID else { return }
        stop()
        guard pid > 0, pid != getpid() else { return }
        observedPID = pid
        var obs: AXObserver?
        let callback: AXObserverCallback = { _, _, _, context in
            guard let context else { return }
            let me = Unmanaged<AccessibilityObserver>.fromOpaque(context).takeUnretainedValue()
            MainActor.assumeIsolated { me.onEvent?() }
        }
        guard AXObserverCreate(pid, callback, &obs) == .success, let obs else { return }
        let element = AXUIElementCreateApplication(pid)
        let me = Unmanaged.passUnretained(self).toOpaque()
        for n in [kAXWindowMovedNotification, kAXWindowResizedNotification, kAXWindowCreatedNotification,
                  kAXWindowMiniaturizedNotification, kAXWindowDeminiaturizedNotification, kAXFocusedWindowChangedNotification] {
            AXObserverAddNotification(obs, element, n as CFString, me)
        }
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(obs), .commonModes)
        observer = obs
    }

    func stop() {
        if let observer { CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes) }
        observer = nil
        observedPID = 0
    }

    /// Frame of the Dock's tile area in desktop space. nil without permission, or when the
    /// Dock is hidden or at the side of the screen.
    static func dockFrame(displays: [DisplayInfo]) -> CGRect? {
        guard isTrusted, let app = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first else { return nil }
        let dock = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(dock, 0.25)
        var children: CFTypeRef?
        guard AXUIElementCopyAttributeValue(dock, kAXChildrenAttribute as CFString, &children) == .success,
              let list = (children as? [AXUIElement])?.first else { return nil }
        var posRef: CFTypeRef?, sizeRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(list, kAXPositionAttribute as CFString, &posRef) == .success,
              AXUIElementCopyAttributeValue(list, kAXSizeAttribute as CFString, &sizeRef) == .success,
              let posRef, let sizeRef, CFGetTypeID(posRef) == AXValueGetTypeID(), CFGetTypeID(sizeRef) == AXValueGetTypeID()
        else { return nil }
        var p = CGPoint.zero, s = CGSize.zero
        AXValueGetValue(posRef as! AXValue, .cgPoint, &p)
        AXValueGetValue(sizeRef as! AXValue, .cgSize, &s)
        let r = CGRect(origin: p, size: s)
        guard r.width > r.height, r.height > 20, let d = CoordinateSpace.display(for: r, in: displays),
              r.maxY <= d.frame.maxY + 2, r.minY < d.frame.maxY - 20 else { return nil }
        return r
    }
}
