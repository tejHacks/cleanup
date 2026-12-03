import AppKit
import SwiftUI

/// One binary, three ways in:
///   Cleanup                 → the normal window
///   Cleanup --scheduled     → headless run started by the LaunchAgent
///   Cleanup --scan-report   → prints what it found (handy from Terminal)
@main
enum Entry {
    static func main() {
        let args = CommandLine.arguments
        if args.contains("--scheduled") || args.contains("--scan-report") || args.contains("--trash") {
            Task.detached {
                if args.contains("--scheduled") {
                    await ScheduledRun.run()
                } else if let i = args.firstIndex(of: "--trash"), i + 1 < args.count {
                    await trash(category: args[i + 1], args: args)
                } else {
                    await report()
                }
                exit(0)
            }
            RunLoop.main.run()
        } else {
            CleanupApp.main()
        }
    }

    /// Cleanup --trash builds [--except hagah,kairos] [--stale]
    /// Moves every item of one category to the Trash, skipping the named projects.
    private static func trash(category raw: String, args: [String]) async {
        guard let category = Category(rawValue: raw) else {
            print("Unknown category. Use one of: \(Category.allCases.map(\.rawValue).joined(separator: ", "))")
            return
        }
        var except: Set<String> = []
        if let i = args.firstIndex(of: "--except"), i + 1 < args.count {
            except = Set(args[i + 1].split(separator: ",").map(String.init))
        }
        let result = await Scanner(roots: Prefs.roots.map { URL(fileURLWithPath: $0) }).scan()
        let items = result.items(in: category).filter { item in
            !except.contains(item.note) && (!args.contains("--stale") || item.isStale(days: Prefs.staleDays))
        }
        let outcome = Cleaner.trash(items)
        for item in items where !outcome.failed.contains(item.url.path) {
            print("  \(Format.bytes(item.size).padding(toLength: 10, withPad: " ", startingAt: 0)) \(item.url.path.replacingOccurrences(of: NSHomeDirectory(), with: "~"))")
        }
        print("Moved \(outcome.removed) items (\(Format.bytes(outcome.freed))) to the Trash.")
        if !outcome.failed.isEmpty { print("Could not move: \(outcome.failed.joined(separator: ", "))") }
    }

    private static func report() async {
        let result = await Scanner(roots: Prefs.roots.map { URL(fileURLWithPath: $0) }).scan()
        let disk = Disk.space()
        print("Free: \(Format.bytes(disk.free)) of \(Format.bytes(disk.total))")
        print("Can be cleaned: \(Format.bytes(result.total)) in \(result.items.count) items\n")
        for c in Category.allCases {
            let items = result.items(in: c)
            guard !items.isEmpty else { continue }
            print("\(c.title): \(Format.bytes(result.total(in: c)))")
            for i in items.prefix(6) {
                print("   \(Format.bytes(i.size).padding(toLength: 10, withPad: " ", startingAt: 0)) \(i.note.isEmpty ? "" : i.note + " · ")\(i.url.path.replacingOccurrences(of: NSHomeDirectory(), with: "~"))")
            }
            if items.count > 6 { print("   … and \(items.count - 6) more") }
        }
    }
}

struct CleanupApp: App {
    @State private var store = Store()

    var body: some Scene {
        Window("Cleanup", id: "main") {
            ContentView()
                .environment(store)
                .frame(minWidth: 880, minHeight: 560)
                .task {
                    if store.result == nil { await store.scan() }
                    if let i = CommandLine.arguments.firstIndex(of: "--snapshot"), i + 1 < CommandLine.arguments.count {
                        await Snapshot.run(store: store, to: URL(fileURLWithPath: CommandLine.arguments[i + 1]))
                    }
                }
        }
        .windowToolbarStyle(.unified)

        Settings {
            SettingsView()
                .environment(store)
        }

        MenuBarExtra {
            MenuBarView().environment(store)
        } label: {
            Label("Cleanup", systemImage: "sparkles")
        }
    }
}
