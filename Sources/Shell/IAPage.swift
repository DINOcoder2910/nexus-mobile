import SwiftUI
import UIKit
import NexusCore

/// An Internal Assessment's Overview (Dec 23 2026, project files ia-workspace/mockup/2-physics-ia.png; NexusCore IAs.swift, the laptop's
/// ias.rs): the question, where it stands, and every comment a teacher or tutor made in one list, each ticked off with Undo. Beside
/// it (under it on the iPhone) the drafts, what it is marked on and the sources cited, then what a project's page always had. The
/// laptop reads the Google Docs; nothing here writes or suggests an IA's words.
struct IAOverview<Below: View, Side: View>: View {
    let workstream: Workstream
    @Binding var sheet: IASheetStart?
    let below: Below
    let side: Side
    @Environment(NexusStore.self) private var store
    @Environment(\.horizontalSizeClass) private var size
    @Environment(\.openURL) private var openURL
    @Environment(\.pushPage) private var pushPage
    @State private var ia: IA?
    @State private var show: IAShow = .todo
    @State private var asking = false
    @State private var question = ""
    @State private var allSources = false

    init(workstream: Workstream, sheet: Binding<IASheetStart?>, @ViewBuilder below: () -> Below, @ViewBuilder side: () -> Side) {
        self.workstream = workstream
        _sheet = sheet
        self.below = below()
        self.side = side()
    }

    private var pad: CGFloat { size == .regular ? 28 : 16 }
    private var canEdit: Bool { store.snapshot.readOnlyReason == nil && ia?.problem == nil }

    var body: some View {
        Group {
            if size == .regular {
                HStack(alignment: .top, spacing: 0) {
                    list(wide: true)
                    ScrollView {
                        VStack(alignment: .leading, spacing: 24) {
                            if let ia { about(ia) }
                            side
                        }
                        .padding(.trailing, pad)
                        .padding(.bottom, 28)
                    }
                    .frame(width: 320)
                    .accessibilityIdentifier("ia-side")
                }
            } else {
                list(wide: false)
            }
        }
        .task(id: "\(workstream.id)|\(store.snapshot.loadedAt.timeIntervalSince1970)") {
            let w = workstream, folder = store.folder
            var now = IA.load(folder, w)
            now?.latex = ia?.latex
            ia = now
            let latex = await IAFacts.latex(folder, w)
            if latex != nil { await LatexHere.shared.look(folder) }
            if !Task.isCancelled { ia?.latex = latex }
        }
        .alert("Research question", isPresented: $asking) {
            TextField("Your question", text: $question)
            Button("Save") {
                let q = question
                store.editIA(workstream, "Research question saved") { try IAEdit.question($0, q) }
            }
            Button("Cancel", role: .cancel) {}
        }
    }

    // MARK: the list

    private func list(wide: Bool) -> some View {
        List {
            if let ia {
                head(ia).modifier(IARow(pad: pad))
                feedbackHead(ia).modifier(IARow(pad: pad))
                feedback(ia)
                VStack(alignment: .leading, spacing: 24) {
                    if !wide { about(ia) }
                    below
                    if !wide { side }
                }
                .padding(.top, 28)
                .padding(.bottom, wide ? 28 : 90)
                .modifier(IARow(pad: pad))
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .environment(\.defaultMinListRowHeight, 0)
        .accessibilityIdentifier("ia-page")
    }

    private func head(_ ia: IA) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            Button { question = ia.question; asking = true } label: {
                Text(ia.question.isEmpty ? "Add your research question" : ia.question)
                    .font(.nx(.body)).foregroundStyle(ia.question.isEmpty ? Theme.accent : Kit.muted)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!canEdit)
            .accessibilityIdentifier("ia-question")
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 130), spacing: 16, alignment: .topLeading)], alignment: .leading, spacing: 14) {
                ForEach(IAFacts.strip(ia, workstream, store)) { f in
                    VStack(alignment: .leading, spacing: 1) {
                        Text(f.value).font(.nx(.title3, .semibold)).foregroundStyle(Kit.ink).monospacedDigit()
                        Text(f.words).font(.nx(.footnote)).foregroundStyle(Kit.muted)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("ia-fact-" + f.id)
                }
            }
            if let p = ia.problem {
                Text("ia.yaml can't be read, so nothing in it can be changed until it is put right. \(p)")
                    .font(.nx(.callout)).foregroundStyle(Kit.muted).accessibilityIdentifier("ia-problem")
            }
            Kit.line.frame(height: 1)
        }
        .padding(.top, 2)
    }

    private func feedbackHead(_ ia: IA) -> some View {
        let n = ia.counts
        let tabs: [(IAShow, String)] = [(.todo, "To do \(n.todo)"), (.answered, "You answered \(n.answered)"), (.settled, "Settled \(n.settled)"), (.notes, "Your notes \(n.notes)")]
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("Feedback").font(.nx(.title3, .semibold)).foregroundStyle(Kit.ink)
                if let at = ia.syncedAt {
                    Text("read from Google Docs \(at.formatted(.relative(presentation: .named)))").font(.nx(.footnote)).foregroundStyle(Kit.muted)
                }
            }
            ScrollView(.horizontal, showsIndicators: false) { KitSwitch(items: tabs, selection: $show) }
            if ia.syncedAt == nil {
                Text(IAFacts.unread(ia)).font(.nx(.callout)).foregroundStyle(Kit.muted).accessibilityIdentifier("ia-unread")
            }
        }
        .padding(.top, 20)
    }

    @ViewBuilder
    private func feedback(_ ia: IA) -> some View {
        let found: [IA.Group] = groups(ia)
        if found.isEmpty && (ia.syncedAt != nil || !ia.feedback.isEmpty) {
            Text(show.nothing).font(.nx(.callout)).foregroundStyle(Kit.muted)
                .padding(.top, 16)
                .modifier(IARow(pad: pad))
                .accessibilityIdentifier("ia-nothing")
        }
        ForEach(found) { g in
            groupHead(g, ia).modifier(IARow(pad: pad))
            ForEach(g.items) { i in
                IAFeedbackRow(item: i, canEdit: canEdit, act: { act($0, i) })
                    .overlay(alignment: .bottom) { if i.id != g.items.last?.id { Kit.line.frame(height: 1).padding(.leading, 44) } }
                    .modifier(IARow(pad: pad))
                    .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                        if canEdit && !i.resolved {
                            Button { act(.tick, i) } label: { Label(i.settled ? "Not settled" : "Settle", systemImage: i.settled ? "arrow.uturn.left" : "checkmark") }
                                .tint(Theme.accent)
                        }
                        if canEdit { Button { act(.task, i) } label: { Label("Make a task", systemImage: "plus") } }
                    }
                    .swipeActions(edge: .leading) { Button { act(.copy, i) } label: { Label("Copy", systemImage: "doc.on.doc") } }
                    .contextMenu { menu(i) }
            }
        }
    }

    /// What the switch shows, by where it sits in the draft; the notes he has settled come last, in one group.
    private func groups(_ ia: IA) -> [IA.Group] {
        var out = ia.groups([show.place])
        if show == .notes {
            let over = ia.groups([.noteSettled]).flatMap(\.items)
            if !over.isEmpty { out.append(IA.Group(part: "Settled notes", items: over)) }
        }
        return out
    }

    private func groupHead(_ g: IA.Group, _ ia: IA) -> some View {
        let marks: Int? = ia.kind.criteria.first { $0.covers(g.part) }?.marks
        return HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(g.part).font(.nx(.callout, .semibold)).foregroundStyle(Kit.ink)
            if g.part == IA.changed && show == .todo {
                Text("check these are settled, then tick them").font(.nx(.footnote)).foregroundStyle(Kit.muted)
            } else if let marks {
                Text("\(marks) marks").font(.nx(.footnote)).foregroundStyle(Kit.muted)
            }
        }
        .padding(.top, 20)
        .padding(.bottom, 2)
    }

    @ViewBuilder
    private func menu(_ i: IA.Item) -> some View {
        if let u = i.url { Button { openURL(u) } label: { Label(i.byHand ? "Open its link" : "Open in the Doc", systemImage: "arrow.up.right.square") } }
        if canEdit && !i.resolved {
            Button { act(.tick, i) } label: { Label(i.settled ? "Not settled" : "Settle", systemImage: i.settled ? "arrow.uturn.left" : "checkmark.square") }
        }
        Button { act(.copy, i) } label: { Label("Copy", systemImage: "doc.on.doc") }
        if canEdit { Button { act(.task, i) } label: { Label("Make a task…", systemImage: "plus") } }
        if canEdit && i.byHand {
            Button { act(.edit, i) } label: { Label("Edit…", systemImage: "pencil") }
            Button(role: .destructive) { act(.remove, i) } label: { Label("Remove", systemImage: "trash") }
        }
    }

    private func act(_ a: IAAct, _ i: IA.Item) {
        switch a {
        case .open:
            if let u = i.url { openURL(u) } else if canEdit { act(.edit, i) }
        case .tick:
            guard !i.resolved else { return }
            let day: String? = i.settled ? nil : store.today
            let words = (i.settled ? "To do again: " : "Settled: ") + IAFacts.short(i.text)
            store.editIA(workstream, words) { t in
                try i.byHand ? IAEdit.done(t, feedback: i.itemId, day: day) : IAEdit.tick(t, comment: i.itemId, day: day)
            }
        case .copy:
            UIPasteboard.general.string = i.text
            store.toast = .init(message: "Copied")
        case .task:
            store.capture = .init(workstream: workstream.id, parent: nil, plan: nil, text: IAFacts.oneLine(i.text))
        case .edit:
            if let f = ia?.feedback.first(where: { $0.id == i.itemId }) { sheet = IASheetStart(workstream: workstream.id, editing: f) }
        case .remove:
            store.editIA(workstream, "Removed: " + IAFacts.short(i.text)) { try IAEdit.remove($0, feedback: i.itemId) }
        }
    }

    // MARK: beside it

    @ViewBuilder
    private func about(_ ia: IA) -> some View {
        card("Drafts", nil) {
            if let l = ia.latex { latexRow(l) }
            if ia.latex != nil && !ia.drafts.isEmpty { Kit.line.frame(height: 1) }
            if ia.drafts.isEmpty && ia.latex == nil {
                line(Text("No draft linked. Link one on your laptop."), nil)
            }
            ForEach(Array(ia.drafts.enumerated()), id: \.offset) { i, d in
                if i > 0 { Kit.line.frame(height: 1) }
                Button { if let u = URL(string: d.url) { openURL(u) } } label: {
                    line(Text(draftName(d, ia)), ia.doc(d)?.editedDay.map(IAFacts.day))
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("ia-draft")
            }
        }
        if !ia.kind.criteria.isEmpty {
            card("What it's marked on", nil) {
                ForEach(Array(ia.kind.criteria.enumerated()), id: \.offset) { i, c in
                    if i > 0 { Kit.line.frame(height: 1) }
                    line(Text("\(c.name) ").foregroundColor(Kit.ink) + Text("\(c.marks) marks").font(.nx(.footnote)).foregroundColor(Kit.muted), ia.standing(c))
                }
            }
        }
        let cited = ia.sources
        if !cited.isEmpty {
            card("Sources", "\(cited.count) cited") {
                ForEach(Array((allSources ? cited : Array(cited.prefix(6))).enumerated()), id: \.offset) { i, s in
                    if i > 0 { Kit.line.frame(height: 1) }
                    line(Text(s), nil)
                }
                if cited.count > 6 && !allSources {
                    Button("\(cited.count - 6) more") { allSources = true }
                        .font(.nx(.callout)).foregroundStyle(Theme.accent).buttonStyle(.borderless).padding(.vertical, 8)
                }
            }
        }
    }

    /// The LaTeX draft: a tap opens it in the editor here (LatexView); with a core too old for that, on Overleaf when it is there.
    @ViewBuilder
    private func latexRow(_ l: IA.Latex) -> some View {
        if LatexHere.shared.ready, let pushPage {
            VStack(alignment: .leading, spacing: 0) {
                Button { pushPage(.latex(workstream.folder + "/latex")) } label: { line(Text(l.name), l.pages.map(IAFacts.pages)) }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("ia-latex")
                if let there = l.overleaf {
                    Text("Your laptop keeps it the same as Overleaf.").font(.nx(.footnote)).foregroundStyle(Kit.muted)
                    Button("Open on Overleaf") { openURL(there) }
                        .font(.nx(.callout)).foregroundStyle(Theme.accent).buttonStyle(.borderless).padding(.vertical, 8)
                        .accessibilityIdentifier("ia-overleaf")
                }
            }
        } else if let there = l.overleaf {
            VStack(alignment: .leading, spacing: 0) {
                Button { openURL(there) } label: { line(Text(l.name), l.pages.map(IAFacts.pages)) }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("ia-latex")
                Text("Your laptop keeps it the same as Overleaf.").font(.nx(.footnote)).foregroundStyle(Kit.muted).padding(.bottom, 10)
            }
        } else {
            line(Text(l.name), l.pages.map(IAFacts.pages)).accessibilityIdentifier("ia-latex")
        }
    }

    private func draftName(_ d: IA.Draft, _ ia: IA) -> String {
        if !d.label.isEmpty { return d.label }
        if d == ia.mainDraft { return "The one you're writing" }
        return ia.doc(d)?.name ?? "Google Doc"
    }

    private func card<C: View>(_ title: String, _ note: String?, @ViewBuilder _ rows: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(title).font(.nx(.title3, .semibold)).foregroundStyle(Kit.ink)
                if let note { Text(note).font(.nx(.footnote)).foregroundStyle(Kit.muted) }
            }
            VStack(alignment: .leading, spacing: 0) { rows() }
                .padding(.horizontal, 14).padding(.vertical, 2)
                .frame(maxWidth: .infinity, alignment: .leading)
                .kitSurface()
        }
    }

    private func line(_ words: Text, _ fact: String?) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            words.font(.nx(.callout)).foregroundStyle(Kit.ink).multilineTextAlignment(.leading)
            Spacer(minLength: 8)
            if let fact { Text(fact).font(.nx(.footnote)).foregroundStyle(Kit.muted) }
        }
        .padding(.vertical, 10)
        .contentShape(Rectangle())
    }
}

/// Feedback's switch.
enum IAShow: Hashable {
    case todo, answered, settled, notes
    var place: IA.Place { self == .todo ? .todo : self == .answered ? .answered : self == .settled ? .settled : .note }
    var nothing: String {
        switch self {
        case .todo: return "Nothing to do."
        case .answered: return "No comment is waiting on a teacher after your reply."
        case .settled: return "Nothing settled yet. Tick a comment and it moves here."
        case .notes: return "Comments you leave yourself in the Doc show here."
        }
    }
}

enum IAAct { case open, tick, copy, task, edit, remove }

/// A row of the IA's list: the page's own margins, no list lines.
private struct IARow: ViewModifier {
    let pad: CGFloat
    func body(content: Content) -> some View {
        content
            .listRowInsets(EdgeInsets(top: 0, leading: pad, bottom: 0, trailing: pad))
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
    }
}

/// One comment: its tick, what was said, on which words, by whom and when, and the replies. A tap opens it in the Doc.
struct IAFeedbackRow: View {
    let item: IA.Item
    let canEdit: Bool
    let act: (IAAct) -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 4) {
            Button { act(.tick) } label: {
                Image(systemName: item.settled ? "checkmark.square.fill" : "square")
                    .font(.system(size: 21))
                    .foregroundStyle(item.settled ? Theme.accent : Kit.muted)
                    .frame(width: 40, height: 40, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!canEdit || item.resolved)
            .accessibilityLabel(item.resolved ? "Settled in Google Docs" : item.settled ? "Not settled" : "Settle")
            .accessibilityIdentifier("ia-tick-" + item.itemId)
            Button { act(.open) } label: { words }
                .buttonStyle(.plain)
                .accessibilityIdentifier("ia-comment-" + item.itemId)
        }
        .padding(.vertical, 4)
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(item.text).font(.nx(.body)).foregroundStyle(item.settled ? Kit.muted : Kit.ink)
                Spacer(minLength: 8)
                if let d = item.day { Text(IAFacts.day(d)).font(.nx(.footnote)).foregroundStyle(Kit.muted) }
            }
            if !item.quote.isEmpty {
                Text("on “\(IAFacts.oneLine(item.quote))”").font(.nx(.callout)).foregroundStyle(Kit.muted).lineLimit(2)
            }
            if !who.isEmpty { Text(who).font(.nx(.footnote)).foregroundStyle(Kit.muted) }
            ForEach(Array(item.replies.enumerated()), id: \.offset) { _, r in
                if !r.text.isEmpty {
                    HStack(alignment: .top, spacing: 8) {
                        Kit.line.frame(width: 3)
                        Text((r.mine ? "You" : r.who) + ": " + r.text).font(.nx(.callout)).foregroundStyle(Kit.muted)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 8)
        .contentShape(Rectangle())
    }

    private var who: String {
        let mine = item.place == .note || item.place == .noteSettled
        return [mine ? "" : item.who, item.from].filter { !$0.isEmpty }.joined(separator: ", ")
    }
}

/// What an IA's page and the IAs page both say.
enum IAFacts {
    struct Fact: Identifiable {
        let id: String
        let value: String
        let words: String
    }

    /// The IAs in the folder that aren't finished, in the sidebar's order.
    @MainActor
    static func all(_ store: NexusStore) -> [Workstream] {
        let s = store.snapshot
        guard s.isDataFolder else { return [] }
        let layout = SidebarLayoutModel.shared.layout
        var out: [Workstream] = []
        for g in SidebarLayout.inOrder(s.groups, by: layout.groups, id: { $0.id }) {
            let list = SidebarLayout.inOrder(s.workstreams(in: g), by: layout.subjects) { $0.id }
            out += list.filter { !$0.finished && IA.kind($0) != nil }
        }
        return out
    }

    /// The same, soonest hand-in first and those with no date last (the laptop's IAs page).
    @MainActor
    static func soonest(_ store: NexusStore) -> [Workstream] {
        let dated = all(store).enumerated().map { (at: $0.offset, due: due($0.element, store) ?? "9", w: $0.element) }
        return dated.sorted { a, b in a.due == b.due ? a.at < b.at : a.due < b.due }.map(\.w)
    }

    /// The soonest due date of its open tasks.
    @MainActor
    static func due(_ w: Workstream, _ store: NexusStore) -> String? {
        store.planning.open.filter { $0.shows(in: w.id) }.compactMap(\.due).min()
    }

    @MainActor
    static func days(_ due: String?, _ store: NexusStore) -> (value: String, words: String) {
        guard let due else { return ("No date yet", "give one of its tasks a due date") }
        let n = Days.between(store.today, due)
        if n == 0 { return ("Today", Days.label(due)) }
        if n < 0 { return (n == -1 ? "Yesterday" : "\(-n) days ago", "was due \(Days.label(due))") }
        return (n == 1 ? "1 day" : "\(n) days", "to \(Days.label(due))")
    }

    @MainActor
    static func strip(_ ia: IA, _ w: Workstream, _ store: NexusStore) -> [Fact] {
        let d = days(due(w, store), store)
        var out = [Fact(id: "days", value: d.value, words: d.words)]
        let doc = ia.mainDoc
        if let l = ia.latexDraft {
            if let wanted = ia.kind.pages {
                out.append(Fact(id: "words", value: l.pages.map(IAFacts.pages) ?? "No PDF yet", words: l.pages == nil ? "\(wanted) wanted" : "of \(wanted)"))
            }
        } else if let limit = ia.limit {
            out.append(Fact(id: "words", value: doc.map { $0.words.formatted() } ?? "No count", words: "words of \(limit.formatted())"))
        } else if let pages = ia.kind.pages {
            out.append(Fact(id: "words", value: pages, words: doc.map { "\($0.words.formatted()) words so far" } ?? "is what it should fill"))
        } else if let doc {
            out.append(Fact(id: "words", value: doc.words.formatted(), words: "words"))
        }
        let todo = ia.items.filter { $0.place == .todo }
        let from = Set(todo.map(\.who).filter { !$0.isEmpty })
        var people = "from feedback"
        if let one = from.first { people = from.count == 1 ? "from \(one)" : "from \(from.count) people" }
        out.append(Fact(id: "todo", value: "\(todo.count) to do", words: people))
        if let day = doc?.editedDay { out.append(Fact(id: "edited", value: IAFacts.day(day), words: "draft last edited")) }
        return out
    }

    static func unread(_ ia: IA) -> String {
        if let l = ia.latexDraft {
            return l.overleaf == nil ? "What a teacher says shows here once you put it in with Add feedback."
                                     : "Overleaf doesn't share its comments with other apps, so add what a teacher writes there with Add feedback."
        }
        return ia.drafts.isEmpty ? "Your laptop reads the comments from Google Docs. Link a draft there first."
                                 : "Your laptop reads the comments from Google Docs. They show here once it has read this draft."
    }

    static func pages(_ n: Int) -> String { n == 1 ? "1 page" : "\(n) pages" }

    /// Its LaTeX project, read off the main thread.
    static func latex(_ folder: URL, _ w: Workstream) async -> IA.Latex? {
        await Task.detached(priority: .userInitiated) { IA.latex(folder, w) }.value
    }

    /// "4 Dec"
    static func day(_ iso: String) -> String { Days.label(iso).split(separator: " ").dropFirst().joined(separator: " ") }
    static func oneLine(_ s: String) -> String { s.split(whereSeparator: \.isWhitespace).joined(separator: " ") }
    static func short(_ s: String) -> String { let t = oneLine(s); return t.count > 50 ? String(t.prefix(48)) + "…" : t }
}

extension NexusStore {
    /// One edit of an IA's ia.yaml (NexusCore IAEdit), read fresh and written with Undo on the bar and in Actions. False when it
    /// couldn't be made; the file is then as it was.
    @discardableResult
    func editIA(_ w: Workstream, _ message: String, _ make: (String) throws -> String) -> Bool {
        if let r = snapshot.readOnlyReason { problem = r; return false }
        let rel = w.folder + "/" + IA.file
        let url = folder.appendingPathComponent(rel)
        let there = FileManager.default.fileExists(atPath: url.path)
        do {
            let before = there ? try FolderAccess.read(url) : ""
            let after = try make(before)
            guard after != before else { return true }
            try FolderAccess.write(url, after)
            reload()
            didWrite(touched: [rel])
            var c = Change(file: rel, before: before, after: after, message: message)
            c.created = !there
            toast = Toast(message: message, change: c)
            recordAction(c)
            return true
        } catch {
            problem = "\(error)"
            return false
        }
    }
}
