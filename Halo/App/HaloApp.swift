import AppKit

/// Plain AppKit entry point: no SwiftUI `App` scene graph to build at launch, so the menu bar icon appears fast.
@main
enum HaloMain {
    static let delegate = AppDelegate()

    static func main() {
        let app = NSApplication.shared
        app.delegate = delegate
        app.run()
    }
}
