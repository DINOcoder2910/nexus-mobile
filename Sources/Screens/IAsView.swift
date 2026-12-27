import SwiftUI
import NexusCore

/// IAs: every Internal Assessment side by side (the iPad) or one under the other (the iPhone): its question, the days to its hand-in,
/// its feedback, its words, its draft and its sources (Dec 23 2026, project files ia-workspace/mockup/1-all-three-ias.png). A tap opens
/// the IA's page (Sources/Shell/IAPage.swift).
struct IAsView: View {
    let go: (Screen) -> Void
    @Environment(NexusStore.self) private var store
    @Environment(\.horizontalSizeClass) private var size
    @State private var read: [String: IA] = [:]
    @State private var sheet: IASheetStart?

    var body: some View {
        let all = IAFacts.soonest(store)
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("IAs").font(.nx(size: size == .regular ? 40 : 32, .bold, display: true, relativeTo: .largeTitle)).foregroundStyle(Kit.ink)
                if all.isEmpty {
                    EmptyNote(title: "No IAs yet", detail: "A project whose name has IA in it, like Physics IA, shows here.", icon: "text.book.closed")
                } else {
                    Text(handIns(all)).font(.nx(.body)).foregroundStyle(Kit.muted).accessibilityIdentifier("ias-hand-ins")
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 260), spacing: 16, alignment: .top)], alignment: .leading, spacing: 16) {
                        ForEach(all) { w in
                            Button { go(.subject(w.id)) } label: { card(w) }
                                .buttonStyle(.plain)
                                .accessibilityIdentifier("ias-card-" + w.id)
                        }
                    }
                }
            }
            .padding(.horizontal, size == .regular ? 28 : 16)
            .padding(.top, 4)
            .padding(.bottom, size == .regular ? 28 : 90)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityIdentifier("ias-page")
        .background(Kit.page)
        .navigationTitle("IAs")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !all.isEmpty { ToolbarItem(placement: .primaryAction) { IAAddButton { sheet = IASheetStart(workstream: nil) } } }
        }
        .sheet(item: $sheet) { IAFeedbackSheet(start: $0) }
        .task(id: store.snapshot.loadedAt) { await load() }
    }

    private func load() async {
        let all = IAFacts.all(store), folder = store.folder
        var out: [String: IA] = [:]
        for w in all {
            out[w.id] = IA.load(folder, w)
            out[w.id]?.latex = read[w.id]?.latex
        }
        read = out
        for w in all {
            let latex = await IAFacts.latex(folder, w)
            if Task.isCancelled { return }
            read[w.id]?.latex = latex
        }
    }

    /// "Hand-ins in Nexus: Maths IA on Wed 13 Jan, Physics IA on Mon 18 Jan."
    private func handIns(_ all: [Workstream]) -> String {
        var dated: [(due: String, name: String)] = []
        for w in all { if let d = IAFacts.due(w, store) { dated.append((d, w.name)) } }
        if dated.isEmpty { return "No hand-in dates yet. A due date on an IA's task shows here." }
        dated.sort { $0.due < $1.due }
        let list: String = dated.map { "\($0.name) on \(Days.label($0.due))" }.joined(separator: ", ")
        return (dated.count == 1 ? "Next date: " : "Next dates: ") + list + "."
    }

    private func card(_ w: Workstream) -> some View {
        let days = IAFacts.days(IAFacts.due(w, store), store)
        let color = store.color(workstream: w.id)
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Circle().fill(color).frame(width: 10, height: 10)
                Text(w.name).font(.nx(.title3, .semibold)).foregroundStyle(Kit.ink)
            }
            if let ia = read[w.id] {
                Text(ia.question.isEmpty ? "No research question yet." : ia.question).font(.nx(.callout)).foregroundStyle(Kit.muted)
                VStack(alignment: .leading, spacing: 1) {
                    Text(days.value).font(.nx(.title2, .bold)).foregroundStyle(Kit.ink)
                    Text(days.words).font(.nx(.footnote)).foregroundStyle(Kit.muted)
                }
                fact("Feedback", ia.counts.todo == 0 ? "nothing to do" : "\(ia.counts.todo) to do", feedback(ia))
                words(ia, color)
                if let l = ia.latexDraft {
                    fact("Draft", l.overleaf == nil ? "in LaTeX" : "on Overleaf", notes(ia.counts.notes))
                    fact("Sources", l.sources.isEmpty ? "none yet" : "\(l.sources.count) cited", nil)
                } else if let doc = ia.mainDoc {
                    fact("Draft", doc.editedDay.map { "edited \(IAFacts.day($0))" } ?? "", notes(ia.counts.notes))
                    fact("Sources", doc.sources.isEmpty ? "none yet" : "\(doc.sources.count) cited", nil)
                }
            }
        }
        .multilineTextAlignment(.leading)
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .kitSurface()
        .contentShape(Rectangle())
    }

    private func notes(_ n: Int) -> String? {
        if n == 0 { return nil }
        return n == 1 ? "1 note to yourself is open." : "\(n) notes to yourself are open."
    }

    private func feedback(_ ia: IA) -> String {
        if ia.syncedAt == nil && ia.feedback.isEmpty { return IAFacts.unread(ia) }
        let n = ia.counts
        if n.todo + n.answered + n.settled == 0 { return "No feedback yet." }
        return "You answered \(n.answered), and \(n.settled) \(n.settled == 1 ? "is" : "are") settled."
    }

    @ViewBuilder
    private func words(_ ia: IA, _ color: Color) -> some View {
        if let l = ia.latexDraft {
            if let wanted = ia.kind.pages { fact("Pages", l.pages.map { "\($0)" } ?? "no PDF yet", "\(wanted) wanted.") }
        } else if let doc = ia.mainDoc {
            if let limit = ia.limit {
                let left = limit - doc.words
                VStack(alignment: .leading, spacing: 6) {
                    fact("Words", "\(doc.words.formatted()) of \(limit.formatted())", nil)
                    ProgressView(value: min(Double(doc.words), Double(limit)), total: Double(limit)).tint(color)
                    Text(left >= 0 ? "\(left.formatted()) left." : "\((-left).formatted()) over.").font(.nx(.callout)).foregroundStyle(Kit.muted)
                }
            } else {
                fact(ia.kind.pages == nil ? "Words" : "Pages", ia.kind.pages ?? doc.words.formatted(), ia.kind.pages == nil ? nil : "The draft has \(doc.words.formatted()) words so far.")
            }
        }
    }

    private func fact(_ name: String, _ value: String, _ more: String?) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Kit.line.frame(height: 1).padding(.bottom, 6)
            HStack(alignment: .firstTextBaseline) {
                Text(name).font(.nx(.callout, .medium)).foregroundStyle(Kit.ink)
                Spacer(minLength: 8)
                Text(value).font(.nx(.callout)).foregroundStyle(Kit.muted)
            }
            if let more { Text(more).font(.nx(.callout)).foregroundStyle(Kit.muted) }
        }
    }
}

/// The bar's green Add feedback (its mark alone on the iPhone, whose bar has no room for the words).
struct IAAddButton: View {
    @Environment(NexusStore.self) private var store
    let press: () -> Void
    var body: some View {
        Button(action: press) {
            if Device.isPhone { Label("Add feedback", systemImage: "plus.bubble").labelStyle(.iconOnly) }
            else { Label("Add feedback", systemImage: "plus").labelStyle(.titleAndIcon) }
        }
        .buttonStyle(KitButtonStyle(kind: .primary, small: true))
        .disabled(store.snapshot.readOnlyReason != nil)
        .accessibilityLabel("Add feedback")
        .accessibilityIdentifier("ia-add")
    }
}
