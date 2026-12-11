import SwiftUI
import NexusCore

/// Notifications on the iPad and iPhone (Dec 10 2026, the laptop's Notifications place, desktop/src/notices/Notices.tsx): the focus mode
/// on now and the modes (FocusModesView), Claude's latest sweep of what came in, and what Nexus's own Claude did by itself from new mail
/// and followed WhatsApp chats on the G14, each with Undo. All of it is the shared backend's (watch.rs `claudeDid`, `claudeSweep`,
/// duet.rs `duetUndo`); an undo here goes in this device's own log and reaches the laptop by sync. This device tells each new thing
/// once as a notification of its own (ReminderCenter.tellClaude).
struct NoticesScreen: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.openURL) private var openURL

    struct Did: Identifiable, Equatable {
        let id: String
        let words: String
        let from: String
        let why: String
        let text: String
        let link: String
        let change: String
        let undone: Bool
        let when: String
    }

    struct Need: Identifiable, Equatable {
        let id: Int
        let title: String
        let why: String
        let link: String
    }

    @State private var did: [Did]?
    @State private var headline = ""
    @State private var sweepWhen = ""
    @State private var needs: [Need] = []
    @State private var fyi: [String] = []
    @State private var note: String?
    @State private var busy = false

    var body: some View {
        List {
            FocusModesView()
            Section {
                if headline.isEmpty && needs.isEmpty {
                    Text("Claude looks over what came in at 7:30 and 21:00 (mail, WhatsApp, today's events, what's due). Nothing came in yet today.")
                        .font(.nx(.callout)).foregroundStyle(.secondary)
                        .accessibilityIdentifier("sweep-none")
                } else {
                    if !headline.isEmpty {
                        Text(headline).font(.nx(.body, .semibold)).accessibilityIdentifier("sweep-headline")
                    }
                    ForEach(needs) { n in needRow(n) }
                    ForEach(Array(fyi.enumerated()), id: \.offset) { _, f in
                        Label(f, systemImage: "info.circle").font(.nx(.callout)).foregroundStyle(.secondary)
                            .accessibilityIdentifier("sweep-fyi")
                    }
                }
            } header: {
                Text(sweepWhen.isEmpty ? "Claude's sweep" : "Claude's sweep · \(sweepWhen)")
            }
            Section {
                if let did {
                    if did.isEmpty {
                        Text("Nothing yet. When a mail or a WhatsApp chat you follow asks for something, Claude adds the task or the date, or drafts a reply (never sent), and it shows here with Undo.")
                            .font(.nx(.callout)).foregroundStyle(.secondary)
                            .accessibilityIdentifier("did-none")
                    }
                    ForEach(did) { d in didRow(d) }
                } else {
                    ProgressView()
                }
                if let note { Text(note).font(.nx(.callout)).foregroundStyle(.secondary).accessibilityIdentifier("did-note") }
            } header: {
                Text("Done by Claude on its own")
            } footer: {
                Text("Claude on the G14 reads new mail and the WhatsApp chats you follow and does what it would have suggested. It never sends anything. Turn it off on the laptop, Notifications › Settings.")
            }
        }
        // the list by name, for the tests to scroll it (the sidebar's list comes first in the tree on the iPad)
        .accessibilityIdentifier("notices-list")
        .navigationTitle("Notifications")
        .task(id: store.snapshot.loadedAt) { await load() }
    }

    private func needRow(_ n: Need) -> some View {
        Button {
            if let u = URL(string: n.link), !n.link.isEmpty { openURL(u) }
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(n.title).font(.nx(.body)).foregroundStyle(.primary)
                if !n.why.isEmpty { Text(n.why).font(.nx(.caption)).foregroundStyle(.secondary) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("sweep-need")
    }

    private func didRow(_ d: Did) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(d.words).font(.nx(.body)).strikethrough(d.undone)
            Text(d.when.isEmpty ? d.from : "\(d.when) · \(d.from)").font(.nx(.caption)).foregroundStyle(.secondary)
            if !d.why.isEmpty { Text(d.why).font(.nx(.caption)).foregroundStyle(.secondary) }
            if !d.text.isEmpty {
                Text(d.text).font(.nx(.callout)).padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Kit.accentWash, in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
            }
            HStack(spacing: 16) {
                if !d.link.isEmpty, let u = URL(string: d.link) {
                    Button("Open") { openURL(u) }.accessibilityIdentifier("did-open")
                }
                if d.undone {
                    Text("Undone").font(.nx(.caption)).foregroundStyle(.secondary)
                } else if !d.change.isEmpty {
                    Button { Task { await undo(d) } } label: { Label("Undo", systemImage: "arrow.uturn.backward") }
                        .disabled(busy)
                        .accessibilityIdentifier("did-undo")
                }
            }
            .buttonStyle(.borderless)
            .font(.nx(.callout))
        }
        .foregroundStyle(d.undone ? .secondary : .primary)
        .accessibilityElement(children: .contain)
    }

    private func load() async {
        guard store.snapshot.isDataFolder else { did = []; return }
        do {
            let both = try await Task.detached(priority: .userInitiated) { [folder = store.folder] in
                (try SharedBackend.shared.call("claudeDid", [("days", .number(3))], folder: folder),
                 try SharedBackend.shared.call("claudeSweep", [], folder: folder))
            }.value
            var out: [Did] = []
            for l in both.0["list"]?.array ?? [] {
                guard let id = l["id"]?.string else { continue }
                out.append(Did(id: id, words: l["words"]?.string ?? "", from: l["from"]?.string ?? "", why: l["why"]?.string ?? "",
                               text: l["text"]?.string ?? "", link: l["link"]?.string ?? "", change: l["change"]?.string ?? "",
                               undone: l["undone"]?.bool ?? false, when: Self.when(l["at"]?.number)))
            }
            did = out
            readSweep(both.1["latest"])
        } catch {
            did = []
            note = "Couldn't read what Claude did: \(error)"
        }
    }

    private func readSweep(_ s: JSONValue?) {
        guard let s, s.object != nil else { headline = ""; needs = []; fyi = []; sweepWhen = ""; return }
        headline = s["headline"]?.string ?? ""
        var list: [Need] = []
        for (i, n) in (s["needs"]?.array ?? []).enumerated() {
            list.append(Need(id: i, title: n["title"]?.string ?? "", why: n["why"]?.string ?? "", link: n["link"]?.string ?? ""))
        }
        needs = list
        fyi = (s["fyi"]?.array ?? []).compactMap(\.string)
        sweepWhen = Self.when(s["at"]?.number)
    }

    /// "07:31" today, "Tue 21:00" before
    static func when(_ ms: Double?) -> String {
        guard let ms else { return "" }
        let d = Date(timeIntervalSince1970: ms / 1000)
        let f = DateFormatter()
        f.dateFormat = Calendar.current.isDateInToday(d) ? "HH:mm" : "EEE HH:mm"
        return f.string(from: d)
    }

    private func undo(_ d: Did) async {
        busy = true
        defer { busy = false }
        do {
            let r = try await Task.detached(priority: .userInitiated) { [folder = store.folder, by = Device.isPhone ? "iphone" : "ipad"] in
                try SharedBackend.shared.call("duetUndo", [("id", .string(d.change)), ("by", .string(by))], folder: folder)
            }.value
            note = r["words"]?.string ?? "Undone"
            store.reload()
            store.didWrite()
        } catch {
            note = "\(error)"
        }
        await load()
    }
}
