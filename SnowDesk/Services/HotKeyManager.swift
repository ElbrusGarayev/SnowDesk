import AppKit
import Carbon.HIToolbox

/// System-wide shortcuts through Carbon's RegisterEventHotKey. It needs no permission and
/// delivers only the registered combinations, so typing is never observed.
@MainActor
final class HotKeyManager: ObservableObject {
    /// Actions whose shortcut could not be registered, with a reason.
    @Published private(set) var conflicts: [ShortcutAction: String] = [:]
    var onAction: ((ShortcutAction) -> Void)?
    var onEscape: (() -> Void)?

    private var handler: EventHandlerRef?
    private var refs: [UInt32: EventHotKeyRef] = [:]
    private static let signature: OSType = 0x534E_4F57 // 'SNOW'
    private static let escapeID: UInt32 = 100

    init() {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
            guard let event, let context else { return OSStatus(eventNotHandledErr) }
            var id = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                              MemoryLayout<EventHotKeyID>.size, nil, &id)
            let me = Unmanaged<HotKeyManager>.fromOpaque(context).takeUnretainedValue()
            MainActor.assumeIsolated { me.pressed(id.id) }
            return noErr
        }, 1, &spec, Unmanaged.passUnretained(self).toOpaque(), &handler)
    }

    private func pressed(_ id: UInt32) {
        if id == Self.escapeID { onEscape?(); return }
        if let a = ShortcutAction.allCases[safe: Int(id)] { onAction?(a) }
    }

    func register(_ shortcuts: [String: KeyCombo]) {
        for a in ShortcutAction.allCases { unregister(UInt32(ShortcutAction.allCases.firstIndex(of: a)!)) }
        var problems: [ShortcutAction: String] = [:]
        var used: [KeyCombo: ShortcutAction] = [:]
        let system = Self.systemShortcuts()
        for (i, a) in ShortcutAction.allCases.enumerated() {
            guard let k = shortcuts[a.rawValue], !k.isEmpty else { continue }
            if let other = used[k] { problems[a] = "Already used for “\(other.title)”"; continue }
            used[k] = a
            if system.contains(k) { problems[a] = "Used by a macOS shortcut" }
            if !register(k, id: UInt32(i)) { problems[a] = "Used by another application" }
        }
        if problems != conflicts { conflicts = problems }
    }

    /// Only while a tool is active: Escape works even if keyboard focus went elsewhere.
    func setEscapeEnabled(_ on: Bool) {
        unregister(Self.escapeID)
        if on { _ = register(KeyCombo(keyCode: UInt32(kVK_Escape), modifiers: 0), id: Self.escapeID) }
    }

    private func register(_ k: KeyCombo, id: UInt32) -> Bool {
        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(k.keyCode, k.modifiers, EventHotKeyID(signature: Self.signature, id: id),
                                         GetApplicationEventTarget(), 0, &ref)
        guard status == noErr, let ref else { return false }
        refs[id] = ref
        return true
    }

    private func unregister(_ id: UInt32) {
        if let r = refs.removeValue(forKey: id) { UnregisterEventHotKey(r) }
    }

    /// Enabled shortcuts from System Settings > Keyboard.
    static func systemShortcuts() -> Set<KeyCombo> {
        var raw: Unmanaged<CFArray>?
        guard CopySymbolicHotKeys(&raw) == noErr, let list = raw?.takeRetainedValue() as? [[String: Any]] else { return [] }
        return Set(list.compactMap { d in
            guard d[kHISymbolicHotKeyEnabled as String] as? Bool == true, let c = d[kHISymbolicHotKeyCode as String] as? Int,
                  let m = d[kHISymbolicHotKeyModifiers as String] as? Int, c >= 0 else { return nil }
            return KeyCombo(keyCode: UInt32(c), modifiers: UInt32(truncatingIfNeeded: m))
        })
    }
}

extension Array {
    subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil }
}

extension KeyCombo {
    static let none = KeyCombo(keyCode: .max, modifiers: 0)
    var isEmpty: Bool { keyCode == .max }

    init?(event e: NSEvent) {
        var m: UInt32 = 0
        if e.modifierFlags.contains(.command) { m |= UInt32(cmdKey) }
        if e.modifierFlags.contains(.option) { m |= UInt32(optionKey) }
        if e.modifierFlags.contains(.control) { m |= UInt32(controlKey) }
        if e.modifierFlags.contains(.shift) { m |= UInt32(shiftKey) }
        // Without a real modifier the shortcut would swallow ordinary typing.
        guard m & ~UInt32(shiftKey) != 0 else { return nil }
        self.init(keyCode: UInt32(e.keyCode), modifiers: m)
    }

    var label: String {
        guard !isEmpty else { return "None" }
        var s = ""
        if modifiers & UInt32(controlKey) != 0 { s += "⌃" }
        if modifiers & UInt32(optionKey) != 0 { s += "⌥" }
        if modifiers & UInt32(shiftKey) != 0 { s += "⇧" }
        if modifiers & UInt32(cmdKey) != 0 { s += "⌘" }
        return s + Self.name(keyCode)
    }

    /// Name of the key in the user's current keyboard layout.
    private static func name(_ code: UInt32) -> String {
        let special: [Int: String] = [kVK_Space: "Space", kVK_Return: "↩", kVK_Tab: "⇥", kVK_Delete: "⌫", kVK_Escape: "⎋",
                                      kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓",
                                      kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6",
                                      kVK_F7: "F7", kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12"]
        if let s = special[Int(code)] { return s }
        guard let src = TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue(),
              let ptr = TISGetInputSourceProperty(src, kTISPropertyUnicodeKeyLayoutData) else { return "Key \(code)" }
        let data = Unmanaged<CFData>.fromOpaque(ptr).takeUnretainedValue() as Data
        var dead: UInt32 = 0, length = 0
        var chars = [UniChar](repeating: 0, count: 4)
        data.withUnsafeBytes { raw in
            _ = UCKeyTranslate(raw.bindMemory(to: UCKeyboardLayout.self).baseAddress!, UInt16(code), UInt16(kUCKeyActionDisplay), 0,
                               UInt32(LMGetKbdType()), OptionBits(kUCKeyTranslateNoDeadKeysBit), &dead, 4, &length, &chars)
        }
        return length > 0 ? String(utf16CodeUnits: chars, count: length).uppercased() : "Key \(code)"
    }
}
