import SwiftUI
import UniformTypeIdentifiers
import NexusCore

/// Settings: which data folder the app reads, and what it found there.
struct SettingsView: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.pushPage) private var pushPage
    @State private var picking = false
    @State private var confirmSample = false
    @AppStorage(Days.dayStartKey) private var dayStart = 4
    @State private var find = ""
    /// the part of Settings on screen (nil: all of it)
    @State private var part: String?

    /// Settings in six parts, so nothing is more than a tap and a short page away (it was one page, twenty screens long)
    private static let parts: [(name: String, icon: String, keys: Set<String>)] = [
        ("This app", "square.grid.2x2", ["folder", "shortcuts", "notes", "look", "about"]),
        ("Devices", "laptopcomputer.and.iphone", ["sync", "laptop", "share", "smarthome"]),
        ("Calendar", "calendar", ["calendar", "reminders"]),
        ("Claude", "sparkle", ["claude", "voice", "duet", "actions", "usage", "chat", "tutor"]),
        ("Recordings", "waveform", ["recordings"]),
        ("Widgets", "square.stack", ["live", "widgets"]),
    ]

    /// the words each section answers to, for the find field (as the laptop's Settings find): every word typed must be among them.
    /// Each section's words differ, so a section is found by its words in `all`
    private enum W {
        // (the words live in NexusCore SettingsFind.sections, so ⌘K's settings + Tab finds what this field finds)
        static let folder = SettingsFind.words(of: "folder")
        static let shortcuts = SettingsFind.words(of: "shortcuts")
        static let notes = SettingsFind.words(of: "notes")
        static let look = SettingsFind.words(of: "look")
        static let sync = SettingsFind.words(of: "sync")
        static let laptop = SettingsFind.words(of: "laptop")
        static let calendar = SettingsFind.words(of: "calendar")
        static let reminders = SettingsFind.words(of: "reminders")
        static let share = SettingsFind.words(of: "share")
        static let claude = SettingsFind.words(of: "claude")
        static let voice = SettingsFind.words(of: "voice")
        static let duet = SettingsFind.words(of: "duet")
        static let actions = SettingsFind.words(of: "actions")
        static let usage = SettingsFind.words(of: "usage")
        static let chat = SettingsFind.words(of: "chat")
        static let tutor = SettingsFind.words(of: "tutor")
        static let recordings = SettingsFind.words(of: "recordings")
        static let live = SettingsFind.words(of: "live")
        static let widgets = SettingsFind.words(of: "widgets")
        static let about = SettingsFind.words(of: "about")
        static let smarthome = SettingsFind.words(of: "smarthome")
        static let all = SettingsFind.sections.map(\.words)
    }
    /// a section shows when every word typed is among its words; with none matching as written, one typo off (SettingsFind)
    private func shows(_ words: String) -> Bool {
        guard let i = W.all.firstIndex(of: words) else { return true }
        if find.isEmpty, let part, let p = Self.parts.first(where: { $0.name == part }) { return p.keys.contains(SettingsFind.sections[i].key) }
        return SettingsFind.shown(find, W.all)[i]
    }

    private func takeFind() {
        guard let q = store.settingsFind else { return }
        part = nil
        store.settingsFind = nil
        find = q
    }

    private var partsBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                partChip(nil, "All", nil)
                ForEach(Self.parts, id: \.name) { p in partChip(p.name, p.name, p.icon) }
            }
            .padding(.horizontal, 16).padding(.vertical, 8)
        }
        .background(Kit.page)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("settings-parts")
    }

    private func partChip(_ id: String?, _ name: String, _ icon: String?) -> some View {
        let on = part == id
        return Button { withAnimation(Kit.snap) { part = id } } label: {
            HStack(spacing: 6) {
                if let icon { Image(systemName: icon).font(.system(size: 13, weight: .medium)) }
                Text(name).font(.nx(.subheadline, .medium)).lineLimit(1)
            }
            .foregroundStyle(on ? Theme.accent : Kit.ink)
            .padding(.horizontal, 12).frame(height: 34)
            .background(on ? Kit.accentWash : Kit.hover, in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier("settings-part-" + (id ?? "all"))
    }

    /// On the iPad a page of the stack's path, so Cmd+click opens it in a new tab (as StudyPageRow's link)
    @ViewBuilder
    private func voiceLink<L: View>(@ViewBuilder _ label: () -> L) -> some View {
        if pushPage != nil, !Device.isPhone {
            NavigationLink(value: Screen.voice, label: label)
        } else {
            NavigationLink(destination: { MyVoiceView() }, label: label)
        }
    }

    var body: some View {
        let s = store.snapshot
        Form {
            if shows(W.smarthome) { Section {
                NavigationLink { SmartHomeView() } label: { Label("Smart home", systemImage: "lightbulb") }
                    .accessibilityIdentifier("settings-smarthome")
            } footer: {
                Text("Your lights on your home Wi-Fi, schedules and the wake-up light, through the G14.")
            } }

            if shows(W.folder) { Section {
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
            } }

            if shows(W.shortcuts) { Section {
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
            } }

            if shows(W.notes) { NotesSettings() }

            if shows(W.look) { GlassSettings() }

            if shows(W.sync) { SyncSettings() }

            if shows(W.laptop) { LaptopSettings() }

            if shows(W.calendar) { CalendarSettings() }

            if shows(W.reminders) { ReminderSettingsView() }

            if shows(W.share) { ShareSettings() }

            if shows(W.claude) { ClaudeSettings() }

            if shows(W.voice), s.isDataFolder { Section {
                voiceLink { Label("My writing voice", systemImage: "text.quote") }.accessibilityIdentifier("settings-voice")
            } footer: {
                Text("What you send reads like you, not like AI: your tones, the words you never use, and Claude writing and checking drafts in your voice.")
            } }

            // What Claude did and your Actions moved out of Settings into History (Dec 10 2026): one line here opens it on Claude
            if shows(W.duet) || shows(W.actions) { Section {
                NavigationLink { ActionsView(start: .claude) } label: { Label("What Claude did", systemImage: "clock.arrow.circlepath") }
                    .accessibilityIdentifier("settings-history")
            } footer: {
                Text("Every change a Claude made, beside yours and each Nexus update, is in History (the sidebar; More on the iPhone), each with Undo.")
            } }

            if shows(W.usage) { UsageSettings() }

            if shows(W.chat) { ClaudeChatSettings() }

            if shows(W.tutor) { TutorSettings() }

            if shows(W.recordings) { RecordingSettings() }

            if shows(W.live) { LiveActivitySettings() }
            if shows(W.widgets) { WidgetSettings() } // the Home Screen widgets (WidgetShare.swift)

            if !W.all.contains(where: { shows($0) }) {
                Section { Text("No setting has that.").foregroundStyle(.secondary).accessibilityIdentifier("settings-none") }
            }

            if !s.problems.isEmpty && part == nil {
                Section("Things to check") {
                    ForEach(s.problems) { p in
                        VStack(alignment: .leading) {
                            Text(p.file).font(.callout.monospaced())
                            Text(p.message).font(.nx(.caption)).foregroundStyle(.secondary)
                        }
                    }
                }
            }

            if shows(W.about) { Section("About") {
                LabeledContent("Version", value: (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "?")
                // the sideloaded install's last day (Sources/Common/ThisInstall.swift)
                InstallUntilRow()
                // until this hour it is still the day before (a task ticked at 1 am lands on the evening's day), as on the laptop
                Picker("Day starts at", selection: Binding(get: { dayStart }, set: { h in
                    dayStart = h
                    Days.dayStartHour = h
                    store.reload()
                })) {
                    ForEach(Days.dayStartHours, id: \.self) { h in Text(h == 0 ? "Midnight" : "\(h):00").tag(h) }
                }
                .accessibilityIdentifier("settings-day-start")
            } }
        }
        .navigationTitle("Settings")
        // in the bar: the parts' bar under it left a large title's room empty, with no title in it
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .top, spacing: 0) { if find.isEmpty { partsBar } }
        .searchable(text: $find, prompt: "Find a setting")
        // ⌘K's settings + Tab: the words it was opened with
        .onAppear { takeFind() }
        .onChange(of: store.settingsFind) { _, _ in takeFind() }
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
                Button("Try with sample data") { store.makeSample() }.mainButton()
                Button("Use a folder from Files…") { picking = true }.softButton()
                Button("Look again") { store.reload() }.softButton()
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
