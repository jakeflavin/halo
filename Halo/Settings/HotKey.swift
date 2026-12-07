import AppKit
import Carbon.HIToolbox
import HaloKit

/// Global shortcuts through Carbon's `RegisterEventHotKey` (F-04): no Accessibility permission needed.
final class HotKey {
    static let shared = HotKey()

    enum Result: Equatable {
        case ok
        /// Another app (or another Halo shortcut) already has it.
        case taken
        /// Needs ⌘, ⌥ or ⌃.
        case unusable
    }

    private var refs: [UInt32: EventHotKeyRef] = [:]
    private var actions: [UInt32: () -> Void] = [:]
    private var handler: EventHandlerRef?

    @discardableResult
    func register(id: UInt32, _ shortcut: Shortcut, action: @escaping () -> Void) -> Result {
        unregister(id: id)
        guard shortcut.isUsable else { return .unusable }
        installHandler()
        var ref: EventHotKeyRef?
        let hotKeyID = EventHotKeyID(signature: OSType(0x4841_4C4F), id: id) // "HALO"
        let status = RegisterEventHotKey(shortcut.keyCode, shortcut.modifiers, hotKeyID, GetApplicationEventTarget(), 0, &ref)
        guard status == noErr, let ref else { return .taken }
        refs[id] = ref
        actions[id] = action
        return .ok
    }

    func unregister(id: UInt32) {
        if let ref = refs.removeValue(forKey: id) { UnregisterEventHotKey(ref) }
        actions[id] = nil
    }

    fileprivate func fire(_ id: UInt32) {
        actions[id]?()
    }

    private func installHandler() {
        guard handler == nil else { return }
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), hotKeyPressed, 1, &spec, nil, &handler)
    }
}

/// Carbon delivers hot key events on the main thread.
private nonisolated func hotKeyPressed(_ next: EventHandlerCallRef?, _ event: EventRef?, _ data: UnsafeMutableRawPointer?) -> OSStatus {
    var hotKeyID = EventHotKeyID()
    let status = GetEventParameter(
        event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
        nil, MemoryLayout<EventHotKeyID>.size, nil, &hotKeyID
    )
    guard status == noErr else { return status }
    let id = hotKeyID.id
    MainActor.assumeIsolated { HotKey.shared.fire(id) }
    return noErr
}

/// Halo's shortcuts and what they do.
enum Shortcuts {
    static let previewID: UInt32 = 1
    static let mirrorID: UInt32 = 2

    static func registerAll() {
        HotKey.shared.register(id: previewID, AppModel.shared.shortcut) {
            PreviewController.shared.toggle()
        }
        if let mirror = AppModel.shared.mirrorShortcut {
            HotKey.shared.register(id: mirrorID, mirror) { PreviewController.shared.toggleMirror() }
        }
    }

    /// The mirror window's own shortcut (F-04), or nil to clear it.
    static func setMirror(_ shortcut: Shortcut?) -> HotKey.Result {
        guard let shortcut else {
            HotKey.shared.unregister(id: mirrorID)
            AppModel.shared.mirrorShortcut = nil
            return .ok
        }
        guard shortcut != AppModel.shared.shortcut else { return .taken }
        let result = HotKey.shared.register(id: mirrorID, shortcut) { PreviewController.shared.toggleMirror() }
        if result == .ok {
            AppModel.shared.mirrorShortcut = shortcut
        } else if let old = AppModel.shared.mirrorShortcut {
            HotKey.shared.register(id: mirrorID, old) { PreviewController.shared.toggleMirror() }
        }
        return result
    }

    /// Tries a new preview shortcut; keeps the old one when the new one can't be used.
    static func setPreview(_ shortcut: Shortcut) -> HotKey.Result {
        guard shortcut != AppModel.shared.mirrorShortcut else { return .taken }
        let old = AppModel.shared.shortcut
        let result = HotKey.shared.register(id: previewID, shortcut) { PreviewController.shared.toggle() }
        if result == .ok {
            AppModel.shared.shortcut = shortcut
        } else {
            HotKey.shared.register(id: previewID, old) { PreviewController.shared.toggle() }
        }
        return result
    }
}
