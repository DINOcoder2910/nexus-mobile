import SwiftUI
import NexusCore

/// The no-calculator drill, as the laptop's Drill.tsx (backend mathsdrill.rs): three-minute rounds of four-answer questions on what a
/// calculator-free paper needs fast (exact trig values, logs, powers, surds, fractions, derivatives, integrals, binomial
/// coefficients, quadratics, complex numbers). Tap an answer or press 1 to 4. A wrong answer shows the right one for a moment. Each
/// skill's standing (right of its last answers, seconds an answer) says which are weak; a mixed round asks the weak ones twice as often.
struct MathsDrillView: View {
    @Environment(NexusStore.self) private var store
    let workstreamId: String

    struct Skill: Identifiable { var id: String; var name: String; var right: Int; var asked: Int; var secs: Double; var weak: Bool }
    struct Item { var skill: String; var ask: String; var answers: [String]; var right: Int }
    struct Answer { var skill: String; var right: Bool; var ms: Int; var item: Item; var picked: Int }

    static let roundSeconds = 180.0

    @State private var skills: [Skill] = []
    @State private var rounds = 0
    @State private var loaded = false
    @State private var pick: [String] = []
    /// the round lives outside the page (MathsDrillRound.kept), so another place and back finds it going (Dec 5 2026)
    @State private var round: MathsDrillRound
    private var items: [Item]? { get { round.items } nonmutating set { round.items = newValue } }
    private var at: Int { get { round.at } nonmutating set { round.at = newValue } }
    private var answers: [Answer] { get { round.answers } nonmutating set { round.answers = newValue } }
    private var shown: Int? { get { round.shown } nonmutating set { round.shown = newValue } }
    private var over: Bool { get { round.over } nonmutating set { round.over = newValue } }
    private var endAt: Date { get { round.endAt } nonmutating set { round.endAt = newValue } }
    private var shownAt: Date { get { round.shownAt } nonmutating set { round.shownAt = newValue } }

    init(workstreamId: String) {
        self.workstreamId = workstreamId
        _round = State(initialValue: MathsDrillRound.take(workstreamId))
    }
    @State private var problem: String?

    private var lib: MathsPrepLibrary { MathsPrepLibrary.shared }
    private func name(_ s: String) -> String { skills.first { $0.id == s }?.name ?? s }

    var body: some View {
        Group {
            if let items, !over, at < items.count {
                going(items[at])
            } else if items != nil && over {
                done
            } else if loaded {
                start
            } else {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .navigationTitle("No-calculator drill")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: lib.version) { await load() }
        // a round seen to its end starts fresh next time
        .onDisappear { if over || items == nil { MathsDrillRound.kept[workstreamId] = nil } }
    }

    private func load() async {
        switch await MathsPrepLibrary.read("mathsPrepDrillHome", workstreamId, folder: store.folder) {
        case .success(let v):
            skills = v["skills"]?.array?.map { s in
                Skill(id: s["id"]?.string ?? "", name: s["name"]?.string ?? "", right: Int(s["right"]?.number ?? 0), asked: Int(s["asked"]?.number ?? 0),
                      secs: s["secs"]?.number ?? 0, weak: s["weak"]?.bool ?? false)
            } ?? []
            rounds = Int(v["rounds"]?.number ?? 0)
            problem = nil
        case .failure(let e):
            problem = "\(e)"
        }
        loaded = true
    }

    private func begin() async {
        let args: [(String, JSONValue)] = [("skills", .array(pick.map { .string($0) })), ("n", .number(60))]
        switch await MathsPrepLibrary.read("mathsPrepDrill", workstreamId, args, folder: store.folder) {
        case .success(let v):
            items = v["items"]?.array?.map { i in
                Item(skill: i["skill"]?.string ?? "", ask: i["ask"]?.string ?? "", answers: i["answers"]?.array?.compactMap(\.string) ?? [],
                     right: Int(i["right"]?.number ?? 0))
            } ?? []
            at = 0; answers = []; shown = nil; over = false
            endAt = Date().addingTimeInterval(Self.roundSeconds)
            shownAt = Date()
            RunningNow.shared.put(.init(id: "drill:" + workstreamId, label: "Maths drill", detail: "No-calculator round", until: endAt, since: nil, screen: .studyPage(workstreamId)))
            problem = nil
        case .failure(let e):
            problem = "\(e)"
        }
    }

    private func finish() {
        guard !over else { return }
        over = true
        RunningNow.shared.clear("drill:" + workstreamId)
        guard !answers.isEmpty else { return }
        let list: [JSONValue] = answers.map { a in .object([("skill", .string(a.skill)), ("right", .bool(a.right)), ("ms", .number(Double(a.ms)))]) }
        lib.change(store, workstreamId, "mathsPrepDrillDone", [("at", .number(MathsPrepLibrary.nowMs)), ("answers", .array(list))], file: MathsPrepLibrary.drillFile)
    }

    private func answer(_ k: Int) {
        guard let items, at < items.count, shown == nil, !over else { return }
        let item = items[at]
        let a = Answer(skill: item.skill, right: k == item.right, ms: Int(Date().timeIntervalSince(shownAt) * 1000), item: item, picked: k)
        answers.append(a)
        shown = k
        let wait = a.right ? 0.35 : 1.4
        DispatchQueue.main.asyncAfter(deadline: .now() + wait) {
            shown = nil
            guard !over else { return }
            if at + 1 >= items.count { finish() } else { at += 1; shownAt = Date() }
        }
    }

    // MARK: a round going

    private func going(_ item: Item) -> some View {
        let right = answers.filter(\.right).count
        return ScrollView {
            VStack(spacing: 18) {
                TimelineView(.periodic(from: .now, by: 0.25)) { ctx in
                    let left = max(0, endAt.timeIntervalSince(ctx.date))
                    VStack(spacing: 10) {
                        HStack(spacing: 12) {
                            HStack(spacing: 6) {
                                Image(systemName: "clock")
                                Text(MathsPrepLibrary.clock(Int(left.rounded(.up)))).font(.nx(size: 17, .semibold, display: true)).monospacedDigit()
                            }
                            .foregroundStyle(left <= 20 ? Theme.soon : Kit.ink)
                            .padding(.horizontal, 10).padding(.vertical, 4)
                            .background(left <= 20 ? Kit.warnWash : Kit.hover, in: Capsule())
                            .accessibilityElement(children: .combine)
                            .accessibilityIdentifier("dr-clock")
                            Text("\(right) of \(answers.count) right").font(.nx(.callout)).foregroundStyle(.secondary)
                                .accessibilityIdentifier("dr-count")
                            Spacer()
                            Button("Stop") { finish() }.buttonStyle(.bordered).accessibilityIdentifier("dr-stop")
                        }
                        GeometryReader { g in
                            ZStack(alignment: .leading) {
                                Capsule().fill(Kit.hover)
                                Capsule().fill(Theme.accent).frame(width: g.size.width * left / Self.roundSeconds)
                            }
                        }
                        .frame(height: 4)
                    }
                    .onChange(of: left <= 0, initial: true) { _, out in if out { finish() } }
                }
                VStack(spacing: 22) {
                    Text(name(item.skill).uppercased()).font(.nx(.caption, .medium)).kerning(0.6).foregroundStyle(.secondary)
                    MxText(s: item.ask, size: 30)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                        .accessibilityIdentifier("dr-ask")
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                        ForEach(Array(item.answers.enumerated()), id: \.offset) { k, a in
                            answerButton(item, k, a)
                        }
                    }
                }
                .padding(.horizontal, 24).padding(.vertical, 24)
                .background(Kit.rests, in: RoundedRectangle(cornerRadius: Kit.surfaceRadius, style: .continuous))
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("dr-card")
                if let problem { Text(problem).font(.nx(.callout)).foregroundStyle(Theme.late) }
            }
            .padding(16)
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
        }
    }

    private func answerButton(_ item: Item, _ k: Int, _ a: String) -> some View {
        let state: String = shown == nil ? "" : k == item.right ? "right" : k == shown ? "wrong" : "dim"
        let fill: Color = state == "right" ? Kit.accentWash : state == "wrong" ? Kit.lateWash : Kit.hover
        let ring: Color = state == "right" ? Theme.accent : state == "wrong" ? Theme.late : .clear
        return Button { answer(k) } label: {
            HStack(spacing: 12) {
                Text("\(k + 1)").font(.nx(.caption2, .medium)).foregroundStyle(Kit.faint)
                    .padding(.horizontal, 6).padding(.vertical, 1)
                    .background(Kit.page, in: RoundedRectangle(cornerRadius: 5))
                MxText(s: a, size: 21)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 16).frame(minHeight: 64)
            .background(fill, in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous).stroke(ring, lineWidth: 2))
            .opacity(state == "dim" ? 0.45 : 1)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .keyboardShortcut(KeyEquivalent(Character(String(k + 1))), modifiers: [])
        .accessibilityLabel("Answer \(k + 1): \(MxText.spoken(a))")
        .accessibilityIdentifier("dr-a-\(k)")
    }

    // MARK: the end of a round

    private var done: some View {
        let right = answers.filter(\.right).count
        let missed = answers.filter { !$0.right }
        var order: [String] = []
        for a in answers where !order.contains(a.skill) { order.append(a.skill) }
        let secs = answers.isEmpty ? 0 : Double(answers.reduce(0) { $0 + $1.ms }) / Double(answers.count) / 1000
        return List {
            Section {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    (Text("\(right)").font(.nx(size: 32, .bold, display: true)) + Text("/\(answers.count)").font(.nx(size: 20, .semibold, display: true)).foregroundStyle(Kit.faint))
                        .monospacedDigit()
                        .accessibilityIdentifier("dr-score")
                    Text(String(format: "%.1f s an answer", secs)).font(.nx(.callout)).foregroundStyle(.secondary)
                }
                FlowRow(spacing: 6) {
                    ForEach(order, id: \.self) { s in
                        let r = answers.filter { $0.skill == s && $0.right }.count
                        let n = answers.filter { $0.skill == s }.count
                        Text("\(name(s)) \(r)/\(n)").font(.nx(.callout))
                            .foregroundStyle(r < n ? Theme.soon : Kit.ink)
                            .padding(.horizontal, 10).padding(.vertical, 5)
                            .background(r < n ? Kit.warnWash : Kit.hover, in: RoundedRectangle(cornerRadius: Kit.chipRadius, style: .continuous))
                    }
                }
                .padding(.vertical, 4)
                Button { Task { await begin() } } label: {
                    Label("Another round", systemImage: "arrow.clockwise").font(.nx(.body, .semibold)).frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent).tint(Theme.accent)
                .listRowInsets(EdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 12))
                .accessibilityIdentifier("dr-again")
            }
            .accessibilityIdentifier("dr-done")
            if !missed.isEmpty {
                Section {
                    ForEach(Array(missed.enumerated()), id: \.offset) { _, a in
                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: 12) { missedParts(a) }
                            VStack(alignment: .leading, spacing: 6) { missedParts(a) }
                        }
                        .padding(.vertical, 4)
                    }
                } header: { SectionTitle(title: "Missed", count: missed.count) }
                .accessibilityIdentifier("dr-missed")
            }
        }
        .listStyle(.insetGrouped)
    }

    @ViewBuilder
    private func missedParts(_ a: Answer) -> some View {
        MxText(s: a.item.ask, size: 17).frame(minWidth: 160, alignment: .leading)
        HStack(spacing: 6) {
            Image(systemName: "checkmark").font(.caption.bold())
            MxText(s: a.item.answers.indices.contains(a.item.right) ? a.item.answers[a.item.right] : "", size: 17)
        }
        .foregroundStyle(Theme.accent)
        .frame(minWidth: 120, alignment: .leading)
        HStack(spacing: 4) {
            Text("you:").font(.nx(.caption))
            MxText(s: a.item.answers.indices.contains(a.picked) ? a.item.answers[a.picked] : "", size: 15)
        }
        .foregroundStyle(Kit.faint)
    }

    // MARK: before a round

    private var start: some View {
        let weak = skills.filter(\.weak)
        let lede = pick.isEmpty
            ? (weak.isEmpty ? "Mixed: every skill." : "Mixed, with \(weak.map { $0.name.lowercased() }.joined(separator: ", ")) asked more (weak).")
            : "Only \(pick.map { name($0) }.joined(separator: ", "))."
        return List {
            Section {
                Text("Four answers each: tap one, or press 1 to 4. " + lede).font(.nx(.callout)).foregroundStyle(.secondary)
                Button { Task { await begin() } } label: {
                    Label("Start a 3-minute round", systemImage: "play.fill").font(.nx(.body, .semibold)).frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent).tint(Theme.accent)
                .listRowInsets(EdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 12))
                .accessibilityIdentifier("dr-start")
                if let problem { Text(problem).font(.nx(.callout)).foregroundStyle(Theme.late) }
            }
            Section {
                ForEach(skills) { s in
                    let on = pick.contains(s.id)
                    let p = s.asked > 0 ? Int((Double(s.right) / Double(s.asked) * 100).rounded()) : 0
                    Button {
                        if let i = pick.firstIndex(of: s.id) { pick.remove(at: i) } else { pick.append(s.id) }
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: on ? "checkmark.square.fill" : "square").foregroundStyle(on ? Theme.accent : Kit.faint)
                            HStack(spacing: 6) {
                                Text(s.name).font(.nx(.callout)).foregroundStyle(Kit.ink).lineLimit(1)
                                if s.weak {
                                    Text("weak").font(.nx(size: 11, .semibold)).foregroundStyle(Theme.soon)
                                        .padding(.horizontal, 5).padding(.vertical, 1)
                                        .background(Kit.warnWash, in: RoundedRectangle(cornerRadius: 5))
                                }
                            }
                            .frame(minWidth: 150, alignment: .leading)
                            MathsBar(got: Double(s.right), of: Double(s.asked), good: 0.8, mid: 0.6)
                            Text(s.asked > 0 ? "\(p)%" : "–").font(.nx(.callout, .semibold)).monospacedDigit().frame(width: 44, alignment: .trailing)
                            Text(s.asked > 0 ? String(format: "%.1f s", s.secs) : "not tried").font(.nx(.caption)).foregroundStyle(Kit.faint)
                                .frame(width: 64, alignment: .trailing)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(on ? .isSelected : [])
                    .accessibilityIdentifier("dr-skill-" + s.id)
                }
            } header: {
                SectionTitle(title: "Skills")
            } footer: {
                Text((rounds > 0 ? "\(MathsPrepLibrary.plural(rounds, "round")) so far. " : "")
                     + "Pick skills to practise just those, or none for a mixed round. A skill is weak under 80% right or over 20 s an answer.")
            }
            .accessibilityIdentifier("dr-skills")
        }
        .listStyle(.insetGrouped)
    }
}

// MARK: the drill's maths markup

/// The drill's maths markup, drawn: \f{a}{b} a fraction, \r{a} a square root, ^{a} and _{a} raised and lowered (the laptop's `Mx`).
struct MxText: View {
    let s: String
    var size: CGFloat = 21

    indirect enum Node {
        case text(String)
        case frac([Node], [Node])
        case root([Node])
        case sup([Node])
        case sub([Node])
    }

    var body: some View { MxRow(nodes: Self.parse(s), size: size) }

    /// s[i] is "{": its contents to the matching "}", and where after it to go on.
    private static func group(_ c: [Character], _ i: Int) -> (String, Int) {
        var d = 0
        var j = i
        while j < c.count {
            if c[j] == "{" { d += 1 } else if c[j] == "}" { d -= 1; if d == 0 { return (String(c[(i + 1)..<j]), j + 1) } }
            j += 1
        }
        return (String(c[min(i + 1, c.count)...]), c.count)
    }

    static func parse(_ s: String) -> [Node] {
        let c = Array(s)
        var out: [Node] = []
        var text = ""
        var i = 0
        func flush() { if !text.isEmpty { out.append(.text(text)); text = "" } }
        func at(_ k: Int, _ word: String) -> Bool {
            let w = Array(word)
            return k + w.count <= c.count && Array(c[k..<(k + w.count)]) == w
        }
        while i < c.count {
            if at(i, "\\f{") {
                let (a, j) = group(c, i + 2)
                let (b, k) = j < c.count && c[j] == "{" ? group(c, j) : ("", j)
                flush(); out.append(.frac(parse(a), parse(b))); i = k
            } else if at(i, "\\r{") {
                let (a, j) = group(c, i + 2)
                flush(); out.append(.root(parse(a))); i = j
            } else if (c[i] == "^" || c[i] == "_") && i + 1 < c.count && c[i + 1] == "{" {
                let (a, j) = group(c, i + 1)
                flush(); out.append(c[i] == "^" ? .sup(parse(a)) : .sub(parse(a))); i = j
            } else {
                text.append(c[i]); i += 1
            }
        }
        flush()
        return out
    }

    /// What VoiceOver reads: "1 over 2", "root 3", "x to the 2".
    static func spoken(_ s: String) -> String {
        func say(_ ns: [Node]) -> String {
            ns.map { n in
                switch n {
                case .text(let t): return t
                case .frac(let a, let b): return "\(say(a)) over \(say(b))"
                case .root(let a): return "root \(say(a))"
                case .sup(let a): return " to the \(say(a))"
                case .sub(let a): return " sub \(say(a))"
                }
            }.joined()
        }
        return say(parse(s))
    }
}

/// One row of the markup at a size (a fraction's parts and a power are smaller).
struct MxRow: View {
    let nodes: [MxText.Node]
    let size: CGFloat

    var body: some View {
        HStack(alignment: .center, spacing: 0) {
            ForEach(Array(nodes.enumerated()), id: \.offset) { _, n in node(n) }
        }
        .fixedSize()
    }

    private func node(_ n: MxText.Node) -> AnyView {
        switch n {
        case .text(let t):
            return AnyView(Text(t).font(.nx(size: size, display: true)))
        case .frac(let a, let b):
            return AnyView(
                VStack(spacing: 2) {
                    MxRow(nodes: a, size: size * 0.82).padding(.horizontal, size * 0.12)
                    Rectangle().frame(height: 1.5)
                    MxRow(nodes: b, size: size * 0.82).padding(.horizontal, size * 0.12)
                }
                .fixedSize()
                .padding(.horizontal, size * 0.1)
            )
        case .root(let a):
            return AnyView(
                HStack(alignment: .bottom, spacing: 0) {
                    Text("√").font(.nx(size: size, display: true))
                    MxRow(nodes: a, size: size)
                        .padding(.top, 3).padding(.horizontal, size * 0.06)
                        .overlay(alignment: .top) { Rectangle().frame(height: 1.5) }
                }
                .fixedSize()
            )
        case .sup(let a):
            return AnyView(MxRow(nodes: a, size: size * 0.66).offset(y: -size * 0.36).padding(.top, size * 0.2))
        case .sub(let a):
            return AnyView(MxRow(nodes: a, size: size * 0.66).offset(y: size * 0.28).padding(.bottom, size * 0.14))
        }
    }
}

/// A drill round under way in a subject, kept while you look at another place (MathsDrillView reads and writes it).
@MainActor
@Observable
final class MathsDrillRound {
    static var kept: [String: MathsDrillRound] = [:]
    /// the subject's round, or a new one
    static func take(_ workstreamId: String) -> MathsDrillRound {
        if let r = kept[workstreamId] { return r }
        let r = MathsDrillRound()
        kept[workstreamId] = r
        return r
    }
    /// a round under way in the subject (its tool says "Back to your round")
    static func going(_ workstreamId: String) -> Bool {
        guard let r = kept[workstreamId] else { return false }
        return r.items != nil && !r.over
    }
    var items: [MathsDrillView.Item]?
    var at = 0
    var answers: [MathsDrillView.Answer] = []
    var shown: Int?
    var over = false
    var endAt = Date()
    var shownAt = Date()
}
