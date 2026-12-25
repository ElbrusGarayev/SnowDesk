import AppKit
import IOKit.ps

/// Battery, Low Power Mode, thermal state, sleep and screen lock.
@MainActor
final class PowerManager {
    struct State: Equatable {
        var onBattery = false
        /// 0...100; 100 on Macs without a battery.
        var batteryLevel = 100
        var lowPowerMode = false
        var thermal = ProcessInfo.ThermalState.nominal
        var asleep = false
        var locked = false
        var isAway: Bool { asleep || locked }
    }

    private(set) var state = State()
    var onChange: ((State) -> Void)?
    private var source: CFRunLoopSource?
    private var tokens: [(NotificationCenter, NSObjectProtocol)] = []

    init() {
        refresh()
        let ctx = Unmanaged.passUnretained(self).toOpaque()
        source = IOPSNotificationCreateRunLoopSource({ c in
            guard let c else { return }
            let me = Unmanaged<PowerManager>.fromOpaque(c).takeUnretainedValue()
            MainActor.assumeIsolated { me.refresh() }
        }, ctx)?.takeRetainedValue()
        if let source { CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes) }

        let ws = NSWorkspace.shared.notificationCenter
        on(ws, NSWorkspace.willSleepNotification) { $0.asleep = true }
        on(ws, NSWorkspace.didWakeNotification) { $0.asleep = false }
        on(ws, NSWorkspace.screensDidSleepNotification) { $0.asleep = true }
        on(ws, NSWorkspace.screensDidWakeNotification) { $0.asleep = false }
        on(ws, NSWorkspace.sessionDidResignActiveNotification) { $0.locked = true }
        on(ws, NSWorkspace.sessionDidBecomeActiveNotification) { $0.locked = false }
        let dnc = DistributedNotificationCenter.default()
        on(dnc, Notification.Name("com.apple.screenIsLocked")) { $0.locked = true }
        on(dnc, Notification.Name("com.apple.screenIsUnlocked")) { $0.locked = false }
        on(.default, .NSProcessInfoPowerStateDidChange) { _ in }
        on(.default, ProcessInfo.thermalStateDidChangeNotification) { _ in }
    }

    /// The run loop source holds an unretained pointer to this object and must not outlive it.
    deinit {
        if let source { CFRunLoopSourceInvalidate(source) }
        for (nc, t) in tokens { nc.removeObserver(t) }
    }

    private func on(_ nc: NotificationCenter, _ name: Notification.Name, _ change: @escaping (inout State) -> Void) {
        tokens.append((nc, nc.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh(change) }
        }))
    }

    private func refresh(_ change: (inout State) -> Void = { _ in }) {
        var s = state
        change(&s)
        s.lowPowerMode = ProcessInfo.processInfo.isLowPowerModeEnabled
        s.thermal = ProcessInfo.processInfo.thermalState
        s.onBattery = false
        s.batteryLevel = 100
        if let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
           let list = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef] {
            for ps in list {
                guard let d = IOPSGetPowerSourceDescription(blob, ps)?.takeUnretainedValue() as? [String: Any],
                      d[kIOPSTypeKey] as? String == kIOPSInternalBatteryType else { continue }
                s.onBattery = d[kIOPSPowerSourceStateKey] as? String == kIOPSBatteryPowerValue
                if let c = d[kIOPSCurrentCapacityKey] as? Int, let m = d[kIOPSMaxCapacityKey] as? Int, m > 0 { s.batteryLevel = c * 100 / m }
            }
        }
        guard s != state else { return }
        state = s
        onChange?(s)
    }
}
