import AVFoundation

/// The system video effects (F-12). Center Stage can be switched by apps in cooperative mode; Portrait and Studio
/// Light can only be shown, and changed in the system Video Effects panel.
enum VideoEffects {
    static func setUp() {
        AVCaptureDevice.centerStageControlMode = .cooperative
    }

    private static var format: AVCaptureDevice.Format? {
        CameraEngine.shared.input?.device.activeFormat
    }

    static var centerStageSupported: Bool { format?.isCenterStageSupported ?? false }
    static var centerStageOn: Bool { AVCaptureDevice.isCenterStageEnabled }
    static var portraitSupported: Bool { format?.isPortraitEffectSupported ?? false }
    static var portraitOn: Bool { AVCaptureDevice.isPortraitEffectEnabled }
    static var studioLightSupported: Bool { format?.isStudioLightSupported ?? false }
    static var studioLightOn: Bool { AVCaptureDevice.isStudioLightEnabled }

    static func setCenterStage(_ on: Bool) {
        guard centerStageSupported else { return }
        AVCaptureDevice.isCenterStageEnabled = on
    }

    static func openSystemPanel() {
        AVCaptureDevice.showSystemUserInterface(.videoEffects)
    }

    /// Menu items for the camera menu. Effects this camera can't do are dimmed with the reason (DESIGN.md).
    @MainActor static func menuItems() -> [NSMenuItem] {
        var items: [NSMenuItem] = []
        let centre = MenuAction.item("Center Stage") { setCenterStage(!centerStageOn) }
        centre.state = centerStageOn && centerStageSupported ? .on : .off
        centre.isEnabled = centerStageSupported
        if !centerStageSupported { centre.setAccessibilityHelp("This camera can't do Center Stage.") ; centre.toolTip = "This camera can't do Center Stage." }
        items.append(centre)

        for (name, supported, on) in [("Portrait", portraitSupported, portraitOn), ("Studio Light", studioLightSupported, studioLightOn)] {
            let item = MenuAction.item("\(name): \(on && supported ? "On" : "Off")…") { openSystemPanel() }
            item.isEnabled = supported
            if !supported { item.toolTip = "This camera can't do \(name)." ; item.setAccessibilityHelp(item.toolTip) }
            items.append(item)
        }
        return items
    }
}

import AppKit

/// Cameras plugged in or out while Halo runs (F-11): use the remembered camera when it is there, the built-in one
/// when it isn't, and switch back when it returns. The menu lists cameras fresh each time it opens.
enum CameraHotPlug {
    static func start() {
        for name in [AVCaptureDevice.wasConnectedNotification, AVCaptureDevice.wasDisconnectedNotification] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { changed() }
            }
        }
    }

    static func changed() {
        let model = AppModel.shared
        let engine = CameraEngine.shared
        guard CameraEngine.authorization == .authorized else { return }
        guard let want = CameraEngine.preferredCamera(uniqueID: model.cameraID) else {
            if model.surface != nil { model.cameraState = .noCamera }
            return
        }
        if engine.input == nil {
            engine.prepare(cameraID: want.uniqueID) {
                CameraEngine.shared.setMirrored(AppModel.shared.mirrored)
                if AppModel.shared.cameraState == .noCamera {
                    PreviewController.shared.close()
                    PreviewController.shared.open()
                }
            }
        } else if want.uniqueID != engine.input?.device.uniqueID {
            engine.switchCamera(to: want.uniqueID)
        }
    }
}
