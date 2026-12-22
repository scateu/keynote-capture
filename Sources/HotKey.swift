import AppKit
import Carbon

final class HotKey {
    static let shortcut = "⌃⌥⌘K"
    private static let signature: OSType = 0x4B436170 // KCap
    private static let identifier: UInt32 = 1
    private var handlerRef: EventHandlerRef?
    private var keyRef: EventHotKeyRef?
    private let onCapture: () -> Void

    init(onCapture: @escaping () -> Void) {
        self.onCapture = onCapture
    }

    @discardableResult
    func register() -> OSStatus {
        if keyRef != nil { return noErr }
        guard let target = GetApplicationEventTarget() else { return OSStatus(eventInternalErr) }
        var specification = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let result = InstallEventHandler(target, { _, event, userData in
            guard let event, let userData else { return OSStatus(eventNotHandledErr) }
            var hotKeyID = EventHotKeyID()
            let status = GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                           nil, MemoryLayout<EventHotKeyID>.size, nil, &hotKeyID)
            guard status == noErr, hotKeyID.signature == HotKey.signature, hotKeyID.id == HotKey.identifier else {
                return OSStatus(eventNotHandledErr)
            }
            let hotKey = Unmanaged<HotKey>.fromOpaque(userData).takeUnretainedValue()
            // Don't perform a synchronous Apple event from inside the Carbon callback.
            DispatchQueue.main.async { hotKey.onCapture() }
            return noErr
        }, 1, &specification, Unmanaged.passUnretained(self).toOpaque(), &handlerRef)
        guard result == noErr else { return result }
        let key = EventHotKeyID(signature: Self.signature, id: Self.identifier)
        let registered = RegisterEventHotKey(UInt32(kVK_ANSI_K), UInt32(controlKey | optionKey | cmdKey), key, target, 0, &keyRef)
        if registered != noErr { unregister() }
        return registered
    }

    func unregister() {
        if let keyRef { UnregisterEventHotKey(keyRef) }
        if let handlerRef { RemoveEventHandler(handlerRef) }
        keyRef = nil
        handlerRef = nil
    }

    deinit { unregister() }
}
