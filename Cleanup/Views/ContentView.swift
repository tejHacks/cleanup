import SwiftUI

enum Pane: Hashable {
    case overview
    case category(Category)
}

struct ContentView: View {
    @Environment(Store.self) private var store
    @State private var confirming = false

    var body: some View {
        @Bindable var store = store
        NavigationSplitView {
            List(selection: $store.pane) {
                Label("Overview", systemImage: "gauge.with.dots.needle.33percent").tag(Pane.overview)
                Section("Found") {
                    ForEach(Category.allCases) { c in
                        HStack {
                            Label(c.title, systemImage: c.symbol)
                            Spacer()
                            if let r = store.result, r.total(in: c) > 0 {
                                Text(Format.bytes(r.total(in: c)))
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .tag(Pane.category(c))
                    }
                }
            }
            .navigationSplitViewColumnWidth(min: 230, ideal: 250)
            .scrollContentBackground(Snapshot.active ? .hidden : .automatic)
            .background(Snapshot.active ? Color(nsColor: .windowBackgroundColor) : .clear)
        } detail: {
            Group {
                switch store.pane ?? .overview {
                case .overview: OverviewView(section: $store.pane)
                case .category(let c): CategoryView(category: c)
                }
            }
            .safeAreaInset(edge: .bottom) { if !store.selected.isEmpty { cleanBar } }
        }
        .toolbar {
            ToolbarItem {
                Button {
                    Task { await store.scan() }
                } label: {
                    if store.scanning { ProgressView().controlSize(.small) } else { Label("Scan again", systemImage: "arrow.clockwise") }
                }
                .help("Scan again")
                .disabled(store.scanning)
            }
        }
        .confirmationDialog("Move \(store.selected.count) items to the Trash?", isPresented: $confirming) {
            Button("Move to Trash (\(Format.bytes(store.selectedSize)))", role: .destructive) {
                Task { await store.cleanSelected() }
            }
        } message: {
            Text("They go to the Trash first, so you can put anything back. Empty the Trash to free the space.")
        }
    }

    private var cleanBar: some View {
        HStack {
            Text("\(store.selected.count) selected · \(Format.bytes(store.selectedSize))")
                .font(.headline.monospacedDigit())
            Spacer()
            Button("Deselect all") { store.selected.removeAll() }
            Button("Move to Trash") { confirming = true }
                .buttonStyle(.borderedProminent)
                .tint(.red)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .background(Color(nsColor: .windowBackgroundColor))
        .overlay(alignment: .top) { Divider() }
    }
}

// MARK: - Overview

struct OverviewView: View {
    @Environment(Store.self) private var store
    @Binding var section: Pane?
    @AppStorage(Prefs.Keys.scheduleOn) private var scheduleOn = false
    @AppStorage(Prefs.Keys.frequency) private var frequency = Frequency.weekly.rawValue
    @AppStorage(Prefs.Keys.weekday) private var weekday = 1
    @AppStorage(Prefs.Keys.hour) private var hour = 10

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                header
                if let outcome = store.lastOutcome { freedBanner(outcome) }
                if store.scanning && store.result == nil {
                    HStack(spacing: 12) {
                        ProgressView().controlSize(.small)
                        Text(store.status).foregroundStyle(.secondary)
                    }
                } else if let r = store.result {
                    breakdown(r)
                }
                scheduleCard
            }
            .padding(32)
            .frame(maxWidth: 760, alignment: .leading)
        }
    }

    private var header: some View {
        let used = store.disk.total - store.disk.free
        let fraction = store.disk.total > 0 ? Double(used) / Double(store.disk.total) : 0
        return HStack(alignment: .center, spacing: 28) {
            ZStack {
                Circle().stroke(.quaternary, lineWidth: 14)
                Circle()
                    .trim(from: 0, to: fraction)
                    .stroke(fraction > 0.85 ? Color.red : fraction > 0.7 ? .orange : .accentColor, style: StrokeStyle(lineWidth: 14, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                VStack(spacing: 0) {
                    Text("\(Int(fraction * 100))%").font(.title.bold().monospacedDigit())
                    Text("used").font(.caption).foregroundStyle(.secondary)
                }
            }
            .frame(width: 120, height: 120)

            VStack(alignment: .leading, spacing: 6) {
                Text("\(Format.bytes(store.disk.free)) free")
                    .font(.system(size: 34, weight: .bold))
                Text("of \(Format.bytes(store.disk.total)) on this Mac")
                    .foregroundStyle(.secondary)
                if let r = store.result {
                    Text("Cleanup can free up to **\(Format.bytes(r.total))**")
                        .font(.title3)
                        .padding(.top, 6)
                }
            }
        }
    }

    private func freedBanner(_ o: Cleaner.Outcome) -> some View {
        HStack {
            Image(systemName: "checkmark.circle.fill").foregroundStyle(.green).font(.title2)
            VStack(alignment: .leading) {
                Text("Moved \(o.removed) items (\(Format.bytes(o.freed))) to the Trash").font(.headline)
                Text("Empty the Trash to get the space back.").foregroundStyle(.secondary)
            }
            Spacer()
            Button("Empty Trash…") { store.emptyTrash() }
        }
        .padding(16)
        .background(.green.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
    }

    private func breakdown(_ r: ScanResult) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("What's taking space").font(.title2.bold())
                Spacer()
                Button("Select safe items") { store.selectSafe() }
                    .help("Rebuildable things untouched for \(Prefs.staleDays)+ days")
            }
            ForEach(Category.allCases.filter { r.total(in: $0) > 0 }.sorted { r.total(in: $0) > r.total(in: $1) }) { c in
                Button {
                    section = .category(c)
                } label: {
                    HStack(spacing: 14) {
                        Image(systemName: c.symbol)
                            .font(.title3)
                            .frame(width: 36, height: 36)
                            .background(.quaternary, in: RoundedRectangle(cornerRadius: 9))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(c.title).font(.headline)
                            Text("\(r.items(in: c).count) \(r.items(in: c).count == 1 ? "item" : "items")\(c.autoCleanable ? " · safe to rebuild" : "")")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(Format.bytes(r.total(in: c))).font(.headline.monospacedDigit())
                        Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                    }
                    .padding(12)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .background(.background.secondary, in: RoundedRectangle(cornerRadius: 12))
            }
        }
    }

    private var scheduleCard: some View {
        HStack {
            Image(systemName: "calendar.badge.clock").font(.title2).foregroundStyle(Color.accentColor)
            VStack(alignment: .leading, spacing: 2) {
                Text("Scheduled clean").font(.headline)
                Text(scheduleOn
                     ? Schedule.describe(frequency: Frequency(rawValue: frequency) ?? .weekly, weekday: weekday, hour: hour)
                     : "Off. Turn it on to have Cleanup check for you on a set date.")
                    .foregroundStyle(.secondary)
            }
            Spacer()
            SettingsLink { Text("Set up…") }
        }
        .padding(16)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 12))
    }
}

// MARK: - Category

struct CategoryView: View {
    @Environment(Store.self) private var store
    let category: Category
    @State private var sort = [KeyPathComparator(\Item.size, order: .reverse)]

    var body: some View {
        let items = (store.result?.items(in: category) ?? []).sorted(using: sort)
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline) {
                    Text(category.title).font(.largeTitle.bold())
                    Spacer()
                    Text(Format.bytes(items.reduce(0) { $0 + $1.size })).font(.title2.monospacedDigit()).foregroundStyle(.secondary)
                }
                Text(category.blurb).foregroundStyle(.secondary)
                HStack {
                    Button("Select all") { store.select(items) }
                    Button("Select stale (\(Prefs.staleDays)+ days)") { store.select(items.filter { $0.isStale(days: Prefs.staleDays) }) }
                    Button("Clear") { store.deselect(items) }
                }
                .controlSize(.small)
                .padding(.top, 4)
            }
            .padding(24)

            if items.isEmpty {
                ContentUnavailableView("Nothing here", systemImage: "checkmark.seal", description: Text("No \(category.title.lowercased()) worth cleaning."))
            } else {
                Table(items, sortOrder: $sort) {
                    TableColumn("") { item in
                        Toggle("", isOn: Binding(get: { store.selected.contains(item.id) }, set: { _ in store.toggle(item) }))
                            .labelsHidden()
                    }
                    .width(24)
                    TableColumn("Name", value: \.name) { item in
                        VStack(alignment: .leading, spacing: 1) {
                            Text(item.note.isEmpty ? item.name : item.note).fontWeight(.medium)
                            Text(item.url.path.replacingOccurrences(of: NSHomeDirectory(), with: "~"))
                                .font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                        }
                    }
                    TableColumn("Last used", value: \.sortDate) { item in
                        Text(Format.age(item.lastUsed))
                            .foregroundStyle(item.isStale(days: Prefs.staleDays) ? .secondary : .primary)
                    }
                    .width(110)
                    TableColumn("Size", value: \.size) { item in
                        Text(Format.bytes(item.size)).monospacedDigit()
                    }
                    .width(90)
                }
                .contextMenu(forSelectionType: Item.ID.self) { ids in
                    if let id = ids.first, let item = items.first(where: { $0.id == id }) {
                        Button("Show in Finder") { store.reveal(item) }
                    }
                } primaryAction: { ids in
                    if let id = ids.first, let item = items.first(where: { $0.id == id }) { store.reveal(item) }
                }
            }
        }
    }
}

extension Item {
    var sortDate: Date { lastUsed ?? .distantPast }
}

// MARK: - Menu bar

struct MenuBarView: View {
    @Environment(Store.self) private var store
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Text("\(Format.bytes(store.disk.free)) free")
        if let r = store.result { Text("\(Format.bytes(r.total)) can be cleaned") }
        Divider()
        Button("Open Cleanup") {
            openWindow(id: "main")
            NSApp.activate()
        }
        Button("Scan now") { Task { await store.scan() } }
        Divider()
        Button("Quit") { NSApp.terminate(nil) }
    }
}
