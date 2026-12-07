import AppKit
import AVFoundation
import HaloKit

/// What a capture card can do (F-13, F-20 to F-23): copy, edit, play, trim, transcript, Copy for AI, GIF,
/// Show in Finder, Move to Trash and Close. Each action names its card, so several captures can wait in the tray.
enum CaptureView {
    private static var tray: CaptureTray { .shared }
    private static var model: AppModel { .shared }

    // MARK: Adding cards

    /// A finished recording: a card in the tray, the file on the clipboard, then its transcript.
    static func present(_ url: URL) {
        Task { await addRecording(url, replacing: nil) }
    }

    /// A saved snapshot: a card in the tray. The picture is already on the clipboard.
    static func presentStill(url: URL, image: CGImage) {
        tray.add(CaptureTray.Item(kind: .still, url: url, thumbnail: image.scaled(maxSide: 480) ?? image))
    }

    /// Show Last Recording in the menu: brings its card back if it was closed.
    static func showLastRecording() {
        guard let url = tray.lastRecording else { return }
        if tray.items.contains(where: { $0.url == url }) {
            tray.show()
        } else if FileManager.default.fileExists(atPath: url.path) {
            present(url)
        }
    }

    private static func addRecording(_ url: URL, replacing id: UUID?) async {
        let asset = AVURLAsset(url: url)
        let duration = (try? await asset.load(.duration).seconds) ?? 0
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 480, height: 480)
        let thumbnail = try? await generator.image(at: CMTime(seconds: min(0.5, duration / 2), preferredTimescale: 600)).image
        let hasSound = !((try? await asset.loadTracks(withMediaType: .audio)) ?? []).isEmpty
        let transcribing = hasSound && model.transcripts

        let itemID: UUID
        if let id, tray.item(id) != nil {
            itemID = id
            tray.update(id) {
                $0.duration = duration
                $0.thumbnail = thumbnail
                $0.transcript = nil
                $0.transcribing = transcribing
                $0.working = nil
                $0.mode = .card
            }
            tray.note(id, "Trimmed")
        } else {
            var item = CaptureTray.Item(kind: .recording, url: url, thumbnail: thumbnail, duration: duration)
            item.transcribing = transcribing
            itemID = item.id
            tray.add(item)
            NSPasteboard.general.clearContents()
            NSPasteboard.general.writeObjects([url as NSURL])
        }
        if transcribing { await transcribe(itemID, url) }
    }

    private static func transcribe(_ id: UUID, _ url: URL) async {
        let outcome = await Transcriber.transcribe(url)
        guard tray.item(id)?.url == url else { return }
        tray.update(id) { $0.transcribing = false }
        switch outcome {
        case .done(let transcript):
            tray.update(id) { $0.transcript = transcript }
            Transcriber.save(transcript, nextTo: url)
        case .noSpeech:
            tray.update(id) { $0.transcript = Transcript(lines: []) }
        case .unavailable(let reason):
            tray.note(id, reason, for: 3)
        }
    }

    // MARK: Card actions

    static func close(_ id: UUID) {
        tray.remove(id)
    }

    /// Moves the file, and a recording's transcript files, to the Trash, then closes the card.
    static func moveToTrash(_ id: UUID) {
        guard let item = tray.item(id) else { return }
        var files = [item.url]
        if item.kind == .recording {
            let base = item.url.deletingPathExtension()
            files += ["txt", "vtt"].map { base.appendingPathExtension($0) }
                .filter { FileManager.default.fileExists(atPath: $0.path) }
        }
        NSWorkspace.shared.recycle(files) { _, error in
            Task { @MainActor in
                if error != nil {
                    tray.note(id, "Couldn't move it to the Trash.", for: 3)
                } else {
                    tray.remove(id)
                }
            }
        }
    }

    /// A still: the picture and the file. A recording: the file.
    static func copy(_ id: UUID) {
        guard let item = tray.item(id) else { return }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        if item.kind == .still, let image = NSImage(contentsOf: item.url) {
            pasteboard.writeObjects([image])
        }
        pasteboard.writeObjects([item.url as NSURL])
        tray.note(id, "Copied")
    }

    /// Opens a still in Preview, where Markup can draw on it.
    static func edit(_ id: UUID) {
        guard let item = tray.item(id) else { return }
        guard let preview = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Preview") else {
            NSWorkspace.shared.open(item.url)
            return
        }
        NSWorkspace.shared.open([item.url], withApplicationAt: preview, configuration: NSWorkspace.OpenConfiguration())
    }

    static func showInFinder(_ id: UUID) {
        guard let item = tray.item(id) else { return }
        NSWorkspace.shared.activateFileViewerSelecting([item.url])
    }

    static func togglePlay(_ id: UUID) {
        tray.update(id) { $0.mode = $0.mode == .playing ? .card : .playing }
    }

    static func trim(_ id: UUID) {
        tray.update(id) { $0.mode = .trimming }
    }

    /// Done under the player or transcript.
    static func backToCard(_ id: UUID) {
        tray.update(id) { $0.mode = .card }
    }

    /// Called by the player when trimming ends. Keeps the original until the trimmed copy is written.
    static func trimEnded(_ id: UUID, start: TimeInterval?, end: TimeInterval?) {
        guard let item = tray.item(id) else { return }
        tray.update(id) { $0.mode = .card }
        guard let start, let end, end - start > 0.2, start > 0.05 || end < item.duration - 0.05 else { return }
        tray.update(id) { $0.working = "Saving trim…" }
        Task {
            let url = item.url
            let temp = url.deletingLastPathComponent().appendingPathComponent(".halo-trim-\(UUID().uuidString).mp4")
            let asset = AVURLAsset(url: url)
            let ok: Bool
            if let export = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetPassthrough) {
                export.timeRange = CMTimeRange(start: CMTime(seconds: start, preferredTimescale: 600), end: CMTime(seconds: end, preferredTimescale: 600))
                ok = (try? await export.export(to: temp, as: .mp4)) != nil
            } else {
                ok = false
            }
            guard ok, (try? FileManager.default.replaceItemAt(url, withItemAt: temp)) != nil else {
                try? FileManager.default.removeItem(at: temp)
                tray.update(id) { $0.working = nil }
                tray.note(id, "Couldn't save the trim. The recording is unchanged.", for: 3)
                return
            }
            // The old transcript no longer lines up: make a new one.
            await addRecording(url, replacing: id)
        }
    }

    static func toggleTranscript(_ id: UUID) {
        tray.update(id) { $0.mode = $0.mode == .transcript ? .card : .transcript }
    }

    static func copyTranscript(_ id: UUID) {
        guard let transcript = tray.item(id)?.transcript, !transcript.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(transcript.plainText, forType: .string)
        tray.note(id, "Transcript copied")
    }

    static func copyForAI(_ id: UUID, save: Bool = false) {
        guard let item = tray.item(id), item.working == nil else { return }
        tray.update(id) { $0.working = save ? "Saving for AI…" : "Getting it ready…" }
        Task {
            let bundle = await AIExport.make(url: item.url, duration: item.duration, transcript: tray.item(id)?.transcript)
            tray.update(id) { $0.working = nil }
            if save {
                if let folder = AIExport.save(bundle, nextTo: item.url) {
                    NSWorkspace.shared.activateFileViewerSelecting([folder])
                }
            } else {
                AIExport.copy(bundle)
                tray.note(id, "Copied \(bundle.frames.count) pictures and the transcript", for: 2.5)
            }
        }
    }

    static func makeGIF(_ id: UUID) {
        guard let item = tray.item(id), item.working == nil else { return }
        tray.update(id) { $0.working = "Making GIF…" }
        Task {
            let gif = await GIFMaker.make(from: item.url, duration: item.duration)
            tray.update(id) { $0.working = nil }
            guard let gif else {
                tray.note(id, "Couldn't make a GIF.", for: 3)
                return
            }
            GIFMaker.copy(gif)
            tray.note(id, item.duration > Tuning.maxGIFSeconds ? "GIF copied: the first 20 seconds" : "GIF copied", for: 3)
        }
    }
}
