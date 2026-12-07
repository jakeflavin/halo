import AppIntents
import SwiftUI
import WidgetKit

/// The Control Center and menu bar control (F-17): tap to show or hide the preview.
@main
struct HaloControlsBundle: WidgetBundle {
    var body: some Widget {
        HaloPreviewControl()
    }
}

struct HaloPreviewControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "com.jakeflavin.halo.controls.preview") {
            ControlWidgetButton(action: ToggleHaloIntent()) {
                Label("Halo", systemImage: "circle")
            }
        }
        .displayName("Halo")
        .description("Show or hide your camera preview.")
    }
}
