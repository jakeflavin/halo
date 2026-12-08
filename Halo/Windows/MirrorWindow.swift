import AppKit
import HaloKit

/// The mirror window (F-03): the preview popped out into its own borderless window that floats on every Space,
/// as a rectangle or a circle. Same controls as the panel. Hidden from screen sharing unless the setting is off.
final class MirrorWindow: NSPanel {
    let host = PreviewHostView(surface: .mirror)
    private let model = AppModel.shared

    init() {
        super.init(
            contentRect: NSRect(origin: .zero, size: Tuning.mirrorVideoSize),
            styleMask: [.borderless, .nonactivatingPanel, .resizable],
            backing: .buffered, defer: false
        )
        isFloatingPanel = true
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        backgroundColor = .clear
        isOpaque = false
        hasShadow = true
        isMovable = false // Moved by dragging the video, so a drag can pan when zoomed.
        hidesOnDeactivate = false
        animationBehavior = .none
        isReleasedWhenClosed = false
        sharingType = model.hideFromSharing ? .none : .readOnly
        setAccessibilityLabel("Mirror")
        contentView = host
        applyLevel()
        NotificationCenter.default.addObserver(forName: NSWindow.didEndLiveResizeNotification, object: self, queue: .main) { _ in
            MainActor.assumeIsolated { PreviewController.shared.mirror.saveFrame() }
        }
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func cancelOperation(_ sender: Any?) {
        PreviewController.shared.escape()
    }

    override func keyDown(with event: NSEvent) {
        if !PreviewController.shared.handleKey(event) { super.keyDown(with: event) }
    }

    func show(takeFocus: Bool = true) {
        host.attachPreview()
        applyShape()
        if !isVisible {
            setFrame(savedFrame(), display: true)
            shownDrawerHeight = 0
            if drawerHeight > 0 { drawerChanged() }
        }
        if takeFocus { makeKeyAndOrderFront(nil) } else { orderFrontRegardless() }
        host.playOpenGlow()
    }

    func hide() {
        saveFrame()
        orderOut(nil)
    }

    func applyLevel() {
        level = model.mirrorFloat ? .floating : .normal
    }

    /// Rectangle or circle: keeps the window's top-left corner and width, fixes the height to the shape.
    func applyShape() {
        let ratio = model.mirrorShape.aspectRatio
        contentAspectRatio = NSSize(width: ratio, height: 1)
        let width = max(frame.width, Tuning.mirrorMinWidth)
        minSize = NSSize(width: Tuning.mirrorMinWidth, height: Tuning.mirrorMinWidth / ratio)
        if isVisible {
            let height = (width / ratio).rounded() + drawerHeight
            setFrame(NSRect(x: frame.minX, y: frame.maxY - height, width: width, height: height), display: true)
            saveFrame()
        }
        host.needsLayout = true
    }

    private var drawerHeight: CGFloat {
        model.drawerHeight(on: .mirror)
    }
    /// The drawer height the frame was last laid out with.
    private var shownDrawerHeight: CGFloat = 0

    /// A drawer opened, closed or changed: grow or shrink downward, and stop edge resizing while it is open.
    func drawerChanged() {
        let video = frame.height - shownDrawerHeight
        shownDrawerHeight = drawerHeight
        let height = video + drawerHeight
        if model.drawer != nil {
            styleMask.remove(.resizable)
            contentAspectRatio = .zero
        } else {
            styleMask.insert(.resizable)
            contentAspectRatio = NSSize(width: model.mirrorShape.aspectRatio, height: 1)
        }
        setFrame(NSRect(x: frame.minX, y: frame.maxY - height, width: frame.width, height: height), display: true)
        host.needsLayout = true
    }

    // MARK: Position, per display and shape

    private var displayKey: String {
        let number = (screen ?? NSScreen.main)?.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
        return "\(number?.uint32Value ?? 0)-\(model.mirrorShape.rawValue)"
    }

    /// Snaps into a corner when dropped near one, then remembers where it is (F-03).
    func dragEnded() {
        guard let visible = (screen ?? NSScreen.main)?.visibleFrame else { return }
        let video = NSRect(x: frame.minX, y: frame.minY + drawerHeight, width: frame.width, height: frame.height - drawerHeight)
        let snapped = CornerSnap.snapped(video, in: visible)
        if snapped != video {
            let target = NSRect(x: snapped.minX, y: snapped.minY - drawerHeight, width: frame.width, height: frame.height)
            if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
                setFrame(target, display: true)
            } else {
                setFrame(target, display: true, animate: true)
            }
        }
        saveFrame()
        PreviewController.shared.ringLight.update()
    }

    /// ⌘+ and ⌘−: grows or shrinks by one step, keeping the top-left corner and the shape, and staying on screen.
    /// Not while a drawer is open, like edge resizing.
    func resizeStep(bigger: Bool) {
        guard isVisible, model.drawer == nil else { return }
        let ratio = model.mirrorShape.aspectRatio
        let visible = (screen ?? NSScreen.main)?.visibleFrame ?? frame
        let largest = min(visible.width, visible.height * ratio)
        let width = min(max(frame.width + (bigger ? Tuning.sizeStep : -Tuning.sizeStep), Tuning.mirrorMinWidth), largest).rounded()
        let height = (width / ratio).rounded()
        var target = NSRect(x: frame.minX, y: frame.maxY - height, width: width, height: height)
        target.origin.x = min(max(target.minX, visible.minX), visible.maxX - width)
        target.origin.y = min(max(target.minY, visible.minY), visible.maxY - height)
        setFrame(target, display: true)
        host.needsLayout = true
        saveFrame()
        PreviewController.shared.ringLight.update()
    }

    func saveFrame() {
        guard isVisible else { return }
        var frames = UserDefaults.standard.dictionary(forKey: AppModel.Keys.mirrorFrames) as? [String: String] ?? [:]
        let video = NSRect(x: frame.minX, y: frame.minY + drawerHeight, width: frame.width, height: frame.height - drawerHeight)
        frames[displayKey] = NSStringFromRect(video)
        UserDefaults.standard.set(frames, forKey: AppModel.Keys.mirrorFrames)
    }

    /// The remembered frame for this display and shape, or top right of the screen with the pointer.
    private func savedFrame() -> NSRect {
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 875)
        let number = (screen?.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
        let frames = UserDefaults.standard.dictionary(forKey: AppModel.Keys.mirrorFrames) as? [String: String] ?? [:]
        let ratio = model.mirrorShape.aspectRatio
        if let saved = frames["\(number)-\(model.mirrorShape.rawValue)"].map(NSRectFromString), visible.intersects(saved), saved.width >= Tuning.mirrorMinWidth {
            return NSRect(x: saved.minX, y: saved.minY, width: saved.width, height: (saved.width / ratio).rounded())
        }
        let width = model.mirrorShape == .circle ? Tuning.mirrorVideoSize.height : Tuning.mirrorVideoSize.width
        let size = NSSize(width: width, height: (width / ratio).rounded())
        return NSRect(x: visible.maxX - Tuning.snapMargin - size.width, y: visible.maxY - Tuning.snapMargin - size.height,
                      width: size.width, height: size.height)
    }
}

/// Right-click on the mirror window.
enum MirrorMenu {
    static func make() -> NSMenu {
        let model = AppModel.shared
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.addItem(item("Rectangle", state: model.mirrorShape == .rectangle) { PreviewController.shared.setMirrorShape(.rectangle) })
        menu.addItem(item("Circle", state: model.mirrorShape == .circle) { PreviewController.shared.setMirrorShape(.circle) })
        menu.addItem(.separator())
        menu.addItem(item("Float on Top", state: model.mirrorFloat) { PreviewController.shared.setMirrorFloat(!model.mirrorFloat) })
        menu.addItem(item("Ring Light", key: "l", state: model.ringOn) { PreviewController.shared.toggleRingLight() })
        menu.addItem(item(model.mirrored ? "Show as Others See You" : "Show as a Mirror", key: "f") { PreviewController.shared.setMirrored(!model.mirrored) })
        menu.addItem(.separator())
        menu.addItem(item("Back to Menu Bar") { PreviewController.shared.backToMenuBar() })
        menu.addItem(item("Close Mirror") { PreviewController.shared.closeMirror() })
        return menu
    }

    static func item(_ title: String, key: String = "", state: Bool? = nil, _ action: @escaping () -> Void) -> NSMenuItem {
        let entry = MenuAction.item(title, keyEquivalent: key, action)
        if key == "l" { entry.keyEquivalentModifierMask = .command } else if !key.isEmpty { entry.keyEquivalentModifierMask = [] }
        if let state { entry.state = state ? .on : .off }
        return entry
    }
}

/// Runs a closure for a menu item. The item keeps it alive through `representedObject` (its target is weak).
final class MenuAction: NSObject {
    private let run: () -> Void

    init(_ run: @escaping () -> Void) {
        self.run = run
    }

    @objc func fire() { run() }

    static func item(_ title: String, keyEquivalent: String = "", _ run: @escaping () -> Void) -> NSMenuItem {
        let action = MenuAction(run)
        let item = NSMenuItem(title: title, action: #selector(fire), keyEquivalent: keyEquivalent)
        item.target = action
        item.representedObject = action
        return item
    }
}
