import AppKit
import AVFoundation
import AVKit
import HaloKit
import SwiftUI

/// Finished snapshots and recordings, as cards at the bottom right of the screen (DESIGN.md
/// Capture tray). The one Halo surface outside the panel and mirror window. Never takes focus from the app in front.
@Observable
final class CaptureTray {
    static let shared = CaptureTray()

    struct Item: Identifiable, Equatable {
        enum Kind { case still, recording }
        enum Mode { case card, playing, trimming, transcript }

        var id = UUID()
        var kind: Kind
        var url: URL
        var thumbnail: CGImage?
        var duration: TimeInterval = 0
        var transcript: Transcript?
        var transcribing = false
        /// A short line while something runs ("Making GIF…").
        var working: String?
        /// A short line after an action ("Copied"), shown on the card for a moment.
        var note: String?
        var mode: Mode = .card

        /// Width over height of the picture, kept to a sensible range for the card.
        var aspect: CGFloat {
            guard let thumbnail, thumbnail.height > 0 else { return 16 / 9 }
            return min(max(CGFloat(thumbnail.width) / CGFloat(thumbnail.height), 0.6), 2.4)
        }
    }

    private(set) var items: [Item] = []
    /// The newest recording, for Show Last Recording in the menu once its card is closed.
    private(set) var lastRecording: URL?
    private var panel: TrayPanel?
    private var noteTasks: [UUID: Task<Void, Never>] = [:]

    func item(_ id: UUID) -> Item? { items.first { $0.id == id } }

    var latestRecordingID: UUID? { items.last { $0.kind == .recording }?.id }

    func add(_ item: Item) {
        if item.kind == .recording { lastRecording = item.url }
        // A file shows once: a second capture of the same file replaces its card.
        items.removeAll { $0.url == item.url }
        items.append(item)
        if items.count > Tuning.trayMaxItems { items.removeFirst(items.count - Tuning.trayMaxItems) }
        show()
    }

    func update(_ id: UUID, _ change: (inout Item) -> Void) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        change(&items[index])
    }

    func remove(_ id: UUID) {
        items.removeAll { $0.id == id }
        noteTasks[id]?.cancel()
        noteTasks[id] = nil
        if items.isEmpty { panel?.orderOut(nil) }
    }

    /// Shows a short line on the card, then clears it.
    func note(_ id: UUID, _ text: String, for seconds: Double = 1.6) {
        update(id) { $0.note = text }
        noteTasks[id]?.cancel()
        noteTasks[id] = Task {
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled else { return }
            self.update(id) { $0.note = nil }
        }
    }

    /// Brings the tray forward, on the screen with the pointer.
    func show() {
        let panel = self.panel ?? makePanel()
        let mouse = NSEvent.mouseLocation
        panel.anchorScreen = NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main
        panel.sharingType = AppModel.shared.hideFromSharing ? .none : .readOnly
        panel.place(size: panel.frame.size)
        panel.orderFrontRegardless()
    }

    /// The cards report their size; the window follows it, pinned to the bottom right.
    func fit(_ size: CGSize) {
        guard let panel, size.width > 0, size.height > 0 else { return }
        panel.place(size: size)
    }

    private func makePanel() -> TrayPanel {
        let panel = TrayPanel()
        self.panel = panel
        return panel
    }
}

/// A borderless panel that floats over other apps on every Space without making Halo the active app.
final class TrayPanel: NSPanel {
    var anchorScreen: NSScreen?

    init() {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 260, height: 160), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isFloatingPanel = true
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false
        hidesOnDeactivate = false
        becomesKeyOnlyIfNeeded = true
        isReleasedWhenClosed = false
        animationBehavior = .utilityWindow
        title = "Captures"
        let host = NSHostingView(rootView: TrayView())
        host.sizingOptions = []
        contentView = host
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    func place(size: CGSize) {
        guard let screen = anchorScreen ?? NSScreen.main else { return }
        let visible = screen.visibleFrame
        let frame = NSRect(x: visible.maxX - size.width - Tuning.trayMargin, y: visible.minY + Tuning.trayMargin, width: size.width, height: size.height)
        if frame != self.frame { setFrame(frame, display: true) }
    }
}

#if DEBUG
extension CaptureTray {
    /// Debug builds: the tray's cards drawn into a PNG at 2×, hover on, over a grey desktop. Layout check only.
    func render(to path: String) {
        let view = TrayView(hoverPreview: true).background(Color(white: 0.55))
        let renderer = ImageRenderer(content: view)
        renderer.scale = 2
        guard let image = renderer.cgImage else { return }
        try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
    }

    var panelFrame: NSRect { panel?.frame ?? .zero }
}
#endif

// MARK: - Cards

private struct TrayView: View {
    private let tray = CaptureTray.shared
    var hoverPreview = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .trailing, spacing: 10) {
            ForEach(tray.items) { item in
                TrayCard(item: item, hovering: hoverPreview)
                    .transition(reduceMotion ? .opacity : .move(edge: .trailing).combined(with: .opacity))
            }
        }
        // Room for the cards' shadows inside the window.
        .padding(14)
        .fixedSize()
        .onGeometryChange(for: CGSize.self) { $0.size } action: { tray.fit($0) }
        .animation(reduceMotion ? nil : .snappy(duration: 0.25), value: tray.items.map(\.id))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
    }
}

/// One capture: the picture, drag it anywhere; hover for Close, Move to Trash and the actions.
private struct TrayCard: View {
    let item: CaptureTray.Item
    @State var hovering = false

    private var expanded: Bool { item.mode != .card }
    /// Every card is the same outer width; a recording's picture sits inside a 6 pt frame.
    private var width: CGFloat {
        (expanded ? Tuning.trayExpandedWidth : Tuning.trayCardWidth) - (item.kind == .recording ? 12 : 0)
    }
    private var pictureHeight: CGFloat { min(max(width / item.aspect, 90), expanded ? 300 : 200) }

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                if item.mode == .playing || item.mode == .trimming {
                    TrayPlayer(item: item)
                } else {
                    picture
                    if hovering || item.note != nil || item.working != nil {
                        overlay
                    }
                }
            }
            .frame(width: width, height: pictureHeight)
            .clipShape(.rect(cornerRadius: 10, style: .continuous))

            if item.kind == .recording {
                footer
            }
            if item.mode == .transcript {
                TranscriptBox(item: item, width: width)
            }
        }
        .padding(item.kind == .recording ? 6 : 0)
        .background {
            if item.kind == .recording {
                RoundedRectangle(cornerRadius: 14, style: .continuous).fill(.regularMaterial)
            }
        }
        .clipShape(.rect(cornerRadius: item.kind == .recording ? 14 : 10, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: item.kind == .recording ? 14 : 10, style: .continuous)
                .strokeBorder(.white.opacity(0.18), lineWidth: 1)
        }
        .shadow(color: .black.opacity(0.28), radius: 8, y: 3)
        .contentShape(.rect)
        .onHover { hovering = $0 }
        .onDrag { NSItemProvider(contentsOf: item.url) ?? NSItemProvider() }
        .help("Drag into any app or Finder")
        .accessibilityElement(children: .contain)
        .accessibilityLabel(item.kind == .still ? "Snapshot \(item.url.lastPathComponent)" : "Recording \(item.url.lastPathComponent)")
        .accessibilityAction(named: item.kind == .still ? "Copy" : "Play") {
            item.kind == .still ? CaptureView.copy(item.id) : CaptureView.togglePlay(item.id)
        }
        .accessibilityAction(named: item.kind == .still ? "Edit in Preview" : "Trim") {
            item.kind == .still ? CaptureView.edit(item.id) : CaptureView.trim(item.id)
        }
        .accessibilityAction(named: "Show in Finder") { CaptureView.showInFinder(item.id) }
        .accessibilityAction(named: "Move to Trash") { CaptureView.moveToTrash(item.id) }
    }

    @ViewBuilder private var picture: some View {
        if let thumbnail = item.thumbnail {
            Image(decorative: thumbnail, scale: 2)
                .resizable()
                .aspectRatio(contentMode: .fill)
                .frame(width: width, height: pictureHeight)
                .clipped()
        } else {
            Color.black
        }
    }

    /// On hover: X (top left) moves the capture to the Trash; small icons bottom right for the main actions and More.
    private var overlay: some View {
        ZStack {
            Color.black.opacity(hovering ? 0.22 : 0.15)
            if let line = item.working ?? item.note {
                HStack(spacing: 6) {
                    if item.working != nil { ProgressView().controlSize(.small) }
                    Text(line).font(.callout.weight(.medium))
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .glassEffect(.regular, in: .capsule)
            } else {
                VStack {
                    HStack {
                        roundButton("xmark", label: "Move to Trash") { CaptureView.moveToTrash(item.id) }
                        Spacer()
                    }
                    Spacer()
                    HStack(spacing: 6) {
                        Spacer()
                        if item.kind == .still {
                            roundButton("doc.on.doc", label: "Copy") { CaptureView.copy(item.id) }
                            roundButton("pencil", label: "Edit in Preview") { CaptureView.edit(item.id) }
                        } else {
                            roundButton("play.fill", label: "Play") { CaptureView.togglePlay(item.id) }
                            roundButton("scissors", label: "Trim") { CaptureView.trim(item.id) }
                        }
                        moreMenu
                    }
                }
                .padding(7)
            }
        }
        .foregroundStyle(.white)
    }

    private func roundButton(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .bold))
                .frame(width: 24, height: 24)
                .background(.black.opacity(0.55), in: .circle)
        }
        .buttonStyle(.plain)
        .help(label)
        .accessibilityLabel(label)
    }

    private var moreMenu: some View {
        Menu {
            if item.kind == .recording {
                Button("Copy File") { CaptureView.copy(item.id) }
                Button("Copy for AI") { CaptureView.copyForAI(item.id) }
                Button("Save for AI in a Folder") { CaptureView.copyForAI(item.id, save: true) }
                Button("Make GIF") { CaptureView.makeGIF(item.id) }
                Divider()
                Button(item.mode == .transcript ? "Hide Transcript" : "Show Transcript") { CaptureView.toggleTranscript(item.id) }
                    .disabled(item.transcript == nil && !item.transcribing)
            } else {
                Button("Open") { NSWorkspace.shared.open(item.url) }
            }
            Button("Show in Finder") { CaptureView.showInFinder(item.id) }
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 11, weight: .bold))
                .frame(width: 24, height: 24)
                .background(.black.opacity(0.55), in: .circle)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("More")
        .accessibilityLabel("More")
    }

    /// Length and transcript state, with Done while the player or transcript is open.
    private var footer: some View {
        HStack(spacing: 6) {
            Text(status)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Spacer(minLength: 4)
            if item.mode == .playing || item.mode == .transcript {
                Button("Done") { CaptureView.backToCard(item.id) }
                    .buttonStyle(.glass)
                    .controlSize(.small)
            }
        }
        .padding(.horizontal, 4)
        .padding(.top, 6)
        .frame(width: width)
    }

    private var status: String {
        var parts = [Timecode.short(item.duration)]
        if item.mode == .trimming {
            parts.append("Drag the ends, then Trim")
        } else if item.transcribing {
            parts.append("Making the transcript…")
        } else if let transcript = item.transcript {
            parts.append(transcript.isEmpty ? "No speech" : "Transcript saved")
        }
        return parts.joined(separator: " · ")
    }
}

/// The transcript under the recording, with Copy (F-22).
private struct TranscriptBox: View {
    let item: CaptureTray.Item
    let width: CGFloat

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Transcript").font(.headline)
                Spacer()
                Button("Copy") { CaptureView.copyTranscript(item.id) }
                    .buttonStyle(.glass)
                    .controlSize(.small)
                    .disabled(item.transcript?.isEmpty != false)
            }
            if let transcript = item.transcript, !transcript.isEmpty {
                ScrollView {
                    Text(transcript.timedText)
                        .font(.callout)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(height: 140)
            } else {
                // A one-line message needs no scroll area under it.
                Text(item.transcript != nil ? "No speech in this recording."
                     : item.transcribing ? "Making the transcript…" : "No transcript.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .padding(.bottom, 4)
            }
        }
        .padding(.horizontal, 4)
        .padding(.top, 8)
        .frame(width: width)
    }
}

/// The system player inside the card, for Play and Trim (F-20 to F-23).
private struct TrayPlayer: NSViewRepresentable {
    let item: CaptureTray.Item

    final class Coordinator {
        var trimming = false
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> AVPlayerView {
        let view = AVPlayerView()
        view.controlsStyle = .inline
        view.showsFullScreenToggleButton = false
        view.player = AVPlayer(url: item.url)
        return view
    }

    func updateNSView(_ view: AVPlayerView, context: Context) {
        if item.mode == .trimming {
            guard !context.coordinator.trimming else { return }
            context.coordinator.trimming = true
            view.player?.pause()
            beginTrimming(view, coordinator: context.coordinator)
        } else if item.mode == .playing, !context.coordinator.trimming, view.player?.rate == 0,
                  view.player?.currentTime() == .zero {
            view.player?.play()
        }
    }

    static func dismantleNSView(_ view: AVPlayerView, coordinator: Coordinator) {
        view.player?.pause()
        view.player = nil
    }

    /// The system trimming control (F-23). Waits for the recording to load first.
    private func beginTrimming(_ view: AVPlayerView, coordinator: Coordinator) {
        let id = item.id
        Task {
            for _ in 0..<30 where !view.canBeginTrimming {
                try? await Task.sleep(for: .milliseconds(100))
            }
            guard view.canBeginTrimming else {
                coordinator.trimming = false
                CaptureView.trimEnded(id, start: nil, end: nil)
                return
            }
            let result = await view.beginTrimming()
            coordinator.trimming = false
            guard result == .okButton, let playerItem = view.player?.currentItem else {
                CaptureView.trimEnded(id, start: nil, end: nil)
                return
            }
            let start = playerItem.reversePlaybackEndTime.isValid ? playerItem.reversePlaybackEndTime.seconds : 0
            let end = playerItem.forwardPlaybackEndTime.isValid ? playerItem.forwardPlaybackEndTime.seconds : playerItem.duration.seconds
            view.player?.pause()
            CaptureView.trimEnded(id, start: start, end: end)
        }
    }
}
