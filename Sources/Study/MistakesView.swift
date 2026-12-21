import SwiftUI
import NexusCore

/// A subject's mistakes (the laptop's Mistakes page, backend mistakes.rs `mistakeStack` through SharedBackend, filtered to this
/// subject here): each bank question marked Hard or Review later, due ones first, each opening on its question; Go through them
/// walks them one after another with Next; and the mistakes the subject keeps on its own pages (Paper 1 redos, Learn's checks)
/// as counts. Opened from the Exam group of a subject's Study shelf.
struct MistakesView: View {
    let workstreamId: String
    @Environment(NexusStore.self) private var store
    @State private var stack: MistakeStack.Stack?
    @State private var loaded = false

    var body: some View {
        List {
            if let s = stack {
                Section {
                    Text(MistakeStack.line(s)).font(.nx(.callout)).foregroundStyle(Kit.muted).accessibilityIdentifier("mistakes-lede")
                    if !s.items.isEmpty {
                        NavigationLink { MistakesWalk(workstreamId: workstreamId, items: s.items) } label: {
                            Label("Go through them", systemImage: "play.fill").font(.nx(.body, .semibold))
                        }
                        .accessibilityIdentifier("mistakes-go")
                    }
                }
                if !s.items.isEmpty {
                    Section {
                        ForEach(s.items) { i in
                            NavigationLink { BankQuestionView(workstreamId: workstreamId, paper: i.paper, q: i.q) } label: { itemRow(i) }
                                .accessibilityIdentifier("mistake-row")
                        }
                    } header: {
                        SectionTitle(title: "Questions")
                    }
                }
                if !s.groups.isEmpty {
                    Section {
                        ForEach(Array(s.groups.enumerated()), id: \.offset) { _, g in
                            VStack(alignment: .leading, spacing: 2) {
                                Text("\(g.count) \(g.label)")
                                if !g.sub.isEmpty { Text(g.sub).font(.nx(.caption)).foregroundStyle(Kit.muted) }
                            }
                        }
                    } header: {
                        SectionTitle(title: "On the subject's own pages")
                    }
                }
            } else if !loaded {
                LoadingNote(what: "Gathering your mistakes")
            } else {
                Text("The mistakes list needs this app updated to the laptop's Nexus.").foregroundStyle(.secondary)
            }
        }
        .listStyle(.insetGrouped)
        .studyTool("Mistakes", id: workstreamId, here: "mistakes")
        .task(id: BankLibrary.shared.version) { await load() }
    }

    private func itemRow(_ i: MistakeStack.Item) -> some View {
        HStack(spacing: 10) {
            Image(systemName: i.kind == "review" ? "clock.arrow.circlepath" : "exclamationmark.circle")
                .foregroundStyle(i.due ? Theme.accent : Kit.faint).frame(width: 22)
            VStack(alignment: .leading, spacing: 2) {
                Text(BankRow.qName(i.q)).font(.nx(.body))
                Text(MistakeStack.detail(i)).font(.nx(.caption)).foregroundStyle(Kit.muted).lineLimit(2)
            }
            Spacer(minLength: 6)
            if i.due { Text("due").font(.nx(.caption, .semibold)).foregroundStyle(Theme.accent) }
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
        } else {
            EmptyNote(title: "No mistakes to go through", icon: "checkmark.circle")
        }
    }
}
