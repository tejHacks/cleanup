import Foundation

/// Moves items to the Trash, so anything removed by mistake can be put back.
enum Cleaner {
    struct Outcome {
        var freed: Int64 = 0
        var removed = 0
        var failed: [String] = []
    }

    static func trash(_ items: [Item]) -> Outcome {
        var out = Outcome()
        for item in items {
            do {
                try FileManager.default.trashItem(at: item.url, resultingItemURL: nil)
                out.freed += item.size
                out.removed += 1
            } catch {
                out.failed.append(item.url.path)
            }
        }
        History.record(freed: out.freed, count: out.removed)
        return out
    }
}

/// What has been cleaned so far, kept small in UserDefaults.
enum History {
    struct Entry: Codable, Identifiable {
        var id: Date { date }
        let date: Date
        let freed: Int64
        let count: Int
    }

    private static let key = "history"

    static var entries: [Entry] {
        guard let data = UserDefaults.standard.data(forKey: key) else { return [] }
        return (try? JSONDecoder().decode([Entry].self, from: data)) ?? []
    }

    static func record(freed: Int64, count: Int) {
        guard count > 0 else { return }
        let all = Array(([Entry(date: .now, freed: freed, count: count)] + entries).prefix(50))
        UserDefaults.standard.set(try? JSONEncoder().encode(all), forKey: key)
    }

    static var totalFreed: Int64 { entries.reduce(0) { $0 + $1.freed } }
}
