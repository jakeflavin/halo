import AppKit
import Carbon.HIToolbox
import HaloKit
import SwiftUI

/// Click, then press the new shortcut. Esc cancels. Reports a shortcut another app already uses (F-04).
struct ShortcutRecorder: View {
    let current: Shortcut?
    let onChange: (Shortcut) -> HotKey.Result
    /// When set, a Clear button removes the shortcut.
    var onClear: (() -> Void)?

    @State private var recording = false
    @State private var message: String?
    @State private var monitor: Any?

    var body: some View {
        VStack(alignment: .trailing, spacing: 4) {
            Button {
                recording ? stop() : start()
            } label: {
                Text(recording ? "Press a shortcut…" : current.map(AppModel.text(for:)) ?? "None")
                    .monospacedDigit()
                    .frame(minWidth: 110)
            }
            .accessibilityLabel(recording ? "Recording shortcut. Press the new shortcut, or Escape to cancel." : "Shortcut")
            if let onClear, current != nil, !recording {
                Button("Clear", action: onClear)
                    .buttonStyle(.link)
                    .font(.caption)
            }
            if let message {
                Text(message)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .onDisappear(perform: stop)
    }

    private func start() {
        message = nil
        recording = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == UInt16(kVK_Escape) {
                stop()
                return nil
            }
            let shortcut = Shortcut(keyCode: UInt32(event.keyCode), modifiers: Self.carbonModifiers(event.modifierFlags))
            switch onChange(shortcut) {
            case .ok:
                message = nil
            case .taken:
                message = "That shortcut is already in use."
            case .unusable:
                message = "Include ⌘, ⌥ or ⌃."
            }
            stop()
            return nil
        }
    }

    private func stop() {
        recording = false
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }

    static func carbonModifiers(_ flags: NSEvent.ModifierFlags) -> UInt32 {
        var bits: UInt32 = 0
        if flags.contains(.command) { bits |= Shortcut.commandKey }
        if flags.contains(.option) { bits |= Shortcut.optionKey }
        if flags.contains(.shift) { bits |= Shortcut.shiftKey }
        if flags.contains(.control) { bits |= Shortcut.controlKey }
        return bits
    }
}
