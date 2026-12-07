import AppKit
import AVFoundation
import HaloKit
import ImageIO
import UniformTypeIdentifiers

/// Carries out an agent's tool call in the app (F-24). Anything that turns on the camera, mic or screen recording
/// asks first, in the panel; everything is written to the activity list.
enum AgentBridge {
    private static var model: AppModel { .shared }
    private static var controller: PreviewController { .shared }

    static func run(_ name: String, arguments: JSON, agent: String) async -> ToolResult {
        guard model.agentsOn else { return .error("Agents are off in Halo Settings › Agents.") }
        let result: ToolResult
        switch name {
        case "list_captures": result = await listCaptures()
        case "get_capture": result = await getCapture(arguments["name"]?.string)
        case "get_latest_capture": result = await getCapture(nil)
        case "check_appearance": result = await checkAppearance()
        case "take_snapshot": result = await takeSnapshot(agent: agent)
        case "start_recording": result = await startRecording(arguments, agent: agent)
        case "stop_recording": result = await stopRecording()
        case "show_preview": result = await showPreview(agent: agent)
        case "hide_preview":
            controller.close()
            result = .text("The preview is closed.")
        default: result = .error("Unknown tool.")
        }
        AgentLog.add(agent: agent, action: Self.title(name, arguments), outcome: outcome(result))
        return result
    }

    private static func title(_ name: String, _ arguments: JSON) -> String {
        switch name {
        case "list_captures": "Listed captures"
        case "get_capture": "Read \(arguments["name"]?.string ?? "a capture")"
        case "get_latest_capture": "Read the latest capture"
        case "check_appearance": "Checked appearance"
        case "take_snapshot": "Take a snapshot"
        case "start_recording": arguments["kind"]?.string == "screen" ? "Record the screen" : "Record a face clip"
        case "stop_recording": "Stopped recording"
        case "show_preview": "Show the preview"
        case "hide_preview": "Hid the preview"
        default: name
        }
    }

    private static func outcome(_ result: ToolResult) -> String {
        guard result.isError else { return "Done" }
        if case .text(let text)? = result.items.first { return text }
        return "Failed"
    }

    // MARK: Allow prompt

    private static var pending: CheckedContinuation<Bool, Never>?
    /// The panel was closed when the question came, so Don't Allow closes it again and the camera goes off.
    private static var openedForRequest = false
    private static var grants = AgentGrants()
    private static let notAllowed = "The person didn't allow this."

    /// Shows the request in the panel and waits for an answer, at most a minute. Recordings can be allowed for
    /// 10 minutes at a time.
    static func ask(agent: String, action: String, recording: Bool = false) async -> Bool {
        if recording, grants.recordingAllowed(for: agent, at: .now) { return true }
        // One question at a time.
        while model.agentRequest != nil { try? await Task.sleep(for: .milliseconds(200)) }
        let request = AppModel.AgentRequest(agent: agent, action: action, offerTenMinutes: recording)
        model.agentRequest = request
        openedForRequest = !controller.isOpen
        if openedForRequest { controller.open(.panel, takeFocus: false) }
        controller.openDrawer(.agent)
        NSSound.beep()
        let timeout = Task {
            try? await Task.sleep(for: .seconds(60))
            if !Task.isCancelled, model.agentRequest?.id == request.id { answer(allow: false) }
        }
        let allowed = await withCheckedContinuation { pending = $0 }
        timeout.cancel()
        return allowed
    }

    /// The Allow / Don't Allow buttons, Esc, or closing the panel (which counts as Don't Allow).
    static func answer(allow: Bool, forTenMinutes: Bool = false) {
        guard let request = model.agentRequest else { return }
        if allow, forTenMinutes { grants.allowRecording(for: request.agent, from: .now) }
        model.agentRequest = nil
        if model.drawer == .agent { controller.closeDrawer() }
        if !allow, openedForRequest, controller.isOpen { controller.close() }
        openedForRequest = false
        let continuation = pending
        pending = nil
        continuation?.resume(returning: allow)
    }

    // MARK: Camera

    /// Opens the preview without taking the keyboard and waits for a live picture.
    private static func cameraLive() async -> Bool {
        if !controller.isOpen { controller.open(.panel, takeFocus: false) }
        for _ in 0..<40 where model.cameraState != .live {
            try? await Task.sleep(for: .milliseconds(100))
            if model.cameraState == .denied || model.cameraState == .noCamera { break }
        }
        return model.cameraState == .live
    }

    private static func cameraProblem() -> ToolResult {
        switch model.cameraState {
        case .denied: .error("Halo isn't allowed to use the camera.")
        case .noCamera: .error("No camera is connected.")
        default: .error("The camera didn't start.")
        }
    }

    private static func showPreview(agent: String) async -> ToolResult {
        if controller.isOpen, model.cameraState == .live { return .text("The preview is already open.") }
        guard await ask(agent: agent, action: "open the camera preview") else { return .error(notAllowed) }
        return await cameraLive() ? .text("The preview is open under the menu bar icon.") : cameraProblem()
    }

    private static func checkAppearance() async -> ToolResult {
        guard model.cameraState == .live else {
            return .error("The camera is off. Call show_preview first (the person is asked), then check again.")
        }
        let sample = await Checks.shared.sampleOnce()
        var lines: [String] = []
        if !sample.faceFound { lines.append("No face found in the picture.") }
        lines.append("Framing: " + (sample.framing.map { $0.text + "." } ?? (sample.faceFound ? "good." : "can't tell without a face.")))
        lines.append("Light: " + (sample.light.map { $0.text + "." } ?? "good."))
        if model.ringOn { lines.append("The ring light is on.") }
        return .text(lines.joined(separator: "\n"))
    }

    private static func takeSnapshot(agent: String) async -> ToolResult {
        guard await ask(agent: agent, action: "take a photo with your camera") else { return .error(notAllowed) }
        guard await cameraLive() else { return cameraProblem() }
        guard let (image, url) = await Snapshot.takeForAgent() else { return .error("Couldn't take a snapshot.") }
        var items: [ToolResult.Item] = [.text("Snapshot saved to \(url?.path ?? "the clipboard only").")]
        if let data = jpeg(image) { items.append(.image(base64: data, mimeType: "image/jpeg")) }
        return ToolResult(items)
    }

    // MARK: Recording

    private static var savedScreenSettings: (AppModel.ScreenTarget, Bool, Bool)?

    private static func startRecording(_ arguments: JSON, agent: String) async -> ToolResult {
        guard model.recording == nil, !Recorder.isBusy else { return .error("Halo is already recording.") }
        let screen = arguments["kind"]?.string == "screen"
        let mic = arguments["microphone"]?.bool ?? true
        if screen, !ScreenRecorder.hasPermission {
            return .error("Halo doesn't have Screen Recording permission. The person can allow it in System Settings › Privacy & Security › Screen Recording.")
        }
        let action = screen ? "record your screen" + ((arguments["show_face"]?.bool ?? true) ? " with your face" : "") : "record a clip from your camera"
        guard await ask(agent: agent, action: action + (mic ? " and microphone" : ""), recording: true) else { return .error(notAllowed) }

        if screen {
            // Use the agent's choices for this recording only; the person's settings come back after.
            savedScreenSettings = (model.screenTarget, model.recordFace, model.recordMic)
            model.screenTarget = .screen
            model.recordFace = arguments["show_face"]?.bool ?? true
            model.recordMic = mic
            Recorder.startScreen()
        } else {
            guard await cameraLive() else { return cameraProblem() }
            Recorder.toggleFaceClip(withMic: mic)
        }
        for _ in 0..<80 where model.recording == nil {
            try? await Task.sleep(for: .milliseconds(100))
        }
        if let saved = savedScreenSettings {
            (model.screenTarget, model.recordFace, model.recordMic) = saved
            savedScreenSettings = nil
        }
        guard model.recording != nil else { return .error("The recording didn't start.") }
        return .text("Recording. Call stop_recording to finish (at most \(Int(Tuning.maxClipSeconds / 60)) minutes for a face clip).")
    }

    private static func stopRecording() async -> ToolResult {
        guard model.recording != nil else { return .error("Nothing is recording.") }
        let url = await Recorder.stopAndWait()
        guard let url else { return .error("The recording didn't save.") }
        let asset = AVURLAsset(url: url)
        let duration = (try? await asset.load(.duration).seconds) ?? 0
        let hasSound = !((try? await asset.loadTracks(withMediaType: .audio)) ?? []).isEmpty
        var text = "Saved \(url.path), \(Timecode.short(duration)) long."
        if model.transcripts, hasSound { text += " The transcript is being made on this Mac; call get_capture with this name in a minute to read it." }
        return .text(text)
    }

    // MARK: Captures

    private struct CaptureFile {
        var url: URL
        var date: Date
        var isVideo: Bool
    }

    private static func captureFiles() -> [CaptureFile] {
        guard let folder = CaptureFolder.url else { return [] }
        let scoped = folder.startAccessingSecurityScopedResource()
        defer { if scoped { folder.stopAccessingSecurityScopedResource() } }
        let urls = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.creationDateKey], options: .skipsHiddenFiles)) ?? []
        return urls.compactMap { url in
            let ext = url.pathExtension.lowercased()
            guard url.lastPathComponent.hasPrefix("Halo"), ["mp4", "jpg"].contains(ext) else { return nil }
            let date = (try? url.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast
            return CaptureFile(url: url, date: date, isVideo: ext == "mp4")
        }
        .sorted { $0.date > $1.date }
    }

    private static func listCaptures() async -> ToolResult {
        let files = captureFiles().prefix(30)
        guard !files.isEmpty else { return .text("No captures yet in \(CaptureFolder.displayName).") }
        var lines: [String] = []
        for file in files {
            var line = "\(file.url.lastPathComponent) | \(file.isVideo ? "recording" : "snapshot") | \(file.date.formatted(.iso8601))"
            if file.isVideo, let duration = try? await AVURLAsset(url: file.url).load(.duration).seconds {
                line += " | \(Timecode.short(duration))"
            }
            lines.append(line + " | \(file.url.path)")
        }
        return .text("Name | kind | date | length | path\n" + lines.joined(separator: "\n"))
    }

    /// Only files in the capture folder can be read, by name or full path.
    private static func getCapture(_ name: String?) async -> ToolResult {
        let files = captureFiles()
        let file: CaptureFile?
        if let name {
            file = files.first { $0.url.lastPathComponent == name || $0.url.path == name || $0.url.deletingPathExtension().lastPathComponent == name }
        } else {
            file = files.first
        }
        guard let file else { return .error(name == nil ? "No captures yet." : "No capture named \(name ?? "") in Halo's capture folder.") }

        if !file.isVideo {
            guard let source = CGImageSourceCreateWithURL(file.url as CFURL, nil),
                  let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return .error("Couldn't read the snapshot.") }
            var items: [ToolResult.Item] = [.text("Snapshot \(file.url.path), taken \(file.date.formatted(.iso8601)).")]
            if let data = jpeg(image.scaled(maxSide: Tuning.keyFrameMaxWidth) ?? image) {
                items.append(.image(base64: data, mimeType: "image/jpeg"))
            }
            return ToolResult(items)
        }

        let duration = (try? await AVURLAsset(url: file.url).load(.duration).seconds) ?? 0
        let vtt = file.url.deletingPathExtension().appendingPathExtension("vtt")
        let transcript = (try? String(contentsOf: vtt, encoding: .utf8)).map(Transcript.init(vtt:))
        let bundle = await AIExport.make(url: file.url, duration: duration, transcript: transcript)
        var text = bundle.text + "Path: \(file.url.path)\n"
        if transcript == nil, CaptureTray.shared.items.contains(where: { $0.url == file.url && $0.transcribing }) {
            text += "The transcript is still being made.\n"
        }
        var items: [ToolResult.Item] = [.text(text)]
        for frame in bundle.frames {
            if let data = jpeg(frame.image) { items.append(.image(base64: data, mimeType: "image/jpeg")) }
        }
        return ToolResult(items)
    }

    private static func jpeg(_ image: CGImage) -> String? {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.8] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return (data as Data).base64EncodedString()
    }
}

/// Settings › Agents activity list (F-24): every agent action, kept 7 days, in Application Support.
enum AgentLog {
    private static var url: URL {
        AgentServer.socketURL.deletingLastPathComponent().appendingPathComponent("agent-activity.json")
    }

    static func load() {
        let entries = (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode([AgentActivity].self, from: $0) } ?? []
        AppModel.shared.agentActivity = AgentActivity.pruned(entries, now: .now)
    }

    static func add(agent: String, action: String, outcome: String) {
        var entries = AgentActivity.pruned(AppModel.shared.agentActivity, now: .now)
        entries.insert(AgentActivity(date: .now, agent: agent, action: action, outcome: outcome), at: 0)
        AppModel.shared.agentActivity = entries
        save(entries)
    }

    static func clear() {
        AppModel.shared.agentActivity = []
        save([])
    }

    private static func save(_ entries: [AgentActivity]) {
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(entries) { try? data.write(to: url, options: .atomic) }
    }
}
