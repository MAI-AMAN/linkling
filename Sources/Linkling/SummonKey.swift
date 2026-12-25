import AppKit
import Carbon.HIToolbox

// A single registered shortcut receives press events, with no keyboard monitor.
final class SummonKey {
    private var token: EventHotKeyRef?
    private var handler: EventHandlerRef?
    var trigger: (() -> Void)?
    private var modifiers: NSEvent.ModifierFlags?
    func handleLocal(_ event:NSEvent) -> Bool {
        guard let modifiers, event.keyCode == UInt16(kVK_ANSI_X),
              event.modifierFlags.intersection([.command,.control,.shift,.option]) == modifiers else { return false }
        if !event.isARepeat { trigger?() }
        return true
    }
    private(set) var name = "Shortcut unavailable"
    func install() {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard),
                                 eventKind: UInt32(kEventHotKeyPressed))
        let status = InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
            guard let event, let context else { return OSStatus(eventNotHandledErr) }
            var key = EventHotKeyID()
            guard GetEventParameter(event, EventParamName(kEventParamDirectObject),
                 EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &key) == noErr,
                 key.signature == 0x4C6E6B67, key.id == 1 else { return OSStatus(eventNotHandledErr) }
            let owner = Unmanaged<SummonKey>.fromOpaque(context).takeUnretainedValue()
            owner.trigger?()
            return noErr
        }, 1, &spec, Unmanaged.passUnretained(self).toOpaque(), &handler)
        guard status == noErr else { return }
        let key = EventHotKeyID(signature: 0x4C6E6B67, id: 1)
        for (mask,label) in [(optionKey,"⌥X"), (controlKey | optionKey,"⌃⌥X")] {
            if RegisterEventHotKey(UInt32(kVK_ANSI_X), UInt32(mask), key,
                                   GetApplicationEventTarget(), 0, &token) == noErr {
                modifiers = mask == optionKey ? [.option] : [.option,.control]
                name = label
                return
            }
        }
    }
    deinit {
        if let token { UnregisterEventHotKey(token) }
        if let handler { RemoveEventHandler(handler) }
    }
}
