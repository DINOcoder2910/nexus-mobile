import SwiftUI
import NexusCore

/// Where a paper's actions go: pages of the screen that shows it (BankView, or BankPaperSide where it is a page of its own).
struct BankPaperDoes {
    let question: (BankTarget) -> Void
    /// its questions, as a list of their own
    let list: (String) -> Void
    /// a practice set
    let set: (String) -> Void
    let sheet: (BankPaperSheet) -> Void
    /// a test made from it, by its key
    let test: (String) -> Void
}

/// What opens over the page for one paper.
enum BankPaperSheet: Identifiable, Equatable {
    case label(path: String, title: String), peek(path: String, title: String), test(path: String), markscheme(path: String)

    var id: String {
        switch self {
        case .label(let p, _): return "label" + p
        case .peek(let p, _): return "peek" + p
        case .test(let p): return "test" + p
        case .markscheme(let p): return "ms" + p
        }
    }
}

struct BankPaperSheets: ViewModifier {
    @Environment(NexusStore.self) private var store
    let workstreamId: String
    @Binding var sheet: BankPaperSheet?
    let made: (String) -> Void

    func body(content: Content) -> some View {
        content.sheet(item: small) { s in over(s) }.pdfPage(markscheme)
    }

    /// (a markscheme takes the whole screen, as any PDF)
    private var small: Binding<BankPaperSheet?> {
        Binding(get: { if case .markscheme = sheet { return nil }; return sheet }, set: { if $0 == nil { sheet = nil } })
    }
    private var markscheme: Binding<PdfOpen?> {
        Binding(get: { if case .markscheme(let p) = sheet { return PdfOpen(path: p) }; return nil }, set: { if $0 == nil { sheet = nil } })
    }

    @ViewBuilder private func over(_ s: BankPaperSheet) -> some View {
        switch s {
        case .label(let path, let title): SheetLabelView(workstreamId: workstreamId, paper: path, shown: title).environment(store)
        case .peek(let path, let title): PaperPeek(root: store.folder, path: path, title: title)
        case .test(let path): TestMakerView(workstreamId: workstreamId, start: [path], made: made)
        case .markscheme: EmptyView()
        }
    }
}

/// The paper whose board is being made (finding a board already holding it reads the subject's boards): "Opening…" on it.
@MainActor @Observable
final class BankPaperOpening {
    static let shared = BankPaperOpening()
    private(set) var path: String?

    /// The paper's board, or Write on it for a paper with none yet.
    func open(_ p: BankLibrary.Paper, _ store: NexusStore) {
        if let b = p.boards.first { store.openBoard = .init(path: b, focus: nil); return }
        guard p.isPdf, path == nil else { return }
        let at = p.path
        path = at
        store.writeOn(pdf: at)
        // the board opens over the list; if it doesn't (a toast instead), the sign goes after a while
        DispatchQueue.main.asyncAfter(deadline: .now() + 30) { if self.path == at { self.path = nil } }
    }
    func done() { path = nil }
}

extension BankTarget {
    /// A small "Opening…" sign until the question is in (BankQuestionView); false for a second press meanwhile, which pushes nothing
    /// more (each press used to push the question again).
    @MainActor func starts() -> Bool {
        let label = (q.first?.isNumber == true ? "Q" : "") + q + " · " + BoardOpening.name(paper)
        return BoardOpening.shared.start(BoardOpening.questionKey(paper, q), label)
    }
}

/// Everything a paper does (the laptop's paperMenu): a hold on its row, and ⋯ at its side.
struct BankPaperMenu: View {
    @Environment(NexusStore.self) private var store
    let workstreamId: String
    let p: BankLibrary.Paper
    let does: BankPaperDoes
    /// on the paper's own page: what stands in its bar and over its questions is left out
    var here = false

    private var lib: BankLibrary { BankLibrary.shared }
    private var fixed: Bool { !lib.canWrite(store) }

    var body: some View {
        Section { goes }
        Section { facts }
        if p.isPdf && !p.isClass && lib.busy[p.path] == nil { Section { work } }
    }

    @ViewBuilder private var goes: some View {
        if !here && (p.isPdf || !p.boards.isEmpty) {
            Button { BankPaperOpening.shared.open(p, store) } label: { Label("Open", systemImage: "pencil.and.scribble") }
                .accessibilityIdentifier("bank-paper-open")
        }
        if p.sorted && !here {
            Button { does.list(p.path) } label: { Label(p.questions > 0 ? "Its " + BankView.plural(p.questions, "question") : "Its page", systemImage: "list.bullet") }
                .accessibilityIdentifier("bank-paper-questions")
        }
        if !here, let q = p.bookmark {
            Button { does.question(BankTarget(paper: p.path, q: q)) } label: { Label("Go on at \(BankRow.qName(q))", systemImage: "bookmark") }
                .accessibilityIdentifier("bank-paper-continue-menu")
        }
        if let ms = p.markscheme {
            Button { does.sheet(.markscheme(path: ms)) } label: { Label("Markscheme", systemImage: "checkmark.seal") }
        }
        if p.isPdf {
            Button { does.sheet(.peek(path: p.path, title: p.title)) } label: { Label("Peek at its first pages", systemImage: "doc.viewfinder") }
                .accessibilityIdentifier("bank-paper-peek")
        }
        Button { does.sheet(.test(path: p.path)) } label: { Label("Make a test from it", systemImage: "doc.badge.plus") }
            .accessibilityIdentifier("bank-paper-make-test")
    }

    @ViewBuilder private var facts: some View {
        Button { lib.pin(store, workstreamId, paper: p.path, on: !p.pinned) } label: {
            Label(p.pinned ? "No longer working on it" : "Working on it", systemImage: p.pinned ? "pin.slash" : "pin")
        }
        .disabled(fixed)
        .accessibilityIdentifier("bank-pin")
        // what it is, in his words (the laptop's About): its name, kind, units, who it's from
        if !p.isClass, StudyLibrary.shared.study(workstreamId)?.labels.ready == true {
            Button { does.sheet(.label(path: p.path, title: p.title)) } label: { Label("Say what this paper is", systemImage: "tag") }
                .disabled(fixed)
                .accessibilityIdentifier("bank-paper-label")
        }
    }

    // sorting and writing a markscheme run here, on the laptop's own code (BankLibrary.sort / writeMarkscheme)
    @ViewBuilder private var work: some View {
        if !p.sorted && !p.hidden && !here {
            Button { lib.sort(store, workstreamId, paper: p.path) } label: { Label("Sort its questions", systemImage: "wand.and.stars") }
                .disabled(fixed)
                .accessibilityIdentifier("bank-paper-sort-menu")
        }
        if p.markscheme == nil {
            Button { lib.writeMarkscheme(store, workstreamId, paper: p.path) } label: { Label("Write a markscheme", systemImage: "checklist") }
                .disabled(fixed)
                .accessibilityIdentifier("bank-paper-markscheme")
        }
        if !p.sorted && !p.hidden {
            Button { StudyLibrary.shared.setLabel(store, workstreamId, paper: p.path, [("hidden", .bool(true))]) } label: { Label("Not a question sheet", systemImage: "eye.slash") }
                .disabled(fixed)
                .accessibilityIdentifier("bank-paper-hide")
        }
    }
}
