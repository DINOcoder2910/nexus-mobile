import NexusCore
import QuickLook
import SwiftUI

/// Money › Samples: everything made to show, newest first, each with its idea.
struct MoneySamplesPart: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.openURL) private var openURL
    let model: MoneyModel
    @Binding var part: MoneyView.Part
    let wide: Bool
    let open: (String) -> Void
    @State private var preview: URL?
    @State private var pdf: PdfOpen?

    var body: some View {
        let l = model.tried?.samples ?? []
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                MoneyPartSwitch(part: $part)
                if model.tried == nil {
                    LoadingNote(what: "Reading the samples", rows: 3)
                } else if l.isEmpty {
                    EmptyNote(title: "No sample yet", detail: "When Claude makes something to show a buyer, its picture is here.", icon: "photo")
                }
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 20, alignment: .top), count: wide ? 3 : 1), alignment: .leading, spacing: 24) {
                    ForEach(l) { one($0) }
                }
            }
            .padding(.horizontal, wide ? 20 : 16).padding(.vertical, 12)
        }
        .background(Color(.systemGroupedBackground))
        .accessibilityIdentifier("money-samples")
        .refreshable { await model.load(store) }
        .quickLookPreview($preview)
        .pdfPage($pdf)
    }

    private func one(_ e: MoneyTried.Entry) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Button { show(e) } label: {
                VStack(alignment: .leading, spacing: 8) {
                    MoneyPicture(path: e.picture, icon: e.web != nil ? "globe" : "doc")
                    Text(e.title).font(.nx(.headline, .semibold)).foregroundStyle(Kit.ink).multilineTextAlignment(.leading)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Open \(e.title)")
            .accessibilityIdentifier("money-sample-\(e.id)")
            if let x = model.page.stream(e.stream) {
                Button { open(x.id) } label: {
                    HStack(spacing: 4) { Text(x.title); Image(systemName: "chevron.right").imageScale(.small).accessibilityHidden(true) }
                        .font(.nx(.subheadline)).foregroundStyle(Kit.muted).frame(minHeight: 32).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint("Opens the idea")
            }
        }
    }

    private func show(_ e: MoneyTried.Entry) {
        if let web = e.web { openURL(web); return }
        let url = store.folder.appendingPathComponent(e.link.isEmpty ? e.picture : e.link)
        guard FileManager.default.fileExists(atPath: url.path) else { store.toast = .init(message: "It isn’t on this device yet"); return }
        PdfOpen.route(url, root: store.folder, pdf: $pdf, preview: $preview)
    }
}

/// Money › Messages: every email, bid and talk as one list, and What works (the tests and what they taught).
struct MoneyMessagesPart: View {
    @Environment(NexusStore.self) private var store
    let model: MoneyModel
    @Binding var part: MoneyView.Part
    let wide: Bool
    let open: (String) -> Void
    @State private var works = false
    @State private var back: MoneyTried.Back?
    @State private var find = ""
    @State private var row: MoneyTried.Row?

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 12) {
                    MoneyPartSwitch(part: $part)
                    MoneySwitch(items: [(false, "All messages"), (true, "What works")], pick: $works, id: "money-works")
                    if !works { filters }
                }
                .bareRow()
            }
            if let t = model.tried {
                if !t.broken.isEmpty { Section { ForEach(t.broken, id: \.self) { ProblemNote(what: $0).bareRow() } } }
                if works { MoneyWorks(model: model, t: t, open: open, talk: { row = $0 }) } else { messages(t) }
            } else {
                Section { LoadingNote(what: "Reading the messages", rows: 4).bareRow() }
            }
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(16)
        .accessibilityIdentifier("money-messages")
        .refreshable { await model.load(store) }
        .sheet(item: $row) { MoneyTalkSheet(model: model, id: $0.id, stream: nil) }
    }

    private var filters: some View {
        let t = model.tried
        func n(_ b: MoneyTried.Back) -> Int { t?.rows(b).count ?? 0 }
        let items: [(MoneyTried.Back?, String)] = [(nil, "All \(t?.rows.count ?? 0)"), (.back, "Wrote back \(n(.back))"), (.waiting, "Waiting \(n(.waiting))"), (.unsent, "Not sent \(n(.unsent))")]
        return VStack(alignment: .leading, spacing: 12) {
            MoneySwitch(items: items, pick: $back, id: "money-back")
            MoneyFind(prompt: "Search every message", id: "money-message-find", text: $find)
        }
    }

    @ViewBuilder private func messages(_ t: MoneyTried) -> some View {
        let l = t.rows(back, find)
        if l.isEmpty {
            Section {
                EmptyNote(title: t.rows.isEmpty ? "Nothing written yet" : "Nothing here", detail: t.rows.isEmpty ? "Emails and bids Claude writes show here, with who answered." : nil, icon: "envelope").bareRow()
            }
        } else {
            Section { ForEach(l) { r in MoneyRowLine(r: r, today: store.today, idea: true) { row = r } } }
        }
    }
}

/// An email, a bid or a talk in a list: who, what about, where it stands, its price and day.
struct MoneyRowLine: View {
    let r: MoneyTried.Row
    let today: String
    /// names its idea too
    let idea: Bool
    let press: () -> Void

    var body: some View {
        Button(action: press) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(r.who).font(.nx(.callout, .semibold)).foregroundStyle(Kit.ink)
                    Spacer(minLength: 8)
                    if !r.price.isEmpty { Text(r.price).font(.nx(.callout)).foregroundStyle(Kit.ink).monospacedDigit() }
                }
                if !r.subject.isEmpty { Text(r.subject).font(.nx(.footnote)).foregroundStyle(Kit.muted) }
                if idea && !r.idea.isEmpty { Text(r.idea).font(.nx(.footnote)).foregroundStyle(Kit.muted) }
                FlowRow(spacing: 10) {
                    HStack(spacing: 5) { MoneyMark(tone: r.tone); Text(r.said).font(.nx(.footnote, .medium)).foregroundStyle(Kit.ink) }
                    if let day { Text(day.text).font(.nx(.footnote)).foregroundStyle(day.soon ? Theme.soon : Kit.muted) }
                }
                if !r.words.isEmpty { Text("“\(r.words)”").font(.nx(.footnote)).foregroundStyle(Kit.muted).lineLimit(2) }
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("money-row-\(r.id)")
    }

    private var day: (text: String, soon: Bool)? {
        if !r.at.isEmpty { return (Days.label(String(r.at.prefix(10))), false) }
        guard !r.planned.isEmpty else { return nil }
        if r.bid == nil { return ("Planned for \(MoneyIdeas.dayMonth(r.planned))", false) }
        let w = MoneyIdeas.when(r.planned, today: today, by: "")
        return r.back == .unsent ? ("Closes \(MoneyIdeas.inside(w.text))", w.soon) : ("Closed \(MoneyIdeas.dayMonth(String(r.planned.prefix(10))))", false)
    }
}

/// how it stands, as a small sign beside its words
struct MoneyMark: View {
    let tone: MoneyTried.Tone
    var body: some View {
        Image(systemName: sign.0).font(.nx(.caption)).foregroundStyle(sign.1).accessibilityHidden(true)
    }
    private var sign: (String, Color) {
        switch tone {
        case .none: return ("circle.dashed", Kit.muted)
        case .out: return ("circle.lefthalf.filled", Kit.muted)
        case .good: return ("checkmark.circle.fill", Theme.accent)
        case .no: return ("minus.circle", Kit.muted)
        case .bad: return ("exclamationmark.circle", Theme.late)
        }
    }
}

/// An email with its answers, or a bid with its words and what to do with it.
struct MoneyTalkSheet: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    let model: MoneyModel
    let id: String
    /// the idea whose page it is over; nil: over Messages
    let stream: String?
    @State private var copied = false

    /// (as it is now: I sent it changes it)
    private var row: MoneyTried.Row? { (stream.flatMap { model.ideas[$0] } ?? model.tried)?.rows.first { $0.id == id } }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if let row {
                        head(row)
                        if let b = row.bid { bid(b, row) } else if let e = row.email { email(e) } else { words(row.words) }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(20)
            }
            .background(Kit.page)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Close") { dismiss() }.accessibilityIdentifier("money-talk-close") } }
        }
        .modifier(SheetUndoBar())
        .presentationDetents([.large])
    }

    private func head(_ r: MoneyTried.Row) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(r.who).font(.nx(.title2, .semibold)).foregroundStyle(Kit.ink).accessibilityAddTraits(.isHeader)
            if !r.subject.isEmpty { Text(r.subject).font(.nx(.subheadline)).foregroundStyle(Kit.muted) }
            HStack(spacing: 6) {
                MoneyMark(tone: r.tone)
                Text(r.said + (r.at.isEmpty ? "" : ", \(Days.label(String(r.at.prefix(10))))")).font(.nx(.callout, .medium)).foregroundStyle(Kit.ink)
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("money-talk-state")
            if let b = r.bid, r.back == .unsent, !b.closes.isEmpty {
                let w = MoneyIdeas.when(b.closes, today: store.today, by: "")
                Text("Closes \(MoneyIdeas.inside(w.text))").font(.nx(.callout)).foregroundStyle(w.soon ? Theme.soon : Kit.muted)
            }
        }
    }

    @ViewBuilder private func bid(_ b: MoneyTried.Bid, _ r: MoneyTried.Row) -> some View {
        let ready = r.back == .unsent
        let copy = Button {
            UIPasteboard.general.string = b.text
            copied = true
        } label: { Label(copied ? "Copied" : "Copy the bid", systemImage: copied ? "checkmark" : "doc.on.doc").frame(minHeight: 30) }.accessibilityIdentifier("money-bid-copy")
        FlowRow(spacing: 10) {
            if !b.text.isEmpty { if ready { copy.mainButton() } else { copy.softButton() } }
            if let job = MoneyTried.web(b.link) {
                Button { openURL(job) } label: { Label("Open the job", systemImage: "arrow.up.right.square").frame(minHeight: 30) }.softButton().accessibilityIdentifier("money-bid-open")
            }
            ForEach(b.can, id: \.self) { st in
                Button { Task { await model.bid(b, st, store) } } label: { Text(MoneyTried.Bid.says(st)).frame(minHeight: 30) }.softButton().accessibilityIdentifier("money-bid-\(st)")
            }
            Menu {
                ForEach(MoneyTried.Bid.states, id: \.self) { st in
                    Button { if st != b.state { Task { await model.bid(b, st, store) } } } label: {
                        if st == b.state { Label(MoneyTried.Bid.says(st), systemImage: "checkmark") } else { Text(MoneyTried.Bid.says(st)) }
                    }
                }
            } label: { Label("Where it stands", systemImage: "chevron.up.chevron.down").frame(minHeight: 30) }
                .softButton().accessibilityIdentifier("money-bid-more")
        }
        .font(.nx(.subheadline, .medium))
        words(b.text.isEmpty ? "Nothing written yet." : b.text)
        MoneyFactRows(facts: bidFacts(b))
    }

    private func bidFacts(_ b: MoneyTried.Bid) -> [(name: String, words: String)] {
        var others: [String] = []
        if b.others > 0 { others.append(MoneyIdeas.count(b.others, "bid")) }
        if !b.average.isEmpty { others.append("\(b.average) on average") }
        if !others.isEmpty && !b.seen.isEmpty { others.append("read \(Days.label(b.seen))") }
        let sample = model.tried?.entries.first { $0.id == b.sample }?.title ?? ""
        let l = [("Price", b.price), ("Their budget", b.budget), ("Others bid", others.joined(separator: ", ")), ("Posted by", b.poster), ("Send with it", b.attach),
                 ("Sample", sample), ("Idea", model.page.stream(b.stream)?.title ?? ""), ("Note", b.note)]
        return l.filter { !$0.1.isEmpty }.map { (name: $0.0, words: $0.1) }
    }

    private func emailFacts(_ e: MoneyTried.Email) -> [(name: String, words: String)] {
        let to: String = [e.person, e.to].filter { !$0.isEmpty }.joined(separator: ", ")
        var next: String = e.next
        if !next.isEmpty && !e.due.isEmpty {
            let day: String = MoneyIdeas.when(e.due, today: store.today).text
            next += ", " + MoneyIdeas.inside(day)
        }
        let l: [(name: String, words: String)] = [(name: "To", words: to), (name: "Why them", words: e.why), (name: "Next", words: next)]
        return l.filter { !$0.words.isEmpty }
    }

    @ViewBuilder private func email(_ e: MoneyTried.Email) -> some View {
        MoneyFactRows(facts: emailFacts(e))
        if e.talk.isEmpty {
            words(e.text.isEmpty ? "Nothing written yet." : e.text)
        } else {
            ForEach(Array(e.talk.enumerated()), id: \.offset) { _, m in
                VStack(alignment: .leading, spacing: 4) {
                    Text("\(m.ours ? "You" : e.company), \(Days.label(String(m.at.prefix(10))))").font(.nx(.footnote, .medium)).foregroundStyle(Kit.muted)
                    words(m.words.isEmpty ? m.said : m.words, theirs: !m.ours)
                }
            }
        }
    }

    private func words(_ t: String, theirs: Bool = false) -> some View {
        Text(t).font(.nx(.callout)).foregroundStyle(Kit.ink).textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .kitSurface(theirs ? Kit.accentWash : Kit.rests)
            .accessibilityIdentifier("money-talk-words")
    }
}

/// What works: the next steps, the tests with who answered, which kinds of email do best, and what has been learned.
struct MoneyWorks: View {
    @Environment(NexusStore.self) private var store
    let model: MoneyModel
    let t: MoneyTried
    let open: (String) -> Void
    let talk: (MoneyTried.Row) -> Void

    var body: some View {
        let next = t.rows.filter { !($0.email?.next ?? "").isEmpty }.sorted { due($0) < due($1) }
        if !next.isEmpty {
            Section {
                ForEach(next) { r in
                    Button { talk(r) } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(r.email?.next ?? "").font(.nx(.callout, .semibold)).foregroundStyle(Kit.ink)
                            Text([r.who, due(r) == "9" ? "" : MoneyIdeas.when(due(r), today: store.today).text].filter { !$0.isEmpty }.joined(separator: " · ")).font(.nx(.footnote)).foregroundStyle(Kit.muted)
                        }
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            } header: { SectionTitle(title: "Next steps") }
        }
        Section {
            if t.tests.isEmpty { quiet("No test is running. A test shows here with who answered.") }
            ForEach(t.tests) { MoneyTestCard(t: $0) }
        } header: { SectionTitle(title: "Tests") }
        ForEach(Array(t.compare.enumerated()), id: \.offset) { _, c in
            Section { ForEach(Array(c.rows.enumerated()), id: \.offset) { MoneyArmLine(a: $1) } } header: { SectionTitle(title: c.name) }
        }
        let results = t.entries.filter { $0.kind == "test" || $0.kind == "result" }
        if !results.isEmpty { Section { MoneyLessons(lessons: [], entries: results) } header: { SectionTitle(title: "Other tests and results") } }
        let learned = t.entries.filter { $0.kind == "learned" }
        Section {
            if t.lessons.isEmpty && learned.isEmpty { quiet("Nothing learned yet. The first answer usually teaches something.") }
            MoneyLessons(lessons: t.lessons, entries: learned)
        } header: { SectionTitle(title: "Learned so far") }
        if !t.toTry.isEmpty {
            Section {
                ForEach(Array(t.toTry.enumerated()), id: \.offset) { _, n in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(n.what).font(.nx(.callout, .semibold)).foregroundStyle(Kit.ink)
                        if !n.why.isEmpty { Text(n.why).font(.nx(.footnote)).foregroundStyle(Kit.muted) }
                    }
                }
            } header: { SectionTitle(title: "To try next") }
        }
        let on = model.page.streams.filter { x in x.open && (t.rows.contains { $0.stream == x.id } || t.entries.contains { $0.stream == x.id }) }
        if !on.isEmpty {
            Section {
                ForEach(on) { x in
                    Button { open(x.id) } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(x.title).font(.nx(.callout, .semibold)).foregroundStyle(Kit.ink)
                            let ready = MoneyIdeas.readyWords(model.page.selling[x.id])
                            Text(ready.isEmpty ? t.entries.first { $0.stream == x.id }?.text ?? "" : ready).font(.nx(.footnote)).foregroundStyle(Kit.muted).lineLimit(2)
                        }
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("money-tried-\(x.id)")
                }
            } header: { SectionTitle(title: "What we’re trying") }
        }
    }

    private func due(_ r: MoneyTried.Row) -> String { let d = r.email?.due ?? ""; return d.isEmpty ? "9" : d }
    private func quiet(_ t: String) -> some View { Text(t).font(.nx(.callout)).foregroundStyle(Kit.muted) }
}

/// One test: what it asks, what it says so far, and each way tried with who answered.
struct MoneyTestCard: View {
    let t: MoneyTried.Test
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(t.question).font(.nx(.callout, .semibold)).foregroundStyle(Kit.ink)
            if !t.closed.isEmpty { Text("Finished \(Days.label(String(t.closed.prefix(10))))").font(.nx(.footnote)).foregroundStyle(Kit.muted) }
            if !t.says.isEmpty { Text(t.says).font(.nx(.callout)).foregroundStyle(Kit.ink) }
            ForEach(Array(t.arms.enumerated()), id: \.offset) { MoneyArmLine(a: $1) }
            if !t.guess.isEmpty { Text("Guess beforehand: \(t.guess)").font(.nx(.footnote)).foregroundStyle(Kit.muted) }
            if t.closed.isEmpty && !t.decide.isEmpty { Text("How it gets decided: \(t.decide)").font(.nx(.footnote)).foregroundStyle(Kit.muted) }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }
}

struct MoneyArmLine: View {
    let a: MoneyTried.Test.Arm
    private var came: String {
        if a.sent == 0 { return "None sent" }
        let wrote = "\(a.replied) of \(a.sent) wrote back"
        return a.good > 0 ? wrote + ", \(a.good) good" : wrote
    }
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(a.name).font(.nx(.subheadline, .medium)).foregroundStyle(Kit.ink)
            Spacer(minLength: 8)
            Text(came).font(.nx(.subheadline)).foregroundStyle(Kit.muted).monospacedDigit()
        }
        .accessibilityElement(children: .combine)
    }
}

/// what was learned, from the emails' tests and noted by hand
struct MoneyLessons: View {
    let lessons: [MoneyTried.Lesson]
    let entries: [MoneyTried.Entry]
    var body: some View {
        ForEach(Array(lessons.enumerated()), id: \.offset) { _, l in one(l.says, [l.use, l.sure.isEmpty ? "" : l.sure.prefix(1).uppercased() + l.sure.dropFirst()]) }
        ForEach(entries) { one($0.text, [$0.word, Days.label($0.day)]) }
    }
    private func one(_ says: String, _ under: [String]) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(says).font(.nx(.callout)).foregroundStyle(Kit.ink)
            Text(under.filter { !$0.isEmpty }.joined(separator: " · ")).font(.nx(.footnote)).foregroundStyle(Kit.muted)
        }
        .accessibilityElement(children: .combine)
    }
}
