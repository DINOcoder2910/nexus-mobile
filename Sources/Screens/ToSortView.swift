import SwiftUI
import NexusCore

/// To sort (Dec 2026, flow map suggestion 3; the laptop's Home.tsx InboxScreen): the Inbox is one queue of what waits on him to
/// decide. Above its tasks (WorkstreamView with no workstream): **To confirm** (RadarModel, the laptop's radar.rs: Add makes the
/// task, Dismiss lets it go) and **New in Drop** (files another device sent since Drop was last looked at: a tap opens Drop, where
/// its actions are; Leave them in Drop marks them seen). The strip of links to Drop, Mail, Recordings and Ideas that sat on top
/// went with it: each shows in the sidebar while it has something new, else under More.
struct ToSortSections: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.pushPage) private var push
    @State private var radar = RadarModel.shared
    @State private var drops = ToSortDrops.shared
    @State private var guesses = InboxGuesses.shared

    var body: some View {
        // senders whose emails made two or more of the tasks below (the laptop's InboxSenders, Dec 16 2026): one press takes them
        // away and Claude never makes tasks from that sender again (mailStop; Undo: mailUnstop)
        if !guesses.senders.isEmpty {
            Section {
                ForEach(guesses.senders, id: \.name) { x in
                    let words = HStack(spacing: 10) {
                        Image(systemName: "envelope").foregroundStyle(Kit.muted)
                        Text("**\(x.n) tasks** came from \(x.name)'s emails").font(.nx(.subheadline)).foregroundStyle(Kit.muted)
                    }
                    let stop = Button("Remove them and stop these") { guesses.stop(x, store) }
                        .softButton().controlSize(.small)
                        .accessibilityIdentifier("tosort-sender-stop-\(x.name)")
                    // on one line where both fit; else the button under the words (on an iPhone it stood three lines tall)
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 10) { words.lineLimit(1); Spacer(minLength: 8); stop.lineLimit(1) }
                        VStack(alignment: .leading, spacing: 8) { words; stop }
                    }
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("tosort-sender-\(x.name)")
                }
            }
        }
        if !radar.items.isEmpty {
            Section {
                ForEach(radar.items) { i in confirmRow(i) }
            } header: {
                SectionTitle(title: "To confirm", count: radar.items.count)
            } footer: {
                Text("Dates that reached you from Mail, chats and Schoology. Nothing is added until you say.")
            }
        }
        if !drops.rows.isEmpty {
            Section {
                ForEach(drops.rows) { d in
                    Button { push?(.drop) } label: { DropRowView(row: d, isNew: true) }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("tosort-drop-\(d.name)")
                }
                Button { drops.leave() } label: { Label("Leave them in Drop", systemImage: "checkmark.circle") }
                    .accessibilityIdentifier("tosort-drop-leave")
            } header: {
                SectionTitle(title: "New in Drop", count: drops.rows.count)
            }
        }
    }

    private func confirmRow(_ i: RadarCard.Item) -> some View {
        let when = i.due.isEmpty ? "No day" : Days.relative(i.due, today: store.today) + (i.time.map { " · \($0)" } ?? "")
        let places = ([i.label] + i.also).filter { !$0.isEmpty }.joined(separator: " + ")
        return VStack(alignment: .leading, spacing: 6) {
            VStack(alignment: .leading, spacing: 2) {
                Text(i.title).font(.nx(.subheadline, .semibold)).foregroundStyle(Kit.ink)
                Text(when).font(.nx(.caption, .semibold)).foregroundStyle(Theme.accent)
                Text(places).font(.nx(.caption)).foregroundStyle(Kit.muted).lineLimit(2)
                // a step of a task he has (Dec 17): Make a task puts it inside that task
                if let u = i.under {
                    Label("Goes inside “\(u)” as a step", systemImage: "link").font(.nx(.caption)).foregroundStyle(Kit.muted).lineLimit(2)
                        .accessibilityIdentifier("tosort-confirm-under-\(i.id)")
                }
            }
            HStack(spacing: 8) {
                Button("Make a task") { radar.settle(i, add: true, store) }
                    .mainButton().controlSize(.small)
                    .accessibilityIdentifier("tosort-confirm-add-\(i.id)")
                Button("Not a task") { radar.settle(i, add: false, store) }
                    .softButton().controlSize(.small)
                    .accessibilityIdentifier("tosort-confirm-dismiss-\(i.id)")
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("tosort-confirm-\(i.id)")
    }
}

/// New in Drop's rows, read again with the Inbox (WorkstreamView's load), never marked seen by opening To sort.
@MainActor
@Observable
final class ToSortDrops {
    static let shared = ToSortDrops()
    var rows: [DropRow] = []

    func reload(_ store: NexusStore) {
        let found = DropRow.list(store.folder).filter(\.isNew)
        if found != rows { rows = found }
    }

    func leave() { DropCount.markSeen(); rows = [] }
}

/// To sort's second guess for each Inbox task whose words name no subject (the laptop's home.rs `like_guess`), read through the
/// shared backend's `inbox`: task id -> the subject and its task most like it. A backend from before Dec 10 sends no `by`: nothing.
@MainActor
@Observable
final class InboxGuesses {
    static let shared = InboxGuesses()
    struct Like: Equatable { let ws: String; let example: String? }
    struct Sender: Equatable { let name: String; let n: Int; let task: String }
    var like: [String: Like] = [:]
    var senders: [Sender] = []
    /// -NexusTestMailSenders: three Inbox tasks Claude made from one sender's emails and one from another, as watch.rs leaves them
    static let seed = ProcessInfo.processInfo.arguments.contains("-NexusTestMailSenders")
    private var seeded = false

    nonisolated static func parseSenders(_ v: JSONValue) -> [Sender] {
        (v["senders"]?.array ?? []).compactMap { x in
            guard let name = x["name"]?.string, let task = x["task"]?.string else { return nil }
            return Sender(name: name, n: Int(x["n"]?.number ?? 0), task: task)
        }
    }

    /// Stop tasks from a sender: its Inbox tasks go and its mail is never read on its own again; Undo brings both back
    func stop(_ x: Sender, _ store: NexusStore) {
        let folder = store.folder
        do {
            let r = try SharedBackend.shared.call("mailStop", [("task", .string(x.task))], folder: folder)
            senders.removeAll { $0.name == x.name }
            store.didWrite(listChanged: true)
            let n = Int(r["n"]?.number ?? 0)
            store.toast = .init(message: "Removed \(n) tasks from \(x.name)'s emails; no more tasks from them", action: .init(label: "Undo", testId: "tosort-sender-undo") {
                _ = try? SharedBackend.shared.call("mailUnstop", [("sender", r["sender"] ?? .null), ("deleted", r["deleted"] ?? .array([]))], folder: folder)
                store.didWrite(listChanged: true)
                Task { await InboxGuesses.shared.load(store) }
            })
        } catch {
            store.toast = .init(message: (error as? SharedBackend.Failure)?.description ?? error.localizedDescription)
        }
    }

    nonisolated static func parse(_ v: JSONValue) -> [String: Like] {
        var out: [String: Like] = [:]
        for r in v["rows"]?.array ?? [] {
            guard let id = r["id"]?.string, r["guess"]?["by"]?.string == "like", let ws = r["guess"]?["id"]?.string else { continue }
            out[id] = Like(ws: ws, example: r["guess"]?["like"]?.string)
        }
        return out
    }

    func load(_ store: NexusStore) async {
        let folder = store.folder
        if Self.seed && !seeded {
            seeded = true
            let task = { (title: String, who: String) in
                _ = try? SharedBackend.shared.call("duetDo", [("action", .string("add")), ("by", .string("laptop")), ("args", .object([("title", .string(title)), ("subject", .string("Inbox")),
                    ("source", .object([("url", .string("https://mail.google.com/mail/#all/\(title.count)")), ("label", .string("Email · \(who): Run failed, 14 Dec"))]))]))], folder: folder)
            }
            for t in ["Check failed UI check run", "Look into failed simulator run", "Check why the UI check failed"] { task(t, "Build bot") }
            task("Cancel Liven before it renews", "Liven")
            store.didWrite(listChanged: true)
        }
        let found: ([String: Like], [Sender])? = try? await Task.detached(priority: .utility) { () throws -> ([String: Like], [Sender]) in
            let v = try SharedBackend.shared.call("inbox", [], folder: folder)
            return (InboxGuesses.parse(v), InboxGuesses.parseSenders(v))
        }.value
        guard let found else { return }
        if found.0 != like { like = found.0 }
        if found.1 != senders { senders = found.1 }
    }
}
