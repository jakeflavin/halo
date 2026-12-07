import Foundation

/// A global keyboard shortcut (F-04): a virtual key code and Carbon modifier flags, stored in settings.
public struct Shortcut: Codable, Equatable, Hashable, Sendable {
    public var keyCode: UInt32
    public var modifiers: UInt32

    // Carbon modifier bits (Events.h), repeated here so HaloKit needs no Carbon.
    public static let commandKey: UInt32 = 1 << 8
    public static let shiftKey: UInt32 = 1 << 9
    public static let optionKey: UInt32 = 1 << 11
    public static let controlKey: UInt32 = 1 << 12

    public init(keyCode: UInt32, modifiers: UInt32) {
        self.keyCode = keyCode
        self.modifiers = modifiers
    }

    /// ⌥` : Option + the key left of 1 (kVK_ANSI_Grave = 0x32).
    public static let defaultPreview = Shortcut(keyCode: 0x32, modifiers: optionKey)

    /// A shortcut needs at least one of ⌘, ⌥ or ⌃, so it can't steal plain typing.
    public var isUsable: Bool {
        modifiers & (Self.commandKey | Self.optionKey | Self.controlKey) != 0
    }

    /// Symbols in the macOS order: ⌃⌥⇧⌘ then the key.
    public func display(keyName: String) -> String {
        var s = ""
        if modifiers & Self.controlKey != 0 { s += "⌃" }
        if modifiers & Self.optionKey != 0 { s += "⌥" }
        if modifiers & Self.shiftKey != 0 { s += "⇧" }
        if modifiers & Self.commandKey != 0 { s += "⌘" }
        return s + keyName
    }

    /// Names for keys whose character isn't useful to show.
    public static func keyName(for keyCode: UInt32, character: String?) -> String {
        switch keyCode {
        case 0x32: return "`"
        case 0x31: return "Space"
        case 0x24: return "↩"
        case 0x30: return "⇥"
        case 0x35: return "⎋"
        case 0x33: return "⌫"
        case 0x7A: return "F1"
        case 0x78: return "F2"
        case 0x63: return "F3"
        case 0x76: return "F4"
        case 0x60: return "F5"
        case 0x61: return "F6"
        case 0x62: return "F7"
        case 0x64: return "F8"
        case 0x65: return "F9"
        case 0x6D: return "F10"
        case 0x67: return "F11"
        case 0x6F: return "F12"
        default: return (character ?? "?").uppercased()
        }
    }
}
