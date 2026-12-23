import AppKit
import Carbon

enum ShortcutCommand: String, CaseIterable {
    case capture, monoText, quickNote, bringKeynote, useFrontPresentation, timestamp, activateAfterCapture, settings, quit

    var title: String {
        switch self {
        case .capture: return "Capture Clipboard"
        case .monoText: return "Capture Clipboard as Mono Text"
        case .quickNote: return "Quick Note…"
        case .bringKeynote: return "Bring Keynote to Front"
        case .useFrontPresentation: return "Use Front Presentation"
        case .timestamp: return "Add Capture Timestamp"
        case .activateAfterCapture: return "Bring Keynote to Front After Capture"
        case .settings: return "Keyboard Shortcuts…"
        case .quit: return "Quit Keynote Capture"
        }
    }

    var defaultShortcut: KeyboardShortcut? {
        let modifiers: NSEvent.ModifierFlags = [.control, .option, .command]
        switch self {
        case .capture: return .init(keyCode: UInt16(kVK_ANSI_C), key: "c", modifiers: modifiers)
        case .monoText: return .init(keyCode: UInt16(kVK_ANSI_V), key: "v", modifiers: modifiers.union(.shift))
        case .quickNote: return .init(keyCode: UInt16(kVK_Space), key: " ", modifiers: modifiers)
        case .bringKeynote: return .init(keyCode: UInt16(kVK_ANSI_K), key: "k", modifiers: modifiers)
        default: return nil
        }
    }
}

struct KeyboardShortcut: Codable {
    private static let allowed: NSEvent.ModifierFlags = [.control, .option, .shift, .command]
    static let appendQuickNote = Self(keyCode: UInt16(kVK_ANSI_V), key: "v", modifiers: [.control, .option, .command])
    let keyCode: UInt16
    let key: String
    private let flags: UInt

    var modifiers: NSEvent.ModifierFlags { .init(rawValue: flags) }

    init(keyCode: UInt16, key: String, modifiers: NSEvent.ModifierFlags) {
        self.keyCode = keyCode
        self.key = key
        self.flags = modifiers.intersection(Self.allowed).rawValue
    }

    init?(event: NSEvent) {
        guard !event.modifierFlags.contains(.function) || event.specialKey != nil,
              let key = event.characters(byApplyingModifiers: [])?.lowercased(), !key.isEmpty else { return nil }
        self.init(keyCode: event.keyCode, key: key, modifiers: event.modifierFlags)
        guard isSupported else { return nil }
    }

    var isSupported: Bool {
        // Avoid bare keys and single-modifier shortcuts such as ⌘C, ⌘Q and ⌥E.
        flags.nonzeroBitCount >= 2 && modifiers.isSubset(of: Self.allowed) && key.count == 1
    }

    func matches(_ other: Self) -> Bool { keyCode == other.keyCode && flags == other.flags }

    private var keyLabel: String {
        if let code = key.unicodeScalars.first?.value, (0xF704...0xF726).contains(code) {
            return "F\(code - 0xF704 + 1)"
        }
        switch key {
        case " ": return "Space"
        case "\t": return "⇥"
        case "\r", "\u{3}": return "↩"
        case "\u{1b}": return "⎋"
        case "\u{7f}", "\u{8}": return "⌫"
        case "\u{F728}": return "⌦"
        case "\u{F700}": return "↑"
        case "\u{F701}": return "↓"
        case "\u{F702}": return "←"
        case "\u{F703}": return "→"
        case "\u{F729}": return "↖"
        case "\u{F72B}": return "↘"
        case "\u{F72C}": return "⇞"
        case "\u{F72D}": return "⇟"
        default: return key.uppercased()
        }
    }

    var display: String {
        let marks: [(NSEvent.ModifierFlags, String)] = [(.control, "⌃"), (.option, "⌥"), (.shift, "⇧"), (.command, "⌘")]
        return marks.filter { modifiers.contains($0.0) }.map(\.1).joined() + keyLabel
    }

    var carbonModifiers: UInt32 {
        let bits: [(NSEvent.ModifierFlags, Int)] = [(.control, controlKey), (.option, optionKey), (.shift, shiftKey), (.command, cmdKey)]
        return bits.reduce(0) { $0 | (modifiers.contains($1.0) ? UInt32($1.1) : 0) }
    }
}

struct ShortcutPreferences {
    private struct Override: Codable { let shortcut: KeyboardShortcut? }
    private static let key = "keyboardShortcutOverrides"
    private let defaults: UserDefaults
    private var overrides: [String: Override]

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        overrides = defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode([String: Override].self, from: $0) } ?? [:]
    }

    subscript(_ command: ShortcutCommand) -> KeyboardShortcut? {
        get {
            if let value = overrides[command.rawValue] { return value.shortcut }
            // Explicit bindings take priority if a newly introduced default uses the same keys.
            guard let shortcut = command.defaultShortcut,
                  !overrides.values.contains(where: { $0.shortcut?.matches(shortcut) == true }) else { return nil }
            return shortcut
        }
        set {
            overrides[command.rawValue] = Override(shortcut: newValue)
            defaults.set(try? JSONEncoder().encode(overrides), forKey: Self.key)
        }
    }

    func conflict(for shortcut: KeyboardShortcut, excluding command: ShortcutCommand) -> ShortcutCommand? {
        ShortcutCommand.allCases.first { $0 != command && self[$0]?.matches(shortcut) == true }
    }

    mutating func restoreDefaults() {
        overrides.removeAll()
        defaults.removeObject(forKey: Self.key)
    }
}

final class GlobalShortcuts {
    private static let signature: OSType = 0x4B436170 // KCap
    private struct Registration {
        let id: UInt32
        let ref: EventHotKeyRef
    }
    private var handler: EventHandlerRef?
    private var registrations: [ShortcutCommand: Registration] = [:]
    private var nextID: UInt32 = 0
    private var down: Set<UInt32> = []
    private var preferences: ShortcutPreferences
    private let onCommand: (ShortcutCommand) -> Void

    init(defaults: UserDefaults = .standard, onCommand: @escaping (ShortcutCommand) -> Void) {
        self.preferences = ShortcutPreferences(defaults: defaults)
        self.onCommand = onCommand
    }

    func shortcut(for command: ShortcutCommand) -> KeyboardShortcut? { preferences[command] }
    func isActive(_ command: ShortcutCommand) -> Bool { registrations[command] != nil }

    func resume() {
        for command in ShortcutCommand.allCases where registrations[command] == nil {
            if let shortcut = preferences[command] { registrations[command] = register(shortcut) }
        }
    }

    func suspend() {
        for registration in registrations.values { UnregisterEventHotKey(registration.ref) }
        registrations.removeAll()
        down.removeAll()
    }

    /// Reserve a replacement before releasing the old shortcut, so rejection leaves it working.
    func assign(_ shortcut: KeyboardShortcut, to command: ShortcutCommand) -> String? {
        guard shortcut.isSupported else { return "Use a key with at least two modifiers." }
        if let conflict = preferences.conflict(for: shortcut, excluding: command) {
            return "\(shortcut.display) is already assigned to \(conflict.title)."
        }
        if isActive(command), preferences[command]?.matches(shortcut) == true { return nil }
        guard let registration = register(shortcut) else {
            return "\(shortcut.display) is unavailable. macOS or another app may be using it."
        }
        unregister(command)
        registrations[command] = registration
        preferences[command] = shortcut
        resume()
        return nil
    }

    func clear(_ command: ShortcutCommand) {
        unregister(command)
        preferences[command] = nil
        resume()
    }

    func restoreDefaults() {
        suspend()
        preferences.restoreDefaults()
        resume()
    }

    private func unregister(_ command: ShortcutCommand) {
        if let old = registrations.removeValue(forKey: command) {
            UnregisterEventHotKey(old.ref)
            down.remove(old.id)
        }
    }

    private func register(_ shortcut: KeyboardShortcut) -> Registration? {
        guard shortcut.isSupported, let target = GetApplicationEventTarget() else { return nil }
        if handler == nil {
            let specifications = [kEventHotKeyPressed, kEventHotKeyReleased].map {
                EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32($0))
            }
            let status = InstallEventHandler(target, { _, event, userData in
                guard let event, let userData else { return OSStatus(eventNotHandledErr) }
                var key = EventHotKeyID()
                guard GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                        nil, MemoryLayout<EventHotKeyID>.size, nil, &key) == noErr,
                      key.signature == GlobalShortcuts.signature else { return OSStatus(eventNotHandledErr) }
                let shortcuts = Unmanaged<GlobalShortcuts>.fromOpaque(userData).takeUnretainedValue()
                shortcuts.handle(id: key.id, pressed: GetEventKind(event) == UInt32(kEventHotKeyPressed))
                return noErr
            }, specifications.count, specifications, Unmanaged.passUnretained(self).toOpaque(), &handler)
            guard status == noErr else { return nil }
        }
        nextID &+= 1
        let id = nextID
        let key = EventHotKeyID(signature: Self.signature, id: id)
        var ref: EventHotKeyRef?
        guard RegisterEventHotKey(UInt32(shortcut.keyCode), shortcut.carbonModifiers, key, target,
                                  UInt32(kEventHotKeyExclusive), &ref) == noErr, let ref else { return nil }
        return Registration(id: id, ref: ref)
    }

    private func handle(id: UInt32, pressed: Bool) {
        guard pressed else { down.remove(id); return }
        guard let command = registrations.first(where: { $0.value.id == id })?.key,
              down.insert(id).inserted else { return }
        // Dispatch outside Carbon so capture can send synchronous Apple events.
        DispatchQueue.main.async { [weak self] in
            guard let self, self.registrations[command]?.id == id else { return }
            self.onCommand(command)
        }
    }

    deinit {
        suspend()
        if let handler { RemoveEventHandler(handler) }
    }
}
