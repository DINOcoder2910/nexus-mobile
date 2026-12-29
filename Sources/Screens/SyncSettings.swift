import SwiftUI
import NexusCore

/// Settings › Sync: the hub's address and token, this iPad's name, on and off, where things stand, and the questions sync
/// asks (how to start the first time, files that would be deleted). The sections sit inside SettingsView's Form.
struct SyncSettings: View {
    @Environment(SyncService.self) private var sync
    @Environment(NexusStore.self) private var store
    /// With the Duo shut's rows, loaded here on a row that is always there (a .task on its own empty section would never run)
    @State private var duoJobs: [DuoShutSection.Job] = []
    /// where the laptop's hub would answer (its device file), for StandbySection
    @State private var laptopHub: String?
    @State private var fixes: [SyncFixesSection.Fix] = []
    /// What runs on the G14 (G14Section), looked at once a minute while Settings is open
    @State private var g14 = G14Section.Look()

    var body: some View {
        // what needs him, before the settings: as a card with its press, or as the question itself
        SettingsNeedsHere("sync")
        switch sync.status {
        case .choose(let s): firstSync(s)
        case .paused(let paths): paused(paths)
        case .notDataFolder: missingFolder
        default: EmptyView()
        }

        // (Settings' "See them" opens this page for these)
        if !sync.conflictCopies.isEmpty {
            Section {
                ForEach(sync.conflictCopies, id: \.self) { path in
                    Text(path).font(.callout.monospaced()).textSelection(.enabled)
                }
            } header: {
                SectionTitle(title: "Conflict copies", count: sync.conflictCopies.count)
            } footer: {
                Text("When the same lines changed on two devices, the hub keeps one version and saves the other beside it with “(conflict …)” in its name. The laptop sorts most of these out by itself within a couple of minutes (Fixed by itself, below); any it can’t decide wait in the laptop’s Settings › Sync.")
            }
        }

        if !sync.problems.isEmpty {
            Section {
                ForEach(sync.problems, id: \.self) { p in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(p.path).font(.callout.monospaced())
                        Text(p.message).font(.nx(.caption)).foregroundStyle(.secondary)
                    }
                }
            } header: {
                SectionTitle(title: "Not synced", count: sync.problems.count)
            }
        }

        Section {
            LabeledContent("Hub address") {
                TextField("Hub address", text: Binding(get: { sync.hubAddress }, set: { sync.setHubAddress($0) }),
                          prompt: Text(verbatim: "http://100.x.y.z:8743"))
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .multilineTextAlignment(.trailing)
            }
            .task { laptopHub = await StandbySection.load(folder: store.folder, me: sync.thisDevice) }
            .task { duoJobs = await DuoShutSection.load(folder: store.folder); fixes = await SyncFixesSection.load(folder: store.folder) }
            LabeledContent("Hub token") {
                SecureField("Hub token", text: Binding(get: { sync.token }, set: { sync.setToken($0) }), prompt: Text("Paste it here"))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .multilineTextAlignment(.trailing)
            }
            .task {
                while !Task.isCancelled {
                    g14 = await G14Section.load()
                    try? await Task.sleep(for: .seconds(60))
                }
            }
            LabeledContent("This device's name") {
                TextField("This device's name", text: Binding(get: { sync.deviceName }, set: { sync.setDeviceName($0) }), prompt: Text(Device.name))
                    .autocorrectionDisabled()
                    .multilineTextAlignment(.trailing)
            }
            Toggle("Sync with the hub", isOn: Binding(get: { sync.enabled }, set: { sync.setEnabled($0) }))
            if sync.enabled {
                // (what stopped it is said at the top)
                if !saidAbove {
                    LabeledContent("Status") {
                        Text(sync.statusText).foregroundStyle(sync.statusColor).multilineTextAlignment(.trailing)
                    }
                }
                if let last = sync.lastSynced {
                    LabeledContent("Last synced") { Text(last, format: .relative(presentation: .named)) }
                }
                if case .offline = sync.status, sync.waitingHere > 0 {
                    LabeledContent("Waiting here") { Text(sync.waitingHere == 1 ? "1 change" : "\(sync.waitingHere) changes") }
                }
                if sync.hubImpl == "rust" {
                    // the Rust hub (the Nexus repo's docs/sync.md): it tells this device the moment something changes
                    LabeledContent("Hub") { Text("New hub, live changes") }
                }
                Button("Sync now") { sync.syncNow() }.disabled(!sync.isSetUp)
                SyncActivityButton()
            }
        } header: {
            SettingsHeading("Sync", key: "sync")
        } footer: {
            Text("Keeps this \(Device.name)'s data folder the same as the laptop's, through the hub on the G14. The address and token come from the hub's first start (Tailscale's address works anywhere, the home network's at home). The device name goes into the name of a conflict copy made from this \(Device.name).")
        }

        StandbySection(laptop: laptopHub)

        if let moved = sync.movedAside {
            Section {
                Label("This \(Device.name)'s old files are in On My \(Device.name) › Nexus › \(moved).", systemImage: "folder")
                    .foregroundStyle(.secondary)
            }
        }

        SyncFixesSection(fixes: fixes)

        DuoShutSection(jobs: duoJobs)
        G14Section(look: g14)
    }

    private var saidAbove: Bool {
        switch sync.status {
        case .problem, .notSetUp, .hubEmpty, .choose, .paused, .notDataFolder: return true
        default: return false
        }
    }

    private func firstSync(_ s: FirstSyncSummary) -> some View {
        Section {
            Text(summary(s))
            if sync.canMoveAside {
                Button { sync.useHubCopy() } label: {
                    choice("Use the hub's copy (recommended)",
                           "Moves this \(Device.name)'s folder aside to “nexus-data before sync …” in On My \(Device.name) › Nexus (nothing is deleted), then downloads everything from the hub.")
                }
                .disabled(sync.working)
            }
            if s.localIsDataFolder {
                Button { sync.mergeWithThisIPad() } label: {
                    choice("Merge with this \(Device.name)'s files",
                           "Files only on this \(Device.name) go to the hub. Where a file differs, this \(Device.name) takes the hub's version and keeps its own beside it as a conflict copy.")
                }
                .disabled(sync.working)
            }
            if !sync.canMoveAside && !s.localIsDataFolder {
                Text("This folder was picked from Files and isn't a Nexus data folder. Empty it in Files, or go back to \(Device.defaultFolder), to download the hub's copy.")
                    .foregroundStyle(.secondary)
            }
        } header: {
            Text("How to start syncing")
        }
    }

    private func paused(_ paths: [String]) -> some View {
        Section {
            Text("\(paths.count) files are gone from this \(Device.name)'s folder. Sync stopped so they aren't deleted on the hub and the laptop too.")
            Button("Bring them back from the hub") { sync.bringBack() }.disabled(sync.working)
            Button("Delete them everywhere", role: .destructive) { sync.deleteOnHubToo() }.disabled(sync.working)
            DisclosureGroup("Show the files") {
                ForEach(paths, id: \.self) { Text($0).font(.caption.monospaced()) }
            }
        } header: {
            Text("Paused: \(paths.count) files would be deleted")
        }
    }

    private var missingFolder: some View {
        Section {
            Text("The data folder has no nexus.yaml, so sync isn't changing anything (an empty or missing folder must never look like “everything was deleted”).")
            Button("Download the data folder from the hub") { sync.useHubCopy() }.disabled(sync.working)
        } footer: {
            Text("Anything still in the folder is moved aside first, into a folder named “… before sync” beside it.")
        }
    }

    private func choice(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).fontWeight(.semibold)
            Text(detail).font(.nx(.caption)).foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
    }

    private func summary(_ s: FirstSyncSummary) -> String {
        var parts = ["This \(Device.name)'s folder has \(s.localFiles) files and the hub has \(s.hubFiles)."]
        if s.differ > 0 { parts.append(s.differ == 1 ? "1 file is different." : "\(s.differ) files are different.") }
        if s.onlyHere > 0 { parts.append(s.onlyHere == 1 ? "1 file is only on this \(Device.name)." : "\(s.onlyHere) files are only on this \(Device.name).") }
        if !s.localIsDataFolder { parts.append("This folder has no nexus.yaml, so it isn't a Nexus data folder.") }
        return parts.joined(separator: " ")
    }
}

/// If the G14 is away: one press to sync through the laptop's own hub, one press back (NexusCore StandbyHub, the Nexus repo's docs/sync.md
/// "The laptop as standby hub"). Shown only when a laptop has said where its hub would answer. Nothing switches by itself.
struct StandbySection: View {
    let laptop: String?
    @Environment(SyncService.self) private var sync

    var body: some View {
        switch sync.standbyOffer(laptop) {
        case .none: EmptyView()
        case .useLaptop(let address): toLaptop(address)
        case .backToG14(let address): back(address)
        }
    }

    private var asking: Bool { sync.standbyStep == .asking }

    private func toLaptop(_ address: String) -> some View {
        Section {
            press(asking ? "Asking the laptop…" : "Sync through the laptop", id: "standby-laptop") { await sync.syncThroughLaptop(address) }
            if sync.standbyStep == .laptopSilent {
                said("The laptop’s hub didn’t answer, so nothing changed. Check that the laptop is awake and “This laptop is the hub” is on, then try again.")
            } else if sync.standbyStep == .laptopRefused {
                said("The laptop’s hub answered but didn’t take this \(Device.name)’s token, so nothing changed.")
            }
        } header: {
            Text("If the G14 is away")
        } footer: {
            Text("First turn on “This laptop is the hub” on the laptop, in Settings › Sync. The laptop has to be awake.")
        }
    }

    private func back(_ address: String) -> some View {
        Section {
            Label("Syncing through the laptop", systemImage: "laptopcomputer")
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("standby-on")
            press(asking ? "Asking the G14…" : "Back to the G14", id: "standby-back") { await sync.backToG14(address) }
            if sync.standbyStep == .g14Silent || sync.standbyStep == .g14Refused {
                said(sync.standbyStep == .g14Silent ? "The G14 didn’t answer, so nothing changed."
                     : "The G14 answered but didn’t take this \(Device.name)’s token, so nothing changed.")
                press("Go back anyway", id: "standby-anyway") { await sync.backToG14(address, anyway: true) }
            }
        } header: {
            Text("If the G14 is away")
        } footer: {
            Text("This \(Device.name) syncs only while the laptop is awake. If it asks how to start syncing, choose “Merge with this \(Device.name)’s files”: nothing is lost.")
        }
    }

    private func press(_ title: String, id: String, _ act: @escaping () async -> Void) -> some View {
        Button { Task { await act() } } label: {
            HStack {
                Text(title)
                Spacer(minLength: 8)
                if asking { ProgressView() }
            }
        }
        .disabled(asking)
        .accessibilityLabel(title)
        .accessibilityIdentifier(id)
    }

    private func said(_ words: String) -> some View {
        Text(words).font(.nx(.callout)).foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier("standby-said")
    }

    static func load(folder: URL, me: String) async -> String? {
        if SyncService.testStandby != nil { return SyncService.StandbyTest.laptop }
        return await Task.detached(priority: .utility) { StandbyHub.known(DeviceLink.all(folder), me: me) }.value
    }
}

/// With the Duo shut (the laptop's Settings › Sync): what the G14 last did for this iPad (the plan usage, the Atlas copy, Schoology
/// homework into tasks) and when, from the files those jobs keep (nexus `desktop/backend` elsewhere.rs through SharedBackend).
struct DuoShutSection: View {
    let jobs: [Job]

    struct Job: Identifiable, Equatable { var id: String; var label: String; var line: String }

    var body: some View {
        if !jobs.isEmpty {
            Section {
                ForEach(jobs) { j in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(j.label).font(.nx(.body))
                        Text(j.line).font(.nx(.caption)).foregroundStyle(.secondary)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("sync-job-\(j.id)")
                }
            } header: { Text("With the Duo shut") } footer: { Text("What keeps this \(Device.name) going while the laptop is closed, and who did it last.") }
        }
    }

    static func load(folder: URL) async -> [Job] {
        guard let v = try? await Task.detached(priority: .utility) { try SharedBackend.shared.call("elsewhere", [], folder: folder) }.value else { return [] }
        var out: [Job] = []
        for j in v["jobs"]?.array ?? [] {
            guard let id = j["id"]?.string, let at = j["at"]?.string else { continue }
            let when: String = Self.ago(at)
            let line: String = "\(j["note"]?.string ?? ""), by \(j["by"]?.string ?? "?"), \(when)"
            out.append(Job(id: id, label: j["label"]?.string ?? id, line: line))
        }
        return out
    }

    static func ago(_ iso: String) -> String {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        guard let d = f.date(from: iso) ?? ISO8601DateFormatter().date(from: iso) else { return iso }
        return d.formatted(.relative(presentation: .named))
    }
}
