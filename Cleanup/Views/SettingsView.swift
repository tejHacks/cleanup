import AppKit
import SwiftUI

struct SettingsView: View {
    @AppStorage(Prefs.Keys.scheduleOn) private var scheduleOn = false
    @AppStorage(Prefs.Keys.frequency) private var frequency = Frequency.weekly.rawValue
    @AppStorage(Prefs.Keys.weekday) private var weekday = 1
    @AppStorage(Prefs.Keys.hour) private var hour = 10
    @AppStorage(Prefs.Keys.mode) private var mode = CleanMode.ask.rawValue
    @AppStorage(Prefs.Keys.staleDays) private var staleDays = 30
    @State private var roots = Prefs.roots
    @State private var error: String?

    var body: some View {
        Form {
            Section("Schedule") {
                Toggle("Check on a set date", isOn: $scheduleOn)
                Picker("How often", selection: $frequency) {
                    ForEach(Frequency.allCases) { Text($0.label).tag($0.rawValue) }
                }
                .disabled(!scheduleOn)
                if frequency == Frequency.weekly.rawValue {
                    Picker("Day", selection: $weekday) {
                        ForEach(1...7, id: \.self) { Text(Calendar.current.weekdaySymbols[$0 - 1]).tag($0) }
                    }
                    .disabled(!scheduleOn)
                }
                Picker("Time", selection: $hour) {
                    ForEach(0..<24, id: \.self) { Text(String(format: "%02d:00", $0)).tag($0) }
                }
                .disabled(!scheduleOn)
                Picker("When it runs", selection: $mode) {
                    ForEach(CleanMode.allCases) { Text($0.label).tag($0.rawValue) }
                }
                .pickerStyle(.radioGroup)
                .disabled(!scheduleOn)
                Text(mode == CleanMode.ask.rawValue
                     ? "Cleanup scans and sends you a notification. You review and clean yourself."
                     : "Cleanup moves rebuildable things (dependencies, builds, Xcode, Gradle, package caches) untouched for \(staleDays)+ days to the Trash. Downloads, app caches and emulators are never touched automatically.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if let error { Text(error).foregroundStyle(.red).font(.caption) }
            }

            Section("Rules") {
                Stepper("Stale after \(staleDays) days", value: $staleDays, in: 7...365, step: 7)
            }

            Section {
                ForEach(roots, id: \.self) { root in
                    HStack {
                        Image(systemName: "folder")
                        Text(root.replacingOccurrences(of: NSHomeDirectory(), with: "~"))
                        Spacer()
                        Button(role: .destructive) {
                            roots.removeAll { $0 == root }
                        } label: { Image(systemName: "minus.circle") }
                            .buttonStyle(.borderless)
                            .disabled(roots.count == 1)
                    }
                }
                Button("Add folder…") { addFolder() }
            } header: {
                Text("Folders to search for projects")
            } footer: {
                Text("System folders like Library and Pictures are skipped.").font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: 480)
        .onChange(of: scheduleOn) { applySchedule() }
        .onChange(of: frequency) { applySchedule() }
        .onChange(of: weekday) { applySchedule() }
        .onChange(of: hour) { applySchedule() }
        .onChange(of: roots) { Prefs.roots = roots }
    }

    private func applySchedule() {
        error = nil
        guard scheduleOn else { Schedule.remove(); return }
        Notifier.requestPermission()
        do {
            try Schedule.install(frequency: Frequency(rawValue: frequency) ?? .weekly, weekday: weekday, hour: hour)
        } catch {
            self.error = "Could not set the schedule: \(error.localizedDescription)"
        }
    }

    private func addFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = true
        if panel.runModal() == .OK {
            roots = Array(Set(roots + panel.urls.map(\.path))).sorted()
        }
    }
}
