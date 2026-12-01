import AppKit
import Carbon.HIToolbox
import ServiceManagement

/// A system-wide keyboard shortcut (works in any app, no special permission needed).
final class HotKey {
    private var ref: EventHotKeyRef?
    private static var actions: [UInt32: () -> Void] = [:]
    private static var handlerInstalled = false

    /// keyCode: e.g. kVK_ANSI_G. modifiers: e.g. cmdKey | optionKey.
    init(keyCode: Int, modifiers: Int, id: UInt32, action: @escaping () -> Void) {
        HotKey.actions[id] = action
        HotKey.installHandlerOnce()
        let hotKeyID = EventHotKeyID(signature: OSType(0x474C_4D43), id: id)   // 'GLMC'
        RegisterEventHotKey(UInt32(keyCode), UInt32(modifiers), hotKeyID, GetApplicationEventTarget(), 0, &ref)
    }

    deinit {
        if let ref = ref { UnregisterEventHotKey(ref) }
    }

    private static func installHandlerOnce() {
        guard !handlerInstalled else { return }
        handlerInstalled = true
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ -> OSStatus in
            var hotKeyID = EventHotKeyID()
            let status = GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                           nil, MemoryLayout<EventHotKeyID>.size, nil, &hotKeyID)
            if status == noErr, let action = HotKey.actions[hotKeyID.id] {
                DispatchQueue.main.async { action() }
            }
            return noErr
        }, 1, &spec, nil, nil)
    }
}

/// "Start GlassMac when I log in" (macOS 13 Ventura and newer).
enum LoginItem {
    static var isSupported: Bool {
        if #available(macOS 13.0, *) { return true } else { return false }
    }

    static var isEnabled: Bool {
        #if compiler(>=5.7)
        if #available(macOS 13.0, *) { return SMAppService.mainApp.status == .enabled }
        #endif
        return false
    }

    static func set(_ on: Bool) {
        #if compiler(>=5.7)
        if #available(macOS 13.0, *) {
            do {
                if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            } catch {
                NSLog("GlassMac: login item change failed: \(error.localizedDescription)")
            }
        }
        #endif
    }
}
