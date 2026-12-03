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
        if args.contains("--scheduled") || args.contains("--scan-report") {
            Task.detached {
                if args.contains("--scheduled") {
                    await ScheduledRun.run()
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
                .task { if store.result == nil { await store.scan() } }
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
