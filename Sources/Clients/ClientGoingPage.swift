import NexusCore
import SwiftUI

/// The middle of How it's going, in the laptop's order: four numbers, people each day, what they use, how far setup got, everyone's last 14
/// days, then versions, errors, AI, slow screens and the people in numbers. NexusCore `ClientGoing` works it all out.
struct ClientGoingPage: View {
    /// Where the people are: in a column beside the page, behind a button, or under it.
    enum People {
        case beside
        case behind(() -> Void)
        case under
    }

    let client: String
    let state: ClientGoingState
    let pushed: Bool
    let people: People
    let open: (ClientPage) -> Void

    @State private var lib = ClientsLibrary.shared
    @State private var width: CGFloat = 600
    /// the day under a finger
    @State private var day: String?
    @Environment(\.space) private var space
    @Environment(\.dynamicTypeSize) private var type

    /// names over their bars, not beside them
    private var tight: Bool { width < 430 || type.isAccessibilitySize }

    var body: some View {
        ScrollViewReader { scroll in
            ScrollView {
                VStack(alignment: .leading, spacing: space.partGap + 14) {
                    head { withAnimation(Kit.snap) { scroll.scrollTo("people", anchor: .top) } }
                    if let problem = state.problem {
                        ProblemNote(what: problem, safe: state.again ? "What they sent is kept on your G14." : nil, id: "client-going-problem",
                                    action: state.again ? { Task { await state.ask(client) } } : nil)
                    }
                    if let g = state.going {
                        if g.people.isEmpty { nobody } else { parts(g) }
                    } else if state.problem == nil {
                        LoadingNote(what: "Asking your G14", rows: 4)
                    }
                }
                .frame(maxWidth: 900, alignment: .leading)
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
                .padding(.horizontal, space.colPad)
                .padding(.top, 16).padding(.bottom, 80)
                .frame(maxWidth: .infinity)
            }
            .refreshable { await state.ask(client) }
        }
        .background(Kit.page)
        .modifier(ClientBar(pushed: pushed, title: "How it's going"))
        .task(id: client) { await state.watch(client) }
        .onChange(of: lib.version) { _, _ in state.work(client) }
    }

    private var nobody: some View {
        Text("Nobody's Nexus has reported yet. Each one does, an hour after they start.")
            .font(.nx(.subheadline)).foregroundStyle(Kit.muted).accessibilityIdentifier("client-going-none")
    }

    private func head(_ toPeople: @escaping () -> Void) -> some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                // (pushed, the bar says it)
                if !pushed { Text("How it's going").font(.nx(.title2, .bold)).foregroundStyle(Kit.ink).accessibilityAddTraits(.isHeader) }
                Text(lib.list?[client]?.name ?? "").font(.nx(.subheadline)).foregroundStyle(Kit.muted)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("client-going")
            if let g = state.going, !g.people.isEmpty {
                switch people {
                case .beside: EmptyView()
                // (everyone, not whoever was picked last)
                case .behind(let show): peopleButton(g) { state.picked = nil; show() }
                case .under: peopleButton(g, toPeople)
                }
            }
        }
    }

    private func peopleButton(_ g: ClientGoing, _ show: @escaping () -> Void) -> some View {
        Button(action: show) {
            HStack(spacing: 8) {
                Label("People", systemImage: "person.2")
                if !g.needs.isEmpty { Text("\(g.needs.count)").monospacedDigit().foregroundStyle(Theme.soon) }
            }
            .frame(minHeight: 32)
        }
        .buttonStyle(.kit)
        .accessibilityLabel(g.needs.isEmpty ? "People" : "People, \(g.needs.count) to look at")
        .accessibilityIdentifier("client-going-people")
    }

    @ViewBuilder private func parts(_ g: ClientGoing) -> some View {
        numbers(g)
        if !g.days.isEmpty { eachDay(g) }
        uses(g)
        part("How far setup got", "people") { bars(g.setup).accessibilityIdentifier("client-going-setup") }
        if g.hasCells { part("Activity", "the last 14 days") { squares(g) } }
        LazyVGrid(columns: [GridItem(.adaptive(minimum: tight ? 260 : 300), spacing: 32, alignment: .topLeading)], alignment: .leading, spacing: space.partGap + 14) {
            part("Versions", "people") { bars(g.versions, narrow: true) }
            part("Errors by version", "30 days") { bars(g.errorsByVersion, narrow: true) }
            part("AI", "30 days") { bars(g.ai, narrow: true) }
            part("Slow screens", "times") { bars(g.slow, narrow: true) }
            part("The people", nil) { DetailFacts(g.facts.map { DetailFact($0.name, $0.value) }) }
        }
        if case .under = people {
            ClientGoingSide(client: client, state: state, pick: { state.pick($0) }, open: open)
                .id("people")
        }
    }

    // MARK: its parts

    private func part<Content: View>(_ name: String, _ note: String?, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            title(name, note)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func title(_ name: String, _ note: String?) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(name).font(.nx(.headline, .semibold)).foregroundStyle(Kit.ink).accessibilityAddTraits(.isHeader)
            if let note { Text(note).font(.nx(.footnote)).foregroundStyle(Kit.muted) }
        }
    }

    private func numbers(_ g: ClientGoing) -> some View {
        let columns: [GridItem] = type.isAccessibilitySize ? [GridItem(.flexible(), alignment: .topLeading)]
            : Array(repeating: GridItem(.flexible(), spacing: 16, alignment: .topLeading), count: width < 560 ? 2 : 4)
        return LazyVGrid(columns: columns, alignment: .leading, spacing: 20) {
            ForEach(g.numbers) { n in
                VStack(alignment: .leading, spacing: 4) {
                    Text(n.value).font(.nx(.title, .bold)).monospacedDigit().foregroundStyle(n.bad ? Theme.soon : Kit.ink)
                    Text(n.words).font(.nx(.footnote)).foregroundStyle(Kit.muted).fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("client-going-\(n.id)")
            }
        }
    }

    private func eachDay(_ g: ClientGoing) -> some View {
        let said = g.days.first { $0.day == day }?.words
        return part("People each day", said ?? "the last 30 days") {
            VStack(spacing: 6) {
                GeometryReader { r in
                    HStack(alignment: .bottom, spacing: tight ? 2 : 4) {
                        ForEach(g.days) { d in
                            UnevenRoundedRectangle(topLeadingRadius: 3, topTrailingRadius: 3, style: .continuous)
                                .fill(Theme.accent.opacity(d.isToday || d.day == day ? 1 : 0.45))
                                .frame(height: d.people == 0 ? 1 : max(3, r.size.height * d.share))
                                .frame(maxWidth: .infinity)
                                .accessibilityElement()
                                .accessibilityLabel(d.words)
                        }
                    }
                    .frame(maxHeight: .infinity, alignment: .bottom)
                    .contentShape(Rectangle())
                    // a tap says that day at the top, and again the same day takes it away
                    .onTapGesture { at in
                        let i = min(g.days.count - 1, max(0, Int(at.x / max(1, r.size.width) * CGFloat(g.days.count))))
                        day = day == g.days[i].day ? nil : g.days[i].day
                    }
                }
                .frame(height: 120)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("client-going-days")
                Kit.line.frame(height: 1)
                if let ends = g.ends {
                    HStack { Text(ends.first); Spacer(minLength: 8); Text(ends.last) }
                        .font(.nx(.footnote)).foregroundStyle(Kit.muted)
                }
            }
        }
    }

    private func uses(_ g: ClientGoing) -> some View {
        let pick = Picker("What they use", selection: Binding(get: { state.actions }, set: { state.actions = $0 })) {
            Text("Screens").tag(false)
            Text("Actions").tag(true)
        }
        .pickerStyle(.segmented).labelsHidden()
        .accessibilityIdentifier("client-going-use")
        let name = title("What they use", state.actions ? "times, 30 days" : "minutes, 30 days")
        return VStack(alignment: .leading, spacing: 12) {
            if tight {
                name
                pick
            } else {
                HStack(spacing: 12) { name; Spacer(minLength: 8); pick.frame(width: 190) }
            }
            bars(state.actions ? g.actions : g.screens)
        }
    }

    private func bars(_ all: [ClientGoing.Bar], narrow: Bool = false) -> some View { ClientGoingBars(bars: all, over: tight, names: narrow ? 110 : 180) }

    // MARK: everyone's days

    /// where their card is behind People, it comes with the press
    private func pick(_ p: ClientGoing.Person) {
        state.pick(p)
        if case .behind(let show) = people { show() }
    }

    private func squares(_ g: ClientGoing) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(g.people) { p in
                Button { pick(p) } label: { squaresRow(p).contentShape(Rectangle()) }
                    .buttonStyle(.plain)
                    .accessibilityLabel([p.name, p.lastHere, p.mostUsed, p.total.isEmpty ? nil : "\(p.total) in 14 days"].compactMap { $0 }.joined(separator: ", "))
                    .accessibilityIdentifier("client-going-activity")
            }
        }
    }

    private func squaresRow(_ p: ClientGoing.Person) -> some View {
        let words = VStack(alignment: .leading, spacing: 1) {
            Text(p.name).font(.nx(.subheadline, .medium)).foregroundStyle(Kit.ink)
            Text(p.lastHere).font(.nx(.caption)).foregroundStyle(Kit.muted)
            if let m = p.mostUsed { Text(m).font(.nx(.caption)).foregroundStyle(Kit.muted) }
        }
        let total = Text(p.total).font(.nx(.footnote, .medium)).monospacedDigit().foregroundStyle(Kit.ink)
        let cells = HStack(spacing: 3) {
            ForEach(p.cells) { c in
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .fill(c.step == 0 ? Kit.line : Theme.accent.opacity([0, 0.3, 0.5, 0.75, 1][min(4, c.step)]))
                    .frame(height: 18)
                    .frame(maxWidth: 26)
            }
        }
        return Group {
            if width < 620 || type.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .firstTextBaseline) { words; Spacer(minLength: 8); total }
                    cells
                }
            } else {
                HStack(spacing: 16) {
                    words.frame(maxWidth: .infinity, alignment: .leading)
                    cells.frame(width: 14 * 20 + 13 * 3)
                    total.frame(width: 64, alignment: .trailing)
                }
            }
        }
        .padding(.vertical, 8)
        .frame(minHeight: space.row2)
    }
}

/// The most of something, a line each: its name, how much against the first, the number. `over`: the name over its bar.
struct ClientGoingBars: View {
    let bars: [ClientGoing.Bar]
    var over = false
    var names: CGFloat = 120
    @Environment(\.space) private var space

    var body: some View {
        if bars.isEmpty {
            Text("Nothing yet").font(.nx(.subheadline)).foregroundStyle(Kit.muted)
        } else {
            VStack(spacing: over ? 12 : 0) {
                ForEach(bars) { b in
                    line(b).accessibilityElement(children: .ignore).accessibilityLabel("\(b.name), \(b.value)")
                }
            }
            .accessibilityElement(children: .contain)
        }
    }

    @ViewBuilder private func line(_ b: ClientGoing.Bar) -> some View {
        let name = Text(b.name).font(.nx(.subheadline)).foregroundStyle(Kit.ink)
        let value = Text(b.value).font(.nx(.footnote)).monospacedDigit().foregroundStyle(Kit.muted)
        if over {
            VStack(alignment: .leading, spacing: 5) {
                HStack(alignment: .firstTextBaseline) { name; Spacer(minLength: 8); value }
                track(b)
            }
        } else {
            HStack(spacing: 12) {
                name.lineLimit(1).frame(width: names, alignment: .leading)
                track(b)
                value.lineLimit(1).fixedSize().frame(minWidth: 40, alignment: .trailing)
            }
            .frame(minHeight: space.row - 14)
        }
    }

    private func track(_ b: ClientGoing.Bar) -> some View {
        GeometryReader { r in
            Capsule().fill(Kit.line)
            Capsule().fill(Kit.muted).frame(width: max(4, r.size.width * b.share))
        }
        .frame(height: 6)
    }
}
