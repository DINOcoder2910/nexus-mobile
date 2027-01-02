import NexusCore
import QuickLook
import SwiftUI

/// Money › Samples: everything made to show, newest first, each with its idea.
struct MoneySamplesPart: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.openURL) private var openURL
    @Environment(\.space) private var space
    let model: MoneyModel
    let open: (String) -> Void
    @State private var preview: URL?
    @State private var pdf: PdfOpen?

    var body: some View {
        let l = model.tried?.samples ?? []
        ScrollView {
            VStack(alignment: .leading, spacing: space.partGap) {
                if model.tried == nil {
                    LoadingNote(what: "Reading the samples", rows: 3)
                } else if l.isEmpty {
                    EmptyNote(title: "No sample yet", detail: "When Claude makes something to show a buyer, its picture is here.", icon: "photo")
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: Device.isPhone ? 260 : 220, maximum: Device.isPhone ? .infinity : 340), spacing: space.colPad, alignment: .top)], alignment: .leading, spacing: space.partGap) {
                    ForEach(l) { one($0) }
                }
                MoneyFacts(model: model)
            }
            .padding(.horizontal, space.colPad).padding(.top, space.partGap).padding(.bottom, PhonePlus.room)
        }
        .background(Kit.page)
        .accessibilityIdentifier("money-samples")
        .refreshable { await model.load(store) }
        .quickLookPreview($preview)
        .pdfPage($pdf)
    }

    private func one(_ e: MoneyTried.Entry) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Button { show(e) } label: {
                VStack(alignment: .leading, spacing: 8) {
                    MoneyPicture(path: e.picture, icon: e.web != nil ? "globe" : "doc", shape: Device.isPhone ? 2.8 : 1.7)
                    Text(e.title).font(.nx(.callout, .semibold)).foregroundStyle(Kit.ink).multilineTextAlignment(.leading)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Open \(e.title)")
            .accessibilityIdentifier("money-sample-\(e.id)")
            if let x = model.page.stream(e.stream) {
                Button { open(x.id) } label: {
                    HStack(spacing: 4) { Text(x.title); Image(systemName: "chevron.right").imageScale(.small).accessibilityHidden(true) }
                        .font(.nx(.footnote)).foregroundStyle(Kit.muted).frame(minHeight: space.tap).contentShape(Rectangle())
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

/// Money › Messages (nexus `desktop/src/income/Talk.tsx`): every email, bid and talk in the one table, by what came of each, with the one he
/// picked beside them; or What works (the tests and what they taught). Views, filter, order and groups open from View in the bar.
struct MoneyMessagesPart: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.space) private var space
    let model: MoneyModel
    let works: Bool
    let open: (String) -> Void
    @Environment(\.horizontalSizeClass) private var across
    @State private var picked: String?
    @State private var wide = false
    private var phone: Bool { Device.isPhonePage(across) }

    var body: some View {
        Panes(picked: $picked) {
            Group {
                if let t = model.tried {
                    if works { learned(t) } else { messages(t) }
                } else {
                    LoadingNote(what: "Reading the messages", rows: 4).padding(space.colPad).frame(maxHeight: .infinity, alignment: .top)
                }
            }
            .onGeometryChange(for: Bool.self) { $0.size.width >= 560 } action: { wide = $0 }
        } side: { id in
            MoneyTalkDetail(model: model, id: id, stream: nil) { picked = nil }
        }
        .onChange(of: works) { _, _ in picked = nil }
    }

    private func learned(_ t: MoneyTried) -> some View {
        List(plain: phone) {
            broken(t)
            MoneyWorks(model: model, t: t, open: open, talk: { picked = $0.id })
        }
        .flatOnPhone(phone, grouped: true)
        .listSectionSpacing(space.partGap)
        .contentMargins(.bottom, phone ? PhonePlus.room : 0, for: .scrollContent)
        .accessibilityIdentifier("money-works-page")
        .refreshable { await model.load(store) }
    }

    @ViewBuilder private func broken(_ t: MoneyTried) -> some View {
        if !t.broken.isEmpty { Section { ForEach(t.broken, id: \.self) { ProblemNote(what: $0).bareRow() } }.flatRow(phone, line: false) }
    }

    private func messages(_ t: MoneyTried) -> some View {
        DataTable(Self.spec(t, space: space, picked: picked, open: { picked = $0 }), rows: t.rows) {
            ForEach(t.broken, id: \.self) { ProblemNote(what: $0).padding(space.colPad).framedRow(line: false) }
        } lead: {
            EmptyView()
        } foot: {
            MoneyFacts(model: model).padding(.horizontal, space.colPad).padding(.vertical, space.partGap).framedRow(line: false)
        } menu: { r in
            MoneyRowMenu(model: model, r: r)
        } row: { r in
            MoneyRowLine(r: r, today: store.today, wide: wide, pad: space.colPad) { picked = r.id }
                .contextMenu { MoneyRowMenu(model: model, r: r) }
        }
        .accessibilityIdentifier("money-messages")
    }

    /// The laptop's page "money-messages" (its talktable.tsx): the same views and column ids, so a view saved on one is on the other.
    static func spec(_ t: MoneyTried, space: LayoutSpace, picked: String?, open: @escaping (String) -> Void) -> TableSpec<MoneyTried.Row> {
        let views = MoneyTalkTable.views.map { TablePageView(id: $0.id, name: $0.name, look: $0.look, empty: $0.empty) }
        return TableSpec(page: "money-messages", one: "message", many: "messages", columns: MoneyTalkTable.columns(t.rows), views: views,
                         findPrompt: "Search every message", open: { open($0.id) }, empty: "Nothing written yet. Emails and bids Claude writes show here, with who answered.",
                         framed: true, picked: picked, lineFrom: space.colPad)
    }
}

/// what can be done with a message without opening it: a bid's next states
struct MoneyRowMenu: View {
    @Environment(NexusStore.self) private var store
    let model: MoneyModel
    let r: MoneyTried.Row

    var body: some View {
        if let b = r.bid {
            if !b.text.isEmpty { Button { UIPasteboard.general.string = b.text; store.toast = .init(message: "Bid copied") } label: { Label("Copy the bid", systemImage: "doc.on.doc") } }
            ForEach(b.can, id: \.self) { st in Button(MoneyTried.Bid.says(st)) { Task { await model.bid(b, st, store) } } }
        } else if let e = r.email, !e.text.isEmpty {
            Button { UIPasteboard.general.string = e.text; store.toast = .init(message: "Email copied") } label: { Label("Copy the email", systemImage: "doc.on.doc") }
        }
    }
}

/// An email, a bid or a talk in a list: who and what about, how it stands, and its day. Three things; the rest is beside it.
struct MoneyRowLine: View {
    @Environment(\.space) private var space
    let r: MoneyTried.Row
    let today: String
    let wide: Bool
    /// the air at its sides
    let pad: CGFloat
    let press: () -> Void

    var body: some View {
        Button(action: press) {
            Group {
                if wide {
                    HStack(spacing: 12) {
                        names.frame(maxWidth: .infinity, alignment: .leading)
                        stands.frame(width: 170, alignment: .leading)
                        when.frame(width: 150, alignment: .trailing)
                    }
                } else {
                    VStack(alignment: .leading, spacing: 4) {
                        names
                        FlowRow(spacing: 12) { stands; when }
                    }
                }
            }
            .padding(.horizontal, pad).padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: space.row2, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("money-row-\(r.id)")
    }

    private var names: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(r.who).font(.nx(.callout, .medium)).foregroundStyle(Kit.ink)
            let under = r.subject.isEmpty ? r.words : r.subject
            if !under.isEmpty { Text(under).font(.nx(.footnote)).foregroundStyle(Kit.muted).lineLimit(1) }
        }
        .multilineTextAlignment(.leading)
    }

    private var stands: some View {
        HStack(spacing: 6) { MoneyMark(tone: r.tone); Text(r.said).font(.nx(.footnote)).foregroundStyle(Kit.ink) }
    }

    @ViewBuilder private var when: some View {
        if let day { Text(day.text).font(.nx(.footnote)).foregroundStyle(day.soon ? Theme.soon : Kit.muted) }
    }

    private var day: (text: String, soon: Bool)? {
        if !r.at.isEmpty { return (Days.label(String(r.at.prefix(10))), false) }
        guard !r.planned.isEmpty else { return nil }
        if r.bid == nil { return ("Planned \(MoneyIdeas.dayMonth(r.planned))", false) }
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

/// An idea's email or bid, over the idea: from the right where there is room for both, else as a sheet.
struct MoneyTalkOver: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var still
    let model: MoneyModel
    @Binding var row: MoneyTried.Row?
    let stream: String
    @State private var width: CGFloat = 0

    /// (under this the idea behind it would be a strip)
    private var room: Bool { width >= 640 }

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .trailing) {
                ZStack(alignment: .trailing) {
                    if room, let row {
                        Color.clear.contentShape(Rectangle()).onTapGesture { self.row = nil }.accessibilityHidden(true)
                        MoneyTalkDetail(model: model, id: row.id, stream: stream) { self.row = nil }
                            .id(row.id)
                            .frame(width: 400)
                            .frame(maxHeight: .infinity, alignment: .top)
                            .background { Kit.page.shadow(color: .black.opacity(0.18), radius: 18, x: -4).ignoresSafeArea(edges: .bottom) }
                            .overlay(alignment: .leading) { Kit.line.frame(width: 1).ignoresSafeArea(edges: .bottom).allowsHitTesting(false) }
                            .transition(still ? .opacity : .move(edge: .trailing).combined(with: .opacity))
                    }
                }
                .animation(Kit.snap, value: row?.id)
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .sheet(item: Binding(get: { room ? nil : row }, set: { if !room { row = $0 } })) { r in
                MoneyTalkDetail(model: model, id: r.id, stream: stream) { row = nil }
                    .background(Kit.page)
                    .modifier(SheetUndoBar())
                    .presentationDetents([.large])
            }
    }
}

/// An email with its answers, or a bid with its words and what to do with it.
struct MoneyTalkDetail: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.openURL) private var openURL
    let model: MoneyModel
    let id: String
    /// the idea whose page it is over; nil: beside Messages
    let stream: String?
    let close: () -> Void
    @State private var copied = false

    /// (as it is now: I sent it changes it)
    private var row: MoneyTried.Row? { (stream.flatMap { model.ideas[$0] } ?? model.tried)?.rows.first { $0.id == id } }

    var body: some View {
        if let row {
            Detail(row.who, id: id, onClose: close) {
                about(row)
                if let b = row.bid { bid(b) } else if let e = row.email { email(e) } else { words(row.words) }
            } head: {
                HStack(spacing: 6) {
                    MoneyMark(tone: row.tone)
                    Text(row.said).font(.nx(.subheadline, .medium)).foregroundStyle(Kit.ink)
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("money-talk-state")
            } foot: {
                if let b = row.bid { bidFoot(b, ready: row.back == .unsent) } else if let e = row.email { emailFoot(e) }
            }
        } else {
            Detail("This message is gone", id: id, onClose: close) { EmptyView() }
        }
    }

    /// what it is about, and its day
    @ViewBuilder private func about(_ r: MoneyTried.Row) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            if !r.subject.isEmpty { Text(r.subject).font(.nx(.subheadline)).foregroundStyle(Kit.muted) }
            if let b = r.bid, r.back == .unsent, !b.closes.isEmpty {
                let w = MoneyIdeas.when(b.closes, today: store.today, by: "")
                Text("Closes \(MoneyIdeas.inside(w.text))").font(.nx(.subheadline)).foregroundStyle(w.soon ? Theme.soon : Kit.muted)
            } else if !r.at.isEmpty {
                Text(day(r)).font(.nx(.subheadline)).foregroundStyle(Kit.muted)
            } else if !r.planned.isEmpty {
                Text("Planned for \(MoneyIdeas.dayMonth(r.planned))").font(.nx(.subheadline)).foregroundStyle(Kit.muted)
            }
        }
    }

    /// its day and time, and how long they took to answer
    private func day(_ r: MoneyTried.Row) -> String {
        let took = r.email?.took ?? ""
        return MoneyTried.Moment(r.at).words + (took.isEmpty ? "" : ", answered in \(took)")
    }

    // MARK: a bid

    @ViewBuilder private func bidFoot(_ b: MoneyTried.Bid, ready: Bool) -> some View {
        let copy = Button {
            UIPasteboard.general.string = b.text
            copied = true
        } label: { Label(copied ? "Copied" : "Copy the bid", systemImage: copied ? "checkmark" : "doc.on.doc") }.accessibilityIdentifier("money-bid-copy")
        Group {
            if !b.text.isEmpty { if ready { copy.mainButton() } else { copy.softButton() } }
            if let job = MoneyTried.web(b.link) {
                Button { openURL(job) } label: { Label("Open the job", systemImage: "arrow.up.right.square") }.softButton().accessibilityIdentifier("money-bid-open")
            }
        }
        .font(.nx(.subheadline, .medium))
        if b.text.isEmpty && MoneyTried.web(b.link) == nil { Text("Nothing written yet.").font(.nx(.footnote)).foregroundStyle(Kit.muted) }
    }

    @ViewBuilder private func bid(_ b: MoneyTried.Bid) -> some View {
        FlowRow(spacing: 8) {
            ForEach(b.can, id: \.self) { st in
                Button(MoneyTried.Bid.says(st)) { Task { await model.bid(b, st, store) } }.softButton().accessibilityIdentifier("money-bid-\(st)")
            }
            Menu {
                ForEach(MoneyTried.Bid.states, id: \.self) { st in
                    Button { if st != b.state { Task { await model.bid(b, st, store) } } } label: {
                        if st == b.state { Label(MoneyTried.Bid.says(st), systemImage: "checkmark") } else { Text(MoneyTried.Bid.says(st)) }
                    }
                }
            } label: { Label("Where it stands", systemImage: "chevron.up.chevron.down") }
                .softButton().accessibilityIdentifier("money-bid-more")
        }
        .font(.nx(.subheadline, .medium))
        DetailPart("The bid, word for word") { words(b.text.isEmpty ? "Nothing written yet." : b.text) }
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

    /// what happens next and what came of it, over the words
    private func emailNow(_ e: MoneyTried.Email) -> [(name: String, words: String)] {
        var next: String = e.next
        if !next.isEmpty && !e.due.isEmpty {
            let day: String = MoneyIdeas.when(e.due, today: store.today).text
            next += ", " + MoneyIdeas.inside(day)
        }
        let l: [(name: String, words: String)] = [(name: "Next", words: next), (name: "Outcome", words: e.outcome.joined(separator: ". "))]
        return l.filter { !$0.words.isEmpty }
    }

    private func emailFacts(_ e: MoneyTried.Email) -> [(name: String, words: String)] {
        let to: String = [e.person, e.to].filter { !$0.isEmpty }.joined(separator: ", ")
        let test: String = model.tried?.tests.first { $0.id == e.test && !e.test.isEmpty }?.question ?? ""
        let price: String = e.about.contains { $0.name == "Price" } ? "" : row?.price ?? ""
        var l: [(name: String, words: String)] = [(name: "To", words: to), (name: "Idea", words: model.page.stream(e.stream)?.title ?? ""), (name: "Offer", words: e.offer), (name: "Price", words: price)]
        // (a name said twice would be one row's id twice)
        for f in e.about where !l.contains(where: { $0.name == f.name && !$0.words.isEmpty }) { l.append((name: f.name, words: f.value)) }
        l.append((name: "Why them", words: e.why))
        l.append((name: "Part of", words: test))
        return l.filter { !$0.words.isEmpty }
    }

    /// what each side promised, and by when
    @ViewBuilder private func agreed(_ l: [MoneyTried.Promise]) -> some View {
        if !l.isEmpty {
            DetailPart("Agreed") {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(Array(l.enumerated()), id: \.offset) { _, a in
                        let late = !a.done && Days.isIso(a.due) && a.due < store.today
                        VStack(alignment: .leading, spacing: 2) {
                            Text(a.what).font(.nx(.callout)).foregroundStyle(Kit.ink)
                            Text((a.ours ? "You promised" : "They promised") + (a.done ? ", done" : !Days.isIso(a.due) ? "" : late ? ", late, was due \(Days.label(a.due))" : ", due \(Days.label(a.due))"))
                                .font(.nx(.footnote)).foregroundStyle(late ? Theme.late : Kit.muted)
                        }
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityElement(children: .combine)
                    }
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("money-agreed")
        }
    }

    @ViewBuilder private func emailFoot(_ e: MoneyTried.Email) -> some View {
        Button {
            UIPasteboard.general.string = e.text
            copied = true
        } label: { Label(copied ? "Copied" : "Copy the email", systemImage: copied ? "checkmark" : "doc.on.doc") }
            .softButton().font(.nx(.subheadline, .medium)).disabled(e.text.isEmpty)
            .accessibilityIdentifier("money-email-copy")
        if let mail = MoneyTried.web(e.gmail) {
            Button { openURL(mail) } label: { Label("Open in Gmail", systemImage: "envelope") }
                .softButton().font(.nx(.subheadline, .medium)).accessibilityIdentifier("money-email-gmail")
        }
    }

    /// what was said, his at the right as in any chat
    @ViewBuilder private func email(_ e: MoneyTried.Email) -> some View {
        let now = emailNow(e)
        if !now.isEmpty { MoneyFactRows(facts: now) }
        agreed(e.agreed)
        DetailPart(e.talk.count > 1 ? "The conversation, word for word" : e.talk.isEmpty && e.sent.isEmpty ? "The email, not sent yet" : "The email, word for word") {
            if e.talk.isEmpty {
                words(e.text.isEmpty ? "Nothing written yet." : e.text)
            } else {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(Array(e.talk.enumerated()), id: \.offset) { _, m in
                        VStack(alignment: m.ours ? .trailing : .leading, spacing: 4) {
                            words(m.words.isEmpty ? m.said : m.words, ours: m.ours)
                            Text(under(m, e)).font(.nx(.footnote)).foregroundStyle(Kit.muted)
                            if !m.info.isEmpty { Text("Told us: \(m.info)").font(.nx(.footnote)).foregroundStyle(Kit.ink) }
                            if !m.learned.isEmpty { Text("Taught: \(m.learned)").font(.nx(.footnote)).foregroundStyle(Kit.ink) }
                        }
                        .frame(maxWidth: .infinity, alignment: m.ours ? .trailing : .leading)
                        .padding(m.ours ? .leading : .trailing, 32)
                    }
                }
            }
        }
        if let sample = MoneyTried.web(e.link) {
            Button { openURL(sample) } label: { Label("See the sample", systemImage: "arrow.up.right.square") }
                .softButton().font(.nx(.subheadline, .medium)).accessibilityIdentifier("money-email-sample")
        }
        MoneyFactRows(facts: emailFacts(e))
    }

    /// whose words, when, how they came when not by email, and what they said in short
    private func under(_ m: MoneyTried.Said, _ e: MoneyTried.Email) -> String {
        let why = m.why.replacingOccurrences(of: "-", with: " ")
        return [m.ours ? "You" : e.company, MoneyTried.Moment(m.at).words, m.via, m.words.isEmpty ? "" : m.said, why].filter { !$0.isEmpty }.joined(separator: ", ")
    }

    private func words(_ t: String, ours: Bool? = nil) -> some View {
        Text(t).font(.nx(.subheadline)).foregroundStyle(Kit.ink).textSelection(.enabled)
            .frame(maxWidth: ours == nil ? .infinity : nil, alignment: .leading)
            .padding(14)
            .kitSurface(ours == true ? Kit.accentWash : Kit.rests)
            .accessibilityIdentifier("money-talk-words")
    }
}
