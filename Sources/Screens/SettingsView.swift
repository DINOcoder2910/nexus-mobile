import SwiftUI
import UniformTypeIdentifiers
import NexusCore

/// Settings (Dec 23 2026, the laptop's "calmest screen"): it opens on what needs him, each with the one press that fixes it, or one
/// line when all is well. Under it the sections in a few named groups: on a wide iPad a list with the chosen section beside it, on the
/// iPhone and in a narrow window rows that each open a page. The rules are NexusCore's SettingsNeeds and SettingsGroups.
struct SettingsView: View {
    @Environment(NexusStore.self) private var store
    @Environment(SyncService.self) private var sync
    @Environment(CalendarStore.self) private var cal
    @Environment(ReminderCenter.self) private var reminders
    @Environment(\.horizontalSizeClass) private var size
    @State private var find = ""
    /// the section beside the list (wide only; nil: the first that needs him)
    @State private var chosen: String?
    @State private var width: CGFloat?
    /// counted once the screen is up: comparing every key with every other takes a moment
    @State private var clashes: Int?

    /// the sections that open a screen of their own
    static let apart: Set<String> = ["smarthome", "shortcuts", "voice", "duet"]

    /// room for the list and a section side by side; never on the iPhone, nor in a narrow window or beside the sidebar held upright
    private var wide: Bool { !Device.isPhone && size == .regular && (width ?? 1000) >= 680 }

    var body: some View {
        let facts = SettingsFacts.now(store: store, sync: sync, calendar: cal, reminders: reminders, clashes: clashes)
        let needs = SettingsNeeds.needs(facts, now: Date())
        let marks = SettingsNeeds.marks(facts, needs: needs)
        let line = SettingsNeeds.line(facts, needs: needs)
        Group {
            if wide {
                beside(needs, marks, line)
            } else if find.isEmpty {
                pages(needs, marks, line)
            } else {
                SettingsForm(keys: foundKeys)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Kit.page)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .navigationTitle("Settings")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $find, placement: Device.isPhone ? .navigationBarDrawer(displayMode: .always) : .automatic, prompt: "Find a setting")
        // ⌘K's settings + Tab: the words it was opened with
        .onAppear { takeFind() }
        .onChange(of: store.settingsFind) { _, _ in takeFind() }
        .task {
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            clashes = ShortcutConflicts.errorCount(ShortcutConflicts.compute(ShortcutCenter.shared.ipad))
        }
    }

    private func takeFind() {
        guard let q = store.settingsFind else { return }
        store.settingsFind = nil
        find = q
    }

    /// every section the words find, together
    private var foundKeys: Set<String> { Set(SettingsFind.found(find).map(\.key)) }

    /// the iPad: what needs him across the top, the list, and the section beside it
    private func beside(_ needs: [SettingsNeeds.Need], _ marks: [String: SettingsNeeds.Mark], _ line: String) -> some View {
        let open: String = chosen ?? SettingsGroups.start(needs, apart: Self.apart)
        return VStack(spacing: 0) {
            if find.isEmpty {
                SettingsHead(needs: needs, line: line, most: 3, wide: true) { chosen = $0 }
                    .padding(.horizontal, 24).padding(.top, 12).padding(.bottom, 8)
            }
            HStack(spacing: 0) {
                ScrollView {
                    SettingsList(groups: SettingsGroups.found(find), marks: marks, open: find.isEmpty ? open : nil) { key in
                        // (a section picked while finding: that one alone)
                        find = ""
                        chosen = key
                    }
                    .padding(.horizontal, 12).padding(.vertical, 8)
                }
                .accessibilityIdentifier("settings-parts")
                .frame(width: 272)
                SettingsForm(keys: find.isEmpty ? [open] : foundKeys)
                    .id(find.isEmpty ? open : "found")
            }
        }
        // (the section stays put when its need is met)
        .onAppear { if chosen == nil { chosen = open } }
    }

    /// the iPhone and a narrow window: what needs him, then the groups' rows
    private func pages(_ needs: [SettingsNeeds.Need], _ marks: [String: SettingsNeeds.Mark], _ line: String) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                SettingsHead(needs: needs, line: line, most: 4, wide: false) { _ in }
                SettingsList(groups: SettingsGroups.all, marks: marks, open: nil, pick: nil)
            }
            .padding(.horizontal, 20).padding(.top, 12).padding(.bottom, 24)
        }
        .accessibilityIdentifier("settings-parts")
    }
}

/// One section on a page of its own.
struct SettingsPage: View {
    let key: String

    var body: some View {
        SettingsForm(keys: [key])
            .navigationTitle(SettingsFind.name(of: key))
            .navigationBarTitleDisplayMode(.inline)
            .titleOnScroll(SettingsFind.name(of: key), on: !Self.otherHead.contains(key))
    }

    /// pages whose first heading isn't the page's own name, so the bar says it from the start
    private static let otherHead: Set<String> = ["live", "share", "folder"]
}

/// Sections' settings on the page itself: words left, control right, a line between.
struct SettingsForm: View {
    let keys: Set<String>

    var body: some View {
        Form { SettingsSections(keys: keys).listRowBackground(Kit.page) }
    }
}

/// Settings' sections, those in `keys`, in one order.
struct SettingsSections: View {
    let keys: Set<String>

    /// (tools/viewmap/gen.mjs reads each `if shows(W.…)`; the words that find them live in NexusCore SettingsFind.sections)
    private enum W {
        static let folder = "folder", shortcuts = "shortcuts", homeicons = "homeicons", notes = "notes", look = "look", about = "about"
        static let sync = "sync", laptop = "laptop", share = "share", smarthome = "smarthome"
        static let calendar = "calendar", reminders = "reminders", live = "live", widgets = "widgets"
        static let claude = "claude", voice = "voice", duet = "duet", actions = "actions", usage = "usage", chat = "chat", tutor = "tutor", recordings = "recordings"
    }
    private func shows(_ key: String) -> Bool { keys.contains(key) }

    var body: some View {
        day
        connected
        claude
        app
        if keys.isEmpty {
            Section { Text("No setting has that.").foregroundStyle(.secondary).accessibilityIdentifier("settings-none") }
        }
    }

    @ViewBuilder private var day: some View {
        if shows(W.calendar) { CalendarSettings() }
        if shows(W.reminders) { ReminderSettingsView() }
        if shows(W.live) { LiveActivitySettings() }
        if shows(W.widgets) { WidgetSettings() } // the Home Screen widgets (WidgetShare.swift)
    }

    @ViewBuilder private var connected: some View {
        if shows(W.sync) { SyncSettings() }
        if shows(W.laptop) { LaptopSettings() }
        if shows(W.share) { ShareSettings() }
        if shows(W.smarthome) { Section {
            NavigationLink { SmartHomeView() } label: { Label("Smart home", systemImage: "lightbulb") }
                .accessibilityIdentifier("settings-smarthome")
        } footer: {
            Text("Your lights on your home Wi-Fi, schedules and the wake-up light, through the G14.")
        } }
    }

    @ViewBuilder private var claude: some View {
        if shows(W.claude) { ClaudeSettings() }
        if shows(W.chat) { ClaudeChatSettings() }
        if shows(W.tutor) { TutorSettings() }
        if shows(W.recordings) { RecordingSettings() }
        if shows(W.usage) { UsageSettings() }
        if shows(W.voice) { Section {
            VoiceSettingsLink { Label("My writing voice", systemImage: "text.quote") }.accessibilityIdentifier("settings-voice")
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
    }

    @ViewBuilder private var app: some View {
        if shows(W.look) {
            LayoutSettings() // Sources/Kit/LayoutMode.swift
            GlassSettings()
        }
        if shows(W.notes) { NotesSettings() }
        if shows(W.shortcuts) { Section {
            NavigationLink { ShortcutsView() } label: { Label("Shortcuts", systemImage: "keyboard") }
        } footer: {
            Text("Every key and gesture that does something in Nexus, on the iPad and on the laptop, and changing them.")
        } }
        if shows(W.homeicons) { HomeIconsSettings() } // Sources/HomeIcons
        if shows(W.folder) { FolderSettings() }
        if shows(W.about) { AboutSettings() }
    }
}

/// Settings › Data folder: which folder the app reads, and what it found there.
struct FolderSettings: View {
    @Environment(NexusStore.self) private var store
    @State private var picking = false
    @State private var confirmSample = false

    var body: some View {
        let s = store.snapshot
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
                .fileImporter(isPresented: $picking, allowedContentTypes: [.folder]) { result in
                    if case .success(let url) = result { store.useFolder(url) }
                }
            if store.pickedFolder { Button("Go back to \(Device.defaultFolder)") { store.useDefaultFolder() } }
            if !s.isDataFolder && !store.pickedFolder {
                Button("Fill it with sample data to try the app") { confirmSample = true }
                    .confirmationDialog("Make a sample data folder here?", isPresented: $confirmSample) {
                        Button("Make sample data") { store.makeSample() }
                    } message: { Text("It writes a few example workstreams and tasks into \(store.folderName). It never overwrites a file.") }
            }
        } footer: {
            Text("Sync keeps this folder the same as the laptop's through the hub on the G14. You can also copy a data folder into \(Device.defaultFolder) with the Files app, or pick a folder another app keeps in sync.")
        }
    }
}

/// Settings › About: the version, how long this install works, and when a day starts.
struct AboutSettings: View {
    @Environment(NexusStore.self) private var store
    @AppStorage(Days.dayStartKey) private var dayStart = 4

    var body: some View {
        Section("About") {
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
            NavigationLink { PartsGallery() } label: { Label("Parts", systemImage: "square.on.circle") }
                .accessibilityIdentifier("settings-parts")
        }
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
                 : "Blocks open in the \(Device.name)'s earlier editor. The files stay the same either way.")
        }
    }
}
