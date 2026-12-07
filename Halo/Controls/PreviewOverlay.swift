import AppKit
import HaloKit
import SwiftUI

/// Everything drawn over the video on either surface: the glass control strip, the short flash message, the
/// "Paused" capsule, the camera-denied and no-camera states, and the drawer that grows out under the video
/// (F-01, F-05, F-06, F-14, F-18, F-19; DESIGN.md: no floating windows).
struct PreviewOverlay: View {
    let surface: AppModel.Surface
    let regions: OverlayRegions
    private let model = AppModel.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var drawerOpen: Bool { model.drawer != nil && model.surface == surface }
    private var isCircle: Bool { surface == .mirror && model.mirrorShape == .circle }
    @State private var circleDiameter: CGFloat = 0
    /// The drawer continues the video's shape: square top, rounded bottom, no gap.
    private var drawerShape: some Shape {
        UnevenRoundedRectangle(
            topLeadingRadius: isCircle ? 14 : 0,
            bottomLeadingRadius: isCircle ? 14 : PreviewHostView.cornerRadius,
            bottomTrailingRadius: isCircle ? 14 : PreviewHostView.cornerRadius,
            topTrailingRadius: isCircle ? 14 : 0,
            style: .continuous
        )
    }

    var body: some View {
        VStack(spacing: 0) {
            video
            if drawerOpen, let drawer = model.drawer, drawer.height > 0 {
                DrawerView(drawer: drawer)
                    .frame(height: drawer.height)
                    .background(drawerShape.fill(.regularMaterial))
                    .overlayRegion("drawer", regions)
                    .transition(.opacity)
            }
        }
        .coordinateSpace(.named("overlay"))
        .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: model.flash)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.25), value: model.controlsVisible)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: model.isFrozen)
    }

    @ViewBuilder private var video: some View {
        ZStack {
            switch model.cameraState {
            case .denied:
                CameraMessage(
                    title: "Halo can't see your camera.",
                    detail: "Turn on camera access for Halo in System Settings.",
                    button: "Open System Settings",
                    action: openCameraPrivacy
                )
                .overlayRegion("message", regions)
            case .noCamera:
                CameraMessage(title: "No camera found.", detail: "Connect a camera to see yourself.", button: nil, action: {})
            default:
                liveControls
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var bubbleRecording: Bool {
        surface == .mirror && (model.bubbleReady || model.recording?.kind == .screen)
    }

    @ViewBuilder private var liveControls: some View {
                if model.guidesOn { Guides(circle: isCircle).allowsHitTesting(false) }
                VStack(spacing: 6) {
                    HStack(spacing: 6) {
                        if let recording = model.recording, !bubbleRecording { RecordingBadge(recording: recording) }
                        if let countdown = model.countdown { Capsule(text: "\(countdown)") }
                        if model.isFrozen { Capsule(text: "Paused") }
                        if let flash = model.flash { Capsule(text: flash) }
                    }
                    .padding(.top, isCircle ? 22 : 0)
                    if model.flash == nil, let hint = model.hint {
                        HintCapsule(text: hint.text, ringLightButton: hint.ringLightButton)
                            .overlayRegion("hint", regions)
                    }
                    Spacer(minLength: 0)
                    if bubbleRecording {
                        BubbleStrip()
                            .overlayRegion("bubblestrip", regions)
                    } else if model.controlsVisible || drawerOpen || model.recording != nil {
                        if model.micCheck, model.micMeterVisible, let name = model.micName, !isCircle {
                            Text(name)
                                .font(.caption)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 2)
                                .glassEffect(.regular, in: .capsule)
                                .transition(.opacity)
                        }
                        Group {
                            if model.drawer == .record && model.surface == surface {
                                RecordBar()
                                    .overlayRegion("recordbar", regions)
                                    .transition(.opacity)
                            } else {
                                ControlStrip(surface: surface, compact: isCircle)
                                    .overlayRegion("strip", regions)
                                    .transition(.opacity)
                            }
                        }
                        .modifier(FitInCircle(diameter: isCircle ? circleDiameter : nil))
                    }
                }
                .padding(isCircle ? 14 : 10)
                .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { circleDiameter = $0 + 28 }
                if model.micCheck, model.micMeterVisible, model.cameraState == .live {
                    MicMeter(level: model.micLevel).allowsHitTesting(false)
                }
    }

    private func openCameraPrivacy() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Camera") {
            NSWorkspace.shared.open(url)
        }
        PreviewController.shared.close()
    }
}

/// In the circle mirror, keeps the strip or record bar inside the circle: shrinks it to fit the circle's width and
/// lifts it until its bottom corners are inside the edge (icons were cut off by the circle).
private struct FitInCircle: ViewModifier {
    let diameter: CGFloat?
    @State private var size: CGSize = .zero

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGSize.self, of: { $0.size }) { size = $0 }
            .scaleEffect(scale, anchor: .bottom)
            .padding(.bottom, lift)
    }

    private var scale: CGFloat {
        guard let diameter, size.width > 0 else { return 1 }
        return min(1, diameter * 0.82 / size.width)
    }

    /// Extra space under the bar, beyond the 14 pt the circle already keeps.
    private var lift: CGFloat {
        guard let diameter, size.width > 0 else { return 0 }
        let radius = diameter / 2
        let halfWidth = size.width * scale / 2 + 6
        let fromCentre = (radius * radius - halfWidth * halfWidth).squareRoot()
        return max(0, radius - fromCentre - 14)
    }
}

/// A hint, one at a time (F-08, F-09, F-16). "Too dark" offers the ring light.
private struct HintCapsule: View {
    let text: String
    let ringLightButton: Bool

    var body: some View {
        HStack(spacing: 8) {
            Text(text)
                .font(.callout.weight(.medium))
                .multilineTextAlignment(.center)
            if ringLightButton {
                Button("Ring Light") { PreviewController.shared.toggleRingLight() }
                    .buttonStyle(.glass)
                    .controlSize(.small)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .glassEffect(.regular, in: .capsule)
        .transition(.opacity)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isStaticText)
    }
}

/// Thin framing lines (F-08): thirds, an eye line one third from the top, and a centre line.
private struct Guides: View {
    let circle: Bool
    private let model = AppModel.shared

    var body: some View {
        Canvas { context, size in
            var thin = Path()
            if model.guideThirds {
                for i in 1...2 {
                    let x = size.width * CGFloat(i) / 3
                    let y = size.height * CGFloat(i) / 3
                    thin.move(to: CGPoint(x: x, y: 0)); thin.addLine(to: CGPoint(x: x, y: size.height))
                    thin.move(to: CGPoint(x: 0, y: y)); thin.addLine(to: CGPoint(x: size.width, y: y))
                }
            }
            if model.guideCentre {
                thin.move(to: CGPoint(x: size.width / 2, y: 0)); thin.addLine(to: CGPoint(x: size.width / 2, y: size.height))
            }
            context.stroke(thin, with: .color(.white.opacity(0.45)), lineWidth: 0.75)
            if model.guideEyeLine {
                var eye = Path()
                let y = size.height / 3
                eye.move(to: CGPoint(x: size.width * 0.2, y: y)); eye.addLine(to: CGPoint(x: size.width * 0.8, y: y))
                context.stroke(eye, with: .color(Color(nsColor: PreviewHostView.warmLight).opacity(0.85)), style: StrokeStyle(lineWidth: 1.2, dash: [5, 4]))
            }
        }
        .accessibilityHidden(true)
    }
}

/// A thin level meter along the bottom edge of the video (F-16).
private struct MicMeter: View {
    let level: Double

    var body: some View {
        VStack {
            Spacer()
            GeometryReader { geo in
                Rectangle()
                    .fill(Color(nsColor: PreviewHostView.warmLight))
                    .frame(width: geo.size.width * level)
                    .animation(.linear(duration: 0.07), value: level)
            }
            .frame(height: 3)
        }
        .accessibilityHidden(true)
    }
}

private struct Capsule: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.callout.weight(.medium))
            .monospacedDigit()
            .padding(.horizontal, 12)
            .padding(.vertical, 5)
            .glassEffect(.regular, in: .capsule)
            .transition(.opacity)
    }
}

/// A short line on the dark video area, never a blank frame.
private struct CameraMessage: View {
    let title: String
    let detail: String
    let button: String?
    let action: () -> Void

    var body: some View {
        VStack(spacing: 6) {
            Text(title).font(.headline)
            Text(detail).font(.callout).foregroundStyle(.secondary)
            if let button {
                Button(button, action: action)
                    .buttonStyle(.glass)
                    .padding(.top, 6)
            }
        }
        .multilineTextAlignment(.center)
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
        .padding(20)
    }
}

/// The glass strip on the video. Snapshot, guides and light check join it in later milestones.
struct ControlStrip: View {
    let surface: AppModel.Surface
    var compact = false
    private let model = AppModel.shared

    var body: some View {
        HStack(spacing: 0) {
            StripButton(symbol: "plus.magnifyingglass", label: "Zoom", isOn: model.drawer == .zoom || model.zoom.isZoomed) {
                PreviewController.shared.toggleDrawer(.zoom)
            }
            StripButton(symbol: "squareshape.split.3x3", label: model.guidesOn ? "Hide guides (G)" : "Show guides (G)", isOn: model.guidesOn) {
                PreviewController.shared.toggleGuides()
            }
            StripButton(
                symbol: "arrow.left.and.right.righttriangle.left.righttriangle.right",
                label: model.mirrored ? "Show as others see you (F)" : "Show as a mirror (F)",
                isOn: !model.mirrored
            ) {
                PreviewController.shared.setMirrored(!model.mirrored)
            }
            StripButton(symbol: model.ringOn ? "circle.circle.fill" : "circle.circle", label: model.ringOn ? "Turn off ring light (⌘L)" : "Ring light (⌘L)", isOn: model.ringOn) {
                PreviewController.shared.toggleRingLight()
            }
            if model.ringOn {
                StripButton(symbol: "chevron.down", label: "Ring light width and warmth", isOn: model.drawer == .ring, small: true) {
                    PreviewController.shared.toggleDrawer(.ring)
                }
            }
            if !compact {
                StripButton(symbol: model.isFrozen ? "play.fill" : "pause.fill", label: model.isFrozen ? "Let go (Space)" : "Hold the picture (Space)", isOn: model.isFrozen) {
                    PreviewController.shared.toggleFreeze()
                }
            }
            SnapshotButton()
            RecordButton()
            if model.lightCheck, !compact {
                LightDot()
            }
            if model.micCheck, !compact {
                StripButton(symbol: model.micHint == nil ? "mic" : "mic.slash", label: model.micMeterVisible ? "Hide mic level" : "Show mic level", isOn: model.micMeterVisible) {
                    PreviewController.shared.toggleMicMeter()
                }
            }
            if model.snapshot != nil {
                StripButton(symbol: "square.split.2x1", label: "\(model.compareMode.next.title) (C)", isOn: model.compareMode != .off) {
                    PreviewController.shared.cycleCompare()
                }
            }
            Divider().frame(height: 16).padding(.horizontal, 3)
            if surface == .panel {
                StripButton(symbol: "pip.exit", label: "Pop out mirror") {
                    PreviewController.shared.popOut()
                }
            } else {
                if !compact {
                    StripButton(symbol: "menubar.arrow.up.rectangle", label: "Back to menu bar") {
                        PreviewController.shared.backToMenuBar()
                    }
                }
                StripButton(symbol: "xmark", label: "Close mirror") {
                    PreviewController.shared.closeMirror()
                }
            }
        }
        .padding(3)
        .glassEffect(.regular.interactive(), in: .capsule)
    }
}

/// Snapshot, or a 3 s timer with Option held (F-13).
private struct SnapshotButton: View {
    var body: some View {
        StripButton(symbol: "camera", label: "Snapshot (⌘S). Option-click for a 3 second timer.") {
            Snapshot.take(withTimer: NSEvent.modifierFlags.contains(.option))
        }
    }
}

/// Record: opens the record choices (face clip, screen, one window), or stops the recording (F-20, F-21).
private struct RecordButton: View {
    private let model = AppModel.shared

    var body: some View {
        let recording = model.recording != nil
        StripButton(
            symbol: recording ? "stop.circle.fill" : "record.circle",
            label: recording ? "Stop recording (⌘R)" : "Record your face or your screen",
            isOn: recording
        ) {
            if recording { Recorder.stop() } else { PreviewController.shared.toggleDrawer(.record) }
        }
        .contextMenu {
            Button("Record Face Clip") { Recorder.toggleFaceClip() }
            Button("Record Screen…") { Recorder.showScreenChoices() }
        }
    }
}

/// A red dot and the time while recording.
private struct RecordingBadge: View {
    let recording: AppModel.Recording

    var body: some View {
        TimelineView(.periodic(from: recording.started, by: 1)) { context in
            HStack(spacing: 6) {
                Circle().fill(.red).frame(width: 8, height: 8)
                Text(Timecode.short(context.date.timeIntervalSince(recording.started)))
                    .font(.callout.weight(.medium))
                    .monospacedDigit()
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .glassEffect(.regular, in: .capsule)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Recording")
    }
}

/// On the face bubble during a screen recording: only the time and Stop, so the recording stays clean (F-21).
private struct BubbleStrip: View {
    private let model = AppModel.shared

    var body: some View {
        HStack(spacing: 4) {
            if let recording = model.recording {
                TimelineView(.periodic(from: recording.started, by: 1)) { context in
                    HStack(spacing: 4) {
                        Circle().fill(.red).frame(width: 7, height: 7)
                        Text(Timecode.short(context.date.timeIntervalSince(recording.started)))
                            .font(.caption.weight(.medium))
                            .monospacedDigit()
                    }
                    .padding(.leading, 8)
                }
                StripButton(symbol: "stop.fill", label: "Stop recording", small: false) { Recorder.stop() }
            } else {
                StripButton(symbol: "xmark", label: "Cancel recording") { Recorder.cancelScreen() }
            }
        }
        .padding(2)
        .glassEffect(.regular.interactive(), in: .capsule)
    }
}

/// Green when the light is fine, amber while a light hint shows. Click to see the hint again (F-09).
private struct LightDot: View {
    private let model = AppModel.shared

    var body: some View {
        let fine = model.lightHint == nil
        Button { PreviewController.shared.showLightHint() } label: {
            Circle()
                .fill(fine ? Color.green : Color.orange)
                .frame(width: 8, height: 8)
                .frame(width: 26, height: 28)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(fine ? "Light looks good" : "Light: \(model.lightHint?.text ?? "")")
        .accessibilityLabel(fine ? "Light looks good" : "Light problem")
        .accessibilityValue(model.lightHint?.text ?? "")
    }
}

struct StripButton: View {
    let symbol: String
    let label: String
    var isOn = false
    var isEnabled = true
    var disabledReason: String?
    var small = false
    /// Narrower hit area, for the record bar on a small preview.
    var narrow = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: small ? 10 : 14, weight: .medium))
                .frame(width: small ? 18 : narrow ? 25 : 30, height: 28)
                .contentShape(Rectangle())
                .foregroundStyle(isOn ? Color(nsColor: PreviewHostView.warmLight) : Color.primary)
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .help(label)
        .accessibilityLabel(label)
        .accessibilityHint(isEnabled ? "" : (disabledReason ?? ""))
    }
}

/// The drawer: the preview grows taller to hold ring light width and warmth, zoom, compare, record choices, the
/// meeting card or an agent's request. Drawn on the preview's own background, joined to the video.
private struct DrawerView: View {
    let drawer: AppModel.Drawer
    @Bindable private var model = AppModel.shared

    var body: some View {
        HStack(spacing: 10) {
            switch drawer {
            case .zoom:
                Image(systemName: "minus.magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
                Slider(value: Binding(get: { Double(model.zoom.scale) }, set: { PreviewController.shared.setZoomScale(CGFloat($0)) }),
                       in: Double(Tuning.zoomRange.lowerBound)...Double(Tuning.zoomRange.upperBound))
                    .accessibilityLabel("Zoom")
                    .accessibilityValue(model.zoom.label)
                Text(model.zoom.label).monospacedDigit().frame(width: 36, alignment: .trailing)
            case .ring:
                Picker("Width", selection: Binding(get: { model.ringWidth }, set: {
                    model.ringWidth = $0
                    PreviewController.shared.ringSettingsChanged()
                })) {
                    ForEach(RingWidth.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .pickerStyle(.menu)
                .labelsHidden()
                .fixedSize()
                .accessibilityLabel("Ring light width")
                Image(systemName: "snowflake").foregroundStyle(.secondary).font(.caption).accessibilityHidden(true)
                Slider(value: Binding(get: { model.ringWarmth }, set: {
                    model.ringWarmth = $0
                    PreviewController.shared.ringSettingsChanged()
                }), in: 0...1)
                .accessibilityLabel("Ring light warmth")
                Image(systemName: "sun.max").foregroundStyle(.secondary).font(.caption).accessibilityHidden(true)
                StripButton(symbol: model.ringKeepOn ? "pin.fill" : "pin",
                            label: model.ringKeepOn ? "The ring light stays on after the preview closes. Click to turn this off."
                                                    : "Keep the ring light on after the preview closes",
                            isOn: model.ringKeepOn) { model.ringKeepOn.toggle() }
            case .meeting:
                if let meeting = model.meeting {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(meeting.title).font(.callout.weight(.semibold)).lineLimit(1)
                        Text("Starts at \(meeting.start.formatted(date: .omitted, time: .shortened))")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 8)
                    Button("Join") { CalendarWatcher.shared.join() }
                        .buttonStyle(.glassProminent)
                        .keyboardShortcut(.defaultAction)
                } else {
                    Text("No meeting coming up.").foregroundStyle(.secondary)
                }
            case .record:
                EmptyView()
            case .agent:
                AgentRequestView()
            case .compare:
                Text("Snapshot").foregroundStyle(.secondary)
                Slider(value: $model.compareOpacity, in: 0...1)
                    .accessibilityLabel("Snapshot strength")
                Button("Choose…") { PreviewController.shared.chooseSnapshotToCompare() }
            }
        }
        .controlSize(.small)
        .padding(.horizontal, 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// The record bar (F-20, F-21): clicking Record turns the glass strip into this bar, like the
/// macOS screenshot toolbar. Cancel, what to record, icon toggles for the options, and Record. A short line above
/// it only when something needs saying (Screen Recording access, picking a window).
private struct RecordBar: View {
    @Bindable private var model = AppModel.shared

    var body: some View {
        VStack(spacing: 6) {
            if let note {
                Text(note)
                    .font(.callout.weight(.medium))
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 250)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .glassEffect(.regular, in: .capsule)
            }
            ViewThatFits(in: .horizontal) {
                bar(narrow: false)
                bar(narrow: true)
            }
        }
    }

    /// The whole bar. Narrow: smaller hit areas and a Record button without its word, so it fits a small preview.
    private func bar(narrow: Bool) -> some View {
            HStack(spacing: 0) {
                StripButton(symbol: "xmark", label: "Cancel (Esc)", narrow: narrow) {
                    PreviewController.shared.closeDrawer()
                }
                divider
                choice(.face, narrow: narrow, symbol: "person.crop.square", label: "Record a face clip")
                choice(.screen, narrow: narrow, symbol: "display", label: "Record the whole screen")
                choice(.window, narrow: narrow, symbol: "macwindow", label: "Record one window")
                divider
                if model.recordKind != .face {
                    StripButton(symbol: model.recordFace ? "person.crop.circle.fill" : "person.crop.circle",
                                label: model.recordFace ? "Your face shows in a circle. Click to hide it." : "Show your face in a circle",
                                isOn: model.recordFace, narrow: narrow) { model.recordFace.toggle() }
                }
                StripButton(symbol: model.recordMic ? "mic.fill" : "mic.slash",
                            label: model.recordMic ? "Microphone on" : "Microphone off",
                            isOn: model.recordMic, narrow: narrow) { model.recordMic.toggle() }
                if model.recordKind != .face {
                    StripButton(symbol: model.recordSystemAudio ? "speaker.wave.2.fill" : "speaker.slash",
                                label: model.recordSystemAudio ? "System sound on" : "System sound off",
                                isOn: model.recordSystemAudio, narrow: narrow) { model.recordSystemAudio.toggle() }
                    StripButton(symbol: "cursorarrow.click.2",
                                label: model.highlightClicks ? "Clicks shown" : "Show clicks",
                                isOn: model.highlightClicks, narrow: narrow) { model.highlightClicks.toggle() }
                }
                Button { Recorder.startChosen() } label: {
                    HStack(spacing: 5) {
                        Circle().fill(.red).frame(width: 9, height: 9)
                        if !narrow { Text("Record").font(.callout.weight(.semibold)) }
                    }
                    .padding(.horizontal, narrow ? 9 : 10)
                    .frame(height: 28)
                    .contentShape(.capsule)
                }
                .buttonStyle(.plain)
                .background(.white.opacity(0.14), in: .capsule)
                .padding(.leading, 4)
                .keyboardShortcut(.defaultAction)
                .help("Start recording (Return)")
                .accessibilityLabel("Record")
            }
            .padding(3)
            .glassEffect(.regular.interactive(), in: .capsule)
    }

    private var divider: some View {
        Divider().frame(height: 16).padding(.horizontal, 3)
    }

    private func choice(_ kind: AppModel.RecordKind, narrow: Bool, symbol: String, label: String) -> some View {
        StripButton(symbol: symbol, label: label, isOn: model.recordKind == kind, narrow: narrow) { model.recordKind = kind }
            .background {
                if model.recordKind == kind { SwiftUI.Capsule().fill(.white.opacity(0.14)).padding(.vertical, 1) }
            }
    }

    private var note: String? {
        guard model.recordKind != .face else { return nil }
        if !ScreenRecorder.hasPermission { return "macOS will ask for Screen Recording access." }
        if model.recordKind == .window { return "After Record, click the window to record." }
        return nil
    }
}

/// An agent asks to turn on the camera, mic or screen (F-24): named, plain, every time.
private struct AgentRequestView: View {
    private let model = AppModel.shared

    var body: some View {
        if let request = model.agentRequest {
            VStack(alignment: .leading, spacing: 8) {
                Text("\(request.agent) wants to \(request.action).")
                    .font(.callout.weight(.semibold))
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 8) {
                    Button("Don't Allow") { AgentBridge.answer(allow: false) }
                        .keyboardShortcut(.cancelAction)
                    Spacer(minLength: 0)
                    if request.offerTenMinutes {
                        Button("Allow for 10 Minutes") { AgentBridge.answer(allow: true, forTenMinutes: true) }
                    }
                    Button("Allow") { AgentBridge.answer(allow: true) }
                        .buttonStyle(.glassProminent)
                }
                .buttonStyle(.glass)
            }
            .padding(.vertical, 8)
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Request from \(request.agent)")
        }
    }
}
