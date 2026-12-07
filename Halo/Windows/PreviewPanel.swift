import AppKit
import HaloKit

/// The menu bar panel (F-01): borderless, non-activating, hidden from screen sharing, made once at launch and only
/// ordered in and out after that (ARCHITECTURE.md, windows).
final class PreviewPanel: NSPanel {
    let host = PreviewHostView(surface: .panel)
    private var anchor: NSRect?
    private var outsideClickMonitor: Any?

    init() {
        super.init(
            contentRect: NSRect(origin: .zero, size: AppModel.shared.panelVideoSize),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered, defer: false
        )
        isFloatingPanel = true
        level = .statusBar
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        backgroundColor = .clear
        isOpaque = false
        hasShadow = true
        isMovable = false
        hidesOnDeactivate = false
        animationBehavior = .none
        isReleasedWhenClosed = false
        sharingType = AppModel.shared.hideFromSharing ? .none : .readOnly
        setAccessibilityLabel("Camera preview")
        contentView = host
        host.layoutSubtreeIfNeeded()
        warmUp()
    }

    /// Draws the panel once, invisibly, at launch, so the first real open doesn't pay for SwiftUI's first layout.
    private func warmUp() {
        alphaValue = 0
        setFrameOrigin(NSPoint(x: -10_000, y: -10_000))
        orderFrontRegardless()
        displayIfNeeded()
        orderOut(nil)
        alphaValue = 1
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    /// Esc lets go of a freeze, closes a drawer, then closes the preview.
    override func cancelOperation(_ sender: Any?) {
        PreviewController.shared.escape()
    }

    override func keyDown(with event: NSEvent) {
        if !PreviewController.shared.handleKey(event) { super.keyDown(with: event) }
    }

    /// The window's size: the video plus an open drawer.
    private var fullSize: CGSize {
        let video = AppModel.shared.panelVideoSize
        let drawer = AppModel.shared.drawerHeight(on: .panel)
        return CGSize(width: video.width, height: video.height + drawer)
    }

    /// Resized by its handle or a drawer: keep the top edge under the menu bar icon.
    func relayout() {
        guard isVisible else { return }
        place(size: fullSize)
    }

    func show(below anchor: NSRect?, takeFocus: Bool = true) {
        self.anchor = anchor
        host.attachPreview()
        place(size: fullSize)
        if takeFocus { makeKeyAndOrderFront(nil) } else { orderFrontRegardless() }
        host.playOpenGlow()
        startOutsideClickMonitor()
    }

    func hide() {
        stopOutsideClickMonitor()
        orderOut(nil)
    }

    /// Puts the panel under the menu bar icon, centred on it and kept on screen. The top edge stays put on resize.
    func place(size: CGSize) {
        let screen = anchor.flatMap { a in NSScreen.screens.first { $0.frame.contains(NSPoint(x: a.midX, y: a.midY)) } } ?? NSScreen.main
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let a = anchor ?? NSRect(x: visible.maxX - size.width / 2 - 8, y: visible.maxY, width: 0, height: 0)
        var x = a.midX - size.width / 2
        x = min(max(x, visible.minX + 8), visible.maxX - size.width - 8)
        let top = min(a.minY, visible.maxY) - 6
        setFrame(NSRect(x: x.rounded(), y: (top - size.height).rounded(), width: size.width, height: size.height), display: true)
    }

    /// A click in any other app closes the preview, like a menu.
    private func startOutsideClickMonitor() {
        guard outsideClickMonitor == nil else { return }
        outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { _ in
            MainActor.assumeIsolated {
                // Recording a face clip: the panel stays until you stop.
                guard AppModel.shared.recording == nil else { return }
                PreviewController.shared.close()
            }
        }
    }

    private func stopOutsideClickMonitor() {
        if let outsideClickMonitor { NSEvent.removeMonitor(outsideClickMonitor) }
        outsideClickMonitor = nil
    }
}
