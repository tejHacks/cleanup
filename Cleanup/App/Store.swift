import AppKit
import Foundation
import Observation

@MainActor
@Observable
final class Store {
    var result: ScanResult?
    var scanning = false
    var status = ""
    var selected: Set<String> = []
    var disk = Disk.space()
    var lastOutcome: Cleaner.Outcome?
    var pane: Pane? = .overview

    var selectedItems: [Item] { result?.items.filter { selected.contains($0.id) } ?? [] }
    var selectedSize: Int64 { selectedItems.reduce(0) { $0 + $1.size } }

    func scan() async {
        guard !scanning else { return }
        scanning = true
        status = "Starting…"
        let roots = Prefs.roots.map { URL(fileURLWithPath: $0) }
        let scanner = Scanner(roots: roots, progress: { msg in
            Task { @MainActor in self.status = msg }
        })
        let r = await Task.detached(priority: .userInitiated) { await scanner.scan() }.value
        result = r
        selected = selected.filter { id in r.items.contains { $0.id == id } }
        disk = Disk.space()
        scanning = false
        status = ""
    }

    func toggle(_ item: Item) {
        if selected.contains(item.id) { selected.remove(item.id) } else { selected.insert(item.id) }
    }

    func select(_ items: [Item]) { selected.formUnion(items.map(\.id)) }
    func deselect(_ items: [Item]) { selected.subtract(items.map(\.id)) }

    /// Pick everything stale and rebuildable — the same set an automatic clean would take.
    func selectSafe() {
        guard let result else { return }
        select(result.items.filter { $0.category.autoCleanable && $0.isStale(days: Prefs.staleDays) })
    }

    func cleanSelected() async {
        let items = selectedItems
        guard !items.isEmpty else { return }
        let outcome = await Task.detached(priority: .userInitiated) { Cleaner.trash(items) }.value
        lastOutcome = outcome
        let gone = Set(items.map(\.id))
        result?.items.removeAll { gone.contains($0.id) && !outcome.failed.contains($0.url.path) }
        selected.removeAll()
        disk = Disk.space()
    }

    func reveal(_ item: Item) {
        NSWorkspace.shared.activateFileViewerSelecting([item.url])
    }

    func emptyTrash() {
        // Ask Finder, so macOS shows its usual confirmation.
        let script = NSAppleScript(source: "tell application \"Finder\" to empty trash")
        script?.executeAndReturnError(nil)
        disk = Disk.space()
    }
}
