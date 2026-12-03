import Foundation

/// Finds things that take space and can be rebuilt. Read-only: it never deletes.
struct Scanner {
    var roots: [URL]
    var progress: (@Sendable (String) -> Void)?

    private let fm = FileManager.default
    private var home: URL { fm.homeDirectoryForCurrentUser }

    func scan() async -> ScanResult {
        var found: [Item] = []
        progress?("Looking through your projects…")
        found += projectItems()
        progress?("Checking Xcode, Gradle and caches…")
        found += xcodeItems() + gradleItems() + packageCacheItems() + appCacheItems()
        progress?("Checking Downloads and emulators…")
        found += downloadItems() + emulatorItems()

        // Drop anything inside another hit, and anything tiny.
        let paths = Set(found.map(\.url.path))
        found = found.filter { item in
            !paths.contains { $0 != item.url.path && item.url.path.hasPrefix($0 + "/") }
        }
        found = found.filter { item in
            item.size >= 1_000_000 && !Self.protectedRoots.contains { r in item.url.path == r || item.url.path.hasPrefix(r + "/") }
        }
        return ScanResult(items: found.sorted { $0.size > $1.size }, finishedAt: .now)
    }

    // MARK: - Projects

    /// Folder names never descended into while looking for projects.
    private static let skipNames: Set<String> = [
        "Library", "Applications", "Music", "Movies", "Pictures", "Public", ".Trash",
        ".git", ".svn", "Photos Library.photoslibrary",
    ]

    private func projectItems() -> [Item] {
        var out: [Item] = []
        for root in roots { walk(root, depth: 0, into: &out) }
        return out
    }

    private func walk(_ dir: URL, depth: Int, into out: inout [Item]) {
        guard depth <= 7,
              let entries = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey, .isPackageKey], options: [])
        else { return }
        let names = Set(entries.map(\.lastPathComponent))

        for url in entries {
            guard let v = try? url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey, .isPackageKey]),
                  v.isDirectory == true, v.isSymbolicLink != true, v.isPackage != true
            else { continue }
            let name = url.lastPathComponent
            if Self.isProtected(url.path) && !url.path.hasPrefix(NSHomeDirectory() + "/Library") {
                // Don't descend into SDKs; but still walk folders that merely contain one.
                if Self.protectedRoots.contains(where: { url.path == $0 || url.path.hasPrefix($0 + "/") }) { continue }
            }

            if let category = Self.match(name: name, parent: dir, siblings: names) {
                out.append(Item(url: url, category: category, size: Self.size(of: url),
                                lastUsed: Self.projectActivity(dir), note: Self.projectName(for: dir)))
                continue
            }
            if Self.skipNames.contains(name) { continue }
            // Hidden folders: only the home-level tool folders matter, and those are handled elsewhere.
            if name.hasPrefix(".") { continue }
            walk(url, depth: depth + 1, into: &out)
        }
    }

    /// Decide whether a folder is a rebuildable dependency or build output, using the files next to it.
    static func match(name: String, parent: URL, siblings: Set<String>) -> Category? {
        let p = parent.lastPathComponent
        let hasXcode = siblings.contains { $0.hasSuffix(".xcodeproj") || $0.hasSuffix(".xcworkspace") }
        switch name {
        case "node_modules":
            return siblings.contains("package.json") ? .dependencies : nil
        case "Pods":
            return siblings.contains("Podfile") ? .dependencies : nil
        case "vendor":
            return siblings.contains("composer.json") ? .dependencies : nil
        case ".next", ".expo", ".turbo", ".parcel-cache":
            return siblings.contains("package.json") ? .builds : nil
        case ".dart_tool":
            return siblings.contains("pubspec.yaml") ? .builds : nil
        case ".gradle":
            return siblings.contains("gradlew") || siblings.contains("settings.gradle") || siblings.contains("settings.gradle.kts") ? .builds : nil
        case "DerivedData", ".build":
            return hasXcode || siblings.contains("Package.swift") ? .builds : nil
        case "build":
            if siblings.contains("pubspec.yaml") || siblings.contains("build.gradle") || siblings.contains("build.gradle.kts") || hasXcode || siblings.contains("Podfile") {
                return .builds
            }
            return ["ios", "android", "app", "macos", "linux", "windows"].contains(p) ? .builds : nil
        default:
            return nil
        }
    }

    private static func projectName(for dir: URL) -> String {
        // ios/, android/, app/ live inside the project: name the project, not the subfolder.
        var d = dir
        while ["ios", "android", "app", "macos", "web", "linux", "windows"].contains(d.lastPathComponent) {
            d = d.deletingLastPathComponent()
        }
        return d.lastPathComponent
    }

    /// The newest change among a project's top-level files: a cheap "when did I last work on this".
    private static func projectActivity(_ dir: URL) -> Date? {
        let fm = FileManager.default
        guard let entries = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.contentModificationDateKey], options: [.skipsHiddenFiles]) else { return nil }
        return entries
            .filter { !["node_modules", "build", "Pods", "vendor"].contains($0.lastPathComponent) }
            .compactMap { try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate }
            .max()
    }

    // MARK: - Fixed places

    private func children(of path: String, category: Category, note: String = "", minSize: Int64 = 0) -> [Item] {
        let dir = home.appendingPathComponent(path)
        guard let entries = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.contentModificationDateKey], options: []) else { return [] }
        return entries.compactMap { url in
            guard url.lastPathComponent != ".DS_Store" else { return nil }
            let size = Self.size(of: url)
            guard size >= minSize else { return nil }
            return Item(url: url, category: category, size: size, lastUsed: Self.modified(url), note: note)
        }
    }

    private func single(_ path: String, category: Category, note: String) -> [Item] {
        let url = home.appendingPathComponent(path)
        guard fm.fileExists(atPath: url.path) else { return [] }
        return [Item(url: url, category: category, size: Self.size(of: url), lastUsed: Self.modified(url), note: note)]
    }

    private func xcodeItems() -> [Item] {
        children(of: "Library/Developer/Xcode/DerivedData", category: .xcode, note: "DerivedData")
            + children(of: "Library/Developer/Xcode/iOS DeviceSupport", category: .xcode, note: "iOS DeviceSupport")
            + single("Library/Developer/CoreSimulator/Caches", category: .xcode, note: "Simulator caches")
    }

    private func gradleItems() -> [Item] {
        var out: [Item] = []
        // ~/.gradle/caches/<version>: keep the newest version, offer the rest.
        let caches = home.appendingPathComponent(".gradle/caches")
        let versions = ((try? fm.contentsOfDirectory(atPath: caches.path)) ?? []).filter { Self.version($0) != nil }
        if let newest = versions.max(by: { Self.version($0)! .lexicographicallyPrecedes(Self.version($1)!) }) {
            for v in versions where v != newest {
                let url = caches.appendingPathComponent(v)
                out.append(Item(url: url, category: .gradle, size: Self.size(of: url), lastUsed: Self.modified(url), note: "Gradle \(v) cache"))
            }
        }
        // ~/.gradle/wrapper/dists/gradle-<version>-bin|all: same idea.
        let dists = home.appendingPathComponent(".gradle/wrapper/dists")
        let wrappers = ((try? fm.contentsOfDirectory(atPath: dists.path)) ?? []).filter { Self.wrapperVersion($0) != nil }
        if let newest = wrappers.max(by: { Self.wrapperVersion($0)!.lexicographicallyPrecedes(Self.wrapperVersion($1)!) }) {
            let keep = Self.wrapperVersion(newest)!
            for w in wrappers where Self.wrapperVersion(w)! != keep {
                let url = dists.appendingPathComponent(w)
                out.append(Item(url: url, category: .gradle, size: Self.size(of: url), lastUsed: Self.modified(url), note: "Gradle wrapper"))
            }
        }
        return out + single(".gradle/.tmp", category: .gradle, note: "Gradle temp files")
    }

    static func version(_ s: String) -> [Int]? {
        let parts = s.split(separator: ".").map { Int($0) }
        guard parts.count >= 2, parts.allSatisfy({ $0 != nil }) else { return nil }
        return parts.map { $0! }
    }

    static func wrapperVersion(_ s: String) -> [Int]? {
        // gradle-9.4.1-bin → [9, 4, 1]
        let parts = s.split(separator: "-")
        guard parts.count >= 2, parts[0] == "gradle" else { return nil }
        return version(String(parts[1]))
    }

    private func packageCacheItems() -> [Item] {
        single(".npm/_cacache", category: .packageCaches, note: "npm")
            + single("Library/Caches/Homebrew", category: .packageCaches, note: "Homebrew")
            + single("Library/Caches/CocoaPods", category: .packageCaches, note: "CocoaPods")
            + single("Library/Caches/Yarn", category: .packageCaches, note: "Yarn")
            + single("Library/Caches/pnpm", category: .packageCaches, note: "pnpm")
            + single(".cache/pip", category: .packageCaches, note: "pip")
    }

    private func appCacheItems() -> [Item] {
        let handled: Set<String> = ["Homebrew", "CocoaPods", "Yarn", "pnpm"]
        return children(of: "Library/Caches", category: .appCaches, note: "App cache", minSize: 100_000_000)
            .filter { !handled.contains($0.name) && !$0.name.hasPrefix("com.apple.") }
    }

    private func downloadItems() -> [Item] {
        let installers: Set<String> = ["dmg", "pkg", "zip", "rar", "7z", "xip", "apk", "aab", "ipa", "iso", "tar", "gz"]
        let dir = home.appendingPathComponent("Downloads")
        guard let entries = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.contentAccessDateKey, .contentModificationDateKey], options: [.skipsHiddenFiles]) else { return [] }
        return entries.compactMap { url in
            let size = Self.size(of: url)
            let used = (try? url.resourceValues(forKeys: [.contentAccessDateKey]).contentAccessDate) ?? Self.modified(url)
            let installer = installers.contains(url.pathExtension.lowercased())
            guard installer ? size >= 20_000_000 : size >= 300_000_000 else { return nil }
            return Item(url: url, category: .downloads, size: size, lastUsed: used, note: installer ? "Installer or archive" : "Large file")
        }
    }

    private func emulatorItems() -> [Item] {
        let dir = home.appendingPathComponent(".android/avd")
        guard let entries = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) else { return [] }
        return entries.filter { $0.pathExtension == "avd" }.map { url in
            Item(url: url, category: .emulators, size: Self.size(of: url), lastUsed: Self.modified(url), note: url.deletingPathExtension().lastPathComponent)
        }
    }

    // MARK: - Helpers

    static func modified(_ url: URL) -> Date? {
        try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
    }

    /// Space a file or folder really takes on disk, like `du`: hard-linked
    /// files (npm and pnpm use lots) are counted once.
    static func size(of url: URL) -> Int64 {
        var total: Int64 = 0
        var seen = Set<UInt64>()
        url.path.withCString { cPath in
            let paths: [UnsafeMutablePointer<CChar>?] = [strdup(cPath), nil]
            defer { free(paths[0]) }
            var argv = paths
            guard let fts = fts_open(&argv, FTS_PHYSICAL | FTS_NOCHDIR | FTS_XDEV, nil) else { return }
            defer { fts_close(fts) }
            while let ent = fts_read(fts) {
                let info = Int32(ent.pointee.fts_info)
                guard info == FTS_F || info == FTS_SL || info == FTS_DEFAULT, let st = ent.pointee.fts_statp?.pointee else { continue }
                if st.st_nlink > 1 {
                    guard seen.insert(UInt64(st.st_ino)).inserted else { continue }
                }
                total += Int64(st.st_blocks) * 512
            }
        }
        return total
    }

    /// Folders that hold tools you use right now (anything on your PATH, e.g.
    /// ~/develop/flutter). Cleanup never looks inside or removes these.
    static let protectedRoots: [String] = {
        let path = ProcessInfo.processInfo.environment["PATH"] ?? ""
        let fromShell = (try? String(contentsOfFile: NSHomeDirectory() + "/.zshrc", encoding: .utf8)) ?? ""
        var dirs = path.split(separator: ":").map(String.init)
        // launchd and Finder start apps with a bare PATH, so also read PATH exports from ~/.zshrc.
        for line in fromShell.split(separator: "\n") where line.contains("PATH=") {
            dirs += line.split(whereSeparator: { $0 == ":" || $0 == "\"" || $0 == "=" })
                .map { $0.replacingOccurrences(of: "$HOME", with: NSHomeDirectory()).trimmingCharacters(in: .whitespaces) }
                .filter { $0.hasPrefix("/") }
        }
        return Set(dirs.compactMap { d -> String? in
            guard d.hasPrefix(NSHomeDirectory() + "/") else { return nil }
            // .../flutter/bin → protect .../flutter
            return d.hasSuffix("/bin") ? String(d.dropLast(4)) : d
        }).sorted()
    }()

    static func isProtected(_ path: String) -> Bool {
        protectedRoots.contains { path == $0 || path.hasPrefix($0 + "/") || $0.hasPrefix(path + "/") }
    }
}

enum Disk {
    /// (total, free) bytes on the startup disk, counting space macOS can purge as free.
    static func space() -> (total: Int64, free: Int64) {
        let url = URL(fileURLWithPath: NSHomeDirectory())
        let v = try? url.resourceValues(forKeys: [.volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey])
        return (Int64(v?.volumeTotalCapacity ?? 0), v?.volumeAvailableCapacityForImportantUsage ?? 0)
    }
}
