import Foundation

/// A kind of thing Cleanup can remove. Everything here can be rebuilt or
/// re-downloaded, except Downloads and Emulators, which are never cleaned
/// automatically.
enum Category: String, CaseIterable, Identifiable, Codable {
    case dependencies, builds, xcode, gradle, packageCaches, appCaches, downloads, emulators

    var id: String { rawValue }

    var title: String {
        switch self {
        case .dependencies: "Project dependencies"
        case .builds: "Build outputs"
        case .xcode: "Xcode"
        case .gradle: "Old Gradle versions"
        case .packageCaches: "Package caches"
        case .appCaches: "App caches"
        case .downloads: "Downloads"
        case .emulators: "Android emulators"
        }
    }

    var symbol: String {
        switch self {
        case .dependencies: "shippingbox"
        case .builds: "hammer"
        case .xcode: "swift"
        case .gradle: "elephant"
        case .packageCaches: "archivebox"
        case .appCaches: "square.stack.3d.up"
        case .downloads: "arrow.down.circle"
        case .emulators: "iphone.gen3"
        }
    }

    var blurb: String {
        switch self {
        case .dependencies: "node_modules, Pods and vendor folders. Run npm install, pod install or composer install to get them back."
        case .builds: "ios/build, android/build, Flutter build, .next, .dart_tool and friends. Rebuilt on the next run."
        case .xcode: "DerivedData and iOS DeviceSupport. Xcode recreates them when needed."
        case .gradle: "Caches and wrappers for Gradle versions older than the newest one you use."
        case .packageCaches: "npm, Homebrew, CocoaPods and Yarn download caches."
        case .appCaches: "Big cache folders other apps keep in ~/Library/Caches."
        case .downloads: "Installers and big files in Downloads you have not opened in a while."
        case .emulators: "Android Virtual Devices. You will have to create them again in Android Studio."
        }
    }

    /// Whether a scheduled automatic clean may remove these without asking.
    var autoCleanable: Bool {
        switch self {
        case .dependencies, .builds, .xcode, .gradle, .packageCaches: true
        case .appCaches, .downloads, .emulators: false
        }
    }
}

struct Item: Identifiable, Hashable {
    var id: String { url.path }
    let url: URL
    let category: Category
    let size: Int64
    /// When the thing (or its project) was last touched.
    let lastUsed: Date?
    /// Short context, e.g. the project name.
    let note: String

    var name: String { url.lastPathComponent }

    func isStale(days: Int, now: Date = .now) -> Bool {
        guard let lastUsed else { return true }
        return now.timeIntervalSince(lastUsed) > Double(days) * 86_400
    }
}

struct ScanResult {
    var items: [Item] = []
    var finishedAt: Date = .now

    func items(in category: Category) -> [Item] { items.filter { $0.category == category } }
    func total(in category: Category) -> Int64 { items(in: category).reduce(0) { $0 + $1.size } }
    var total: Int64 { items.reduce(0) { $0 + $1.size } }
}

enum Format {
    static func bytes(_ n: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: n, countStyle: .file)
    }

    static func age(_ date: Date?) -> String {
        guard let date else { return "—" }
        let days = Int(Date.now.timeIntervalSince(date) / 86_400)
        switch days {
        case ..<1: return "Today"
        case 1: return "Yesterday"
        case ..<30: return "\(days) days ago"
        case ..<365: return "\(days / 30) mo ago"
        default: return "\(days / 365) yr ago"
        }
    }
}
