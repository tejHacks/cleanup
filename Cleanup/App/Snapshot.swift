import AppKit

/// `Cleanup --snapshot <folder>`: saves PNGs of its own window (for the README
/// and portfolio). Captures only this app's window, so no screen-recording
/// permission is needed.
@MainActor
enum Snapshot {
    /// Solid backgrounds while capturing, since translucent ones don't render into images.
    nonisolated static let active = CommandLine.arguments.contains("--snapshot")

    static func run(store: Store, to dir: URL) async {
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        guard let window = NSApp.windows.first(where: { $0.isVisible && $0.title == "Cleanup" }) else { return }
        window.setContentSize(NSSize(width: 1180, height: 760))
        window.center()

        let shots: [(String, Pane)] = [
            ("01-overview", .overview),
            ("02-dependencies", .category(.dependencies)),
            ("03-builds", .category(.builds)),
            ("04-caches", .category(.packageCaches)),
        ]
        for (name, pane) in shots {
            store.selected.removeAll()
            store.pane = pane
            if case .category(.builds) = pane, let r = store.result { store.select(Array(r.items(in: .builds).prefix(3))) }
            try? await Task.sleep(for: .seconds(1.5))
            save(window, to: dir.appendingPathComponent("\(name).png"))
        }
        NSApp.terminate(nil)
    }

    private static func save(_ window: NSWindow, to url: URL) {
        guard let view = window.contentView?.superview ?? window.contentView,
              let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
    }
}
