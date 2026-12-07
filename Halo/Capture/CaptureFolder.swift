import AppKit

/// Where snapshots and captures go (F-13, F-14). Pictures/Halo by default; Downloads, Desktop or any folder.
/// Other folders are kept as a bookmark so the choice survives a move and would still work if Halo were sandboxed.
enum CaptureFolder {
    enum Choice: String, CaseIterable {
        case pictures, downloads, desktop, other

        var title: String {
            switch self {
            case .pictures: "Pictures"
            case .downloads: "Downloads"
            case .desktop: "Desktop"
            case .other: "Other…"
            }
        }
    }

    private static let defaults = UserDefaults.standard

    static var choice: Choice {
        get { Choice(rawValue: defaults.string(forKey: AppModel.Keys.captureFolder) ?? "") ?? .pictures }
        set { defaults.set(newValue.rawValue, forKey: AppModel.Keys.captureFolder) }
    }

    private static func system(_ directory: FileManager.SearchPathDirectory) -> URL {
        FileManager.default.urls(for: directory, in: .userDomainMask).first ?? URL(fileURLWithPath: NSHomeDirectory())
    }

    /// The folder to save into, or nil when an Other… folder is gone.
    static var url: URL? {
        switch choice {
        case .pictures: system(.picturesDirectory).appendingPathComponent("Halo", isDirectory: true)
        case .downloads: system(.downloadsDirectory)
        case .desktop: system(.desktopDirectory)
        case .other: otherURL
        }
    }

    /// A short name for Settings, like "Downloads" or the Other… folder's name.
    static var displayName: String {
        choice == .other ? (otherURL?.lastPathComponent ?? "Folder missing") : choice.title
    }

    private static var otherURL: URL? {
        guard let data = defaults.data(forKey: AppModel.Keys.captureFolderBookmark) else { return nil }
        var stale = false
        guard let url = try? URL(resolvingBookmarkData: data, options: [.withSecurityScope, .withoutUI], bookmarkDataIsStale: &stale),
              FileManager.default.fileExists(atPath: url.path) else { return nil }
        if stale, let fresh = try? url.bookmarkData(options: .withSecurityScope) {
            defaults.set(fresh, forKey: AppModel.Keys.captureFolderBookmark)
        }
        return url
    }

    /// Opens a folder picker; returns true when a folder was chosen.
    @discardableResult
    static func chooseOther(message: String = "Choose where Halo saves snapshots and captures.") -> Bool {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "Choose"
        panel.message = message
        NSApp.activate()
        guard panel.runModal() == .OK, let url = panel.url,
              let data = try? url.bookmarkData(options: .withSecurityScope) else { return false }
        defaults.set(data, forKey: AppModel.Keys.captureFolderBookmark)
        choice = .other
        return true
    }

    /// The folder, created if needed. If the chosen folder is gone, asks for a new one (never fails silently).
    static func ready() -> URL? {
        var folder = url
        if folder == nil {
            guard chooseOther(message: "The folder Halo saved into is gone. Choose a new one.") else { return nil }
            folder = url
        }
        guard let folder else { return nil }
        let scoped = folder.startAccessingSecurityScopedResource()
        defer { if scoped { folder.stopAccessingSecurityScopedResource() } }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    /// "Halo 2026-12-07 at 09.41.05.jpg", never overwriting.
    static func newFileURL(in folder: URL, prefix: String = "Halo", ext: String) -> URL {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
        let base = "\(prefix) \(formatter.string(from: .now))"
        var url = folder.appendingPathComponent("\(base).\(ext)")
        var n = 2
        while FileManager.default.fileExists(atPath: url.path) {
            url = folder.appendingPathComponent("\(base) \(n).\(ext)")
            n += 1
        }
        return url
    }
}
