import Carbon.HIToolbox

/// A shortcut that works in every app. Reports both press and release, so it can be held.
/// Needs no Accessibility permission.
@MainActor
final class HotKey {
    var pressed: () -> Void = {}
    var released: () -> Void = {}
    private var key: EventHotKeyRef?
    private var handler: EventHandlerRef?

    /// Returns false if another app has claimed the shortcut for itself.
    func set(_ shortcut: Shortcut) -> Bool {
        if let key { UnregisterEventHotKey(key) }
        key = nil
        guard let modifiers = shortcut.modifiers else { return true }
        if handler == nil {
            var kinds = [kEventHotKeyPressed, kEventHotKeyReleased].map {
                EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32($0))
            }
            InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
                guard let event, let context else { return OSStatus(eventNotHandledErr) }
                let down = GetEventKind(event) == UInt32(kEventHotKeyPressed)
                MainActor.assumeIsolated {
                    let me = Unmanaged<HotKey>.fromOpaque(context).takeUnretainedValue()
                    if down { me.pressed() } else { me.released() }
                }
                return noErr
            }, kinds.count, &kinds, Unmanaged.passUnretained(self).toOpaque(), &handler)
        }
        let id = EventHotKeyID(signature: OSType(0x48424B41), id: 1) // "HBKA"
        return RegisterEventHotKey(UInt32(kVK_Space), UInt32(modifiers), id, GetApplicationEventTarget(), 0, &key) == noErr
    }
}
