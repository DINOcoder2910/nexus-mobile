import SwiftUI
import NexusCore

/// Study › Paper 1, a chemistry subject's, as the laptop's `ChemPaper1.tsx` has it: practice for the IB's Chemistry Paper 1 from the
/// question bank. The logic is the laptop's own backend (nexus `desktop/backend/src/chemp1.rs`: `chemP1Home`, `chemP1Set`,
/// `chemP1Answer`, `chemP1Key`, `chemP1Finish`, `chemP1Unit`), run here through the shared library; this file only draws it. Start a
/// set (1A multiple choice, 1B data-based, a full timed Paper 1, a past paper, one unit, your mistakes), answer A to D (marked at once
/// while practising; timed, at the end), mark 1B against the markscheme, and see the score by unit and what to go over.
@MainActor
enum ChemP1 {
    static let file = "study/chem/paper1.yaml"

    /// One call to the backend, off the main thread.
    static func call(_ cmd: String, _ args: [(String, JSONValue)], folder: URL) async -> Result<JSONValue, Error> {
        NavTrace.note("\(cmd) asked")
        let asked = Date()
        let r = await Task.detached(priority: .userInitiated) { Result { try SharedBackend.shared.call(cmd, args, folder: folder) } }.value
        NavTrace.note(String(format: "%@ answered after %.1f s", cmd, Date().timeIntervalSince(asked)))
        return r
    }

    /// A change: the backend writes the file, then sync is told.
    static func write(_ store: NexusStore, _ id: String, _ cmd: String, _ args: [(String, JSONValue)]) async -> Result<JSONValue, Error> {
        let r = await call(cmd, [("id", .string(id))] + args, folder: store.folder)
        if case .success = r {
            if let w = store.snapshot.workstreams[id] { store.didWrite(touched: [w.folder + "/" + file]) } else { store.didWrite() }
        }
        return r
    }

    static func pct(_ a: Double, _ b: Double) -> Int { b > 0 ? Int((a / b * 100).rounded()) : 0 }
    static func mins(_ s: Double) -> String {
        if s < 60 { return "under a minute" }
        let m = Int((s / 60).rounded())
        return m >= 60 ? "\(m / 60) h" + (m % 60 > 0 ? " \(m % 60) min" : "") : "\(m) min"
    }
    static func clock(_ s: Double) -> String {
        let t = max(0, Int(s.rounded()))
        let h = t / 3600, m = (t % 3600) / 60, x = t % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, x) : String(format: "%d:%02d", m, x)
    }
    static func mistakesLine(due: Int, all: Int) -> String {
        if all == 0 { return "What you get wrong comes back here two days later." }
        let more = all > due ? ", \(all - due) more in a day or two." : "."
        return plural(due, "question") + " ready to redo" + more
    }
    static func plural(_ n: Int, _ one: String, _ many: String? = nil) -> String { "\(n) " + (n == 1 ? one : (many ?? one + "s")) }
}

/// A question of a set: the bank's row with its kind here (1a or 1b) and its marks.
struct P1Question: Identifiable, Equatable {
    var row: BankRow
    var kind: String
    var of: Int
    var id: String { row.id }
    init(_ v: JSONValue) {
        row = BankRow(v)
        kind = v["kind"]?.string ?? "1a"
        of = Int(v["of"]?.number ?? 1)
    }
}

struct P1Set {
    var kind: String
    var title: String
    var run: String
    var questions: [P1Question]
    var limit: Double
    var paper: String?
    init(_ v: JSONValue) {
        kind = v["kind"]?.string ?? ""
        title = v["title"]?.string ?? "Paper 1"
        run = v["run"]?.string ?? "r\(Int(Date().timeIntervalSince1970 * 1000))"
        questions = v["questions"]?.array?.map(P1Question.init) ?? []
        limit = v["limit"]?.number ?? 0
        paper = v["paper"]?.string
    }
}

struct P1Answer: Equatable {
    var pick: String?
    var right: Bool?
    /// the answer, once known; nil with a pick: no key could be read
    var answer: String?
    var got: Int?
}

// MARK: the page

struct ChemPaper1View: View {
    @Environment(NexusStore.self) private var store
    let workstreamId: String
    @State private var home: JSONValue?
    @State private var problem: String?
    @State private var timed = false
    @State private var busy = false
    @State private var running: P1Set?
    @State private var runTimed = false
    @State private var rev = 0

    var body: some View {
        List {
            if let h = home { content(h) } else if let problem { Text(problem).foregroundStyle(.red) } else { ProgressView() }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Paper 1")
        .task(id: rev) { await load() }
        .navigationDestination(item: Binding(get: { running.map { P1RunKey(set: $0) } }, set: { if $0 == nil { running = nil; rev += 1 } })) { k in
            P1RunView(workstreamId: workstreamId, set: k.set, timed: runTimed)
        }
    }

    private func load() async {
        switch await ChemP1.call("chemP1Home", [("id", .string(workstreamId))], folder: store.folder) {
        case .success(let v): home = v; problem = nil
        case .failure(let e): problem = "\(e)"
        }
    }

    private func start(_ args: [(String, JSONValue)], timed t: Bool) {
        busy = true
        Task {
            let r = await ChemP1.call("chemP1Set", [("id", .string(workstreamId))] + args, folder: store.folder)
            busy = false
            switch r {
            case .success(let v):
                let s = P1Set(v)
                if s.questions.isEmpty { problem = "No questions for that yet: sort more papers in the Question bank, or switch more units on." }
                else { runTimed = t; running = s }
            case .failure(let e): problem = "\(e)"
            }
        }
    }

    @ViewBuilder
    private func content(_ h: JSONValue) -> some View {
        let c = h["counts"] ?? .null
        let mcq = Int(c["mcq"]?.number ?? 0), b = Int(c["b"]?.number ?? 0)
        let perMark = h["perMark"]?.number ?? 96
        Section {
            Text("1A multiple choice, marked as you answer; 1B data-based questions, marked by you against the markscheme. \(ChemP1.plural(mcq, "multiple-choice question")) and \(ChemP1.plural(b, "data-based question")) in the units in play.")
                .font(.nx(.callout)).foregroundStyle(Kit.muted)
                .accessibilityIdentifier("p1-lede")
            Toggle("Time the 1A and 1B sets too, with the answers at the end", isOn: $timed).font(.nx(.callout))
                .accessibilityIdentifier("p1-timed")
        }
        Section {
            startRow("1A · Multiple choice", "One mark each, the answer shown as you go.", icon: "list.bullet") {
                ForEach([10, 20, 40], id: \.self) { n in pill("\(n)", id: "p1-1a-\(n)", disabled: mcq == 0) { start([("kind", .string("1a")), ("n", .number(Double(n)))], timed: timed) } }
            }
            startRow("1B · Data-based", "Whole questions, every part. Mark each against the markscheme.", icon: "chart.xyaxis.line") {
                ForEach([1, 3, 5], id: \.self) { n in pill("\(n)", id: "p1-1b-\(n)", disabled: b == 0) { start([("kind", .string("1b")), ("n", .number(Double(n)))], timed: timed) } }
            }
            let fm = h["full"] ?? .null
            let full = (fm["mcq"]?.number ?? 40) + (fm["bMarks"]?.number ?? 35)
            startRow("A full Paper 1", "40 multiple choice, then about 35 marks of 1B, timed at the IB's pace (\(ChemP1.mins(perMark * full))). Answers show at the end.", icon: "clock") {
                pill("Start", id: "p1-full", disabled: mcq == 0, primary: true) { start([("kind", .string("full"))], timed: true) }
            }
            let mi = h["mistakes"] ?? .null
            let due = Int(mi["due"]?.number ?? 0), all = Int(mi["all"]?.number ?? 0)
            startRow("Mistakes", ChemP1.mistakesLine(due: due, all: all), icon: "arrow.counterclockwise") {
                pill("Redo", id: "p1-redo", disabled: all == 0) { start([("kind", .string("mistakes"))], timed: false) }
            }
        } header: { SectionTitle(title: "Start") }

        if let sits = h["sittings"]?.array, !sits.isEmpty {
            Section {
                ForEach(Array(sits.enumerated()), id: \.offset) { _, s in
                    let score = s["score"]?.number ?? 0, of = s["of"]?.number ?? 0
                    HStack(spacing: 12) {
                        Text("\(ChemP1.pct(score, of))%").font(.nx(.title3, .semibold)).foregroundStyle(Theme.accent).monospacedDigit().frame(minWidth: 52, alignment: .leading)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(s["title"]?.string ?? "").font(.nx(.callout, .semibold))
                            Text("\(s["at"]?.string ?? "") · \(JSONValue.format(score)) of \(ChemP1.plural(Int(of), "mark")) · \(ChemP1.mins(s["secs"]?.number ?? 0))")
                                .font(.nx(.caption)).foregroundStyle(Kit.faint)
                        }
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("p1-sitting")
                }
            } header: { SectionTitle(title: "Your sets") }
        }

        Section {
            ForEach(Array((h["units"]?.array ?? []).enumerated()).filter { ($0.element["n"]?.number ?? 0) > 0 }, id: \.offset) { _, u in
                let code = u["code"]?.string ?? ""
                HStack(spacing: 10) {
                    Toggle(isOn: Binding(get: { u["on"]?.bool ?? true }, set: { on in
                        Task { _ = await ChemP1.write(store, workstreamId, "chemP1Unit", [("unit", .string(code)), ("on", .bool(on))]); rev += 1 }
                    })) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(code) \(u["title"]?.string ?? "")").font(.nx(.callout)).lineLimit(1)
                            Text([ChemP1.plural(Int(u["n"]?.number ?? 0), "question"), u["score"]?.number.map { "\(Int($0))% right" }].compactMap { $0 }.joined(separator: " · "))
                                .font(.nx(.caption)).foregroundStyle(Kit.faint)
                        }
                    }
                    .accessibilityIdentifier("p1-unit-\(code)")
                    Button("Practise") { start([("kind", .string("unit")), ("unit", .string(code))], timed: false) }
                        .buttonStyle(.borderless).font(.nx(.caption, .semibold))
                }
            }
        } header: { SectionTitle(title: "Units in play") } footer: { Text("Covered units are in. Units with no Paper 1 questions yet aren't listed.") }

        if let papers = h["papers"]?.array, !papers.isEmpty {
            Section {
                ForEach(Array(papers.enumerated()), id: \.offset) { _, p in
                    let path = p["path"]?.string ?? ""
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(p["title"]?.string ?? "").font(.nx(.callout)).lineLimit(1)
                            Text([p["year"]?.number.map { "\(Int($0))" }, p["level"]?.string, (p["mcq"]?.number ?? 0) > 0 ? "\(Int(p["mcq"]?.number ?? 0)) multiple choice" : nil,
                                  (p["b"]?.number ?? 0) > 0 ? ChemP1.plural(Int(p["b"]?.number ?? 0), "data-based question") : nil].compactMap { $0 }.joined(separator: " · "))
                                .font(.nx(.caption)).foregroundStyle(Kit.faint)
                        }
                        Spacer()
                        Button("Sit it") { start([("kind", .string("paper")), ("paper", .string(path))], timed: true) }.softButton().font(.nx(.caption, .semibold))
                            .accessibilityIdentifier("p1-paper")
                    }
                }
            } header: { SectionTitle(title: "Past papers") }
        }
    }

    private func startRow<Buttons: View>(_ title: String, _ sub: String, icon: String, @ViewBuilder buttons: () -> Buttons) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(title, systemImage: icon).font(.nx(.callout, .semibold)).foregroundStyle(Kit.ink)
            Text(sub).font(.nx(.caption)).foregroundStyle(Kit.muted)
            HStack(spacing: 8) { buttons() }
        }
        .padding(.vertical, 4)
    }

    private func pill(_ t: String, id: String, disabled: Bool, primary: Bool = false, _ go: @escaping () -> Void) -> some View {
        Button(action: go) {
            Text(t).font(.nx(.callout, .semibold)).padding(.horizontal, 14).padding(.vertical, 7)
                .foregroundStyle(primary ? Color.white : Kit.ink)
                .background(primary ? Theme.accent : Kit.hover, in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
        }
        .buttonStyle(.borderless)
        .disabled(disabled || busy)
        .opacity(disabled ? 0.45 : 1)
        .accessibilityIdentifier(id)
    }
}

/// A set to open, by its run.
struct P1RunKey: Hashable, Identifiable {
    var set: P1Set
    var id: String { self.set.run }
    static func == (a: P1RunKey, b: P1RunKey) -> Bool { a.set.run == b.set.run }
    func hash(into h: inout Hasher) { h.combine(set.run) }
}

// MARK: a set

struct P1RunView: View {
    @Environment(NexusStore.self) private var store
    let workstreamId: String
    let set: P1Set
    let timed: Bool

    @State private var i = 0
    @State private var answers: [String: P1Answer] = [:]
    @State private var flags: Set<String> = []
    @State private var started = Date()
    @State private var ended: Date?
    @State private var now = Date()
    @State private var since = Date()
    @State private var secs: [String: Double] = [:]
    @State private var picture: UIImage?
    @State private var ms: UIImage?
    @State private var msLooked = false
    /// answered, and the backend is still looking for the paper's key
    @State private var marking: Set<String> = []
    @State private var showMs = false
    @State private var booklet = false
    @State private var result: JSONValue?
    @State private var problem: String?

    private var q: P1Question { self.set.questions[i] }
    private var a: P1Answer? { answers[q.id] }
    private var shown: Bool { !timed || ended != nil }

    var body: some View {
        Group {
            if let result { P1ResultsView(workstreamId: workstreamId, set: set, result: result, answers: answers, markB: markB, setKey: setKey) }
            else { question }
        }
        .navigationTitle(result == nil ? set.title : (result?["sitting"]?["title"]?.string ?? set.title))
        .toolbar {
            if result == nil {
                ToolbarItem(placement: .principal) { clockView }
                ToolbarItem(placement: .primaryAction) {
                    Button("Finish") { Task { await finish() } }.font(.nx(.callout, .semibold)).accessibilityIdentifier("p1-finish")
                }
            }
        }
        .task {
            while ended == nil && result == nil && !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                now = Date()
                NavTrace.note("tick")
            }
        }
        .alert("Paper 1", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) { Button("OK") {} } message: { Text(problem ?? "") }
    }

    private var clockView: some View {
        let elapsed = (ended ?? now).timeIntervalSince(started)
        let left = set.limit - elapsed
        return HStack(spacing: 6) {
            Image(systemName: "clock")
            if timed { Text(left >= 0 ? "\(ChemP1.clock(left)) left" : "\(ChemP1.clock(-left)) over").foregroundStyle(left < 0 ? Color.red : Kit.ink) }
            else { Text(ChemP1.clock(elapsed)).foregroundStyle(Kit.muted) }
            Text("· \(i + 1) of \(set.questions.count)").foregroundStyle(Kit.faint)
        }
        .font(.nx(.callout)).monospacedDigit()
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("p1-clock")
    }

    private var question: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                dots
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("\(q.kind == "1a" ? "1A" : "1B") · \(BankRow.qName(q.row.q))").font(.nx(.headline, .semibold))
                    Text([q.row.title, q.row.topics.joined(separator: ", "), ChemP1.plural(q.of, "mark")].filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.nx(.caption)).foregroundStyle(Kit.faint).lineLimit(1)
                    if flags.contains(q.id) { Text("Flagged").font(.nx(.caption, .semibold)).foregroundStyle(.orange) }
                }
                .accessibilityIdentifier("p1-q-\(q.row.q)")
                Button(action: write) {
                    if let picture {
                        Image(uiImage: picture).resizable().scaledToFit().background(Color.white)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Color.secondary.opacity(0.25), lineWidth: 1))
                    } else {
                        Label("Write on it", systemImage: "pencil.and.scribble").font(.nx(.callout)).foregroundStyle(Theme.accent)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("p1-picture")
                if q.kind == "1a" { mcq } else { partB }
                if booklet { BookletPane(subject: workstreamId, close: { booklet = false }).frame(minHeight: 420) }
                nav
                benchRows
            }
            .padding(20)
            .frame(maxWidth: 900, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .task(id: q.id) { await draw() }
    }

    private var dots: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 4) {
                ForEach(Array(set.questions.enumerated()), id: \.offset) { k, x in
                    let bg = dotColor(x)
                    Button { go(k) } label: {
                        Text("\(k + 1)").font(.nx(.caption, .semibold)).monospacedDigit().frame(width: 30, height: 30)
                            .background(bg, in: RoundedRectangle(cornerRadius: x.kind == "1b" ? 15 : Kit.chipRadius, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: x.kind == "1b" ? 15 : Kit.chipRadius, style: .continuous).stroke(k == i ? Theme.accent : .clear, lineWidth: 2))
                            .overlay(alignment: .topTrailing) { if flags.contains(x.id) { Circle().fill(.orange).frame(width: 6, height: 6).padding(3) } }
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Kit.ink)
                }
            }
        }
    }

    private var mcq: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                ForEach(["A", "B", "C", "D"], id: \.self) { l in
                    let colors = optionColors(l)
                    Button { pick(l) } label: {
                        Text(l).font(.nx(.title2, .semibold)).frame(maxWidth: 110, minHeight: 52)
                            .foregroundStyle(colors.1)
                            .background(colors.0, in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("p1-opt-\(l)")
                }
            }
            if shown, let a, let p = a.pick {
                if a.right == true {
                    verdict("Right: \(p).", ok: true).accessibilityIdentifier("p1-verdict")
                } else if a.right == false {
                    verdict("Not \(p): it's \(a.answer ?? "?").", ok: false).accessibilityIdentifier("p1-verdict")
                    WhyPick(workstreamId: workstreamId, paper: q.row.paper, q: q.row.q, why: nil).id(q.row.id)
                    msPart
                } else if marking.contains(q.id) {
                    LoadingNote(what: "Looking for the answer")
                } else if a.answer == nil {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("No answer key could be read for this paper. Which does the markscheme say?").font(.nx(.callout))
                        keyButtons { setKey(q, $0) }
                            .onAppear { NavTrace.note("keys there"); TouchTrace.start() }.onDisappear { NavTrace.note("keys gone") }
                    }
                    .accessibilityElement(children: .contain)
                    msPart
                }
            }
        }
    }

    /// a dot's colour: not answered, answered (timed), right, wrong
    private func dotColor(_ x: P1Question) -> Color {
        guard let v = answers[x.id] else { return Kit.hover }
        if !shown { return Kit.selected }
        var right = v.right == true
        var wrong = v.right == false
        if let g = v.got {
            right = right || g >= x.of
            wrong = wrong || g < x.of
        }
        if right { return Kit.accentWash }
        if wrong { return Kit.lateWash }
        return Kit.selected
    }

    /// an answer button's fill and ink: your pick (right, wrong, or not shown yet), the right one when you were wrong, the rest
    private func optionColors(_ l: String) -> (Color, Color) {
        let picked = a?.pick == l
        if picked {
            if shown && a?.right == true { return (Theme.accent, Kit.page) }
            if shown && a?.right == false { return (Kit.lateWash, Color.red) }
            return (Kit.ink, Kit.page)
        }
        let isRight = shown && a?.pick != nil && a?.answer == l && a?.right == false
        return isRight ? (Theme.accent, Color.white) : (Kit.hover, Kit.ink)
    }

    private func keyButtons(_ set: @escaping (String) -> Void) -> some View {
        HStack(spacing: 8) {
            ForEach(["A", "B", "C", "D"], id: \.self) { l in
                P1KeyButton(letter: l) { NavTrace.note("key \(l) pressed"); set(l) }
            }
        }
    }

    /// (bench) the old form and its parts, each on a row of its own; the middle of the B is tapped
    private var benchRows: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) { ForEach(["A", "B"], id: \.self) { l in
                Button(l) { NavTrace.note("PRESS r1 \(l)") }.softButton().accessibilityIdentifier("r1-\(l)") } }
            HStack(spacing: 8) { ForEach(["A", "B"], id: \.self) { l in
                Button(l) { NavTrace.note("PRESS r2 \(l)") }.buttonStyle(.bordered).accessibilityIdentifier("r2-\(l)") } }
            HStack(spacing: 8) { ForEach(["A", "B"], id: \.self) { l in
                Button(l) { NavTrace.note("PRESS r3 \(l)") }.buttonStyle(.bordered).buttonBorderShape(.roundedRectangle(radius: Kit.controlRadius)).accessibilityIdentifier("r3-\(l)") } }
            HStack(spacing: 8) { ForEach(["A", "B"], id: \.self) { l in
                Button(l) { NavTrace.note("PRESS r4 \(l)") }.softButton().contentShape(Rectangle()).accessibilityIdentifier("r4-\(l)") } }
            HStack(spacing: 8) {
                Button("A") { NavTrace.note("PRESS r5 A") }.softButton().accessibilityIdentifier("r5-A")
                Button("B") { NavTrace.note("PRESS r5 B") }.softButton().accessibilityIdentifier("r5-B")
            }
        }
    }

    private func verdict(_ t: String, ok: Bool) -> some View {
        Label(t, systemImage: ok ? "checkmark" : "xmark").font(.nx(.callout, .semibold))
            .foregroundStyle(ok ? Theme.accent : Color.red)
            .padding(.horizontal, 12).padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(ok ? Kit.accentWash : Kit.lateWash, in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
    }

    @ViewBuilder
    private var partB: some View {
        if shown {
            msPart
            P1MarkBar(workstreamId: workstreamId, row: q.row, of: q.of, got: a?.got) { markB(q, $0) }
        } else {
            Text("Answer it on the paper; you mark it against the markscheme at the end.").font(.nx(.callout)).foregroundStyle(Kit.muted)
        }
    }

    @ViewBuilder
    private var msPart: some View {
        if let ms {
            VStack(alignment: .leading, spacing: 4) {
                Label("Markscheme", systemImage: "checkmark.seal").font(.nx(.caption, .semibold)).foregroundStyle(Theme.accent)
                Image(uiImage: ms).resizable().scaledToFit().background(Color.white)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Theme.accent.opacity(0.35), lineWidth: 1))
                    .accessibilityIdentifier("p1-ms")
            }
        } else if msLooked {
            Text("No markscheme found for this question.").font(.nx(.caption)).foregroundStyle(.secondary)
        } else {
            ProgressView().task(id: q.id) { await lookUpMs(q) }
        }
    }

    private var nav: some View {
        HStack(spacing: 10) {
            Button { go(i - 1) } label: { Label("Previous", systemImage: "chevron.left") }.softButton().disabled(i == 0)
            Button { if flags.contains(q.id) { flags.remove(q.id) } else { flags.insert(q.id) } } label: {
                Label(flags.contains(q.id) ? "Unflag" : "Flag", systemImage: "flag")
            }.buttonStyle(.borderless).accessibilityIdentifier("p1-flag")
            Button { booklet.toggle() } label: { Label("Data booklet", systemImage: "book") }.buttonStyle(.borderless).accessibilityIdentifier("p1-booklet")
            Spacer()
            if i < set.questions.count - 1 {
                Button { go(i + 1) } label: { Label("Next", systemImage: "chevron.right") }.mainButton().accessibilityIdentifier("p1-next")
            } else {
                Button("Finish and see the score") { Task { await finish() } }.mainButton().accessibilityIdentifier("p1-end")
            }
        }
        .font(.nx(.callout, .semibold))
        .padding(.top, 6)
    }

    // MARK: doing

    private func go(_ k: Int) {
        guard k >= 0, k < set.questions.count, k != i else { return }
        secs[q.id, default: 0] += Date().timeIntervalSince(since)
        since = Date()
        i = k
        ms = nil
        msLooked = false
    }

    private func write() {
        let r = q.row
        if let p = r.place { store.openBoard = .init(path: p.board, focus: BankQuestionView.union(p.rects)) }
        else if r.paper.lowercased().hasSuffix(".pdf") { store.writeOn(pdf: r.paper) }
    }

    private func draw() async {
        let r = q.row
        if let p = r.place {
            picture = BankClip.image(root: store.folder, board: p.board, rects: p.rects, width: 900)
        } else if let f = r.from, let t = r.to, r.paper.lowercased().hasSuffix(".pdf") {
            // drawn off the main thread and kept (the bank's list keeps the same pictures); no last question's picture meanwhile
            let key = BankClip.paperKey(r, from: f, to: t)
            if let kept = BankClip.picture(key) { picture = kept; return }
            picture = nil
            let drawn = await BankClip.rememberedPDF(key, root: store.folder, path: r.paper, from: f, to: t, width: 900)
            guard r.id == q.row.id, !Task.isCancelled else { return }
            picture = drawn
        } else {
            picture = nil
        }
    }

    private func lookUpMs(_ x: P1Question) async {
        let d = await BankLibrary.shared.question(workstreamId, paper: x.row.paper, q: x.row.q, folder: store.folder)
        guard x.id == q.id else { return }
        if let m = d?.markscheme {
            let to = m.to ?? (page: m.page, y: 1.0)
            let drawn = await BankClip.rememberedPDF("ms|\(m.path)|\(m.page)|\(m.y)|\(to.page)|\(to.y)", root: store.folder, path: m.path,
                                                     from: (page: m.page, y: m.y), to: to, width: 900)
            guard x.id == q.id else { return }
            ms = drawn
        }
        msLooked = true
    }

    private func pick(_ l: String) {
        NavTrace.note("pick \(l)")
        guard q.kind == "1a", ended == nil else { return }
        if !timed, a?.pick != nil { return }
        let x = q
        answers[x.id, default: P1Answer()].pick = l
        let spent = secs[x.id, default: 0] + Date().timeIntervalSince(since)
        // the key is asked for only once the paper's own is known not to be there: one given sooner was undone as this answer came in
        marking.insert(x.id)
        Task {
            defer { marking.remove(x.id) }
            let r = await ChemP1.write(store, workstreamId, "chemP1Answer", [("paper", .string(x.row.paper)), ("q", .string(x.row.q)), ("pick", .string(l)),
                                                                            ("run", .string(set.run)), ("secs", .number(spent.rounded()))])
            switch r {
            case .success(let v): answers[x.id] = P1Answer(pick: l, right: v["right"]?.bool, answer: v["answer"]?.string)
            case .failure(let e): problem = "\(e)"
            }
        }
    }

    func setKey(_ x: P1Question, _ l: String) {
        Task {
            let r = await ChemP1.write(store, workstreamId, "chemP1Key", [("paper", .string(x.row.paper)), ("q", .string(x.row.q)), ("answer", .string(l))])
            switch r {
            case .success(let v):
                var old = answers[x.id] ?? P1Answer()
                old.answer = v["answer"]?.string
                let key = old.answer
                old.right = old.pick.map { $0 == key }
                answers[x.id] = old
                if result != nil { await finish(again: true) }
            case .failure(let e): problem = "\(e)"
            }
        }
    }

    func markB(_ x: P1Question, _ got: Int) {
        answers[x.id] = P1Answer(got: got)
        Task {
            let r = await ChemP1.write(store, workstreamId, "chemP1Answer", [("paper", .string(x.row.paper)), ("q", .string(x.row.q)), ("got", .number(Double(got))),
                                                                            ("of", .number(Double(x.of))), ("run", .string(set.run)), ("secs", .number((secs[x.id] ?? 0).rounded()))])
            if case .failure(let e) = r { problem = "\(e)" } else if result != nil { await finish(again: true) }
        }
    }

    private func finish(again: Bool = false) async {
        if !again { ended = ended ?? Date() }
        let total = (ended ?? Date()).timeIntervalSince(started)
        let qs: [JSONValue] = set.questions.map { x in
            .object([("paper", .string(x.row.paper)), ("q", .string(x.row.q)), ("title", .string(x.row.title)), ("type", x.row.sort["type"] ?? .null),
                     ("paperNo", .string(x.kind == "1a" ? "1A" : "1B")), ("marks", .number(Double(x.of))), ("topics", .array(x.row.topics.map { .string($0) }))])
        }
        let r = await ChemP1.write(store, workstreamId, "chemP1Finish", [("run", .string(set.run)), ("kind", .string(set.kind)), ("title", .string(set.title)),
                                                                        ("paper", set.paper.map(JSONValue.string) ?? JSONValue.null), ("secs", .number(total.rounded())),
                                                                        ("limit", timed ? JSONValue.number(set.limit) : JSONValue.null), ("questions", .array(qs))])
        switch r {
        case .success(let v): result = v
        case .failure(let e): problem = "\(e)"
        }
    }
}

/// Which letter the markscheme gives, tapped in where no key could be read: drawn as the answer buttons above it.
struct P1KeyButton: View {
    let letter: String
    let act: () -> Void
    var body: some View {
        Button(action: act) {
            Text(letter).font(.nx(.callout, .semibold)).foregroundStyle(Theme.accent)
                .frame(width: 44, height: 36)
                .background(Kit.accentWash, in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("p1-key-\(letter)")
    }
}

/// A 1B part's marks: 0 up to its marks, one tap.
struct P1MarkBar: View {
    let workstreamId: String
    let row: BankRow
    let of: Int
    let got: Int?
    let mark: (Int) -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Text("Marks you got").font(.nx(.callout)).foregroundStyle(Kit.muted)
                ForEach(0...max(0, of), id: \.self) { g in
                    Button("\(g)") { mark(g) }
                        .softButton().tint(got == g ? Theme.accent : Color.secondary)
                        .accessibilityIdentifier("p1-mark-\(g)")
                }
                Text("of \(of)").font(.nx(.caption)).foregroundStyle(Kit.faint)
            }
            // below full marks: why, kept on the bank's mark (Cram counts it)
            if let got, got < of {
                WhyPick(workstreamId: workstreamId, paper: row.paper, q: row.q, why: nil).id(row.id)
            }
        }
    }
}

// MARK: the end

struct P1ResultsView: View {
    @Environment(NexusStore.self) private var store
    let workstreamId: String
    let set: P1Set
    let result: JSONValue
    let answers: [String: P1Answer]
    let markB: (P1Question, Int) -> Void
    let setKey: (P1Question, String) -> Void
    @State private var ms: [String: UIImage] = [:]

    var body: some View {
        let s = result["sitting"] ?? .null
        let score = s["score"]?.number ?? 0, of = s["of"]?.number ?? 0
        let unmarked = set.questions.filter { $0.kind == "1b" && answers[$0.id]?.got == nil }
        let nokey = set.questions.filter { x in x.kind == "1a" && answers[x.id]?.pick != nil && answers[x.id]?.right == nil }
        List {
            Section {
                HStack(spacing: 16) {
                    Text("\(ChemP1.pct(score, of))%").font(.nx(.largeTitle, .bold)).foregroundStyle(Theme.accent).monospacedDigit()
                        .accessibilityIdentifier("p1-score")
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(JSONValue.format(score)) of \(ChemP1.plural(Int(of), "mark"))").font(.nx(.callout, .semibold))
                        Text("\(Int(s["answered"]?.number ?? 0)) of \(Int(s["n"]?.number ?? 0)) answered · \(ChemP1.mins(s["secs"]?.number ?? 0))")
                            .font(.nx(.caption)).foregroundStyle(Kit.muted)
                    }
                }
                .padding(.vertical, 6)
            }
            if let units = result["units"]?.array, !units.isEmpty {
                Section {
                    ForEach(Array(units.enumerated()), id: \.offset) { _, u in
                        let g = u["got"]?.number ?? 0, o = u["of"]?.number ?? 0
                        HStack {
                            Text(u["code"]?.string ?? "").font(.nx(.callout, .semibold))
                            Spacer()
                            Text("\(JSONValue.format(g)) of \(JSONValue.format(o))").font(.nx(.caption)).foregroundStyle(Kit.muted)
                            ProgressView(value: o > 0 ? g / o : 0).frame(width: 90).tint(Theme.accent)
                            Text("\(ChemP1.pct(g, o))%").font(.nx(.caption)).monospacedDigit().frame(width: 40, alignment: .trailing)
                        }
                    }
                } header: { SectionTitle(title: "By unit") }
            }
            if !nokey.isEmpty {
                Section {
                    ForEach(nokey) { x in
                        VStack(alignment: .leading, spacing: 8) {
                            Text("\(BankRow.qName(x.row.q)) · \(x.row.title) · you said \(answers[x.id]?.pick ?? "")").font(.nx(.callout, .semibold))
                            msImage(x)
                            HStack(spacing: 8) {
                                Text("The markscheme says").font(.nx(.caption)).foregroundStyle(Kit.muted)
                                ForEach(["A", "B", "C", "D"], id: \.self) { l in P1KeyButton(letter: l) { setKey(x, l) } }
                            }
                        }
                    }
                } header: { SectionTitle(title: "Which is right?") }
            }
            if !unmarked.isEmpty {
                Section {
                    ForEach(unmarked) { x in
                        VStack(alignment: .leading, spacing: 8) {
                            Text("\(BankRow.qName(x.row.q)) · \(x.row.title)").font(.nx(.callout, .semibold))
                            msImage(x)
                            P1MarkBar(workstreamId: workstreamId, row: x.row, of: x.of, got: answers[x.id]?.got) { markB(x, $0) }
                        }
                        .accessibilityElement(children: .contain)
                    }
                } header: { SectionTitle(title: "Mark your 1B answers") }
            }
            if let redo = result["redo"]?.array, !redo.isEmpty {
                Section {
                    ForEach(Array(redo.enumerated()), id: \.offset) { _, x in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(BankRow.qName(x["q"]?.string ?? "")).font(.nx(.callout, .semibold))
                            Text(redoLine(x))
                                .font(.nx(.caption)).foregroundStyle(Kit.faint)
                        }
                    }
                } header: { SectionTitle(title: "To go over") } footer: { Text("These come back under Mistakes in two days.") }
            }
        }
        .listStyle(.insetGrouped)
    }

    /// a question to go over: its title, then what you said (multiple choice) or what you got (1B)
    private func redoLine(_ x: JSONValue) -> String {
        let title = x["title"]?.string ?? ""
        if let p = x["pick"]?.string { return title + " · you said " + p }
        let of = x["of"]?.number ?? 1
        if of > 1 { return title + " · " + JSONValue.format(x["got"]?.number ?? 0) + " of " + JSONValue.format(of) }
        return title + " · not answered"
    }

    @ViewBuilder
    private func msImage(_ x: P1Question) -> some View {
        if let i = ms[x.id] {
            Image(uiImage: i).resizable().scaledToFit().background(Color.white)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        } else {
            ProgressView().task(id: x.id) {
                let d = await BankLibrary.shared.question(workstreamId, paper: x.row.paper, q: x.row.q, folder: store.folder)
                if let m = d?.markscheme {
                    let to = m.to ?? (page: m.page, y: 1.0)
                    if let img = await BankClip.rememberedPDF("ms|\(m.path)|\(m.page)|\(m.y)|\(to.page)|\(to.y)", root: store.folder, path: m.path,
                                                             from: (page: m.page, y: m.y), to: to, width: 900) { ms[x.id] = img }
                }
            }
        }
    }
}
