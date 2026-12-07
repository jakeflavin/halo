import AppIntents
import AVFoundation

// App Intents for Shortcuts and Spotlight (F-17). Each runs in the running menu bar app without bringing it forward.

struct ShowHaloIntent: AppIntent {
    static let title: LocalizedStringResource = "Show Halo"
    static let description = IntentDescription("Shows the camera preview under the menu bar icon.")
    static let openAppWhenRun = false

    @MainActor func perform() async throws -> some IntentResult {
        PreviewController.shared.open(AppModel.shared.preferMirror ? .mirror : .panel)
        return .result()
    }
}

struct HideHaloIntent: AppIntent {
    static let title: LocalizedStringResource = "Hide Halo"
    static let description = IntentDescription("Hides the camera preview or mirror window.")
    static let openAppWhenRun = false

    @MainActor func perform() async throws -> some IntentResult {
        PreviewController.shared.close()
        return .result()
    }
}

struct PopOutMirrorIntent: AppIntent {
    static let title: LocalizedStringResource = "Pop Out Mirror"
    static let description = IntentDescription("Shows the camera in its own floating mirror window.")
    static let openAppWhenRun = false

    @MainActor func perform() async throws -> some IntentResult {
        PreviewController.shared.popOut()
        return .result()
    }
}

struct TakeSnapshotIntent: AppIntent {
    static let title: LocalizedStringResource = "Take Snapshot"
    static let description = IntentDescription("Takes a still from the camera and saves it to the snapshot folder.")
    static let openAppWhenRun = false

    @MainActor func perform() async throws -> some IntentResult {
        let controller = PreviewController.shared
        if !controller.isOpen { controller.open(.panel, takeFocus: false) }
        // Give a cold camera time for its first frame.
        for _ in 0..<20 where AppModel.shared.cameraState != .live {
            try await Task.sleep(for: .milliseconds(100))
        }
        Snapshot.take()
        return .result()
    }
}

struct SetRingLightIntent: AppIntent {
    static let title: LocalizedStringResource = "Turn Ring Light On or Off"
    static let description = IntentDescription("Lights the edges of the screen to light your face.")
    static let openAppWhenRun = false

    @Parameter(title: "On", default: true) var on: Bool

    static var parameterSummary: some ParameterSummary {
        Summary("Turn ring light \(\.$on)")
    }

    @MainActor func perform() async throws -> some IntentResult {
        let controller = PreviewController.shared
        if on, !controller.isOpen { controller.open(.panel, takeFocus: false) }
        if AppModel.shared.ringOn != on { controller.toggleRingLight() }
        return .result()
    }
}

struct CameraEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Camera"
    static let defaultQuery = CameraQuery()
    let id: String
    let name: String

    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }
}

struct CameraQuery: EntityQuery {
    @MainActor func entities(for identifiers: [String]) async throws -> [CameraEntity] {
        try await suggestedEntities().filter { identifiers.contains($0.id) }
    }

    @MainActor func suggestedEntities() async throws -> [CameraEntity] {
        CameraEngine.availableCameras().map { CameraEntity(id: $0.uniqueID, name: $0.localizedName) }
    }
}

struct SwitchCameraIntent: AppIntent {
    static let title: LocalizedStringResource = "Switch Camera"
    static let description = IntentDescription("Uses another camera for the preview.")
    static let openAppWhenRun = false

    @Parameter(title: "Camera") var camera: CameraEntity

    @MainActor func perform() async throws -> some IntentResult {
        AppModel.shared.cameraID = camera.id
        CameraEngine.shared.switchCamera(to: camera.id)
        return .result()
    }
}

struct RecordFaceClipIntent: AppIntent {
    static let title: LocalizedStringResource = "Record Face Clip"
    static let description = IntentDescription("Starts a short video of you from the camera, with sound. Run Stop Recording to finish.")
    static let openAppWhenRun = false

    @MainActor func perform() async throws -> some IntentResult {
        let controller = PreviewController.shared
        if !controller.isOpen { controller.open(.panel, takeFocus: false) }
        for _ in 0..<20 where AppModel.shared.cameraState != .live {
            try await Task.sleep(for: .milliseconds(100))
        }
        if AppModel.shared.recording == nil { Recorder.toggleFaceClip() }
        return .result()
    }
}

struct RecordScreenIntent: AppIntent {
    static let title: LocalizedStringResource = "Record Screen"
    static let description = IntentDescription("Records your screen, with your face in a circle if you choose. Run Stop Recording to finish.")
    static let openAppWhenRun = false

    @Parameter(title: "Show my face", default: true) var showFace: Bool
    @Parameter(title: "Microphone", default: true) var microphone: Bool

    @MainActor func perform() async throws -> some IntentResult {
        let model = AppModel.shared
        model.screenTarget = .screen
        model.recordFace = showFace
        model.recordMic = microphone
        Recorder.startScreen()
        return .result()
    }
}

struct StopRecordingIntent: AppIntent {
    static let title: LocalizedStringResource = "Stop Recording"
    static let description = IntentDescription("Stops the Halo recording that is running and shows it.")
    static let openAppWhenRun = false

    @MainActor func perform() async throws -> some IntentResult {
        Recorder.stop()
        return .result()
    }
}

struct HaloShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: ShowHaloIntent(), phrases: ["Show \(.applicationName)", "Open \(.applicationName)"], shortTitle: "Show Halo", systemImageName: "circle")
        AppShortcut(intent: PopOutMirrorIntent(), phrases: ["Pop out the \(.applicationName) mirror"], shortTitle: "Pop Out Mirror", systemImageName: "pip.exit")
        AppShortcut(intent: TakeSnapshotIntent(), phrases: ["Take a \(.applicationName) snapshot"], shortTitle: "Take Snapshot", systemImageName: "camera")
        AppShortcut(intent: RecordScreenIntent(), phrases: ["Record my screen with \(.applicationName)"], shortTitle: "Record Screen", systemImageName: "record.circle")
        AppShortcut(intent: StopRecordingIntent(), phrases: ["Stop the \(.applicationName) recording"], shortTitle: "Stop Recording", systemImageName: "stop.circle")
        AppShortcut(intent: SetRingLightIntent(), phrases: ["Turn on the \(.applicationName) ring light"], shortTitle: "Ring Light", systemImageName: "circle.circle")
    }
}
