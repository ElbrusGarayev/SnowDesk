import AppKit
import SwiftUI

@MainActor
final class MenuBarController: NSObject, NSPopoverDelegate {
    private var item: NSStatusItem?
    private let popover = NSPopover()
    private unowned let coordinator: AppCoordinator

    init(coordinator: AppCoordinator) {
        self.coordinator = coordinator
        super.init()
        popover.behavior = .transient
        popover.delegate = self
    }

    var isPopoverShown: Bool { popover.isShown }

    func setVisible(_ on: Bool) {
        if on, item == nil {
            let i = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
            let image = NSImage(systemSymbolName: "snowflake", accessibilityDescription: "SnowDesk")
            image?.isTemplate = true
            i.button?.image = image
            i.button?.target = self
            i.button?.action = #selector(toggle)
            i.button?.toolTip = "SnowDesk"
            item = i
        } else if !on, let i = item {
            closePopover()
            NSStatusBar.system.removeStatusItem(i)
            item = nil
        }
    }

    @objc private func toggle() {
        if popover.isShown { closePopover(); return }
        guard let b = item?.button else { return }
        // Built on demand and released on close: a hidden popover costs nothing.
        let host = NSHostingController(rootView: MenuBarView().environmentObject(coordinator).environmentObject(coordinator.prefs))
        host.sizingOptions = .preferredContentSize
        popover.contentViewController = host
        popover.show(relativeTo: b.bounds, of: b, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
    }

    func closePopover() { if popover.isShown { popover.performClose(nil) } }

    func popoverDidClose(_ notification: Notification) { popover.contentViewController = nil }
}
