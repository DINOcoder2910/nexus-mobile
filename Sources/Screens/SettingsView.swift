import SwiftUI
import UniformTypeIdentifiers
import NexusCore

/// Settings: which data folder the app reads, and what it found there.
struct SettingsView: View {
    @Environment(NexusStore.self) private var store
    @State private var picking = false
    @State private var confirmSample = false
    @AppStorage(Days.dayStartKey) private var dayStart = 4

    var body: some View {
        let s = store.snapshot
        Form {
            Section {
                LabeledContent("Folder", value: store.folderName)
                if s.isDataFolder {
                    LabeledContent("Workstreams", value: "\(s.workstreams.count) in \(s.groups.count) groups")
                    LabeledContent("Tasks", value: "\(store.planning.open.count) open")
                    LabeledContent("Read", value: s.loadedAt.formatted(date: .omitted, time: .standard))
                } else {
                    Text("No Nexus data folder here yet (it needs a nexus.yaml).").foregroundStyle(.secondary)
                }
                if let why = s.readOnlyReason { Label(why, systemImage: "lock").foregroundStyle(.secondary) }
                Button("Read the folder again") { store.reload() }
            } header: { Text("Data folder") } footer: {
                Text("Nexus on the \(Device.name) works on the same plain files as on the laptop. Every change is a small edit to one tasks.yaml, so the laptop sees exactly what changed.")
            }

            Section {
                Button("Use a folder from Files…") { picking = true }
                if store.pickedFolder { Button("Go back to \(Device.defaultFolder)") { store.useDefaultFolder() } }
                if !s.isDataFolder && !store.pickedFolder { Button("Fill it with sample data to try the app") { confirmSample = true } }
            } footer: {
                Text("Sync (below) keeps this folder the same as the laptop's through the hub on the G14. You can also copy a data folder into \(Device.defaultFolder) with the Files app, or pick a folder another app keeps in sync.")
            }

            Section {
                NavigationLink {
                    ShortcutsView()
                } label: {
                    LabeledContent {
                        let n = ShortcutConflicts.errorCount(ShortcutConflicts.compute(ShortcutCenter.shared.ipad))
                        if n > 0 { Text(n == 1 ? "1 conflict" : "\(n) conflicts").foregroundStyle(.red) }
                    } label: {
                        Label("Shortcuts", systemImage: "keyboard")
                    }
                }
            } footer: {
                Text("Every key and gesture that does something in Nexus, on the iPad and on the laptop, and changing them.")
            }

            NotesSettings()

            SyncSettings()

            LaptopSettings()

            CalendarSettings()

            ReminderSettingsView()

            ShareSettings()

            ClaudeSettings()

            DuetChangesSection()

            UsageSettings()

            ClaudeChatSettings()

            TutorSettings()

            RecordingSettings()

            LiveActivitySettings()
            WidgetSettings() // the Home Screen widgets (WidgetShare.swift)

            if !s.problems.isEmpty {
                Section("Things to check") {
                    ForEach(s.problems) { p in
                        VStack(alignment: .leading) {
                            Text(p.file).font(.callout.monospaced())
                            Text(p.message).font(.nx(.caption)).foregroundStyle(.secondary)
                        }
                    }
                }
            }

            Section("About") {
                LabeledContent("Version", value: (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "?")
                // until this hour it is still the day before (a task ticked at 1 am lands on the evening's day), as on the laptop
                Picker("Day starts at", selection: Binding(get: { dayStart }, set: { h in
                    dayStart = h
                    Days.dayStartHour = h
                    store.reload()
                })) {
                    ForEach(Days.dayStartHours, id: \.self) { h in Text(h == 0 ? "Midnight" : "\(h):00").tag(h) }
                }
                .accessibilityIdentifier("settings-day-start")
            }
        }
        .navigationTitle("Settings")
        .fileImporter(isPresented: $picking, allowedContentTypes: [.folder]) { result in
            if case .success(let url) = result { store.useFolder(url) }
        }
        .confirmationDialog("Make a sample data folder here?", isPresented: $confirmSample) {
            Button("Make sample data") { store.makeSample() }
        } message: { Text("It writes a few example workstreams and tasks into \(store.folderName). It never overwrites a file.") }
    }
}

/// What the app shows before it has a data folder.
struct FolderSetupView: View {
    @Environment(NexusStore.self) private var store
    @State private var picking = false

    var body: some View {
        VStack(spacing: 22) {
            Image(systemName: "folder.badge.questionmark").font(.system(size: 54)).foregroundStyle(.secondary)
            Text("No data folder yet").font(.nx(.title, .semibold))
            Text("Nexus reads your plain files: the same data folder as on the laptop. Turn on **Sync** in Settings to download it from your hub, put a copy in **\(Device.defaultFolder)** with the Files app, pick a folder from Files, or try it with sample data first.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
                .frame(maxWidth: 520)
            HStack(spacing: 12) {
                Button("Try with sample data") { store.makeSample() }.buttonStyle(.borderedProminent)
                Button("Use a folder from Files…") { picking = true }.buttonStyle(.bordered)
                Button("Look again") { store.reload() }.buttonStyle(.bordered)
            }
            Text("Looking in: \(store.folderName)").font(.nx(.caption)).foregroundStyle(.tertiary)
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .navigationTitle("Nexus")
        .fileImporter(isPresented: $picking, allowedContentTypes: [.folder]) { result in
            if case .success(let url) = result { store.useFolder(url) }
        }
    }
}

/// Settings › Notes: which editor a board's typed blocks open in (the laptop's Settings › Notes "Rich-text editor").
struct NotesSettings: View {
    @AppStorage(RichEditor.settingKey) private var rich = true

    var body: some View {
        Section {
            Toggle("Rich-text editor", isOn: $rich)
        } header: { Text("Notes") } footer: {
            Text(rich ? "Blocks open in the laptop's editor: formatting shows as you type, and each block keeps the same file as on the laptop and in Google Docs."
                 : "Blocks open in the iPad's earlier editor. The files stay the same either way.")
        }
    }
}
