import Foundation

/// Settings shared by the window and the scheduled background run.
enum Prefs {
    private static let d = UserDefaults.standard

    enum Keys {
        static let roots = "roots"
        static let staleDays = "staleDays"
        static let scheduleOn = "scheduleOn"
        static let frequency = "frequency"
        static let weekday = "weekday"
        static let hour = "hour"
        static let mode = "mode"
        static let lastRun = "lastRun"
        static let lastFreed = "lastFreed"
    }

    static var defaultRoots: [String] {
        [FileManager.default.homeDirectoryForCurrentUser.path]
    }

    /// Folders searched for projects. Defaults to your home folder (system folders are skipped).
    static var roots: [String] {
        get { d.stringArray(forKey: Keys.roots) ?? defaultRoots }
        set { d.set(newValue, forKey: Keys.roots) }
    }

    /// Projects untouched for this many days count as stale.
    static var staleDays: Int {
        get { d.object(forKey: Keys.staleDays) as? Int ?? 30 }
        set { d.set(newValue, forKey: Keys.staleDays) }
    }
}

enum Frequency: String, CaseIterable, Identifiable {
    case daily, weekly, monthly
    var id: String { rawValue }
    var label: String { rawValue.capitalized }
}

enum CleanMode: String, CaseIterable, Identifiable {
    /// Scan, then send a notification so you can review and clean yourself.
    case ask
    /// Scan and move stale, rebuildable things to the Trash, then tell you what was freed.
    case automatic
    var id: String { rawValue }
    var label: String { self == .ask ? "Ask me first" : "Clean automatically" }
}
