import SwiftUI
import PDFKit
import NexusCore

/// The paper he picked in the question bank's Papers, beside the list or as a page (the laptop's BankPapers.tsx PaperSide): its page,
/// its questions as squares coloured by how each went, and what is left of it to practise. Everything else it does is under ⋯.
struct BankPaperSide: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.pushPage) private var pushPage
    @Environment(\.space) private var space
    let workstreamId: String
    let path: String
    let close: () -> Void
    /// a test made from it, where the screen under it opens one
    var test: ((String) -> Void)?

    @State private var rows: [BankRow] = []
    @State private var read = false
    @State private var making = false
    @State private var sheet: BankPaperSheet?
    // where its pages open as pages of this one (the iPhone); on the iPad they join the stack's path
    @State private var open: BankTarget?
    @State private var openList: String?
    @State private var openSet: BankSetTarget?
    @State private var openTest: String?

    private var lib: BankLibrary { BankLibrary.shared }
    private var bank: BankLibrary.Bank? { lib.bank(workstreamId) }
    private var pages: ((Screen) -> Void)? { Device.isPhone ? nil : pushPage }
    private var today: String { Days.today() }

    var body: some View {
        Group {
            if let p = bank?.papers.first(where: { $0.path == path }) { detail(p) } else {
                EmptyNote(title: "This paper is not in the bank any more", detail: "It was moved, renamed or taken out.", icon: "doc")
            }
        }
        .modifier(BankPaperSheets(workstreamId: workstreamId, sheet: $sheet, made: showTest))
        .pageDestinations(pages == nil) { page in
            page
                .navigationDestination(item: $open) { t in BankQuestionView(workstreamId: workstreamId, paper: t.paper, q: t.q) }
                .navigationDestination(item: $openList) { p in BankView(workstreamId: workstreamId, paper: p) }
                .navigationDestination(item: $openSet) { t in BankSetView(workstreamId: workstreamId, set: t.id) }
                .navigationDestination(item: $openTest) { key in MathsPrepPaperView(workstreamId: workstreamId, paper: key) }
        }
        .onChange(of: store.openBoard?.path) { _, _ in BankPaperOpening.shared.done() }
        .task(id: "\(path)|\(lib.version)") { await load() }
    }

    private func load() async {
        // (going down the list asks for the paper he stops at, not for each on the way)
        if !read { try? await Task.sleep(for: .milliseconds(110)) }
        guard !Task.isCancelled else { return }
        var f = BankFilter()
        f.paper = path
        let got = await lib.questions(workstreamId, f, folder: store.folder)
        guard !Task.isCancelled else { return }
        rows = got.filter { $0.paper == path }
        read = true
    }

    // MARK: where its actions go

    private var does: BankPaperDoes {
        BankPaperDoes(question: showQuestion, list: showList, set: showSet, sheet: { sheet = $0 }, test: showTest)
    }
    private func showQuestion(_ t: BankTarget) {
        guard t.starts() else { return }
        if let go = pages { go(.bankQuestion(workstreamId, t.paper, t.q)) } else { open = t }
    }
    private func showList(_ p: String) { if let go = pages { go(.bank(workstreamId, p)) } else { openList = p } }
    private func showSet(_ id: String) { if let go = pages { go(.bankSet(workstreamId, id)) } else { openSet = BankSetTarget(id: id) } }
    private func showTest(_ key: String) {
        if pages == nil { openTest = key } else if let test { test(key) } else {
            // (a page of the path can't push one of its own: the bank's Tests has it)
            lib.tabs[workstreamId] = .tests
            store.toast = .init(message: "Your test is in the question bank's Tests.")
        }
    }

    /// Its questions not marked Done, or all of them again, as a set (one holds 60 at most).
    private func practise(_ p: BankLibrary.Paper, all: Bool) {
        guard !making else { return }
        making = true
        var f = BankFilter()
        f.paper = p.path
        if !all { f.mark = "none|hard|review" }
        let ask = PracticeSets.Ask(n: BankPapers.most, pick: .any, title: p.title)
        Task { @MainActor in
            if let made = await PracticeRun.make(store, workstreamId, ask, filter: f) { showSet(made) }
            making = false
        }
    }

    // MARK: what it says

    private func detail(_ p: BankLibrary.Paper) -> some View {
        let qs = rows.map { BankPapers.Question(q: $0.q, mark: $0.mark, worked: $0.worked, got: $0.got, of: $0.of) }
        let stands = BankPapers.Standing(qs)
        return Detail(p.title, id: p.path, onClose: close) {
            let from = said(p)
            if !from.isEmpty {
                Text(from).font(.nx(.subheadline)).foregroundStyle(Kit.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 4 - space.partGap)
                    .accessibilityIdentifier("bank-paper-say")
            }
            if p.isPdf { BankPaperPages(root: store.folder, path: p.path) { BankPaperOpening.shared.open(p, store) } }
            if p.sorted && !qs.isEmpty { questions(p, qs, stands) }
            facts(p)
            if let s = lib.said[p.path] {
                Text(s).font(.nx(.footnote)).foregroundStyle(Kit.muted).accessibilityIdentifier("bank-paper-said")
            }
        } head: {
            Spacer(minLength: 8)
            Menu { BankPaperMenu(workstreamId: workstreamId, p: p, does: does) } label: {
                Image(systemName: "ellipsis").font(.nx(.subheadline, .semibold)).foregroundStyle(Kit.muted)
                    .frame(width: space.tap, height: space.tap).contentShape(Rectangle())
            }
            .accessibilityLabel("More for this paper")
            .accessibilityIdentifier("bank-paper-menu")
        } foot: {
            ViewThatFits(in: .horizontal) {
                foot(p, stands, words: true)
                foot(p, stands, words: false)
            }
        }
    }

    /// "Your tests and quizzes · May 2023 · Paper 2 · has its markscheme"
    private func said(_ p: BankLibrary.Paper) -> String {
        let from = p.origin.map { o in bank?.origins.first { $0.key == o }?.label ?? o }.joined(separator: ", ")
        var parts: [String] = [from, BankRow.paperFacts(p.facts)]
        if p.isClass, let d = p.facts["classDate"]?.string { parts.append("class " + BankPapers.dayWord(d, today: today)) }
        if p.cells.printout, let w = p.whereOn { parts.append(w) }
        if p.markscheme != nil { parts.append("has its markscheme") }
        return parts.filter { !$0.isEmpty }.joined(separator: " · ")
    }

    private func questions(_ p: BankLibrary.Paper, _ qs: [BankPapers.Question], _ stands: BankPapers.Standing) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text("Questions").foregroundStyle(Kit.muted).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 8)
                Text("\(stands.done) of \(stands.all) done").foregroundStyle(Kit.muted).monospacedDigit().accessibilityIdentifier("bank-paper-done")
            }
            .font(.nx(.footnote, .medium))
            BankSquares(qs: qs) { showQuestion(BankTarget(paper: p.path, q: $0)) }
            if stands.marks.count > 1 { BankSquaresLegend(marks: stands.marks) }
            if let s = stands.scored { Text(s).font(.nx(.footnote)).foregroundStyle(Kit.muted).accessibilityIdentifier("bank-paper-scored") }
            if let q = p.bookmark {
                Button { showQuestion(BankTarget(paper: p.path, q: q)) } label: { Label("Go on at \(BankRow.qName(q))", systemImage: "bookmark.fill").font(.nx(.subheadline, .medium)) }
                    .softButton().tint(Theme.accent)
                    .accessibilityIdentifier("bank-paper-continue")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func facts(_ p: BankLibrary.Paper) -> some View {
        let last = BankPapers.practisedOn(p.cells).map { BankPapers.lastWord($0, today: today) } ?? "Never"
        let written = p.sorted && p.written > 0 ? "\(p.written) of " + BankView.plural(p.questions, "question") : nil
        return DetailFacts([DetailFact("Practised", last), DetailFact("Written on", written), DetailFact("Added", p.cells.added.map { BankPapers.dayWord($0, today: today) })])
    }

    // MARK: what to do about it

    private func foot(_ p: BankLibrary.Paper, _ stands: BankPapers.Standing, words: Bool) -> some View {
        HStack(spacing: 8) {
            main(p, stands)
            Button { BankPaperOpening.shared.open(p, store) } label: {
                Text(BankPaperOpening.shared.path == p.path ? "Opening…" : "Open").lineLimit(1).fixedSize()
            }
            .softButton()
            .disabled(!p.isPdf && p.boards.isEmpty)
            .accessibilityIdentifier("bank-paper-open")
            if let ms = p.markscheme {
                Button { sheet = .markscheme(path: ms) } label: {
                    if words { Text("Markscheme").lineLimit(1).fixedSize() } else { Image(systemName: "checkmark.seal") }
                }
                .softButton()
                .accessibilityLabel("Markscheme")
                .accessibilityIdentifier("bank-paper-ms")
            }
        }
        .font(.nx(.subheadline, .medium))
    }

    @ViewBuilder private func main(_ p: BankLibrary.Paper, _ stands: BankPapers.Standing) -> some View {
        if let b = lib.busy[p.path] {
            LoadingNote(what: b, now: true).lineLimit(1)
                .accessibilityIdentifier("bank-paper-busy")
        } else if !p.sorted && p.isPdf && !p.isClass {
            Button { lib.sort(store, workstreamId, paper: p.path) } label: { Text("Sort its questions").lineLimit(1).fixedSize() }
                .mainButton().tint(Theme.accent)
                .disabled(!lib.canWrite(store))
                .accessibilityIdentifier("bank-paper-sort")
        } else if p.sorted, let words = stands.practise {
            Button { practise(p, all: stands.left == 0) } label: { Text(words).lineLimit(1).fixedSize() }
                .mainButton().tint(Theme.accent)
                .disabled(making || !lib.canWrite(store))
                .accessibilityIdentifier("bank-paper-practise")
        }
    }
}

/// One paper as a page of the iPad's path (Screen.bankPaper), where a slim window has no side for it.
struct BankPaperPage: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let workstreamId: String
    let path: String

    var body: some View {
        BankPaperSide(workstreamId: workstreamId, path: path, close: { dismiss() })
            .detailPage()
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .background(Kit.page)
            .task { if BankLibrary.shared.bank(workstreamId) == nil { BankLibrary.shared.refresh(workstreamId, store: store) } }
    }
}

/// A PDF's page, with the ones before and after it; a tap opens the paper to write on.
private struct BankPaperPages: View {
    let root: URL
    let path: String
    let open: () -> Void
    @Environment(\.space) private var space
    @State private var at = 0
    @State private var count = 0
    @State private var image: UIImage?
    @State private var failed = false

    var body: some View {
        VStack(spacing: 4) {
            Button(action: open) { sheet }
                .buttonStyle(.plain)
                .accessibilityLabel("Page \(at + 1). Open it to write on")
                .accessibilityIdentifier("bank-paper-thumb")
            if count > 1 { turns }
        }
        .frame(maxWidth: .infinity)
        .task(id: path) {
            let url = root.appendingPathComponent(path)
            count = await Task.detached(priority: .utility) { PDFDocument(url: url)?.pageCount ?? 0 }.value
        }
        .task(id: "\(path)|\(at)") {
            let got = await BankClip.rememberedPDF("page|\(path)|\(at)", root: root, path: path, from: (at, 0), to: (at, 1), width: 440)
            guard !Task.isCancelled else { return }
            failed = got == nil
            if let got { image = got }
        }
    }

    private var sheet: some View {
        let shape = RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous)
        return Group {
            if let image {
                Image(uiImage: image).resizable().scaledToFit()
            } else {
                Color.white.aspectRatio(1 / 1.414, contentMode: .fit)
                    .overlay { if failed { Text("Couldn't read this PDF.").font(.nx(.footnote)).foregroundStyle(Color.gray) } else { ProgressView().tint(.gray) } }
            }
        }
        // (on the iPhone the whole page would push everything else about the paper off the screen)
        .frame(maxHeight: Device.isPhone ? 380 : nil)
        .clipShape(shape)
        .overlay { shape.strokeBorder(Kit.line) }
        .contentShape(shape)
    }

    private var turns: some View {
        HStack(spacing: 6) {
            turn("chevron.left", "Previous page", by: -1, off: at == 0)
            Text("Page \(at + 1) of \(count)").font(.nx(.footnote)).foregroundStyle(Kit.muted).monospacedDigit().accessibilityIdentifier("bank-paper-page-n")
            turn("chevron.right", "Next page", by: 1, off: at >= count - 1)
        }
    }

    private func turn(_ icon: String, _ name: String, by n: Int, off: Bool) -> some View {
        Button { at += n } label: {
            Image(systemName: icon).font(.nx(.footnote, .semibold)).foregroundStyle(off ? Kit.faint : Kit.ink)
                .frame(width: max(44, space.tap), height: space.tap)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(off)
        .accessibilityLabel(name)
        .accessibilityIdentifier(n < 0 ? "bank-paper-page-prev" : "bank-paper-page-next")
    }
}

/// A paper's questions, a square each, coloured by its mark: 80 of them, then the rest on a press.
private struct BankSquares: View {
    let qs: [BankPapers.Question]
    let open: (String) -> Void
    @State private var all = false
    @ScaledMetric(relativeTo: .footnote) private var side: CGFloat = 44
    private static let most = 80
    /// the air round a square, part of what is pressed
    private static let air: CGFloat = 3

    var body: some View {
        let shown = all ? qs : Array(qs.prefix(Self.most))
        VStack(alignment: .leading, spacing: 6) {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: side), spacing: 0)], alignment: .leading, spacing: 0) {
                ForEach(shown, id: \.q) { square($0) }
            }
            .padding(.horizontal, -Self.air)
            if shown.count < qs.count {
                Button("Show all \(qs.count)") { all = true }
                    .softButton().controlSize(.small)
                    .accessibilityIdentifier("bank-paper-squares-all")
            }
        }
    }

    private func square(_ q: BankPapers.Question) -> some View {
        Button { open(q.q) } label: {
            Text(q.short).font(.nx(.footnote, .medium)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
                .foregroundStyle(q.mark.map(BankMarks.color) ?? Kit.muted)
                .padding(.horizontal, 3)
                .frame(maxWidth: .infinity, minHeight: side - 2 * Self.air)
                .background(Self.fill(q.mark), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                .padding(Self.air)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Question \(q.short), \(Self.word(q.mark).lowercased())")
        .accessibilityIdentifier("bank-paper-square-\(q.q)")
    }

    static func word(_ m: String?) -> String { m.map { BankRow.markWord[$0] ?? $0 } ?? "Not marked" }
    static func fill(_ m: String?) -> Color { m.map { BankMarks.color($0).opacity(0.2) } ?? Kit.hover }
}

private struct BankSquaresLegend: View {
    let marks: [String?]

    var body: some View {
        FlowRow(spacing: 14) {
            ForEach(marks, id: \.self) { m in
                HStack(spacing: 6) {
                    RoundedRectangle(cornerRadius: 3, style: .continuous).fill(m.map(BankMarks.color) ?? Kit.faint).frame(width: 10, height: 10)
                    Text(BankSquares.word(m)).font(.nx(.footnote)).foregroundStyle(Kit.muted)
                }
            }
        }
        .accessibilityHidden(true)
    }
}
