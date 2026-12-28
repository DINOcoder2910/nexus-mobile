import SwiftUI
import NexusCore

// What the Inbox reads beside its tasks (Sources/Inbox/InboxView.swift): Drop's new files, and the shared backend's `inbox` (the second
// guesses, whose emails made two or more of the tasks, how many were sorted today).

/// New in Drop's rows, read again with the Inbox (InboxView's load), never marked seen by opening it.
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
    /// how many he filed, planned, parked or ticked off here today, on any device
    var sorted = 0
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
            // (this window's store doesn't hear its own notice: the backend wrote, so it reads again here)
            store.reload()
            store.didWrite(listChanged: true)
            let n = Int(r["n"]?.number ?? 0)
            store.toast = .init(message: "Removed \(n) tasks from \(x.name)'s emails; no more tasks from them", action: .init(label: "Undo", testId: "tosort-sender-undo") {
                _ = try? SharedBackend.shared.call("mailUnstop", [("sender", r["sender"] ?? .null), ("deleted", r["deleted"] ?? .array([]))], folder: folder)
                store.reload()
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
            store.reload()
            store.didWrite(listChanged: true)
        }
        let found: (like: [String: Like], senders: [Sender], sorted: Int)? = try? await Task.detached(priority: .utility) { () throws -> (like: [String: Like], senders: [Sender], sorted: Int) in
            let v = try SharedBackend.shared.call("inbox", [], folder: folder)
            return (InboxGuesses.parse(v), InboxGuesses.parseSenders(v), Int(v["sorted"]?.number ?? 0))
        }.value
        guard let found else { return }
        if found.like != like { like = found.like }
        if found.senders != senders { senders = found.senders }
        if found.sorted != sorted { sorted = found.sorted }
    }
}
