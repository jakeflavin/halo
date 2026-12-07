import AppKit
import AVFoundation
import HaloKit
import ServiceManagement
import EventKit
import SwiftUI

/// Settings: the one normal window (DESIGN.md), opened from the menu, sections by feature (F-14). A standard Mac
/// settings window: toolbar tabs with icons, the window titled after the section, each section its own height.
enum SettingsWindow {
    private static var window: NSWindow?
    private static var tabs: NSTabViewController?

    enum Section: Int, CaseIterable {
        case general, camera, mirror, meeting, captures, agents

        var title: String {
            switch self {
            case .general: "General"
            case .camera: "Camera"
            case .mirror: "Mirror Window"
            case .meeting: "Meeting Check"
            case .captures: "Captures"
            case .agents: "Agents"
            }
        }

        var symbol: String {
            switch self {
            case .general: "gearshape"
            case .camera: "camera"
            case .mirror: "pip"
            case .meeting: "person.crop.square"
            case .captures: "photo.on.rectangle"
            case .agents: "terminal"
            }
        }

        @MainActor var view: AnyView {
            switch self {
            case .general: AnyView(GeneralSettings())
            case .camera: AnyView(CameraSettings())
            case .mirror: AnyView(MirrorSettings())
            case .meeting: AnyView(MeetingSettings())
            case .captures: AnyView(CaptureSettings())
            case .agents: AnyView(AgentSettings())
            }
        }
    }

    static func show(_ section: Section? = nil) {
        if window == nil {
            let controller = NSTabViewController()
            controller.tabStyle = .toolbar
            controller.transitionOptions = [.allowUserInteraction]
            for section in Section.allCases {
                let pane = NSHostingController(rootView: SettingsPane(content: section.view))
                pane.sizingOptions = [.preferredContentSize]
                pane.title = section.title
                let item = NSTabViewItem(viewController: pane)
                item.label = section.title
                item.image = NSImage(systemSymbolName: section.symbol, accessibilityDescription: section.title)
                controller.addTabViewItem(item)
            }
            let newWindow = NSWindow(contentViewController: controller)
            newWindow.styleMask = [.titled, .closable]
            newWindow.toolbarStyle = .preference
            newWindow.isReleasedWhenClosed = false
            newWindow.sharingType = .none
            newWindow.title = (section ?? .general).title
            tabs = controller
            window = newWindow
        }
        if let section { tabs?.selectedTabViewItemIndex = section.rawValue }
        if window?.isVisible != true { window?.center() }
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
    }
}

/// One section of Settings at the standard width, as tall as its content.
private struct SettingsPane: View {
    let content: AnyView

    var body: some View {
        content
            .scrollDisabled(true)
            .frame(width: Tuning.settingsWidth)
            .fixedSize(horizontal: false, vertical: true)
    }
}

struct GeneralSettings: View {
    @Bindable private var model = AppModel.shared
    @State private var openAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?

    var body: some View {
        Form {
            Section {
                Toggle("Open at login", isOn: $openAtLogin)
                    .onChange(of: openAtLogin) { _, on in setOpenAtLogin(on) }
                if let loginError {
                    Text(loginError).font(.caption).foregroundStyle(.secondary)
                }
                Toggle("Show in Dock", isOn: $model.showInDock)
                    .onChange(of: model.showInDock) { _, on in
                        NSApp.setActivationPolicy(on ? .regular : .accessory)
                        NSApp.activate()
                    }
            }
            if Updater.shared.isAvailable {
                Section {
                    Toggle("Check for updates automatically", isOn: Binding(
                        get: { Updater.shared.checksAutomatically },
                        set: { Updater.shared.checksAutomatically = $0 }
                    ))
                    Button("Check Now") { Updater.shared.checkNow() }
                }
            }
            Section {
                LabeledContent("Show preview") {
                    ShortcutRecorder(current: model.shortcut) { Shortcuts.setPreview($0) }
                }
                LabeledContent("Show mirror window") {
                    ShortcutRecorder(current: model.mirrorShortcut, onChange: { Shortcuts.setMirror($0) }, onClear: { _ = Shortcuts.setMirror(nil) })
                }
            } footer: {
                Text("Work from any app. After you pop out the mirror, the first shortcut shows and hides the mirror window.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    private func setOpenAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            loginError = nil
        } catch {
            loginError = "macOS didn't allow this. Move Halo to Applications and try again."
            openAtLogin = SMAppService.mainApp.status == .enabled
        }
    }
}

struct CameraSettings: View {
    @Bindable private var model = AppModel.shared
    @State private var cameras: [AVCaptureDevice] = CameraEngine.availableCameras()

    var body: some View {
        Form {
            Section {
                Picker("Camera", selection: Binding(
                    get: { model.cameraID ?? CameraEngine.preferredCamera(uniqueID: nil)?.uniqueID ?? "" },
                    set: { id in
                        model.cameraID = id
                        CameraEngine.shared.switchCamera(to: id)
                    }
                )) {
                    if cameras.isEmpty { Text("No camera").tag("") }
                    ForEach(cameras, id: \.uniqueID) { camera in
                        Text(camera.localizedName).tag(camera.uniqueID)
                    }
                }
                Picker("Keep camera ready", selection: $model.stayWarm) {
                    ForEach(Tuning.stayWarmChoices, id: \.self) { seconds in
                        Text(seconds == 0 ? "Off" : seconds < 60 ? "\(Int(seconds)) seconds" : "\(Int(seconds / 60)) minutes").tag(seconds)
                    }
                }
                Toggle("Sharp close-ups", isOn: $model.sharpZoom)
                    .help("When you zoom past 1.5×, the camera switches to its largest picture size.")
            } footer: {
                Text("After you close the preview, the camera stays on this long so it opens again at once. The camera light stays on while it does.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .onAppear { cameras = CameraEngine.availableCameras() }
    }
}

struct MirrorSettings: View {
    @Bindable private var model = AppModel.shared

    var body: some View {
        Form {
            Section {
                Picker("Shape", selection: Binding(get: { model.mirrorShape }, set: { PreviewController.shared.setMirrorShape($0) })) {
                    Text("Rectangle").tag(MirrorShape.rectangle)
                    Text("Circle").tag(MirrorShape.circle)
                }
                .pickerStyle(.segmented)
                Toggle("Float on top", isOn: Binding(get: { model.mirrorFloat }, set: { PreviewController.shared.setMirrorFloat($0) }))
            }
            Section {
                Toggle("Hide Halo from screen sharing", isOn: Binding(get: { model.hideFromSharing }, set: { PreviewController.shared.setHideFromSharing($0) }))
            } footer: {
                Text("The preview, the mirror window and the ring light stay out of screen shares and recordings. macOS decides whether other apps honour this, so check with a test share after a macOS update.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}

struct MeetingSettings: View {
    @Bindable private var model = AppModel.shared
    @State private var calendars: [EKCalendar] = CalendarWatcher.shared.calendars
    @State private var calendarDenied = false
    @State private var micDenied = false

    var body: some View {
        Form {
            Section("Guides") {
                Toggle("Thirds grid", isOn: $model.guideThirds)
                Toggle("Eye line", isOn: $model.guideEyeLine)
                Toggle("Centre line", isOn: $model.guideCentre)
                Toggle("Framing hints", isOn: Binding(get: { model.framingHints }, set: {
                    model.framingHints = $0
                    Checks.shared.configure()
                }))
            }
            Section {
                Toggle("Light check", isOn: Binding(get: { model.lightCheck }, set: {
                    model.lightCheck = $0
                    Checks.shared.configure()
                }))
            } footer: {
                Text("Looks at a small, low-resolution copy of the picture a few times a second. Nothing is saved.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section {
                Toggle("Mic check", isOn: Binding(get: { model.micCheck }, set: setMicCheck))
                if micDenied {
                    deniedRow("Halo can't use the microphone.", pane: "Privacy_Microphone")
                }
            } footer: {
                Text("Shows a level meter and warns when the mic is muted or hears nothing. Sound is measured, never recorded.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section {
                Toggle("Open the preview before meetings", isOn: Binding(get: { model.meetingPreview }, set: setMeetingPreview))
                if calendarDenied {
                    deniedRow("Halo can't read your calendar.", pane: "Privacy_Calendars")
                }
                Picker("When", selection: $model.meetingLead) {
                    ForEach(MeetingLink.leadChoices, id: \.self) { Text($0 == 1 ? "1 minute before" : "\($0) minutes before").tag($0) }
                }
                .disabled(!model.meetingPreview)
                if model.meetingPreview, !calendars.isEmpty {
                    ForEach(calendars, id: \.calendarIdentifier) { calendar in
                        Toggle(calendar.title, isOn: Binding(
                            get: { model.meetingCalendars.isEmpty || model.meetingCalendars.contains(calendar.calendarIdentifier) },
                            set: { on in toggleCalendar(calendar.calendarIdentifier, on: on) }
                        ))
                    }
                }
            } footer: {
                Text("For events you accepted that have a Zoom, Meet, Teams, Webex or FaceTime link. Halo never changes your calendar.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    private func deniedRow(_ text: String, pane: String) -> some View {
        HStack {
            Text(text).foregroundStyle(.secondary)
            Spacer()
            Button("Open System Settings") {
                if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)") { NSWorkspace.shared.open(url) }
            }
        }
    }

    private func setMicCheck(_ on: Bool) {
        guard on else {
            model.micCheck = false
            MicCheck.shared.configure()
            return
        }
        AVCaptureDevice.requestAccess(for: .audio) { granted in
            Task { @MainActor in
                micDenied = !granted
                AppModel.shared.micCheck = granted
                MicCheck.shared.configure()
            }
        }
    }

    private func setMeetingPreview(_ on: Bool) {
        guard on else {
            model.meetingPreview = false
            CalendarWatcher.shared.configure()
            return
        }
        Task {
            let granted = await CalendarWatcher.shared.requestAccess()
            calendarDenied = !granted
            model.meetingPreview = granted
            calendars = CalendarWatcher.shared.calendars
            CalendarWatcher.shared.configure()
        }
    }

    private func toggleCalendar(_ id: String, on: Bool) {
        var chosen = Set(model.meetingCalendars.isEmpty ? calendars.map(\.calendarIdentifier) : model.meetingCalendars)
        if on { chosen.insert(id) } else { chosen.remove(id) }
        model.meetingCalendars = chosen.count == calendars.count ? [] : Array(chosen)
    }
}

struct CaptureSettings: View {
    @Bindable private var model = AppModel.shared
    @State private var choice = CaptureFolder.choice
    @State private var folderName = CaptureFolder.displayName

    var body: some View {
        Form {
            Section {
                LabeledContent("Save to") {
                    HStack(spacing: 8) {
                        Picker("Save to", selection: Binding<CaptureFolder.Choice?>(get: { choice }, set: pick)) {
                            ForEach([CaptureFolder.Choice.pictures, .downloads, .desktop], id: \.self) { Text($0.title).tag(Optional($0)) }
                            if choice == .other { Text(folderName).tag(Optional(CaptureFolder.Choice.other)) }
                            Divider()
                            Text("Choose Folder…").tag(CaptureFolder.Choice?.none)
                        }
                        .labelsHidden()
                        .fixedSize()
                        Button {
                            if let url = CaptureFolder.ready() { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                        } label: {
                            Image(systemName: "folder")
                        }
                        .buttonStyle(.borderless)
                        .help("Show in Finder")
                        .accessibilityLabel("Show in Finder")
                    }
                }
            } footer: {
                Text("Snapshots and recordings go to Pictures › Halo unless you choose another folder.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Snapshots") {
                Toggle("Save mirrored, as you see yourself", isOn: $model.snapshotMirrored)
                Toggle("Shutter sound", isOn: $model.shutterSound)
            }
            Section {
                Toggle("Count 3-2-1 before a face clip", isOn: $model.clipCountIn)
                Toggle("Save face clips unmirrored, as others see you", isOn: $model.clipUnmirrored)
                Picker("Video format", selection: $model.clipHEVC) {
                    Text("H.264 (plays anywhere)").tag(false)
                    Text("HEVC (smaller files)").tag(true)
                }
                Toggle("Make a transcript after recording", isOn: $model.transcripts)
            } header: {
                Text("Recordings")
            } footer: {
                Text("Transcripts are made on this Mac and saved next to the recording as .txt and .vtt.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    private func pick(_ newChoice: CaptureFolder.Choice?) {
        guard let newChoice, newChoice != .other else {
            _ = CaptureFolder.chooseOther()
            refresh()
            return
        }
        CaptureFolder.choice = newChoice
        refresh()
    }

    private func refresh() {
        choice = CaptureFolder.choice
        folderName = CaptureFolder.displayName
    }
}

/// Settings › Agents (F-24): the switch, how to add Halo to an agent, and what agents did.
struct AgentSettings: View {
    @Bindable private var model = AppModel.shared
    @State private var copied: String?

    private var helperPath: String {
        Bundle.main.bundleURL.appendingPathComponent("Contents/MacOS/halo-mcp").path
    }

    private var claudeCode: String { "claude mcp add halo -- \"\(helperPath)\"" }

    private var desktopJSON: String {
        """
        "halo": {
          "command": "\(helperPath)"
        }
        """
    }

    var body: some View {
        Form {
            Section {
                Toggle("Let AI agents use Halo", isOn: $model.agentsOn)
            } footer: {
                Text("Agents on this Mac can list and read your captures. Halo asks you every time an agent wants to turn on the camera, the mic or screen recording.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Add Halo to an agent") {
                snippet("Claude Code", claudeCode)
                snippet("Claude desktop app (mcpServers)", desktopJSON)
            }
            .disabled(!model.agentsOn)
            Section {
                if model.agentActivity.isEmpty {
                    Text("Nothing yet.").foregroundStyle(.secondary)
                } else {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 10) {
                            ForEach(model.agentActivity.prefix(50)) { entry in
                                HStack(alignment: .firstTextBaseline) {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("\(entry.agent): \(entry.action)")
                                        Text(entry.outcome).font(.caption).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Text(entry.date, format: .relative(presentation: .named))
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                    .scrollDisabled(false)
                    .frame(height: min(CGFloat(model.agentActivity.count) * 44, 220))
                }
            } header: {
                HStack {
                    Text("Activity")
                    Spacer()
                    Button("Clear") { AgentLog.clear() }
                        .controlSize(.small)
                        .disabled(model.agentActivity.isEmpty)
                }
            } footer: {
                Text("Kept for 7 days.").font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    private func snippet(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title)
                Spacer()
                Button(copied == title ? "Copied" : "Copy") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(text, forType: .string)
                    copied = title
                }
            }
            ScrollView(.horizontal) {
                Text(text)
                    .font(.system(.caption, design: .monospaced))
                    .textSelection(.enabled)
                    .fixedSize()
                    .padding(8)
            }
            .scrollIndicators(.never)
            .scrollDisabled(false)
            .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 6))
        }
    }
}
