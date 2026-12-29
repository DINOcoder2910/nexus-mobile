import SwiftUI
import NexusCore

/// The homework radar, "To confirm" (nexus `desktop/backend` radar.rs, Dec 5 2026), opened under its row of Home's Needs you: the dated
/// things that reached him from Mail, a followed WhatsApp group, Schoology or a recording, one row each (the same thing from two places
/// names both). The line under a title opens where it came from.
/// Nothing is added on its own: Add makes the task (`radarAdd`, with its chip back to the message or the assignment), Dismiss lets
/// it go (`radarDismiss`); an Add has its Undo on the bar. Read by Home's own `.task` (a card that loads its own never appears while it is empty), so the card shows only while something waits.
@MainActor
@Observable
final class RadarModel {
    static let shared = RadarModel()
    var items: [RadarCard.Item] = []
    /// what the backend linked to a task he already had instead of asking (nexus taskmatch.rs, "one thing, one task"): said once,
    /// with Undo, until he presses OK
    var linked: [RadarCard.Linked] = []

    nonisolated static func parse(_ v: JSONValue) -> [RadarCard.Item] {
        var out: [RadarCard.Item] = []
        for x in v["items"]?.array ?? [] {
            guard let id = x["id"]?.string else { continue }
            let also: [String] = (x["also"]?.array ?? []).compactMap { $0.string }
            // a task he has that may be this one: "Link to …" (a clear one is linked before it reaches the list)
            let maybe = x["fit"]?.string == "maybe" ? x["match"]?["title"]?.string : nil
            // a step of a task he has (an essay prompt, Dec 17 2026): Add puts it inside that task
            let under = x["fit"]?.string == "part" ? x["match"]?["title"]?.string : nil
            out.append(RadarCard.Item(id: id, from: x["from"]?.string ?? "", title: x["title"]?.string ?? "", due: x["due"]?.string ?? "",
                                      time: x["time"]?.string, label: x["label"]?.string ?? "", why: x["why"]?.string ?? "", also: also, maybe: maybe, under: under,
                                      link: x["link"]?.string ?? ""))
        }
        return out
    }

    nonisolated static func parseLinked(_ v: JSONValue) -> [RadarCard.Linked] {
        (v["linked"]?.array ?? []).map { x in
            RadarCard.Linked(title: x["title"]?.string ?? "", taskTitle: x["taskTitle"]?.string ?? "", change: x["change"]?.string, from: x["from"]?.string ?? "")
        }
    }

    func load(_ store: NexusStore) async {
        let folder = store.folder
        if RadarModel.seed { RadarModel.write(folder, today: store.today) }
        let found: (items: [RadarCard.Item], linked: [RadarCard.Linked])? = try? await Task.detached(priority: .utility) { () throws -> ([RadarCard.Item], [RadarCard.Linked]) in
            let v = try SharedBackend.shared.call("radar", [], folder: folder)
            return (RadarModel.parse(v), RadarModel.parseLinked(v))
        }.value
        guard let found else { return }
        if found.items != items { items = found.items }
        if !found.linked.isEmpty { linked += found.linked; store.didWrite(listChanged: true) }
    }

    /// Link to: this row's link and day onto the task he has (radarLink), Undo in the toast
    func link(_ item: RadarCard.Item, _ store: NexusStore) {
        let was = Self.asks(store.folder)
        do {
            let r = try SharedBackend.shared.call("radarLink", [("id", .string(item.id))], folder: store.folder)
            items = RadarModel.parse(r)
            store.reload()
            store.didWrite(listChanged: true)
            store.toast = .init(message: "Linked to “\(item.maybe ?? "")”: its link and day are on that task now", action: takeBack([r["change"]?.string].compactMap { $0 }, asked: was, store))
        } catch {
            store.toast = .init(message: (error as? SharedBackend.Failure)?.description ?? error.localizedDescription)
        }
    }

    /// Undo of a link the backend made on its own (duetUndo): the row is asked again
    func undo(_ l: RadarCard.Linked, _ store: NexusStore) {
        linked.removeAll { $0 == l }
        guard let c = l.change else { return }
        _ = try? SharedBackend.shared.call("duetUndo", [("id", .string(c))], folder: store.folder)
        store.didWrite(listChanged: true)
        store.toast = .init(message: "Undone: it will be asked again")
    }

    /// Add or Dismiss one row; the answer carries the rows still waiting
    func settle(_ item: RadarCard.Item, add: Bool, _ store: NexusStore) {
        let was = add ? Self.asks(store.folder) : [:]
        do {
            let r = try SharedBackend.shared.call(add ? "radarAdd" : "radarDismiss", [("id", .string(item.id))], folder: store.folder)
            items = RadarModel.parse(r)
            if add { store.reload(); store.didWrite(listChanged: true) }
            let made = add ? (r["changes"]?.array ?? []).compactMap { $0["change"]?.string } : []
            store.toast = .init(message: add ? (item.under.map { "Added “\(item.title)” inside “\($0)”" } ?? "Added “\(item.title)” to your tasks") : "Let “\(item.title)” go", action: takeBack(made, asked: was, store))
        } catch {
            store.toast = .init(message: (error as? SharedBackend.Failure)?.description ?? error.localizedDescription)
        }
    }

    /// What each mail and chat still asks (suggest/pending), as it stands in its file
    private static func asks(_ folder: URL) -> [String: String] {
        let dir = folder.appendingPathComponent(AskBack.folder, isDirectory: true)
        let names = (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []
        return Dictionary(uniqueKeysWithValues: names.filter { $0.hasSuffix(".json") }.compactMap { n in
            (try? String(contentsOf: dir.appendingPathComponent(n), encoding: .utf8)).map { (n, $0) }
        })
    }

    /// Undo of an Add or a Link: Claude Duet's changes taken back, so the task goes, and the row is asked again. A mail's or a chat's
    /// ask left its file (`asked`: the files before) as it was added, and the backend's Undo takes only the task away, so the ask is
    /// put back here (NexusCore AskBack): without it Undo lost both. nil: nothing to undo
    private func takeBack(_ changes: [String], asked was: [String: String], _ store: NexusStore) -> NexusStore.ToastAction? {
        guard !changes.isEmpty else { return nil }
        let folder = store.folder
        let left = Self.asks(folder)
        return .init(label: "Undo", testId: "radar-undo") {
            do {
                for c in changes { _ = try SharedBackend.shared.call("duetUndo", [("id", .string(c)), ("by", .string(Device.isPhone ? "iphone" : "ipad"))], folder: folder) }
                let now = Self.asks(folder)
                for (name, before) in was where left[name] != before {
                    guard let text = AskBack.file(before: before, after: left[name], now: now[name]) else { continue }
                    try FolderAccess.write(folder.appendingPathComponent(AskBack.folder + "/" + name), text)
                    SharedBackend.shared.changed([AskBack.folder + "/" + name])
                }
                store.reload()
                store.didWrite(listChanged: true)
                store.toast = .init(message: "Undone")
            } catch { store.toast = .init(message: (error as? SharedBackend.Failure)?.description ?? error.localizedDescription) }
            Task { await RadarModel.shared.load(store) }
        }
    }

    /// -NexusTestRadar: a teacher's mail with a worksheet due in three days and a class group's test, as suggest.rs leaves them, and
    /// a mail naming the chemistry final that the sample gets a starred task for (one thing, one task: linked, not asked)
    static let seed = ProcessInfo.processInfo.arguments.contains("-NexusTestRadar")
    private static func write(_ folder: URL, today: String) {
        let dir = folder.appendingPathComponent("suggest/pending", isDirectory: true)
        let mail = dir.appendingPathComponent("mail-radar1.json")
        guard !FileManager.default.fileExists(atPath: mail.path) else { return }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let m = """
        {"kind":"mail","key":"radar1","label":"Email · Ms Rao","link":"https://mail.google.com/mail/#all/radar1","upto":1,"suggestions":[{"id":"s1","what":"task","title":"R3.4 redox worksheet","due":"\(Days.add(today, 3))","time":null,"why":"she set it in class"}]}
        """
        let w = """
        {"kind":"whatsapp","key":"maths","label":"WhatsApp · Maths AA HL","link":"nexus://whatsapp/Maths%20AA%20HL","upto":1,"suggestions":[{"id":"w1","what":"date","title":"Calculus test","due":"\(Days.add(today, 6))","time":"09:00","why":"Mr K said"}]}
        """
        try? m.write(to: mail, atomically: true, encoding: .utf8)
        try? w.write(to: dir.appendingPathComponent("whatsapp-maths.json"), atomically: true, encoding: .utf8)
        // one thing, one task: a mail naming the chemistry final he already has a starred task for, on its day (linked, not asked)
        let tasks = folder.appendingPathComponent("classes/chemistry-hl/tasks.yaml")
        if let text = try? String(contentsOf: tasks, encoding: .utf8), !text.contains("Chemistry HL final exam") {
            // and a lab report the mail's graphs are a step of (Goes inside “Redox lab report” as a step, Dec 17)
            try? (text.hasSuffix("\n") ? text : text + "\n").appending("  - id: smfx\n    title: Chemistry HL final exam\n    due: \(Days.add(today, 4))\n    key: true\n"
                + "  - id: smlr\n    title: Redox lab report\n    due: \(Days.add(today, 6))\n").write(to: tasks, atomically: true, encoding: .utf8)
            // the open backend read the tasks before this write: tell it, or its matcher never sees the final (train 12 run 3)
            SharedBackend.shared.changed(["classes/chemistry-hl/tasks.yaml"])
        }
        let f = """
        {"kind":"mail","key":"radar2","label":"Email · Chemistry HL","subject":"chemistry-hl","link":"https://mail.google.com/mail/#all/radar2","upto":1,"suggestions":[{"id":"s1","what":"task","title":"(S) Chem Paper 1 - Final Exam","due":"\(Days.add(today, 4))","time":null,"why":"the exam timetable"},{"id":"s2","what":"task","title":"Redox lab report graphs with error bars","due":"\(Days.add(today, 3))","time":null,"why":"graphs first"}]}
        """
        try? f.write(to: dir.appendingPathComponent("mail-radar2.json"), atomically: true, encoding: .utf8)
    }
}

struct RadarCard: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.openURL) private var openURL
    var go: (Screen) -> Void = { _ in }
    @State private var model = RadarModel.shared

    struct Item: Identifiable, Equatable {
        var id: String; var from: String; var title: String; var due: String; var time: String?; var label: String; var why: String; var also: [String]
        /// the title of a task he has that may be this one (Link to)
        var maybe: String? = nil
        /// the title of the task it is a step of: Add makes it that task's subtask (the laptop's To confirm "Goes inside …")
        var under: String? = nil
        /// where Schoology has it
        var link: String = ""
    }
    struct Linked: Equatable { var title: String; var taskTitle: String; var change: String?; var from: String }

    var body: some View {
        Group {
            if !model.linked.isEmpty {
                Card(title: "Linked to your tasks", count: model.linked.count, icon: "link") {
                    ForEach(Array(model.linked.enumerated()), id: \.offset) { _, l in linkedRow(l) }
                }
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("home-radar-linked")
            }
            if !model.items.isEmpty {
                Card(title: "To confirm", count: model.items.count, icon: "dot.radiowaves.left.and.right") {
                    Text("Dates that reached you from Mail, WhatsApp and Schoology. Nothing is added until you say.")
                        .font(.nx(.footnote)).foregroundStyle(Kit.muted)
                    ForEach(model.items.prefix(6)) { i in row(i) }
                }
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("home-radar")
            }
        }
    }

    private func row(_ i: Item) -> some View {
        // a task from a mail or Claude's sweep with no day waits here too (Dec 20 2026)
        let when = i.due.isEmpty ? "No day" : Days.relative(i.due, today: store.today) + (i.time.map { " · \($0)" } ?? "")
        let places = ([i.label] + i.also).filter { !$0.isEmpty }.joined(separator: " + ")
        return HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon(i.from)).foregroundStyle(Theme.accent).frame(width: 20)
            VStack(alignment: .leading, spacing: 3) {
                Text(i.title).font(.nx(.subheadline, .semibold)).foregroundStyle(Kit.ink)
                Text(when).font(.nx(.caption, .semibold)).foregroundStyle(Theme.accent)
                Button { open(i) } label: {
                    Text(places).font(.nx(.caption)).foregroundStyle(Kit.muted).lineLimit(2).multilineTextAlignment(.leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint("Opens where it came from")
                .accessibilityIdentifier("confirm-source-\(i.id)")
                if !i.why.isEmpty { Text(i.why).font(.nx(.caption)).foregroundStyle(Kit.muted).lineLimit(2) }
                if let m = i.maybe {
                    Button { model.link(i, store) } label: { Label("Link to “\(m)”", systemImage: "link").lineLimit(1) }
                        .font(.nx(.caption, .semibold)).softButton().tint(Theme.accent)
                        .accessibilityIdentifier("home-radar-link-\(i.id)")
                }
                if let u = i.under {
                    Label("Goes inside “\(u)” as a step", systemImage: "link").font(.nx(.caption)).foregroundStyle(Kit.muted).lineLimit(2)
                        .accessibilityIdentifier("home-radar-under-\(i.id)")
                }
            }
            Spacer(minLength: 6)
            // one over the other where the row is narrow: beside the words they left the title three letters a line
            let stand = Device.isPhone ? AnyLayout(VStackLayout(alignment: .trailing, spacing: 6)) : AnyLayout(HStackLayout(spacing: 8))
            stand {
                Button("Add") { model.settle(i, add: true, store) }
                    .mainButton()
                    .accessibilityIdentifier("home-radar-add-\(i.id)")
                Button("Dismiss") { model.settle(i, add: false, store) }
                    .softButton()
                    .accessibilityIdentifier("home-radar-dismiss-\(i.id)")
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("home-radar-\(i.id)")
    }

    /// The mail or the chat in Mail, the recording, the assignment on Schoology.
    private func open(_ i: Item) {
        switch i.from {
        // the conversation itself (the row's id is "mail|<conversation>|…")
        case "mail":
            let parts = i.id.split(separator: "|").map(String.init)
            if parts.count > 1 { MailService.shared.openNext = parts[1] }
            go(.mail)
        case "whatsapp": go(.mail)
        case "recording": go(.recordings)
        default: if let u = URL(string: i.link), !i.link.isEmpty { openURL(u) }
        }
    }

    private func linkedRow(_ l: Linked) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "link").foregroundStyle(Theme.accent).frame(width: 20)
            VStack(alignment: .leading, spacing: 3) {
                Text("Linked to your task “\(l.taskTitle)”").font(.nx(.subheadline, .semibold)).foregroundStyle(Kit.ink)
                Text("“\(l.title)” from \(l.from) is that task, so no new one was made: its link is on it now").font(.nx(.caption)).foregroundStyle(Kit.muted).lineLimit(3)
            }
            Spacer(minLength: 6)
            if l.change != nil {
                Button("Undo") { model.undo(l, store) }.softButton().accessibilityIdentifier("home-radar-linked-undo")
            }
            Button("OK") { model.linked.removeAll { $0 == l } }.softButton().accessibilityIdentifier("home-radar-linked-ok")
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("home-radar-linked-row")
    }

    private func icon(_ from: String) -> String {
        switch from {
        case "mail": return "envelope"
        case "whatsapp": return "bubble.left.and.bubble.right"
        case "sweep": return "sparkles"
        default: return "graduationcap"
        }
    }
}
