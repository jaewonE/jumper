import AppKit
import Carbon

/// On a Mac keyboard F3 is Mission Control unless fn is held; only fn+F3
/// reaches the panel as F3. While the panel is open, this claims the
/// Mission Control key code (160) as a Carbon hotkey, so plain F3 opens
/// Settings too, and gives it back as soon as the panel closes. No
/// permission is needed. If macOS keeps the key for itself, registering
/// simply does nothing and fn+F3 (or ⌘ ,) still works.
@MainActor
final class MediaKeyF3 {
    var onPress: () -> Void = {}
    private(set) var isRegistered = false
    private var hotKey: EventHotKeyRef?
    private static var handler: EventHandlerRef?
    private static weak var active: MediaKeyF3?
    /// "JmF3", told apart from HotKey's own hotkeys by this signature.
    private static let signature: OSType = 0x4A6D_4633
    private static let identifier: UInt32 = 3

    func start() {
        guard hotKey == nil else { return }
        Self.installHandler()
        var ref: EventHotKeyRef?
        let id = EventHotKeyID(signature: Self.signature, id: Self.identifier)
        let status = RegisterEventHotKey(UInt32(KeyCode.missionControl), 0, id, GetEventDispatcherTarget(), 0, &ref)
        if status == noErr, let ref {
            hotKey = ref
            isRegistered = true
            Self.active = self
        }
    }

    func stop() {
        if let hotKey { UnregisterEventHotKey(hotKey) }
        hotKey = nil
        isRegistered = false
        if Self.active === self { Self.active = nil }
    }

    private static func installHandler() {
        guard handler == nil else { return }
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetEventDispatcherTarget(), { _, event, _ -> OSStatus in
            var id = EventHotKeyID()
            let read = GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                         nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
            // Not ours: let the next handler (HotKey's) have it.
            guard read == noErr, id.signature == MediaKeyF3.signature else { return OSStatus(eventNotHandledErr) }
            DispatchQueue.main.async { MainActor.assumeIsolated { MediaKeyF3.active?.onPress() } }
            return noErr
        }, 1, &spec, nil, &handler)
    }
}
