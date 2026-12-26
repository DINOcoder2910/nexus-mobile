import NexusCore
import SwiftUI

/// Money › Messages: every email written for money and every call or message kept, the newest activity first, narrowed by how it stands
/// or by a search. A row opens the conversation: beside the list with room, else over it.
struct MoneyMessages: View {
    let book: MoneyBook
    let today: String
    let on: MoneyPlace?
    let open: (MoneyPlace) -> Void
    @State private var which = MoneyTried.Which.all
    @State private var find = ""

    var body: some View {
        List {
            MoneyTriedProblems(book: book)
            if let t = book.tried {
                let rows = t.messages(which, find: find)
                Section {
                    TextField("Search", text: $find)
                        .font(.nx(.callout))
                        .textFieldStyle(.kit)
                        .autocorrectionDisabled()
                        .accessibilityIdentifier("money-find")
                    filter(t)
                    if rows.isEmpty { Text(empty(t)).font(.nx(.callout)).foregroundStyle(Kit.muted) }
                    ForEach(rows) { MoneyMessageRow(message: $0, stream: book.title(stream($0)), today: today, on: place($0) == on, open: { open($0) }) }
                }
            }
        }
        .listStyle(.insetGrouped)
        .accessibilityIdentifier("money-messages")
    }

    private func stream(_ m: MoneyTried.Message) -> String {
        switch m {
        case .email(let e): return e.stream
        case .talk(let t): return t.stream
        }
    }

    private func place(_ m: MoneyTried.Message) -> MoneyPlace { MoneyMessageRow.place(m) }

    private func filter(_ t: MoneyTried) -> some View {
        let items = MoneyTried.Which.allCases.map { ($0, $0.word) }
        return ViewThatFits(in: .horizontal) {
            KitSwitch(items: items, selection: $which).fixedSize()
            Picker("Show", selection: $which) { ForEach(items, id: \.0) { Text($0.1).tag($0.0) } }.pickerStyle(.menu)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("money-which")
    }

    private func empty(_ t: MoneyTried) -> String {
        if !find.trimmingCharacters(in: .whitespaces).isEmpty { return "Nothing has those words." }
        switch which {
        case .all: return "No messages yet. Each email shows here once it is written."
        case .back: return "Nobody has written back yet."
        case .waiting: return "Not waiting for anybody."
        case .unsent: return "Everything written is sent."
        }
    }
}

/// a conversation in a list: whose, how it stands, what it is about, when it last moved
struct MoneyMessageRow: View {
    let message: MoneyTried.Message
    var stream: String?
    let today: String
    var on = false
    let open: (MoneyPlace) -> Void

    static func place(_ m: MoneyTried.Message) -> MoneyPlace {
        switch m {
        case .email(let e): return .email(e.id)
        case .talk(let t): return .entry(t.id)
        }
    }

    var body: some View {
        Button { open(Self.place(message)) } label: {
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    MoneyToneMark(tone: tone)
                    Text(name).font(.nx(.callout, .semibold)).foregroundStyle(Kit.ink)
                    Spacer(minLength: 4)
                    Text(when).font(.nx(.footnote)).foregroundStyle(Kit.muted)
                }
                Text(state).font(.nx(.subheadline)).foregroundStyle(Kit.ink)
                if !about.isEmpty { Text(about).font(.nx(.footnote)).foregroundStyle(Kit.muted).lineLimit(2) }
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .listRowBackground(on ? Kit.accentWash : Kit.rests)
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier("money-message-\(id)")
    }

    private var id: String {
        switch message {
        case .email(let e): return e.id
        case .talk(let t): return t.id
        }
    }

    private var tone: MoneyTried.Tone {
        switch message {
        case .email(let e): return e.tone
        case .talk: return .out
        }
    }

    private var name: String {
        switch message {
        case .email(let e): return e.name.isEmpty ? "No name" : e.name
        case .talk(let t): return t.with.isEmpty ? t.kindWord : t.with
        }
    }

    private var when: String {
        switch message {
        case .email(let e):
            if !e.last.isEmpty { return Days.past(e.last.day, today: today) }
            return Days.isIso(e.planned) ? "for \(Days.label(e.planned))" : ""
        case .talk(let t): return Days.past(t.day, today: today)
        }
    }

    private var state: String {
        switch message {
        case .email(let e): return e.stateWords
        case .talk(let t): return t.text
        }
    }

    private var about: String {
        switch message {
        case .email(let e): return [e.subject, e.offer].filter { !$0.isEmpty }.joined(separator: " · ")
        case .talk: return stream ?? ""
        }
    }
}

/// One conversation: how it stands, the next step, what came of it, what each side promised, every message word for word, the words not
/// sent yet, and what the email is like.
struct MoneyConversation: View {
    let book: MoneyBook
    let place: MoneyPlace
    let today: String
    /// pushed, its name is the page's; beside the list it says it itself
    var titled = true

    var body: some View {
        List {
            switch place {
            case .email(let id): if let e = book.tried?.email(id) { email(e) } else { gone }
            case .entry(let id): if let t = book.tried?.entries.first(where: { $0.id == id }) { entry(t) } else { gone }
            case .stream: gone
            }
        }
        .listStyle(.insetGrouped)
        .modifier(MoneyTitle(title: titled ? name : nil))
        .accessibilityIdentifier("money-conversation")
    }

    private var gone: some View { Text("This one isn't there any more.").font(.nx(.callout)).foregroundStyle(Kit.muted) }

    private var name: String {
        switch place {
        case .email(let id): return book.tried?.email(id)?.name ?? "Message"
        case .entry(let id): let w = book.tried?.entries.first { $0.id == id }?.with ?? ""; return w.isEmpty ? "Message" : w
        case .stream: return ""
        }
    }

    @ViewBuilder private func email(_ e: MoneyTried.Email) -> some View {
        Section {
            VStack(alignment: .leading, spacing: 8) {
                if !titled { Text(e.name).font(.nx(.title3, .semibold)).foregroundStyle(Kit.ink) }
                HStack(spacing: 6) {
                    MoneyToneMark(tone: e.tone)
                    Text(e.stateWords).font(.nx(.body, .semibold)).foregroundStyle(Kit.ink)
                }
                .accessibilityIdentifier("money-state")
                if !facts(e).isEmpty { Text(facts(e).joined(separator: " · ")).font(.nx(.footnote)).foregroundStyle(Kit.muted) }
                if let n = e.next {
                    pair("Next step", n.what + (Days.isIso(n.due) ? " (\(dueWords(n.due)))" : ""))
                }
                if !e.outcome.isEmpty { pair("What came of it", e.outcome.joined(separator: ". ")) }
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(.vertical, 4)
            if let u = MoneyTried.https(e.link) { Link(destination: u) { Label("See the sample", systemImage: "arrow.up.right.square").frame(minHeight: 30) }.font(.nx(.callout)).accessibilityIdentifier("money-sample") }
            if let u = MoneyTried.https(e.gmail) { Link(destination: u) { Label("Open in Gmail", systemImage: "envelope").frame(minHeight: 30) }.font(.nx(.callout)).accessibilityIdentifier("money-gmail") }
        }
        if !e.agreed.isEmpty {
            Section {
                ForEach(Array(e.agreed.enumerated()), id: \.offset) { _, p in
                    let late = !p.done && Days.isIso(p.due) && p.due < today
                    VStack(alignment: .leading, spacing: 2) {
                        Text(p.what).font(.nx(.callout)).foregroundStyle(Kit.ink)
                        Text((p.ours ? "Us" : "Them") + (p.done ? ", done" : Days.isIso(p.due) ? ", by \(Days.label(p.due))" : ""))
                            .font(.nx(.footnote)).foregroundStyle(late ? Theme.late : Kit.muted)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityElement(children: .combine)
                }
            } header: { SectionTitle(title: "Promised") }
        }
        if e.isSent {
            Section {
                if !e.sentText.isEmpty { message("Us", e.sent.words, e.sentText) }
                ForEach(Array(e.talk.enumerated()), id: \.offset) { _, t in said(t, e) }
            } header: { SectionTitle(title: "The conversation") }
        }
        if !e.unsent.isEmpty {
            Section {
                SelectableText(e.unsent).accessibilityIdentifier("money-unsent")
            } header: { SectionTitle(title: "Not sent yet") } footer: { if Days.isIso(e.planned) { Text("Planned for \(Days.label(e.planned))").font(.nx(.footnote)) } }
        }
        if !e.about.isEmpty || !e.why.isEmpty {
            Section {
                if !e.why.isEmpty { pair("Why them", e.why) }
                ForEach(Array(e.about.enumerated()), id: \.offset) { _, f in pair(f.name, f.value) }
            } header: { SectionTitle(title: "What the email is like") }
        }
    }

    private func dueWords(_ due: String) -> String {
        switch MoneyTried.dayWord(due, today: today) {
        case "Late": return "late, was for \(Days.label(due))"
        case "Today": return "today"
        case "Tomorrow": return "tomorrow"
        default: return "by \(Days.label(due))"
        }
    }

    private func facts(_ e: MoneyTried.Email) -> [String] {
        [e.subject, e.person, e.to, e.offer, e.price.flatMap { Int(exactly: $0.rounded()) }.map(MoneyMap.rupees) ?? "", e.took.isEmpty ? "" : "answered in \(e.took)", book.title(e.stream) ?? ""].filter { !$0.isEmpty }
    }

    private func said(_ t: MoneyTried.Said, _ e: MoneyTried.Email) -> some View {
        let via = t.via.isEmpty || t.via == "email" ? "" : t.via
        return message(t.ours ? "Us" : e.name, [t.at.words, via, t.said].filter { !$0.isEmpty }.joined(separator: " · "), t.words, ours: t.ours,
                       notes: [("Why", t.why), ("Told us", t.info), ("Taught", t.learned)].filter { !$0.1.isEmpty })
    }

    private func message(_ who: String, _ line: String, _ words: String, ours: Bool = true, notes: [(String, String)] = []) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            FlowRow(spacing: 8) {
                Text(who).font(.nx(.subheadline, .semibold)).foregroundStyle(ours ? Kit.muted : Kit.ink)
                Text(line).font(.nx(.footnote)).foregroundStyle(Kit.muted)
            }
            if !words.isEmpty { SelectableText(words) }
            ForEach(Array(notes.enumerated()), id: \.offset) { _, n in pair(n.0, n.1) }
        }
        .padding(.vertical, 4)
        .listRowBackground(ours ? Kit.rests : Kit.accentWash)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(ours ? "money-said-us" : "money-said-them")
    }

    private func pair(_ name: String, _ words: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(name).font(.nx(.footnote, .semibold)).foregroundStyle(Kit.muted)
            Text(words).font(.nx(.callout)).foregroundStyle(Kit.ink).fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private func entry(_ t: MoneyTried.Entry) -> some View {
        Section {
            if !titled { Text(name).font(.nx(.title3, .semibold)).foregroundStyle(Kit.ink) }
            message(t.kindWord, [Days.label(t.day), book.title(t.stream) ?? ""].filter { !$0.isEmpty }.joined(separator: " · "), t.text, ours: t.from != "them")
            if let u = MoneyTried.https(t.link) { Link(destination: u) { Label("Open the link", systemImage: "arrow.up.right.square").frame(minHeight: 30) }.font(.nx(.callout)) }
        }
    }
}

/// a pushed page's own name; beside a list the page keeps Money's
struct MoneyTitle: ViewModifier {
    let title: String?
    func body(content: Content) -> some View {
        if let title { content.navigationTitle(title).navigationBarTitleDisplayMode(.inline) } else { content }
    }
}
