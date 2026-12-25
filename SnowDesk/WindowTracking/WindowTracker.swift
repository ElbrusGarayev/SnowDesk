import AppKit

/// Watches the window list. Event-driven where macOS offers events, otherwise polling at a
/// rate that adapts: slow when nothing changes, once per frame only while a window moves.
@MainActor
final class WindowTracker {
    var onUpdate: (([WindowSnapshot]) -> Void)?
    var onSpaceChange: (() -> Void)?
    /// Seconds between checks while the desktop is quiet.
    var idleInterval = 0.4

    private(set) var windows: [WindowSnapshot] = []
    private let queue = DispatchQueue(label: "app.snowdesk.windows", qos: .userInitiated)
    private var inFlight = false
    private var lastCheck = 0.0
    private var busyUntil = 0.0
    private var burstUntil = 0.0
    private let accessibility = AccessibilityObserver()
    private var tokens: [NSObjectProtocol] = []

    func start() {
        guard tokens.isEmpty else { return }
        let nc = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didActivateApplicationNotification, NSWorkspace.didLaunchApplicationNotification,
                     NSWorkspace.didTerminateApplicationNotification, NSWorkspace.didHideApplicationNotification,
                     NSWorkspace.didUnhideApplicationNotification] {
            tokens.append(nc.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.accessibility.observe(NSWorkspace.shared.frontmostApplication)
                    self?.poke()
                }
            })
        }
        tokens.append(nc.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.poke()
                self?.onSpaceChange?()
            }
        })
        accessibility.onEvent = { [weak self] in self?.poke() }
        accessibility.observe(NSWorkspace.shared.frontmostApplication)
        poke()
    }

    func stop() {
        tokens.forEach(NSWorkspace.shared.notificationCenter.removeObserver)
        tokens = []
        accessibility.stop()
    }

    func permissionChanged() { accessibility.observe(NSWorkspace.shared.frontmostApplication) }

    /// Something has probably changed: look closely for a moment.
    func poke() {
        let now = CACurrentMediaTime()
        burstUntil = now + 0.6
        lastCheck = 0
        tick(now)
    }

    /// Called every frame; decides whether to query the window server at all.
    func tick(_ now: Double) {
        if now < busyUntil {
            // A window is moving right now. Query synchronously, so snow keeps up with it.
            guard now - lastCheck > 0.004 else { return }
            lastCheck = now
            deliver(WindowSnapshot.current(), now)
            return
        }
        // With a mouse button down a drag or resize may begin at any moment.
        let interval = NSEvent.pressedMouseButtons & 1 != 0 ? 0.03 : now < burstUntil ? 0.06 : idleInterval
        guard !inFlight, now - lastCheck >= interval else { return }
        lastCheck = now
        inFlight = true
        queue.async { [weak self] in
            let list = WindowSnapshot.current()
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.inFlight = false
                    self.deliver(list, now)
                }
            }
        }
    }

    private func deliver(_ list: [WindowSnapshot], _ now: Double) {
        let me = getpid()
        let next = list.filter { $0.isRelevant && $0.pid != me }
        guard next != windows else { return }
        // Only geometry changes of a known window count as movement.
        let old = Dictionary(windows.map { ($0.id, $0.frame) }, uniquingKeysWith: { a, _ in a })
        if next.contains(where: { w in old[w.id].map { $0 != w.frame } ?? false }) { busyUntil = now + 0.25 }
        windows = next
        onUpdate?(next)
    }
}
