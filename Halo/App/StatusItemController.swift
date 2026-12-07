import AppKit
import HaloKit
import AVFoundation

/// The menu bar icon (F-01): left click toggles the preview, right click or Control-click opens the menu.
final class StatusItemController: NSObject {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)

    override init() {
        super.init()
        guard let button = item.button else { return }
        button.image = Self.ring(filled: false)
        button.setAccessibilityLabel("Halo")
        button.setAccessibilityHelp("Shows your camera. Right-click for more.")
        button.target = self
        button.action = #selector(clicked(_:))
        // Mouse down, not up: the panel starts opening the moment the button is pressed.
        button.sendAction(on: [.leftMouseDown, .rightMouseDown])
    }

    var buttonFrameOnScreen: NSRect? {
        guard let button = item.button, let window = button.window else { return nil }
        return window.convertToScreen(button.convert(button.bounds, to: nil))
    }

    private var cameraOn = false
    private var recording = false

    func setCameraOn(_ on: Bool) {
        cameraOn = on
        updateIcon()
    }

    /// While recording the icon shows a stop square, and a click stops the recording (F-20, F-21).
    func setRecording(_ on: Bool) {
        recording = on
        updateIcon()
        item.button?.setAccessibilityHelp(on ? "Recording. Click to stop." : "Shows your camera. Right-click for more.")
    }

    private func updateIcon() {
        item.button?.image = recording ? Self.stopRing() : Self.ring(filled: cameraOn)
    }

    @objc private func clicked(_ sender: NSStatusBarButton) {
        let event = NSApp.currentEvent
        if event?.type == .rightMouseDown || event?.modifierFlags.contains(.control) == true {
            showMenu()
        } else if Recorder.isBusy || AppModel.shared.bubbleReady {
            Recorder.stop()
        } else {
            // The icon always means the panel; the shortcut follows a pop out (F-04).
            PreviewController.shared.togglePanel()
        }
    }

    /// Shows the global shortcut in the menu's own shortcut column, lined up with ⌘, and ⌘Q.
    private func showShortcut(_ shortcut: Shortcut?, on item: NSMenuItem) {
        guard let shortcut else { return }
        let key = AppModel.text(for: shortcut).filter { !"⌘⌥⌃⇧".contains($0) }.lowercased()
        guard key.count == 1 else { return }
        var mask: NSEvent.ModifierFlags = []
        if shortcut.modifiers & Shortcut.commandKey != 0 { mask.insert(.command) }
        if shortcut.modifiers & Shortcut.optionKey != 0 { mask.insert(.option) }
        if shortcut.modifiers & Shortcut.controlKey != 0 { mask.insert(.control) }
        if shortcut.modifiers & Shortcut.shiftKey != 0 { mask.insert(.shift) }
        item.keyEquivalent = key
        item.keyEquivalentModifierMask = mask
    }

    private func showMenu() {
        guard let button = item.button else { return }
        // The mirror window can stay up while the menu is open; the panel can't.
        if AppModel.shared.surface == .panel { PreviewController.shared.close() }
        let menu = NSMenu()
        menu.autoenablesItems = false

        let cameras = CameraEngine.availableCameras()
        let current = CameraEngine.shared.input?.device.uniqueID
        menu.addItem(NSMenuItem.sectionHeader(title: "Camera"))
        if cameras.isEmpty {
            let none = NSMenuItem(title: "No Camera", action: nil, keyEquivalent: "")
            none.isEnabled = false
            menu.addItem(none)
        }
        for camera in cameras {
            let entry = NSMenuItem(title: camera.localizedName, action: #selector(pickCamera(_:)), keyEquivalent: "")
            entry.target = self
            entry.representedObject = camera.uniqueID
            entry.state = camera.uniqueID == current ? .on : .off
            menu.addItem(entry)
        }
        if !cameras.isEmpty {
            menu.addItem(.separator())
            VideoEffects.menuItems().forEach(menu.addItem)
        }
        if AppModel.shared.micCheck, MicCheck.authorization == .authorized {
            menu.addItem(.separator())
            menu.addItem(NSMenuItem.sectionHeader(title: "Microphone"))
            let currentMic = AppModel.shared.micID ?? AVCaptureDevice.default(for: .audio)?.uniqueID
            for mic in MicCheck.availableMics() {
                let entry = MenuAction.item(mic.localizedName) {
                    AppModel.shared.micID = mic.uniqueID
                    MicCheck.shared.configure()
                }
                entry.state = mic.uniqueID == currentMic ? .on : .off
                menu.addItem(entry)
            }
            if let currentMic, currentMic != MicCheck.systemInputUID() {
                // Changes the system's input only when asked (F-16).
                menu.addItem(MenuAction.item("Use for Calls") { MicCheck.makeSystemInput(uid: currentMic) })
            }
        }
        menu.addItem(.separator())

        let open = NSMenuItem(title: "Show Preview", action: #selector(openPreview), keyEquivalent: "")
        open.target = self
        showShortcut(AppModel.shared.shortcut, on: open)
        menu.addItem(open)

        let model = AppModel.shared
        let mirror = NSMenuItem(title: model.surface == .mirror ? "Back to Menu Bar" : "Pop Out Mirror", action: #selector(toggleMirror), keyEquivalent: "")
        mirror.target = self
        menu.addItem(mirror)
        let ring = NSMenuItem(title: "Ring Light", action: #selector(toggleRing), keyEquivalent: "l")
        ring.target = self
        ring.state = model.ringOn ? .on : .off
        // The ring light lights a preview: it needs one open (F-06).
        ring.isEnabled = model.surface != nil || model.ringOn
        if !ring.isEnabled { ring.setAccessibilityHelp("Open the preview first.") }
        menu.addItem(ring)

        menu.addItem(.separator())
        menu.addItem(MenuAction.item("Take Snapshot", keyEquivalent: "s") { Snapshot.take() })
        if model.recording != nil {
            menu.addItem(MenuAction.item("Stop Recording") { Recorder.stop() })
        } else {
            let clip = MenuAction.item("Record Face Clip", keyEquivalent: "r") {
                PreviewController.shared.open(.panel)
                Recorder.toggleFaceClip()
            }
            menu.addItem(clip)
            menu.addItem(MenuAction.item("Record Screen…") { Recorder.showScreenChoices() })
        }
        if CaptureTray.shared.lastRecording != nil {
            menu.addItem(MenuAction.item("Show Last Recording") { CaptureView.showLastRecording() })
        }
        if Updater.shared.isAvailable {
            menu.addItem(MenuAction.item("Check for Updates…") { Updater.shared.checkNow() })
        }
        let settings = NSMenuItem(title: "Settings…", action: #selector(openSettings), keyEquivalent: ",")
        settings.target = self
        menu.addItem(settings)
        let quit = NSMenuItem(title: "Quit Halo", action: #selector(quit), keyEquivalent: "q")
        quit.target = self
        menu.addItem(quit)

        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.height + 4), in: button)
    }

    @objc private func pickCamera(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String else { return }
        AppModel.shared.cameraID = id
        CameraEngine.shared.switchCamera(to: id)
    }

    @objc private func openPreview() { PreviewController.shared.open(.panel) }
    @objc private func toggleRing() { PreviewController.shared.toggleRingLight() }
    @objc private func toggleMirror() {
        AppModel.shared.surface == .mirror ? PreviewController.shared.backToMenuBar() : PreviewController.shared.popOut()
    }
    @objc private func openSettings() { SettingsWindow.show() }
    @objc private func quit() {
        PreviewController.shared.stopNow()
        NSApp.terminate(nil)
    }

    /// Recording: the ring with a stop square inside.
    static func stopRing() -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { rect in
            let ringRect = rect.insetBy(dx: 2.5, dy: 2.5)
            let path = NSBezierPath(ovalIn: ringRect)
            path.lineWidth = 1.7
            NSColor.black.setStroke()
            path.stroke()
            NSColor.black.setFill()
            NSBezierPath(roundedRect: ringRect.insetBy(dx: 4, dy: 4), xRadius: 1.2, yRadius: 1.2).fill()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Halo, recording"
        return image
    }

    /// The menu bar icon: a plain ring, filled while the camera is on (DESIGN.md, signature).
    static func ring(filled: Bool) -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { rect in
            let ringRect = rect.insetBy(dx: 2.5, dy: 2.5)
            let path = NSBezierPath(ovalIn: ringRect)
            path.lineWidth = 1.7
            NSColor.black.setStroke()
            path.stroke()
            if filled {
                NSColor.black.setFill()
                NSBezierPath(ovalIn: ringRect.insetBy(dx: 3.4, dy: 3.4)).fill()
            }
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = filled ? "Halo, camera on" : "Halo"
        return image
    }
}
