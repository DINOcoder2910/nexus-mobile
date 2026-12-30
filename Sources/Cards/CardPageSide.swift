import SwiftUI
import NexusCore

/// Beside a card's words: what mentions it, the boards it is on, what it is linked to and about, and when it was kept.
struct CardPageSide: View {
    let card: CardFull
    let model: CardPageModel
    let go: (Screen) -> Void
    /// runs what leaves the page (CardPage `over`)
    let out: (@escaping () -> Void) -> Void
    let openSource: () -> Void
    let askBoard: () -> Void
    @Environment(NexusStore.self) private var store
    @State private var naming = false
    @Environment(\.horizontalSizeClass) private var across
    private var phone: Bool { Device.isPhonePage(across) }
    @State private var topics: [String] = []

    var body: some View {
        VStack(alignment: .leading, spacing: phone ? 0 : 26) {
            if !model.mentions.isEmpty {
                section("Mentioned in", model.mentions.count) {
                    ForEach(model.mentions) { m in mention(m) }
                }
                .accessibilityIdentifier("card-mentions")
            }
            section("On boards", model.boards.isEmpty ? nil : model.boards.count) {
                ForEach(model.boards) { b in
                    line(b.name, "scribble.variable", sub: b.place, id: "card-board") { open(board: b.path, at: b.spots.first?.id) }
                }
                line("Put on a board…", "plus", quiet: true, id: "card-put-on", press: askBoard)
            }
            LinkedRows(path: card.row.path, title: phone ? nil : "Linked", skipTypes: ["mentions", "about"], leaving: { out {} }, folds: phone ? "card" : nil)
            section("About", nil) {
                if !card.row.sourceWords.isEmpty { line(card.row.sourceWords, sourceIcon, id: "card-source", press: openSource) }
                if let f = card.file, card.row.kind == "file" {
                    line((f as NSString).lastPathComponent, "doc", id: "card-kept-file") {
                        store.fileOpen = f
                        go(.files((f as NSString).deletingLastPathComponent))
                    }
                }
                ForEach(card.row.topics, id: \.self) { t in line(t, "number", id: "card-topic") { go(.brainTopic(t)) } }
                line("Person or topic", "plus", quiet: true, id: "card-add-topic") { naming = true }
                    .cardPop($naming) { topicPicker }
                Text(kept).font(.nx(.footnote)).foregroundStyle(Kit.muted).padding(.top, 6).accessibilityIdentifier("card-kept")
            }
        }
    }

    private func section<Inside: View>(_ title: String, _ count: Int?, @ViewBuilder _ inside: @escaping () -> Inside) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            PagePart(title, page: "card", id: title.lowercased().replacingOccurrences(of: " ", with: "-"), count: count.map { "\($0)" }, startsOpen: true) {
                SectionTitle(title: title, count: count).padding(.bottom, 4)
            } content: { inside() }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
    }

    private func line(_ title: String, _ icon: String, sub: String = "", quiet: Bool = false, id: String, press: @escaping () -> Void) -> some View {
        Button(action: press) {
            HStack(spacing: 10) {
                Image(systemName: icon).font(.system(size: 14)).foregroundStyle(Kit.muted).frame(width: 20)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.nx(.subheadline)).foregroundStyle(quiet ? Kit.muted : Kit.ink).lineLimit(2).multilineTextAlignment(.leading)
                    if !sub.isEmpty { Text((sub as NSString).lastPathComponent).font(.nx(.caption)).foregroundStyle(Kit.muted).lineLimit(1) }
                }
                Spacer(minLength: 0)
            }
            .frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityIdentifier(id)
    }

    // MARK: what mentions it

    private func mention(_ m: CardMention) -> some View {
        let cut = CardMention.around(BlockFacts.plainText(m.excerpt), card.row.title)
        let lit = Text(cut.name).foregroundColor(Kit.ink).bold()
        return Button { open(m) } label: {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: LinkLook.icon(m.kind == .card ? "note" : m.kind.rawValue)).font(.system(size: 14)).foregroundStyle(Kit.muted).frame(width: 20).padding(.top, 2)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(m.kind == .day ? TableDay.words(today: store.today)(m.title) : m.title).font(.nx(.subheadline, .semibold)).foregroundStyle(Kit.ink).lineLimit(2)
                        Spacer(minLength: 8)
                        if !m.day.isEmpty, m.kind != .day { Text(m.day == store.today ? "today" : Days.label(m.day)).font(.nx(.caption)).foregroundStyle(Kit.muted) }
                    }
                    (Text(cut.before) + lit + Text(cut.after)).font(.nx(.footnote)).foregroundStyle(Kit.muted).lineLimit(4).multilineTextAlignment(.leading)
                }
            }
            .padding(.vertical, 8).frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityIdentifier("card-mention-\(m.kind.rawValue)")
    }

    private func open(_ m: CardMention) {
        switch m.kind {
        case .board: open(board: m.path, at: m.block)
        case .card: go(.card(CardStore.shared.cardOf(m.path)?.id ?? m.path))
        case .topic: go(.brainTopic(m.title))
        case .day: go(.dayPage(m.title))
        case .note:
            store.fileOpen = m.path
            go(.files((m.path as NSString).deletingLastPathComponent))
        }
    }
    private func open(board path: String, at item: String?) {
        model.save()
        out { store.openBoard = .init(path: path, focusEnd: item.map { .object([("on", .string($0))]) }) }
    }

    // MARK: about

    private var sourceIcon: String {
        let s = (card.row.note.source ?? card.row.note.url ?? "").lowercased()
        return s.hasPrefix("http") ? "link" : s.hasSuffix(".pdf") ? "doc.richtext" : "doc"
    }
    private var kept: String {
        let a = card.row.added
        guard a.count >= 10 else { return "Kept" }
        let day = String(a.prefix(10)), time = a.count >= 16 ? " " + a.dropFirst(11).prefix(5) : ""
        return "Kept \(day == store.today ? "today" : Days.label(day))\(time)" + (card.from.isEmpty ? "" : " from \(card.from)") + (card.place.isEmpty ? "" : ", in \(card.place)")
    }

    private var topicPicker: some View {
        let on = card.row.topics
        let all = on + topics.filter { !on.contains($0) }
        return CardPickList(id: "topic", hint: "Find or name one", rows: all.map { .init(id: $0, title: $0, icon: "number", on: on.contains($0)) }, none: "None yet. Type a name.", makeWord: "Add",
                            make: { set(on + [$0], "About \($0)") },
                            pick: { r in if r.on { set(on.filter { $0 != r.id }, "Not about \(r.id) any more") } else { set(on + [r.id], "About \(r.id)") } })
            .task {
                let folder = store.folder
                let v = try? await Task.detached { try SharedBackend.shared.call("brainTopics", folder: folder) }.value
                topics = (v?["topics"]?.array ?? []).compactMap { $0["name"]?.string }
            }
    }
    private func set(_ t: [String], _ said: String) {
        func list(_ l: [String]) -> [(String, JSONValue)] { [("topics", .array(l.map { .string($0) }))] }
        model.set(list(t), said, back: list(card.row.topics))
    }
}
