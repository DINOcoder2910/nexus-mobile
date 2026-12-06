import SwiftUI
import NexusCore

/// The homework radar on Home, "To confirm" (the laptop's Home card, nexus `desktop/backend` radar.rs, Dec 5 2026): the dated things
/// that reached him from Mail, a followed WhatsApp group or Schoology, one row each (the same thing from two places names both).
/// Nothing is added on its own: Add makes the task (`radarAdd`, with its chip back to the message or the assignment), Dismiss lets
/// it go (`radarDismiss`). Read by Home's own `.task` (as ProjectQuestionsModel is), so the card shows only while something waits.
@MainActor
@Observable
final class RadarModel {
    static let shared = RadarModel()
    var items: [RadarCard.Item] = []

    nonisolated static func parse(_ v: JSONValue) -> [RadarCard.Item] {
        var out: [RadarCard.Item] = []
        for x in v["items"]?.array ?? [] {
            guard let id = x["id"]?.string else { continue }
            let also: [String] = (x["also"]?.array ?? []).compactMap { $0.string }
            out.append(RadarCard.Item(id: id, from: x["from"]?.string ?? "", title: x["title"]?.string ?? "", due: x["due"]?.string ?? "",
                                      time: x["time"]?.string, label: x["label"]?.string ?? "", why: x["why"]?.string ?? "", also: also))
        }
        return out
    }

    func load(_ store: NexusStore) async {
        let folder = store.folder
        if RadarModel.seed { RadarModel.write(folder, today: store.today) }
        let found: [RadarCard.Item] = (try? await Task.detached(priority: .utility) { () throws -> [RadarCard.Item] in
            RadarModel.parse(try SharedBackend.shared.call("radar", [], folder: folder))
        }.value) ?? []
        if found != items { items = found }
    }

    /// Add or Dismiss one row; the answer carries the rows still waiting
    func settle(_ item: RadarCard.Item, add: Bool, _ store: NexusStore) {
        do {
            let r = try SharedBackend.shared.call(add ? "radarAdd" : "radarDismiss", [("id", .string(item.id))], folder: store.folder)
            items = RadarModel.parse(r)
            if add { store.didWrite(listChanged: true) }
            store.toast = .init(message: add ? "Added “\(item.title)” to your tasks" : "Let “\(item.title)” go")
        } catch {
            store.toast = .init(message: (error as? SharedBackend.Failure)?.description ?? error.localizedDescription)
        }
    }

    /// -NexusTestRadar: a teacher's mail with a worksheet due in three days and a class group's test, as suggest.rs leaves them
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
    }
}

struct RadarCard: View {
    @Environment(NexusStore.self) private var store
    @State private var model = RadarModel.shared

    struct Item: Identifiable, Equatable {
        var id: String; var from: String; var title: String; var due: String; var time: String?; var label: String; var why: String; var also: [String]
    }

    var body: some View {
        Group {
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
        let when = Days.relative(i.due, today: store.today) + (i.time.map { " · \($0)" } ?? "")
        let places = ([i.label] + i.also).filter { !$0.isEmpty }.joined(separator: " + ")
        return HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon(i.from)).foregroundStyle(Theme.accent).frame(width: 20)
            VStack(alignment: .leading, spacing: 3) {
                Text(i.title).font(.nx(.subheadline, .semibold)).foregroundStyle(Kit.ink)
                Text(when).font(.nx(.caption, .semibold)).foregroundStyle(Theme.accent)
                Text(places).font(.nx(.caption)).foregroundStyle(Kit.muted).lineLimit(2)
                if !i.why.isEmpty { Text(i.why).font(.nx(.caption)).foregroundStyle(Kit.muted).lineLimit(2) }
            }
            Spacer(minLength: 6)
            Button("Add") { model.settle(i, add: true, store) }
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier("home-radar-add-\(i.id)")
            Button("Dismiss") { model.settle(i, add: false, store) }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("home-radar-dismiss-\(i.id)")
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("home-radar-\(i.id)")
    }

    private func icon(_ from: String) -> String {
        switch from {
        case "mail": return "envelope"
        case "whatsapp": return "bubble.left.and.bubble.right"
        default: return "graduationcap"
        }
    }
}
