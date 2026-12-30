import SwiftUI
import NexusCore

/// A subject's mistakes (the laptop's Mistakes page, backend mistakes.rs `mistakeStack` through SharedBackend, filtered to this
/// subject here): each bank question marked Hard or Review later, due ones first, each opening on its question; Go through them
/// walks them one after another with Next (in the bank, Practise them makes a set of them); Physics' Paper 1 answers got wrong, each with the
/// day it comes back, the due ones redone in one run; and the mistakes the subject keeps on its own pages (Learn's checks) as counts. Opened from the Exam group of a subject's Study shelf.
struct MistakesView: View {
    let workstreamId: String
    /// the question bank's Mistakes tab: the bank's bar stays, and a set made of them opens here
    var practise: ((String) -> Void)?
    @State private var making = false
    @Environment(NexusStore.self) private var store
    @State private var stack: MistakeStack.Stack?
    @State private var loaded = false
    @Environment(\.horizontalSizeClass) private var size
    private let folds = PhoneFolds("mistakes")

    var body: some View {
        BankTabList(on: practise != nil) {
            if let s = stack {
                Section {
                    Text(MistakeStack.line(s)).font(.nx(.callout)).foregroundStyle(Kit.muted).accessibilityIdentifier("mistakes-lede")
                    if !s.items.isEmpty {
                        NavigationLink { MistakesWalk(workstreamId: workstreamId, items: s.items) } label: {
                            Label("Go through them", systemImage: practise == nil ? "play.fill" : "list.bullet").font(.nx(.body, practise == nil ? .semibold : .regular))
                        }
                        .accessibilityIdentifier("mistakes-go")
                    }
                }
                if !s.items.isEmpty {
                    Section {
                        if folds.shows("questions", size) {
                            ForEach(s.items) { i in
                                NavigationLink { BankQuestionView(workstreamId: workstreamId, paper: i.paper, q: i.q) } label: { itemRow(i) }
                                    .accessibilityIdentifier("mistake-row")
                            }
                        }
                    } header: {
                        FoldTitle("Questions", held: folds("questions"))
                    }
                }
                if !s.redos.isEmpty { redoSection(s) }
                if !s.ownPages.isEmpty {
                    Section {
                        if folds.shows("own", size) { ForEach(Array(s.ownPages.enumerated()), id: \.offset) { _, g in
                            VStack(alignment: .leading, spacing: 2) {
                                Text("\(g.count) \(g.label)")
                                if !g.sub.isEmpty { Text(g.sub).font(.nx(.caption)).foregroundStyle(Kit.muted) }
                            }
                        } }
                    } header: {
                        FoldTitle("On the subject's own pages", held: folds("own"))
                    }
                }
            } else if !loaded {
                LoadingNote(what: "Gathering your mistakes")
            } else {
                Text("The mistakes list needs this app updated to the laptop's Nexus.").foregroundStyle(.secondary)
            }
        }
        .toolbar {
            if let practise, stack?.items.isEmpty == false {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { practiseThem(practise) } label: { Label("Practise them", systemImage: "play.fill").font(.nx(.subheadline, .semibold)) }
                        .mainButton().controlSize(.small).tint(Theme.accent)
                        .disabled(making)
                        .accessibilityIdentifier("mistakes-practise")
                }
            }
        }
        .toolNamed(practise == nil, "Mistakes", id: workstreamId, here: "mistakes")
        .task(id: BankLibrary.shared.version) { await load() }
    }

    /// The questions that lost marks or wait for another look, as a practice set.
    private func practiseThem(_ open: @escaping (String) -> Void) {
        guard !making else { return }
        making = true
        Task { @MainActor in
            if let made = await PracticeRun.make(store, workstreamId, PracticeSets.Ask(n: 20, pick: .mistakes, title: "Your mistakes")) { open(made) }
            making = false
        }
    }

    /// Paper 1's own Mistakes, here since Dec 22 2026 (one Mistakes for every subject)
    private func redoSection(_ s: MistakeStack.Stack) -> some View {
        Section {
            if s.redosDue > 0 {
                NavigationLink { PhysicsRunView(workstreamId: workstreamId, mode: "mistakes", units: [], minutes: 0, from: "Mistakes") } label: {
                    Label(s.redosDue == 1 ? "Redo the one due" : "Redo the \(s.redosDue) due", systemImage: "arrow.counterclockwise").font(.nx(.body, .semibold))
                }
                .accessibilityIdentifier("mistakes-redo-go")
            }
            ForEach(s.redos) { i in
                NavigationLink { BankQuestionView(workstreamId: workstreamId, paper: i.paper, q: i.q) } label: { itemRow(i) }
                    .accessibilityIdentifier("mistakes-redo")
            }
        } header: {
            SectionTitle(title: "Paper 1 questions")
        } footer: {
            Text("A wrong answer comes back two days later, and once more a week after you get it right.")
        }
    }

    private func itemRow(_ i: MistakeStack.Item) -> some View {
        HStack(spacing: 10) {
            Image(systemName: i.kind == "review" ? "clock.arrow.circlepath" : i.kind == "redo" ? "arrow.counterclockwise" : "exclamationmark.circle")
                .foregroundStyle(i.due ? Theme.accent : Kit.faint).frame(width: 22)
            VStack(alignment: .leading, spacing: 2) {
                Text(BankRow.qName(i.q)).font(.nx(.body))
                Text(MistakeStack.detail(i)).font(.nx(.caption)).foregroundStyle(Kit.muted).lineLimit(2)
            }
            Spacer(minLength: 6)
            if i.due { Text("due").font(.nx(.caption, .semibold)).foregroundStyle(Theme.accent) }
            else if let back = i.back { Text("back \(Days.label(back))").font(.nx(.caption)).foregroundStyle(Kit.muted) }
        }
    }

    private func load() async {
        stack = await Self.read(workstreamId, folder: store.folder)
        loaded = true
    }

    /// This subject's mistakes, or nil on a core without `mistakeStack`.
    static func read(_ workstreamId: String, folder: URL) async -> MistakeStack.Stack? {
        let v: JSONValue? = try? await Task.detached(priority: .userInitiated) { () throws -> JSONValue in
            try SharedBackend.shared.call("mistakeStack", [("id", .string(workstreamId))], folder: folder)
        }.value
        return v.map { MistakeStack.read($0, ws: workstreamId) }
    }
}

/// Cram's Go through them (as the laptop's `startStack`): the subject's mistakes one after another, or its Mistakes page when
/// none of them is a bank question (only the redos its own pages keep) or the stack can't be read.
struct MistakesGo: View {
    let workstreamId: String
    @Environment(NexusStore.self) private var store
    @State private var items: [MistakeStack.Item] = []
    @State private var loaded = false

    // (a ZStack, not a Group: a Group hands its .task to each child, so it would run again as the child changes)
    var body: some View {
        ZStack {
            if !loaded {
                LoadingNote(what: "Gathering your mistakes", page: true)
            } else if items.isEmpty {
                MistakesView(workstreamId: workstreamId)
            } else {
                MistakesWalk(workstreamId: workstreamId, items: items)
            }
        }
        .task {
            let s: MistakeStack.Stack? = await MistakesView.read(workstreamId, folder: store.folder)
            items = s?.items ?? []
            loaded = true
        }
    }
}

/// Go through them: each mistake's question in turn, with Next at the foot.
struct MistakesWalk: View {
    let workstreamId: String
    let items: [MistakeStack.Item]
    @State private var at = 0

    private var current: MistakeStack.Item? { items.indices.contains(at) ? items[at] : nil }
    private var hasNext: Bool { at + 1 < items.count }
    private var countLine: String { "Mistake \(at + 1) of \(items.count)" }

    var body: some View {
        if let i = current {
            BankQuestionView(workstreamId: workstreamId, paper: i.paper, q: i.q)
                .id(i.id)
                .safeAreaInset(edge: .bottom) {
                    HStack(spacing: 12) {
                        Text(countLine).font(.nx(.callout)).foregroundStyle(Kit.muted).monospacedDigit()
                            .accessibilityIdentifier("mistakes-walk-count")
                        Spacer()
                        if hasNext {
                            Button { at += 1 } label: { Label("Next mistake", systemImage: "arrow.right") }
                                .mainButton()
                                .accessibilityIdentifier("mistakes-next")
                        } else {
                            Text("That's all of them").font(.nx(.callout, .semibold)).foregroundStyle(Kit.muted)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(.bar)
                }
                .ownFoot()
        } else {
            EmptyNote(title: "No mistakes to go through", icon: "checkmark.circle")
        }
    }
}
