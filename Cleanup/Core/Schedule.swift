import Foundation
import UserNotifications

/// Runs Cleanup in the background on a set date using a LaunchAgent
/// (~/Library/LaunchAgents), the standard macOS way to schedule jobs.
enum Schedule {
    static let label = "com.olateju.cleanup.scheduled"

    static var plistURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents/\(label).plist")
    }

    static var isInstalled: Bool { FileManager.default.fileExists(atPath: plistURL.path) }

    /// weekday: 1 = Sunday … 7 = Saturday (Calendar style); launchd wants 0 = Sunday.
    static func install(frequency: Frequency, weekday: Int, hour: Int) throws {
        guard let exe = Bundle.main.executablePath else { return }
        var when: [String: Int] = ["Hour": hour, "Minute": 0]
        switch frequency {
        case .daily: break
        case .weekly: when["Weekday"] = weekday - 1
        case .monthly: when["Day"] = 1
        }
        let plist: [String: Any] = [
            "Label": label,
            "ProgramArguments": [exe, "--scheduled"],
            "StartCalendarInterval": when,
            "ProcessType": "Background",
            "LowPriorityIO": true,
            "Nice": 10,
        ]
        let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        try FileManager.default.createDirectory(at: plistURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        unload()
        try data.write(to: plistURL)
        launchctl(["bootstrap", "gui/\(getuid())", plistURL.path])
    }

    static func remove() {
        unload()
        try? FileManager.default.removeItem(at: plistURL)
    }

    private static func unload() {
        launchctl(["bootout", "gui/\(getuid())/\(label)"])
    }

    @discardableResult
    private static func launchctl(_ args: [String]) -> Int32 {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        p.arguments = args
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        try? p.run()
        p.waitUntilExit()
        return p.terminationStatus
    }

    /// Human description, e.g. "Every Sunday at 10:00".
    static func describe(frequency: Frequency, weekday: Int, hour: Int) -> String {
        let time = String(format: "%02d:00", hour)
        switch frequency {
        case .daily: return "Every day at \(time)"
        case .weekly: return "Every \(Calendar.current.weekdaySymbols[weekday - 1]) at \(time)"
        case .monthly: return "On the 1st of every month at \(time)"
        }
    }
}

enum Notifier {
    static func requestPermission() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    static func post(title: String, body: String) async {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        try? await UNUserNotificationCenter.current().add(request)
    }
}

/// What happens when launchd starts Cleanup with --scheduled: scan, then
/// either clean stale rebuildable things or just tell you what was found.
enum ScheduledRun {
    static func run() async {
        let d = UserDefaults.standard
        let mode = CleanMode(rawValue: d.string(forKey: Prefs.Keys.mode) ?? "") ?? .ask
        let stale = Prefs.staleDays
        let result = await Scanner(roots: Prefs.roots.map { URL(fileURLWithPath: $0) }).scan()
        d.set(Date.now, forKey: Prefs.Keys.lastRun)

        let cleanable = result.items.filter { $0.category.autoCleanable && $0.isStale(days: stale) }
        let cleanableSize = cleanable.reduce(0) { $0 + $1.size }

        switch mode {
        case .automatic:
            guard !cleanable.isEmpty else { return }
            let outcome = Cleaner.trash(cleanable)
            d.set(outcome.freed, forKey: Prefs.Keys.lastFreed)
            await Notifier.post(
                title: "Cleanup freed \(Format.bytes(outcome.freed))",
                body: "Moved \(outcome.removed) rebuildable folders untouched for \(stale)+ days to the Trash. Empty the Trash to get the space back."
            )
        case .ask:
            guard result.total > 500_000_000 else { return }
            await Notifier.post(
                title: "Cleanup found \(Format.bytes(result.total))",
                body: cleanable.isEmpty
                    ? "Open Cleanup to review what can go."
                    : "\(Format.bytes(cleanableSize)) of it is old build stuff that's safe to clear. Click to review."
            )
        }
    }
}
