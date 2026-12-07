import Carbon.HIToolbox
import Foundation

@MainActor
public final class HotkeyManager {
    public static let shared = HotkeyManager()

    private struct Entry {
        let id: String
        let hotKeyID: UInt32
        let ref: EventHotKeyRef
        let handler: @MainActor () -> Void
    }

    private var entriesByAppID: [String: Entry] = [:]
    private var appIDByNumericID: [UInt32: String] = [:]
    private var nextNumericID: UInt32 = 1
    private var eventHandlerRef: EventHandlerRef?

    private static let signature: OSType = 0x4D424F58 // 'MBOX'

    private init() {
        installEventHandler()
    }

    private func installEventHandler() {
        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )

        let callback: EventHandlerUPP = { _, event, _ in
            guard let event else { return OSStatus(eventNotHandledErr) }
            var hotKeyID = EventHotKeyID()
            let status = GetEventParameter(
                event,
                EventParamName(kEventParamDirectObject),
                EventParamType(typeEventHotKeyID),
                nil,
                MemoryLayout<EventHotKeyID>.size,
                nil,
                &hotKeyID
            )
            guard status == noErr, hotKeyID.signature == HotkeyManager.signature else {
                return OSStatus(eventNotHandledErr)
            }
            let pressedID = hotKeyID.id
            Task { @MainActor in
                HotkeyManager.shared.dispatch(numericID: pressedID)
            }
            return noErr
        }

        InstallEventHandler(
            GetApplicationEventTarget(),
            callback,
            1,
            &eventType,
            nil,
            &eventHandlerRef
        )
    }

    @discardableResult
    public func register(
        id: String,
        hotkey: HotkeyDescriptor,
        handler: @escaping @MainActor () -> Void
    ) -> Bool {
        unregister(id: id)

        let numericID = nextNumericID
        nextNumericID &+= 1

        let eventHotKeyID = EventHotKeyID(signature: Self.signature, id: numericID)
        var hotKeyRef: EventHotKeyRef?
        let status = RegisterEventHotKey(
            hotkey.keyCode,
            hotkey.carbonModifiers,
            eventHotKeyID,
            GetApplicationEventTarget(),
            0,
            &hotKeyRef
        )

        guard status == noErr, let ref = hotKeyRef else {
            return false
        }

        entriesByAppID[id] = Entry(id: id, hotKeyID: numericID, ref: ref, handler: handler)
        appIDByNumericID[numericID] = id
        return true
    }

    public func unregister(id: String) {
        guard let existing = entriesByAppID.removeValue(forKey: id) else { return }
        appIDByNumericID.removeValue(forKey: existing.hotKeyID)
        UnregisterEventHotKey(existing.ref)
    }

    public func unregisterAll() {
        for (_, entry) in entriesByAppID {
            UnregisterEventHotKey(entry.ref)
        }
        entriesByAppID.removeAll()
        appIDByNumericID.removeAll()
    }

    private func dispatch(numericID: UInt32) {
        guard let id = appIDByNumericID[numericID],
              let entry = entriesByAppID[id] else {
            return
        }
        entry.handler()
    }
}
