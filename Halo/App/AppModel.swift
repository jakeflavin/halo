import AVFoundation
import HaloKit
import Observation
import SwiftUI

/// Shared app state the windows and controls read. Settings live in UserDefaults under `Keys`.
@Observable final class AppModel {
    static let shared = AppModel()

    enum CameraState: Equatable {
        case off, starting, live, denied, noCamera
    }

    /// The two surfaces (DESIGN.md): the menu bar panel and the mirror window.
    enum Surface: Equatable {
        case panel, mirror
    }

    /// What grows out under the video (DESIGN.md: no floating windows).
    enum Drawer: Equatable {
        case zoom, ring, compare, meeting
        /// Screen recording choices (F-21).
        case record
        /// An agent asks to use the camera, mic or screen (F-24).
        case agent

        var height: CGFloat {
            switch self {
            case .record: 0
            case .agent: 92
            default: Tuning.drawerHeight
            }
        }
    }

    /// A recording in progress (F-20, F-21).
    struct Recording: Equatable {
        enum Kind: Equatable { case face, screen }
        var kind: Kind
        var started: Date
        var showsFace: Bool
    }

    enum ScreenTarget: String { case screen, window }

    /// The record choices' picker (F-20, F-21). Screen and window keep `screenTarget` in step.
    enum RecordKind { case face, screen, window }

    /// An agent's request waiting for Allow or Don't Allow (F-24).
    struct AgentRequest: Equatable {
        var id = UUID()
        var agent: String
        var action: String
        var offerTenMinutes: Bool
    }

    /// The event the before-meeting preview opened for (F-10).
    struct Meeting: Equatable {
        var title: String
        var start: Date
        var link: URL
    }

    enum Keys {
        static let mirrored = "mirrored"
        static let stayWarm = "stayWarm"
        static let shortcut = "previewShortcut"
        static let mirrorShortcut = "mirrorShortcut"
        static let panelWidth = "panelWidth"
        static let showInDock = "showInDock"
        static let didFirstRun = "didFirstRun"
        static let cameraID = "cameraID"
        static let mirrorShape = "mirrorShape"
        static let mirrorFloat = "mirrorFloat"
        static let mirrorFrames = "mirrorFrames"
        static let hideFromSharing = "hideFromSharing"
        static let ringWidth = "ringWidth"
        static let ringWarmth = "ringWarmth"
        static let ringKeepOn = "ringKeepOn"
        static let guidesOn = "guidesOn"
        static let guideThirds = "guideThirds"
        static let guideEyeLine = "guideEyeLine"
        static let guideCentre = "guideCentre"
        static let framingHints = "framingHints"
        static let lightCheck = "lightCheck"
        static let micCheck = "micCheck"
        static let micID = "micID"
        static let meetingPreview = "meetingPreview"
        static let meetingLead = "meetingLead"
        static let meetingCalendars = "meetingCalendars"
        static let snapshotMirrored = "snapshotMirrored"
        static let shutterSound = "shutterSound"
        static let sharpZoom = "sharpZoom"
        static let captureFolder = "captureFolder"
        static let captureFolderBookmark = "captureFolderBookmark"
        static let clipCountIn = "clipCountIn"
        static let clipHEVC = "clipHEVC"
        static let clipUnmirrored = "clipUnmirrored"
        static let transcripts = "transcripts"
        static let screenTarget = "screenTarget"
        static let recordFace = "recordFace"
        static let recordMic = "recordMic"
        static let recordSystemAudio = "recordSystemAudio"
        static let highlightClicks = "highlightClicks"
        static let agentsOn = "agentsOn"
    }

    private let defaults = UserDefaults.standard

    // MARK: Live state

    var cameraState: CameraState = .off
    /// The last small frame seen, blurred, shown while the camera starts (F-02). Memory only.
    var placeholder: CGImage?
    /// A short message shown on the video for a moment ("Mirror", "2.5×").
    var flash: String?
    /// Which surface is showing, if any.
    var surface: Surface?
    /// The shortcut reopens the mirror window rather than the panel after a pop out (F-04).
    var preferMirror = false
    var drawer: Drawer?
    var controlsVisible = true

    var zoom = ZoomState()
    /// Freeze (F-18): `freezing` shows "Paused" at once; `frozen` is the held full-resolution frame once it arrives.
    var freezing = false
    var frozen: CGImage?
    /// The snapshot to compare with (F-19), as the camera saw it (not mirrored). Set by Snapshot (F-13) or picked.
    var snapshot: CGImage?
    var compareMode: CompareMode = .off
    var compareOpacity: Double = Tuning.defaultCompareOpacity
    var ringOn = false

    // Meeting check (F-08, F-09, F-10, F-16)
    var framingHint: FramingHint?
    var lightHint: LightHint?
    var micHint: MicHint?
    /// Meter fill 0...1.
    var micLevel: Double = 0
    var micName: String?
    var micMeterVisible = true
    var meeting: Meeting?
    /// Seconds left on the snapshot timer, while it counts down.
    var countdown: Int?
    /// Bumped on each snapshot so the video can flash white.
    var shutterCount = 0
    var recording: Recording?
    /// The face bubble is up and waiting for Start (F-21).
    var bubbleReady = false
    /// Waiting for a click on the window to record (F-21).
    var pickingWindow = false
    var agentRequest: AgentRequest?
    /// Settings › Agents list, newest first.
    var agentActivity: [AgentActivity] = []

    /// The one hint to show, most useful first (F-08, F-09, F-16: one hint at a time).
    var hint: (text: String, ringLightButton: Bool)? {
        if let micHint, micCheck, micMeterVisible { return (micHint.text, false) }
        if let lightHint, lightCheck { return (lightHint.text, lightHint == .tooDark && !ringOn) }
        if let framingHint, guidesOn, framingHints { return (framingHint.text, false) }
        return nil
    }

    // MARK: Settings

    var mirrored: Bool { didSet { defaults.set(mirrored, forKey: Keys.mirrored) } }
    var stayWarm: TimeInterval { didSet { defaults.set(stayWarm, forKey: Keys.stayWarm) } }
    var shortcut: Shortcut { didSet { save(shortcut, Keys.shortcut) } }
    var mirrorShortcut: Shortcut? { didSet { save(mirrorShortcut, Keys.mirrorShortcut) } }
    var panelWidth: CGFloat { didSet { defaults.set(Double(panelWidth), forKey: Keys.panelWidth) } }
    var showInDock: Bool { didSet { defaults.set(showInDock, forKey: Keys.showInDock) } }
    var cameraID: String? { didSet { defaults.set(cameraID, forKey: Keys.cameraID) } }
    var mirrorShape: MirrorShape { didSet { defaults.set(mirrorShape.rawValue, forKey: Keys.mirrorShape) } }
    var mirrorFloat: Bool { didSet { defaults.set(mirrorFloat, forKey: Keys.mirrorFloat) } }
    var hideFromSharing: Bool { didSet { defaults.set(hideFromSharing, forKey: Keys.hideFromSharing) } }
    var ringWidth: RingWidth { didSet { defaults.set(ringWidth.rawValue, forKey: Keys.ringWidth) } }
    var ringWarmth: Double { didSet { defaults.set(ringWarmth, forKey: Keys.ringWarmth) } }
    var ringKeepOn: Bool { didSet { defaults.set(ringKeepOn, forKey: Keys.ringKeepOn) } }
    var guidesOn: Bool { didSet { defaults.set(guidesOn, forKey: Keys.guidesOn) } }
    var guideThirds: Bool { didSet { defaults.set(guideThirds, forKey: Keys.guideThirds) } }
    var guideEyeLine: Bool { didSet { defaults.set(guideEyeLine, forKey: Keys.guideEyeLine) } }
    var guideCentre: Bool { didSet { defaults.set(guideCentre, forKey: Keys.guideCentre) } }
    var framingHints: Bool { didSet { defaults.set(framingHints, forKey: Keys.framingHints) } }
    var lightCheck: Bool { didSet { defaults.set(lightCheck, forKey: Keys.lightCheck) } }
    var micCheck: Bool { didSet { defaults.set(micCheck, forKey: Keys.micCheck) } }
    var micID: String? { didSet { defaults.set(micID, forKey: Keys.micID) } }
    var meetingPreview: Bool { didSet { defaults.set(meetingPreview, forKey: Keys.meetingPreview) } }
    var meetingLead: Int { didSet { defaults.set(meetingLead, forKey: Keys.meetingLead) } }
    /// Calendar identifiers that count; empty means all.
    var meetingCalendars: [String] { didSet { defaults.set(meetingCalendars, forKey: Keys.meetingCalendars) } }
    /// Save stills mirrored, to match what you see (F-13).
    var snapshotMirrored: Bool { didSet { defaults.set(snapshotMirrored, forKey: Keys.snapshotMirrored) } }
    var shutterSound: Bool { didSet { defaults.set(shutterSound, forKey: Keys.shutterSound) } }
    /// Switch to the camera's largest format when zoomed (F-05, Settings › Camera).
    var sharpZoom: Bool { didSet { defaults.set(sharpZoom, forKey: Keys.sharpZoom) } }
    /// Capture (F-20 to F-22, Settings › Captures).
    var clipCountIn: Bool { didSet { defaults.set(clipCountIn, forKey: Keys.clipCountIn) } }
    var clipHEVC: Bool { didSet { defaults.set(clipHEVC, forKey: Keys.clipHEVC) } }
    var clipUnmirrored: Bool { didSet { defaults.set(clipUnmirrored, forKey: Keys.clipUnmirrored) } }
    var transcripts: Bool { didSet { defaults.set(transcripts, forKey: Keys.transcripts) } }
    var screenTarget: ScreenTarget { didSet { defaults.set(screenTarget.rawValue, forKey: Keys.screenTarget) } }
    var recordFace: Bool { didSet { defaults.set(recordFace, forKey: Keys.recordFace) } }
    /// Starts on Face Clip each launch; Screen and window follow `screenTarget`.
    var recordFaceChosen = true
    var recordKind: RecordKind {
        get { recordFaceChosen ? .face : (screenTarget == .window ? .window : .screen) }
        set {
            recordFaceChosen = newValue == .face
            if newValue == .screen { screenTarget = .screen }
            if newValue == .window { screenTarget = .window }
        }
    }
    var recordMic: Bool { didSet { defaults.set(recordMic, forKey: Keys.recordMic) } }
    var recordSystemAudio: Bool { didSet { defaults.set(recordSystemAudio, forKey: Keys.recordSystemAudio) } }
    var highlightClicks: Bool { didSet { defaults.set(highlightClicks, forKey: Keys.highlightClicks) } }
    /// The local MCP server (F-24). Off by default.
    var agentsOn: Bool {
        didSet {
            defaults.set(agentsOn, forKey: Keys.agentsOn)
            AgentServer.shared.setRunning(agentsOn)
        }
    }

    private init() {
        defaults.register(defaults: [
            Keys.mirrored: true,
            Keys.stayWarm: Tuning.defaultStayWarm,
            Keys.panelWidth: Double(Tuning.panelVideoSize.width),
            Keys.showInDock: false,
            Keys.mirrorShape: MirrorShape.rectangle.rawValue,
            Keys.mirrorFloat: true,
            Keys.hideFromSharing: true,
            Keys.ringWidth: RingWidth.medium.rawValue,
            Keys.ringWarmth: Tuning.defaultRingWarmth,
            Keys.ringKeepOn: false,
            Keys.guidesOn: false,
            Keys.guideThirds: true,
            Keys.guideEyeLine: true,
            Keys.guideCentre: true,
            Keys.framingHints: true,
            Keys.lightCheck: true,
            Keys.micCheck: false,
            Keys.meetingPreview: false,
            Keys.meetingLead: 1,
            Keys.snapshotMirrored: true,
            Keys.shutterSound: true,
            Keys.sharpZoom: true,
            Keys.clipCountIn: true,
            Keys.clipHEVC: false,
            Keys.clipUnmirrored: false,
            Keys.transcripts: true,
            Keys.screenTarget: ScreenTarget.screen.rawValue,
            Keys.recordFace: true,
            Keys.recordMic: true,
            Keys.recordSystemAudio: false,
            Keys.highlightClicks: false,
            Keys.agentsOn: false,
        ])
        mirrored = defaults.bool(forKey: Keys.mirrored)
        stayWarm = defaults.double(forKey: Keys.stayWarm)
        panelWidth = CGFloat(defaults.double(forKey: Keys.panelWidth))
        showInDock = defaults.bool(forKey: Keys.showInDock)
        cameraID = defaults.string(forKey: Keys.cameraID)
        mirrorShape = MirrorShape(rawValue: defaults.string(forKey: Keys.mirrorShape) ?? "") ?? .rectangle
        mirrorFloat = defaults.bool(forKey: Keys.mirrorFloat)
        hideFromSharing = defaults.bool(forKey: Keys.hideFromSharing)
        ringWidth = RingWidth(rawValue: defaults.string(forKey: Keys.ringWidth) ?? "") ?? .medium
        ringWarmth = defaults.double(forKey: Keys.ringWarmth)
        ringKeepOn = defaults.bool(forKey: Keys.ringKeepOn)
        guidesOn = defaults.bool(forKey: Keys.guidesOn)
        guideThirds = defaults.bool(forKey: Keys.guideThirds)
        guideEyeLine = defaults.bool(forKey: Keys.guideEyeLine)
        guideCentre = defaults.bool(forKey: Keys.guideCentre)
        framingHints = defaults.bool(forKey: Keys.framingHints)
        lightCheck = defaults.bool(forKey: Keys.lightCheck)
        micCheck = defaults.bool(forKey: Keys.micCheck)
        micID = defaults.string(forKey: Keys.micID)
        meetingPreview = defaults.bool(forKey: Keys.meetingPreview)
        meetingLead = defaults.integer(forKey: Keys.meetingLead)
        meetingCalendars = defaults.stringArray(forKey: Keys.meetingCalendars) ?? []
        snapshotMirrored = defaults.bool(forKey: Keys.snapshotMirrored)
        shutterSound = defaults.bool(forKey: Keys.shutterSound)
        sharpZoom = defaults.bool(forKey: Keys.sharpZoom)
        clipCountIn = defaults.bool(forKey: Keys.clipCountIn)
        clipHEVC = defaults.bool(forKey: Keys.clipHEVC)
        clipUnmirrored = defaults.bool(forKey: Keys.clipUnmirrored)
        transcripts = defaults.bool(forKey: Keys.transcripts)
        screenTarget = ScreenTarget(rawValue: defaults.string(forKey: Keys.screenTarget) ?? "") ?? .screen
        recordFace = defaults.bool(forKey: Keys.recordFace)
        recordMic = defaults.bool(forKey: Keys.recordMic)
        recordSystemAudio = defaults.bool(forKey: Keys.recordSystemAudio)
        highlightClicks = defaults.bool(forKey: Keys.highlightClicks)
        agentsOn = defaults.bool(forKey: Keys.agentsOn)
        shortcut = Self.load(Shortcut.self, Keys.shortcut, defaults) ?? .defaultPreview
        mirrorShortcut = Self.load(Shortcut.self, Keys.mirrorShortcut, defaults)
    }

    private func save<T: Encodable>(_ value: T?, _ key: String) {
        if let value, let data = try? JSONEncoder().encode(value) {
            defaults.set(data, forKey: key)
        } else {
            defaults.removeObject(forKey: key)
        }
    }

    private static func load<T: Decodable>(_ type: T.Type, _ key: String, _ defaults: UserDefaults) -> T? {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(type, from: $0) }
    }

    // MARK: Derived

    /// The panel's video size for its width, keeping the camera's 3:2 look.
    var panelVideoSize: CGSize {
        let width = min(max(panelWidth, Tuning.panelWidthRange.lowerBound), Tuning.panelWidthRange.upperBound)
        return CGSize(width: width.rounded(), height: (width * Tuning.panelVideoSize.height / Tuning.panelVideoSize.width).rounded())
    }

    var shortcutText: String { Self.text(for: shortcut) }

    static func text(for shortcut: Shortcut) -> String {
        shortcut.display(keyName: Shortcut.keyName(for: shortcut.keyCode, character: nil))
    }

    var isFrozen: Bool { freezing || frozen != nil }

    /// Height of the drawer open under the video on `surface`, or 0.
    func drawerHeight(on surface: Surface) -> CGFloat {
        guard let drawer, self.surface == surface else { return 0 }
        return drawer.height
    }

    // MARK: Messages and controls

    private var flashTask: Task<Void, Never>?
    private var hideTask: Task<Void, Never>?

    func showFlash(_ text: String, for seconds: Double = 1.2) {
        flash = text
        flashTask?.cancel()
        flashTask = Task {
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled else { return }
            flash = nil
        }
    }

    /// The pointer moved over the video: show the controls, then fade them after a moment (F-01).
    func pointerActivity() {
        if !controlsVisible { controlsVisible = true }
        scheduleHide(after: Tuning.controlsFadeDelay)
    }

    func pointerLeft() {
        scheduleHide(after: 0.4)
    }

    func showControlsNow() {
        controlsVisible = true
        scheduleHide(after: Tuning.controlsFadeDelay)
    }

    private func scheduleHide(after seconds: Double) {
        hideTask?.cancel()
        hideTask = Task {
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled, drawer == nil, recording == nil else { return }
            controlsVisible = false
        }
    }
}
