// SPDX-License-Identifier: GPL-3.0-or-later
import Carbon

// Register only these key combinations; no keyboard monitoring permission required.
@MainActor
final class GlobalShortcuts {
    private var handler: EventHandlerRef?
    private var keys: [EventHotKeyRef] = []
    private var actions: [() -> Void] = []

    deinit {
        for key in keys { UnregisterEventHotKey(key) }
        if let handler { RemoveEventHandler(handler) }
    }

    func start(toggle: @escaping () -> Void, mini: @escaping () -> Void) -> Bool {
        let target = GetApplicationEventTarget()
        var event = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let result = InstallEventHandler(target, { _, event, context in
            var key = EventHotKeyID()
            guard let context, GetEventParameter(event, EventParamName(kEventParamDirectObject),
                  EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &key) == noErr,
                  key.signature == 0x4754494D else { return OSStatus(eventNotHandledErr) }
            let owner = Unmanaged<GlobalShortcuts>.fromOpaque(context).takeUnretainedValue()
            let index = Int(key.id)
            MainActor.assumeIsolated {
                if owner.actions.indices.contains(index) { owner.actions[index]() }
            }
            return noErr
        }, 1, &event, Unmanaged.passUnretained(self).toOpaque(), &handler)
        guard result == noErr else { return false }
        actions = [toggle, mini]
        for (index, code) in [kVK_Space, kVK_ANSI_M].enumerated() {
            var ref: EventHotKeyRef?
            let id = EventHotKeyID(signature: 0x4754494D, id: UInt32(index))
            guard RegisterEventHotKey(UInt32(code), UInt32(controlKey | optionKey), id,
                                      target, 0, &ref) == noErr, let ref else {
                stop()
                return false
            }
            keys.append(ref)
        }
        return true
    }

    func stop() {
        for key in keys { UnregisterEventHotKey(key) }
        keys.removeAll()
        if let handler { RemoveEventHandler(handler) }
        handler = nil
        actions.removeAll()
    }
}
