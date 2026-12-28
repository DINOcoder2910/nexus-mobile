import NexusCore
import SwiftUI

/// Go through them: one idea at a time. Right (or Keep) keeps it, left (or Set aside) puts it away, Start it starts it; Undo goes one
/// back, and the end says what he did. The order is the one it was opened with; each answer is written as it is given.
struct MoneyGoThrough: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var still
    @Environment(\.space) private var space
    let model: MoneyModel
    @State private var list: [MoneyMap.Stream]
    @State private var picks: [Pick] = []
    @State private var drag: CGFloat = 0
    /// the writes one after another, in the order he pressed
    @State private var writing: Task<Void, Never>?

    enum Pick { case keep, aside, start }

    init(model: MoneyModel, list: [MoneyMap.Stream]) {
        self.model = model
        _list = State(initialValue: list)
    }

    private var at: MoneyMap.Stream? { picks.count < list.count ? list[picks.count] : nil }

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                progress
                if let x = at { card(x); acts(x) } else { end }
            }
            .padding(.horizontal, 16).padding(.bottom, 12)
            .frame(maxWidth: 620)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Kit.page)
            .safeAreaInset(edge: .bottom) { if let problem = model.problem { ProblemNote(what: problem).padding(16) } }
            .navigationTitle("Not started yet")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close") { close() }.accessibilityIdentifier("money-through-close") }
                ToolbarItem(placement: .primaryAction) {
                    Button { undo() } label: { Label("Undo", systemImage: "arrow.uturn.backward") }
                        .disabled(picks.isEmpty)
                        .accessibilityIdentifier("money-through-undo")
                }
            }
        }
        .preferredColorScheme(ProcessInfo.processInfo.arguments.contains("-NexusTestDark") ? .dark : nil)
    }

    private var progress: some View {
        VStack(spacing: 6) {
            ProgressView(value: Double(picks.count), total: Double(max(1, list.count))).tint(Theme.accent).accessibilityHidden(true)
            Text(at == nil ? "All \(list.count) seen" : "\(picks.count + 1) of \(list.count)")
                .font(.nx(.footnote)).foregroundStyle(Kit.muted).monospacedDigit()
                .accessibilityIdentifier("money-through-at")
        }
        .padding(.top, 8)
    }

    // MARK: one idea

    private func card(_ x: MoneyMap.Stream) -> some View {
        let pic = model.page.selling[x.id]?.picture ?? ""
        return ScrollView {
            VStack(alignment: .leading, spacing: space.partGap) {
                if !pic.isEmpty { MoneyPicture(path: pic) }
                Text(x.title).font(.nx(.title2, .semibold)).foregroundStyle(Kit.ink).accessibilityAddTraits(.isHeader).accessibilityIdentifier("money-through-title")
                let facts = MoneyIdeas.facts(x)
                if facts.isEmpty && x.next.isEmpty { Text("Only a name so far.").font(.nx(.callout)).foregroundStyle(Kit.muted) }
                MoneyFactRows(facts: facts)
                if !x.next.isEmpty { MoneyFactRows(facts: [("Next step", x.step)]) }
                if !x.think.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Label("What Claude thinks", systemImage: "sparkles").font(.nx(.subheadline, .semibold)).foregroundStyle(Theme.claude)
                        Text(x.think).font(.nx(.callout)).foregroundStyle(Kit.ink)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(space.colPad)
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(Kit.rests, in: RoundedRectangle(cornerRadius: Kit.surfaceRadius, style: .continuous))
        .overlay(alignment: drag > 0 ? .topLeading : .topTrailing) { says }
        .clipShape(RoundedRectangle(cornerRadius: Kit.surfaceRadius, style: .continuous))
        .offset(x: drag)
        .rotationEffect(.degrees(still ? 0 : Double(drag) / 40))
        // (beside the card's own scrolling: only a swipe that goes sideways moves the card)
        .simultaneousGesture(DragGesture(minimumDistance: 20)
            .onChanged { g in if drag != 0 || abs(g.translation.width) > abs(g.translation.height) * 1.5 { drag = g.translation.width } }
            .onEnded { g in
                guard drag != 0 else { return }
                if abs(g.translation.width) > 110 { pick(g.translation.width > 0 ? .keep : .aside, x) } else { withAnimation(Kit.spring) { drag = 0 } }
            })
        .id(x.id)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("money-through-card")
    }

    /// what letting go would do
    @ViewBuilder private var says: some View {
        if abs(drag) > 40 {
            Text(drag > 0 ? "Keep" : "Set aside")
                .font(.nx(.headline, .semibold)).foregroundStyle(drag > 0 ? Theme.accent : Kit.ink)
                .padding(.horizontal, 14).padding(.vertical, 8)
                .background(drag > 0 ? Kit.accentWash : Kit.selected, in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
                .padding(16)
                .accessibilityHidden(true)
        }
    }

    private func acts(_ x: MoneyMap.Stream) -> some View {
        VStack(spacing: 8) {
            HStack(spacing: 10) {
                Button { pick(.aside, x) } label: { Label("Set aside", systemImage: "arrow.left").frame(maxWidth: .infinity, minHeight: 32) }
                    .softButton().accessibilityIdentifier("money-through-aside")
                Button { pick(.keep, x) } label: { Label("Keep", systemImage: "arrow.right").frame(maxWidth: .infinity, minHeight: 32) }
                    .mainButton().accessibilityIdentifier("money-through-keep")
            }
            if !x.started {
                Button { pick(.start, x) } label: { Label("Start it", systemImage: "play").frame(maxWidth: .infinity, minHeight: 32) }
                    .softButton().accessibilityIdentifier("money-through-start")
            }
        }
    }

    // MARK: the end

    private var end: some View {
        func n(_ p: Pick) -> Int { picks.filter { $0 == p }.count }
        return VStack(spacing: 14) {
            Spacer()
            Image(systemName: "checkmark.circle").font(.system(size: 44, weight: .light)).foregroundStyle(Theme.accent).accessibilityHidden(true)
            Text("You’ve seen them all").font(.nx(.title2, .semibold)).foregroundStyle(Kit.ink)
            Text(["\(n(.keep)) kept", n(.start) > 0 ? "\(n(.start)) started" : "", "\(n(.aside)) set aside"].filter { !$0.isEmpty }.joined(separator: ", "))
                .font(.nx(.body)).foregroundStyle(Kit.muted).accessibilityIdentifier("money-through-sum")
            if n(.aside) > 0 { Text("What you set aside waits under Set aside, and comes back with one tap.").font(.nx(.footnote)).foregroundStyle(Kit.muted).multilineTextAlignment(.center) }
            Button { close() } label: { Text("Back to Money").frame(minWidth: 160, minHeight: 32) }.mainButton().accessibilityIdentifier("money-through-done")
            Spacer()
        }
    }

    // MARK: what he picks

    private func pick(_ p: Pick, _ x: MoneyMap.Stream) {
        let args: [(String, JSONValue)]
        switch p {
        case .keep: args = [("looked", .bool(true))]
        case .aside: args = [("aside", .string(MoneyModel.why)), ("state", .string("paused"))]
        case .start: args = [("looked", .bool(true)), ("state", .string("moving"))]
        }
        withAnimation(still ? nil : Kit.snap) {
            picks.append(p)
            drag = 0
        }
        write(x, args)
    }

    private func undo() {
        guard let p = picks.popLast() else { return }
        drag = 0
        // (kept: nothing to put back, he answers again)
        if p != .keep { write(list[picks.count], MoneyModel.before(list[picks.count])) }
    }

    private func write(_ x: MoneyMap.Stream, _ args: [(String, JSONValue)]) {
        let last = writing
        writing = Task {
            await last?.value
            await model.set(x.id, args, store, quiet: true)
        }
    }

    /// the page under it is read again once everything is written
    private func close() {
        let last = writing
        Task {
            await last?.value
            // (a write that failed keeps its words on the page)
            let failed = model.problem
            store.reload()
            await model.load(store)
            if let failed { model.problem = failed }
        }
        dismiss()
    }
}
