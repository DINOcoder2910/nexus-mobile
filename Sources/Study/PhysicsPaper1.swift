import SwiftUI
import NexusCore

/// Physics › Paper 1 on the iPad and iPhone (Dec 2026, his finals; Physics's own, not shared with other subjects), as the laptop's
/// `desktop/src/screens/study/physics/` has it, on the laptop's own backend (nexus `desktop/backend/src/physics.rs`, through
/// NexusCore's SharedBackend): the units taught with how each goes, a 1A drill marked at once (the units you pick; your weakest are
/// drilled from Mastery and the mistakes due again from Mistakes, one of each for every subject since Dec 22 2026), a 40-question 1A mock on a clock marked when handed in, and 1B practice (the bank's data-based
/// questions, opening on the question's page). The answers and mocks are the laptop's `study/physics-paper1.yaml`.
enum PhysicsPaper {
    struct Unit: Identifiable {
        var code: String, title: String, taught: Bool, mcq: Int, tried: Int, right: Int, acc: Double?
        var id: String { code }
        init(_ v: JSONValue) {
            code = v["code"]?.string ?? ""
            title = v["title"]?.string ?? ""
            taught = v["taught"]?.bool ?? false
            mcq = Int(v["mcq"]?.number ?? 0)
            tried = Int(v["tried"]?.number ?? 0)
            right = Int(v["right"]?.number ?? 0)
            acc = v["acc"]?.number
        }
    }

    struct Sitting: Identifiable {
        var at: String, right: Int, n: Int, secs: Int, limit: Int?
        var id: String { at }
        init(_ v: JSONValue) {
            at = v["at"]?.string ?? ""
            right = Int(v["right"]?.number ?? 0)
            n = Int(v["n"]?.number ?? 0)
            secs = Int(v["secs"]?.number ?? 0)
            limit = v["limit"]?.number.map { Int($0) }
        }
    }

    struct Home {
        var units: [Unit] = []
        var keyed = 0, unkeyed = 0, b1 = 0, tried = 0, right = 0, due = 0, later = 0, todayN = 0, todayRight = 0
        var pace: Int?
        var sittings: [Sitting] = []
        var weak: [String] = []
        init() {}
        init(_ v: JSONValue) {
            units = v["units"]?.array?.map(Unit.init) ?? []
            keyed = Int(v["keyed"]?.number ?? 0)
            unkeyed = Int(v["unkeyed"]?.number ?? 0)
            b1 = Int(v["b1"]?.number ?? 0)
            tried = Int(v["tried"]?.number ?? 0)
            right = Int(v["right"]?.number ?? 0)
            due = Int(v["mistakes"]?["due"]?.number ?? 0)
            later = Int(v["mistakes"]?["later"]?.number ?? 0)
            todayN = Int(v["today"]?["n"]?.number ?? 0)
            todayRight = Int(v["today"]?["right"]?.number ?? 0)
            pace = v["pace"]?.number.map { Int($0) }
            sittings = v["sittings"]?.array?.map(Sitting.init) ?? []
            weak = v["weak"]?.array?.compactMap(\.string) ?? []
        }
    }

    /// A place in a PDF: its page (from 0) and how far down it (0 to 1).
    struct Spot: Equatable { var page: Int, y: Double }
    static func spot(_ v: JSONValue?) -> Spot? {
        guard let v, let p = v["page"]?.number, let y = v["y"]?.number else { return nil }
        return Spot(page: Int(p), y: y)
    }

    struct Item: Identifiable, Equatable {
        var paper: String, q: String, label: String, topic: String, title: String
        var from: Spot?, to: Spot?, ms: Spot?
        var answer: String?
        var lastRight: Bool?
        var id: String { paper + "#" + q }
        init(_ v: JSONValue) {
            paper = v["paper"]?.string ?? ""
            q = v["q"]?.string ?? ""
            label = v["label"]?.string ?? q
            topic = v["topic"]?.string ?? ""
            title = v["title"]?.string ?? ""
            from = PhysicsPaper.spot(v["from"])
            to = PhysicsPaper.spot(v["to"])
            ms = PhysicsPaper.spot(v["ms"])
            answer = v["answer"]?.string
            lastRight = v["last"]?["right"]?.bool
        }
    }

    struct B1Question: Identifiable {
        var paper: String, q: String, label: String, title: String, marks: Int?, mark: String?
        var id: String { paper + "#" + q }
        init(_ v: JSONValue) {
            paper = v["paper"]?.string ?? ""
            q = v["q"]?.string ?? ""
            label = v["label"]?.string ?? q
            title = v["title"]?.string ?? ""
            marks = v["marks"]?.number.map { Int($0) }
            mark = v["mark"]?.string
        }
    }

    struct B1Unit: Identifiable {
        var code: String, title: String, taught: Bool, questions: [B1Question]
        var id: String { code }
        init(_ v: JSONValue) {
            code = v["code"]?.string ?? ""
            title = v["title"]?.string ?? ""
            taught = v["taught"]?.bool ?? false
            questions = v["questions"]?.array?.map(B1Question.init) ?? []
        }
    }

    struct Result {
        // an explicit init: the memberwise one of `var picked: String?, answer: String, …` on one line doesn't compile (ci-lessons, Dec 2)
        struct Row {
            var picked: String?
            var answer: String
            var right: Bool
            init(picked: String?, answer: String, right: Bool) { self.picked = picked; self.answer = answer; self.right = right }
        }
        var right: Int, n: Int, rows: [Row], units: [(code: String, right: Int, n: Int)]
    }

    /// An unfinished mock, kept while the app runs (leaving the screen and coming back picks it up).
    struct Mock {
        var items: [Item], picks: [String?], flags: [Bool], secs: [Int], start: Date, limit: Int
    }
    @MainActor static var mocks: [String: Mock] = [:]

    static let letters = ["A", "B", "C", "D"]

    static func call(_ cmd: String, _ args: [(String, JSONValue)], folder: URL) async throws -> JSONValue {
        try await Task.detached(priority: .userInitiated) { try SharedBackend.shared.call(cmd, args, folder: folder) }.value
    }

    static func mins(_ s: Int) -> String {
        let m = (s % 3600 + 30) / 60
        if s >= 3600 { return "\(s / 3600) h" + (m > 0 ? " \(m) min" : "") }
        return s >= 60 ? "\((s + 30) / 60) min" : "\(s) s"
    }
    static func pct(_ r: Int, _ n: Int) -> Int { n > 0 ? Int((Double(r) / Double(n) * 100).rounded()) : 0 }
    static func clock(_ s: Int) -> String { let a = abs(s); return "\(a / 60):" + String(format: "%02d", a % 60) }
}

// MARK: - Paper 1's page

struct PhysicsPaper1View: View {
    @Environment(NexusStore.self) private var store
    let workstreamId: String
    @State private var home: PhysicsPaper.Home?
    @State private var problem: String?
    @State private var picked: Set<String> = []
    @AppStorage("nexus.physics.mockMinutes") private var minutes = 60

    var body: some View {
        List {
            if let problem { ProblemNote(what: problem, action: { Task { await load() } }).bareRow() }
            if let h = home { content(h) } else if problem == nil { LoadingNote(what: "Counting the questions") }
        }
        .studyTool("Paper 1", id: workstreamId, here: "physics")
        .accessibilityIdentifier("physics-home")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                NavigationLink {
                    PhysicsRunView(workstreamId: workstreamId, mode: "drill", units: Array(picked).sorted(), minutes: 0)
                } label: {
                    Text(picked.isEmpty ? "Pick units to drill" : "Drill \(picked.count) \(picked.count == 1 ? "unit" : "units")")
                }
                .disabled(picked.isEmpty)
                .accessibilityIdentifier("physics-drill")
            }
        }
        .task { await load() }
        .onAppear { Task { await load() } }
    }

    private func load() async {
        do {
            let v = try await PhysicsPaper.call("physicsHome", [("id", .string(workstreamId))], folder: store.folder)
            home = PhysicsPaper.Home(v)
            problem = nil
        } catch {
            problem = "\(error)"
        }
    }

    @ViewBuilder
    private func content(_ h: PhysicsPaper.Home) -> some View {
        let ready = h.units.filter { $0.taught && $0.mcq > 0 }.count
        Section {
            Text("1A is 40 multiple-choice questions and 1B data-based questions on experimental work, in one 2-hour sitting with the data booklet. \(h.keyed) multiple-choice questions here are marked as you answer, over \(ready) taught units.")
                .font(.nx(.callout)).foregroundStyle(Kit.muted)
                .accessibilityIdentifier("physics-lede")
        }
        Section {
            VStack(alignment: .leading, spacing: 10) {
                Label("1A mock", systemImage: "timer").font(.nx(.headline))
                Text("40 questions spread over every unit you've been taught, in the syllabus' order. Marked when you hand in.")
                    .font(.nx(.subheadline)).foregroundStyle(Kit.muted)
                Picker("Time allowed", selection: $minutes) {
                    Text("1 hour").tag(60)
                    Text("80 minutes").tag(80)
                    Text("No clock").tag(0)
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("physics-time")
                if let last = h.sittings.first {
                    Text("Last: \(last.right) of \(last.n) (\(PhysicsPaper.pct(last.right, last.n))%) in \(PhysicsPaper.mins(last.secs)), \(String(last.at.prefix(10)))")
                        .font(.nx(.caption)).foregroundStyle(Kit.faint)
                }
            }
            .padding(.vertical, 4)
            NavigationLink {
                PhysicsRunView(workstreamId: workstreamId, mode: "mock", units: [], minutes: minutes)
            } label: {
                Label("Start the mock", systemImage: "play.fill")
            }
            .disabled(ready == 0)
            .accessibilityIdentifier("physics-mock")
            NavigationLink {
                Physics1BView(workstreamId: workstreamId)
            } label: {
                Label {
                    HStack {
                        Text("1B practice")
                        Spacer()
                        Text("\(h.b1) data-based").foregroundStyle(.secondary)
                    }
                } icon: { Image(systemName: "chart.xyaxis.line") }
            }
            .disabled(h.b1 == 0)
            .accessibilityIdentifier("physics-1b")
        }
        if h.due + h.later > 0 || !h.weak.isEmpty { elsewhere(h) }
        Section {
            ForEach(h.units) { u in unitRow(u) }
        } header: {
            SectionTitle(title: "1A by unit")
        } footer: {
            VStack(alignment: .leading, spacing: 4) {
                Text(h.todayN > 0 ? "\(h.todayN) answered today, \(h.todayRight) right." : "Tap units to pick them, then Drill.")
                if let p = h.pace { Text("\(p) s a question so far (the paper gives you about 90).") }
                if h.unkeyed > 0 { Text("\(h.unkeyed) more multiple-choice questions have no answer key yet: they're in the question bank.") }
            }
        }
        if !h.sittings.isEmpty {
            Section {
                ForEach(h.sittings) { s in
                    HStack {
                        Text("\(s.right)/\(s.n)").font(.nx(.headline)).monospacedDigit()
                        Text("\(PhysicsPaper.pct(s.right, s.n))%")
                        Spacer()
                        Text(PhysicsPaper.mins(s.secs) + (s.limit.map { " of " + PhysicsPaper.mins($0) } ?? "")).foregroundStyle(.secondary)
                        Text(s.at.replacingOccurrences(of: "T", with: " ")).font(.nx(.caption)).foregroundStyle(Kit.faint)
                    }
                    .accessibilityIdentifier("physics-sitting")
                }
            } header: {
                SectionTitle(title: "Your mocks")
            }
        }
    }

    /// where Paper 1's own lists stand now: the subject's Mistakes and Mastery
    private func elsewhere(_ h: PhysicsPaper.Home) -> some View {
        Section {
            if h.due + h.later > 0 {
                NavigationLink { MistakesView(workstreamId: workstreamId) } label: {
                    placeRow("Mistakes", Self.waiting(h), "arrow.uturn.backward.circle")
                }
                .accessibilityIdentifier("physics-to-mistakes")
            }
            if !h.weak.isEmpty {
                NavigationLink { MasteryView(workstreamId: workstreamId) } label: {
                    placeRow("Mastery", "drill your weakest units: \(h.weak.joined(separator: ", "))", "square.grid.3x3.topleft.filled")
                }
                .accessibilityIdentifier("physics-to-mastery")
            }
        }
    }

    /// "2 due again, 1 later"
    private static func waiting(_ h: PhysicsPaper.Home) -> String {
        var bits: [String] = []
        if h.due > 0 { bits.append("\(h.due) due again") }
        if h.later > 0 { bits.append("\(h.later) later") }
        return bits.joined(separator: ", ")
    }

    private func placeRow(_ title: String, _ sub: String, _ icon: String) -> some View {
        Label {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(sub).font(.nx(.caption)).foregroundStyle(.secondary)
            }
        } icon: { Image(systemName: icon) }
    }

    private func unitRow(_ u: PhysicsPaper.Unit) -> some View {
        let on = picked.contains(u.code)
        let acc = u.acc.map { Int(($0 * 100).rounded()) }
        return Button {
            if on { picked.remove(u.code) } else { picked.insert(u.code) }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: on ? "checkmark.circle.fill" : "circle").foregroundStyle(on ? Theme.accent : Kit.faint)
                Text(u.code).font(.nx(.subheadline, .semibold)).frame(width: 34, alignment: .leading)
                VStack(alignment: .leading, spacing: 1) {
                    Text(u.title).lineLimit(1)
                    if !u.taught { Text("not taught yet").font(.nx(.caption)).foregroundStyle(Kit.faint) }
                }
                Spacer()
                if let acc {
                    Text("\(acc)%").font(.nx(.subheadline, .semibold)).monospacedDigit()
                        .foregroundStyle(acc >= 75 ? Theme.accent : acc >= 50 ? Theme.soon : Theme.late)
                }
                Text(u.mcq > 0 ? "\(u.tried) of \(u.mcq)" : "–").font(.nx(.caption)).monospacedDigit().foregroundStyle(.secondary)
            }
            .opacity(u.taught ? 1 : 0.6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(u.mcq == 0)
        .accessibilityIdentifier("physics-unit-\(u.code)")
    }
}

// MARK: - the question as a picture

struct PhysicsQuestionPicture: View {
    @Environment(NexusStore.self) private var store
    let paper: String
    let from: PhysicsPaper.Spot?
    let to: PhysicsPaper.Spot?
    @State private var image: UIImage?

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image).resizable().scaledToFit()
            } else {
                Rectangle().fill(Color.white).frame(height: 220).overlay(ProgressView())
            }
        }
        .frame(maxWidth: 820)
        .background(Color.white, in: RoundedRectangle(cornerRadius: Kit.surfaceRadius, style: .continuous))
        .clipShape(RoundedRectangle(cornerRadius: Kit.surfaceRadius, style: .continuous))
        .task(id: key) { await draw() }
    }

    private var key: String { "\(paper)|\(from?.page ?? -1)|\(from?.y ?? 0)|\(to?.page ?? -1)|\(to?.y ?? 0)" }

    private func draw() async {
        guard let f = from else { image = nil; return }
        let t = to ?? PhysicsPaper.Spot(page: f.page, y: 1)
        let root = store.folder, path = paper
        image = nil
        let got = await Task.detached(priority: .userInitiated) {
            BankClip.pdf(root: root, path: path, from: (f.page, f.y), to: (t.page, t.y), width: 820)
        }.value
        if !Task.isCancelled { image = got }
    }
}

/// A to D: picked, or after marking the right one green and a wrong pick red.
struct PhysicsOptions: View {
    let picked: String?
    let answer: String?
    let pick: (String) -> Void

    var body: some View {
        HStack(spacing: 10) {
            ForEach(PhysicsPaper.letters, id: \.self) { l in
                let right = answer != nil && l == answer
                let wrong = answer != nil && l == picked && l != answer
                let on = answer == nil && l == picked
                Button { pick(l) } label: {
                    Text(l).font(.nx(.title2, .bold)).frame(maxWidth: .infinity, minHeight: 54)
                        .foregroundStyle(right || on ? Theme.accent : wrong ? Theme.late : Kit.ink)
                        .background(right || on ? Kit.accentWash : wrong ? Kit.lateWash : Kit.hover,
                                    in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous)
                            .stroke(right || on ? Theme.accent : wrong ? Theme.late : Color.clear, lineWidth: 2))
                }
                .buttonStyle(.plain)
                .disabled(answer != nil)
                .accessibilityIdentifier("physics-opt-\(l)")
            }
        }
        .frame(maxWidth: 820)
    }
}

// MARK: - a run: a drill or a mock

struct PhysicsRunView: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let workstreamId: String
    /// "drill", "weak", "mistakes" or "mock"
    let mode: String
    let units: [String]
    let minutes: Int
    /// the page it was opened from, which its Back button names
    var from = "Paper 1"

    @State private var items: [PhysicsPaper.Item] = []
    @State private var loaded = false
    @State private var idx = 0
    // a drill
    @State private var picked: String?
    @State private var answer: String?
    @State private var right = 0
    @State private var missed: [PhysicsPaper.Item] = []
    @State private var shownAt = Date()
    // a mock
    @State private var mock: PhysicsPaper.Mock?
    @State private var result: PhysicsPaper.Result?
    @State private var reviewAt: Int?
    @State private var handing = false
    // beside the question
    @State private var showMs = false
    @State private var showBook = false
    @State private var problem: String?

    private var isMock: Bool { mode == "mock" }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if let problem { Text(problem).foregroundStyle(Theme.late) }
                if isMock { mockBody } else { drillBody }
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { showBook = true } label: { Label("Data booklet", systemImage: "book.pages") }
                    .accessibilityIdentifier("physics-booklet")
            }
        }
        .sheet(isPresented: $showBook) {
            BookletPane(subject: workstreamId, close: { showBook = false })
        }
        .sheet(isPresented: $showMs) {
            if let it = shownItem, let ms = it.ms {
                NavigationStack {
                    ScrollView {
                        PhysicsQuestionPicture(paper: it.paper, from: ms, to: PhysicsPaper.Spot(page: ms.page, y: 1)).padding()
                    }
                    .navigationTitle("The book's answer")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { showMs = false } } }
                }
                .accessibilityIdentifier("physics-ms-pane")
            }
        }
        .task { await start() }
    }

    private var title: String {
        switch mode {
        case "mock": return "1A mock"
        case "mistakes": return "Mistakes"
        case "weak": return "Weakest units"
        default: return "Drill " + units.joined(separator: ", ")
        }
    }

    private var shownItem: PhysicsPaper.Item? {
        if isMock, let m = mock {
            if let r = reviewAt { return m.items[safe: wrongIndexes[safe: r] ?? -1] }
            return m.items[safe: idx]
        }
        return items[safe: idx]
    }

    private func start() async {
        if loaded { return }
        loaded = true
        if isMock, let kept = PhysicsPaper.mocks[workstreamId] { mock = kept; return }
        do {
            var args: [(String, JSONValue)] = [("id", .string(workstreamId)), ("mode", .string(mode)), ("seed", .number((Date().timeIntervalSince1970 * 1000).rounded()))]
            args.append(("n", .number(mode == "mistakes" ? 30 : 10)))
            args.append(("units", .array(units.map { JSONValue.string($0) })))
            let v = try await PhysicsPaper.call("physicsSet", args, folder: store.folder)
            let got = v["items"]?.array?.map(PhysicsPaper.Item.init) ?? []
            if isMock {
                let n = got.count
                let m = PhysicsPaper.Mock(items: got, picks: Array(repeating: nil, count: n), flags: Array(repeating: false, count: n),
                                          secs: Array(repeating: 0, count: n), start: Date(), limit: minutes * 60)
                mock = m
                PhysicsPaper.mocks[workstreamId] = m
            } else {
                items = got
            }
            shownAt = Date()
        } catch {
            problem = "\(error)"
        }
    }

    // MARK: drill

    @ViewBuilder
    private var drillBody: some View {
        let done = min(idx + (answer == nil ? 0 : 1), items.count)
        Text("\(done) of \(items.count) · \(right) right").font(.nx(.subheadline)).foregroundStyle(Kit.muted)
            .accessibilityIdentifier("physics-drill-n")
        ProgressView(value: items.isEmpty ? 0 : Double(done), total: Double(max(1, items.count))).tint(Theme.accent)
        if loaded && items.isEmpty && problem == nil {
            Text(mode == "mistakes" ? "No mistakes due again now." : "No questions with answers in these units yet.")
                .foregroundStyle(Kit.muted)
        } else if idx >= items.count && !items.isEmpty {
            drillEnd
        } else if let it = items[safe: idx] {
            Text("\(it.label) · \(it.title) · \(it.topic)" + (it.lastRight.map { $0 ? " · right last time" : " · wrong last time" } ?? ""))
                .font(.nx(.caption)).foregroundStyle(Kit.faint)
            PhysicsQuestionPicture(paper: it.paper, from: it.from, to: it.to)
                .accessibilityIdentifier("physics-question")
            PhysicsOptions(picked: picked, answer: answer) { l in Task { await answerDrill(it, l) } }
            if let a = answer {
                // the words above the buttons, so a phone's width fits both (CI's phone shot, Dec 2)
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(picked == a ? "Right." : "Not quite: it's \(a).").font(.nx(.headline))
                            .foregroundStyle(picked == a ? Theme.accent : Theme.late)
                            .accessibilityIdentifier("physics-result")
                        if picked != a { Text("It comes back in two days.").font(.nx(.subheadline)).foregroundStyle(Kit.muted) }
                    }
                    if picked != a { WhyPick(workstreamId: workstreamId, paper: it.paper, q: it.q, why: nil).id(it.id) }
                    HStack(spacing: 10) {
                        if it.ms != nil {
                            Button { showMs = true } label: { Label("Book's answer", systemImage: "doc.text").fixedSize() }
                                .buttonStyle(.kit).accessibilityIdentifier("physics-ms")
                        }
                        Spacer()
                        Button(idx + 1 >= items.count ? "See the score" : "Next") { next() }
                            .buttonStyle(.kitPrimary).accessibilityIdentifier("physics-next")
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
                .kitSurface(picked == a ? Kit.accentWash : Kit.lateWash)
                .frame(maxWidth: 820)
            }
        }
    }

    @ViewBuilder
    private var drillEnd: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("\(right) of \(items.count) right").font(.nx(.title2, .bold)).accessibilityIdentifier("physics-drill-end")
            Text(missed.isEmpty ? "None missed." : "The \(missed.count) you missed come back in two days.").foregroundStyle(Kit.muted)
            ForEach(missed) { m in Text("\(m.label) · \(m.title) · \(m.topic)").font(.nx(.subheadline)) }
            // (side by side they broke their words on the iPhone)
            let pair = Device.isPhone ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout())
            pair {
                if !missed.isEmpty {
                    Button("Try the missed ones now (\(missed.count))") { restart(missed) }.buttonStyle(.kitPrimary)
                        .accessibilityIdentifier("physics-drill-missed")
                }
                Button("Back to \(from)") { dismiss() }.buttonStyle(.kit)
            }
        }
        .padding(16)
        .kitSurface()
    }

    private func restart(_ list: [PhysicsPaper.Item]) {
        items = list; idx = 0; picked = nil; answer = nil; right = 0; missed = []; shownAt = Date()
    }

    private func next() {
        idx += 1; picked = nil; answer = nil; shownAt = Date()
    }

    private func answerDrill(_ it: PhysicsPaper.Item, _ l: String) async {
        guard answer == nil else { return }
        picked = l
        let secs = Int(Date().timeIntervalSince(shownAt).rounded())
        do {
            let v = try await PhysicsPaper.call("physicsAnswer", [("id", .string(workstreamId)), ("paper", .string(it.paper)), ("q", .string(it.q)),
                                                                  ("picked", .string(l)), ("secs", .number(Double(secs)))], folder: store.folder)
            let a = v["answer"]?.string ?? ""
            answer = a
            if v["right"]?.bool == true { right += 1 } else { missed.append(it) }
        } catch {
            picked = nil
            problem = "\(error)"
        }
    }

    // MARK: mock

    private var wrongIndexes: [Int] { result?.rows.indices.filter { !(result?.rows[$0].right ?? true) } ?? [] }

    @ViewBuilder
    private var mockBody: some View {
        if let m = mock {
            if let r = result { mockResult(m, r) } else { mockRun(m) }
        }
    }

    @ViewBuilder
    private func mockRun(_ m: PhysicsPaper.Mock) -> some View {
        let answered = m.picks.compactMap { $0 }.count
        HStack {
            Text("\(answered) of \(m.items.count) answered").font(.nx(.subheadline)).foregroundStyle(Kit.muted)
                .accessibilityIdentifier("physics-mock-n")
            Spacer()
            TimelineView(.periodic(from: .now, by: 1)) { ctx in
                let used = Int(ctx.date.timeIntervalSince(m.start))
                let left = m.limit > 0 ? m.limit - used : nil
                Label(left.map { $0 >= 0 ? "\(PhysicsPaper.clock($0)) left" : "\(PhysicsPaper.clock($0)) over" } ?? PhysicsPaper.clock(used), systemImage: "clock")
                    .font(.nx(.subheadline, .semibold)).monospacedDigit()
                    .foregroundStyle(left.map { $0 < 0 ? Theme.late : $0 < 300 ? Theme.soon : Kit.ink } ?? Kit.ink)
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .kitSurface(Kit.hover, radius: 16)
                    .accessibilityIdentifier("physics-clock")
            }
            Button(handing ? "Marking…" : "Hand in") { Task { await handIn() } }.buttonStyle(.kitPrimary).disabled(handing)
                .accessibilityIdentifier("physics-handin")
        }
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 34), spacing: 5)], spacing: 5) {
            ForEach(m.items.indices, id: \.self) { i in
                Button { goTo(i) } label: {
                    Text("\(i + 1)").font(.nx(.caption, .semibold)).monospacedDigit().frame(width: 32, height: 28)
                        .foregroundStyle(m.picks[i] != nil ? Theme.accent : Kit.muted)
                        .background(m.picks[i] != nil ? Kit.accentWash : Kit.hover, in: RoundedRectangle(cornerRadius: 7))
                        .overlay(RoundedRectangle(cornerRadius: 7).stroke(i == idx ? Kit.ink : (m.flags[i] ? Theme.soon : Color.clear), lineWidth: 2))
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("physics-cell-\(i + 1)")
            }
        }
        .frame(maxWidth: 820)
        if let it = m.items[safe: idx] {
            Text("Question \(idx + 1) of \(m.items.count)").font(.nx(.caption)).foregroundStyle(Kit.faint)
            PhysicsQuestionPicture(paper: it.paper, from: it.from, to: it.to).accessibilityIdentifier("physics-question")
            PhysicsOptions(picked: m.picks[idx], answer: nil) { l in pickMock(l) }
            HStack {
                Button { goTo(idx - 1) } label: { Label("Previous", systemImage: "chevron.left") }.buttonStyle(.kit).disabled(idx == 0)
                Button { flag() } label: { Label(m.flags[idx] ? "Flagged" : "Flag", systemImage: m.flags[idx] ? "flag.fill" : "flag") }
                    .buttonStyle(.kit).accessibilityIdentifier("physics-flag")
                Spacer()
                if idx + 1 < m.items.count {
                    Button("Next") { goTo(idx + 1) }.buttonStyle(.kitPrimary).accessibilityIdentifier("physics-mock-next")
                } else {
                    Button("Hand in") { Task { await handIn() } }.buttonStyle(.kitPrimary)
                }
            }
            .frame(maxWidth: 820)
        }
    }

    @ViewBuilder
    private func resultButtons(_ wrong: [Int]) -> some View {
        if !wrong.isEmpty {
            Button("Go through the wrong ones") { reviewAt = 0 }.buttonStyle(.kitPrimary).accessibilityIdentifier("physics-review-start")
        }
        Button("Back to \(from)") { dismiss() }.buttonStyle(.kit)
    }

    @ViewBuilder
    private func mockResult(_ m: PhysicsPaper.Mock, _ r: PhysicsPaper.Result) -> some View {
        let wrong = wrongIndexes
        Text("\(r.right) of \(r.n) · \(PhysicsPaper.pct(r.right, r.n))%").font(.nx(.title, .bold)).accessibilityIdentifier("physics-score")
        if let at = reviewAt, let i = wrong[safe: at], let it = m.items[safe: i], let row = r.rows[safe: i] {
            Text("Wrong \(at + 1) of \(wrong.count) · question \(i + 1) · \(it.label) · \(it.topic)").font(.nx(.caption)).foregroundStyle(Kit.faint)
            PhysicsQuestionPicture(paper: it.paper, from: it.from, to: it.to)
            PhysicsOptions(picked: row.picked, answer: row.answer) { _ in }
            VStack(alignment: .leading, spacing: 10) {
                Text(row.picked.map { "You picked \($0); it's \(row.answer)." } ?? "Left blank; it's \(row.answer).")
                    .font(.nx(.headline)).foregroundStyle(Theme.late).accessibilityIdentifier("physics-review")
                WhyPick(workstreamId: workstreamId, paper: it.paper, q: it.q, why: nil).id(it.id)
                HStack(spacing: 10) {
                    if it.ms != nil { Button { showMs = true } label: { Label("Book's answer", systemImage: "doc.text").fixedSize() }.buttonStyle(.kit) }
                    Spacer()
                    if at + 1 < wrong.count {
                        Button("Next wrong one") { reviewAt = at + 1 }.buttonStyle(.kitPrimary).accessibilityIdentifier("physics-review-next")
                    } else {
                        Button("Back to the score") { reviewAt = nil }.buttonStyle(.kitPrimary)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .kitSurface(Kit.lateWash)
            .frame(maxWidth: 820)
        } else {
            VStack(alignment: .leading, spacing: 8) {
                Text("By unit").font(.nx(.headline))
                ForEach(r.units, id: \.code) { u in
                    HStack {
                        Text(u.code).font(.nx(.subheadline, .semibold)).frame(width: 40, alignment: .leading)
                        ProgressView(value: Double(u.right), total: Double(max(1, u.n)))
                            .tint(PhysicsPaper.pct(u.right, u.n) >= 75 ? Theme.accent : PhysicsPaper.pct(u.right, u.n) >= 50 ? Theme.soon : Theme.late)
                        Text("\(u.right)/\(u.n)").monospacedDigit().frame(width: 44, alignment: .trailing)
                    }
                }
            }
            .padding(16)
            .kitSurface()
            .frame(maxWidth: 820)
            VStack(alignment: .leading, spacing: 10) {
                Text(wrong.isEmpty ? "None wrong" : "\(wrong.count) wrong").font(.nx(.headline))
                Text(wrong.isEmpty ? "Every answer right." : "Each comes back to redo in two days (they wait in Mistakes).").foregroundStyle(Kit.muted)
                // (one under the other where the two don't fit side by side)
                ViewThatFits(in: .horizontal) {
                    HStack { resultButtons(wrong) }.fixedSize()
                    VStack(alignment: .leading, spacing: 8) { resultButtons(wrong) }
                }
            }
            .padding(16)
            .kitSurface()
            .frame(maxWidth: 820)
        }
    }

    private func leave() {
        guard var m = mock, m.items.indices.contains(idx) else { return }
        m.secs[idx] += Int(Date().timeIntervalSince(shownAt).rounded())
        shownAt = Date()
        mock = m
        PhysicsPaper.mocks[workstreamId] = m
    }

    private func goTo(_ i: Int) {
        guard let m = mock, m.items.indices.contains(i), i != idx else { return }
        leave()
        idx = i
    }

    private func pickMock(_ l: String) {
        guard var m = mock, m.items.indices.contains(idx) else { return }
        m.picks[idx] = m.picks[idx] == l ? nil : l
        mock = m
        PhysicsPaper.mocks[workstreamId] = m
    }

    private func flag() {
        guard var m = mock, m.items.indices.contains(idx) else { return }
        m.flags[idx].toggle()
        mock = m
        PhysicsPaper.mocks[workstreamId] = m
    }

    private func handIn() async {
        guard !handing else { return }
        leave()
        guard let m = mock else { return }
        handing = true
        let answers: [JSONValue] = m.items.indices.map { i in
            JSONValue.object([("paper", .string(m.items[i].paper)), ("q", .string(m.items[i].q)),
                              ("picked", m.picks[i].map { JSONValue.string($0) } ?? .null), ("secs", .number(Double(m.secs[i])))])
        }
        let secs = Int(Date().timeIntervalSince(m.start).rounded())
        do {
            let v = try await PhysicsPaper.call("physicsSitting", [("id", .string(workstreamId)), ("kind", .string("1A")), ("secs", .number(Double(secs))),
                                                                   ("limit", m.limit > 0 ? .number(Double(m.limit)) : .null), ("answers", .array(answers))], folder: store.folder)
            let rows = v["items"]?.array?.map { PhysicsPaper.Result.Row(picked: $0["picked"]?.string, answer: $0["answer"]?.string ?? "", right: $0["right"]?.bool ?? false) } ?? []
            var units: [(code: String, right: Int, n: Int)] = []
            if case .object(let pairs)? = v["units"] {
                for (k, x) in pairs { units.append((k, Int(x.array?.first?.number ?? 0), Int(x.array?.last?.number ?? 0))) }
            }
            result = PhysicsPaper.Result(right: Int(v["right"]?.number ?? 0), n: Int(v["n"]?.number ?? 0), rows: rows, units: units)
            PhysicsPaper.mocks[workstreamId] = nil
        } catch {
            problem = "\(error)"
        }
        handing = false
    }
}

// MARK: - 1B

struct Physics1BView: View {
    @Environment(NexusStore.self) private var store
    let workstreamId: String
    @State private var units: [PhysicsPaper.B1Unit] = []
    @State private var problem: String?

    var body: some View {
        List {
            if let problem { Text(problem).foregroundStyle(Theme.late) }
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    Text("What 1B asks of you").font(.nx(.headline))
                    Text("• Uncertainties: absolute, fractional and percentage; absolute ones add for a sum or difference, fractional ones for a product or quotient (times n for a power).")
                    Text("• Graphs: a straight line by linearising (plot y against x², 1/x or ln x), its gradient and intercept with units.")
                    Text("• Error bars and the steepest and shallowest lines through them for the gradient's uncertainty.")
                    Text("• Significant figures that match the data, and a suggestion to improve the experiment that fits it.")
                }
                .font(.nx(.subheadline)).foregroundStyle(Kit.muted)
            }
            ForEach(units) { u in
                Section {
                    ForEach(u.questions) { q in
                        NavigationLink {
                            BankQuestionView(workstreamId: workstreamId, paper: q.paper, q: q.q)
                        } label: {
                            HStack {
                                Text(q.label).font(.nx(.subheadline, .semibold))
                                Text(q.title).foregroundStyle(.secondary).lineLimit(1)
                                Spacer()
                                if let mk = q.marks { Text("\(mk) \(mk == 1 ? "mark" : "marks")").font(.nx(.caption)).foregroundStyle(Kit.faint) }
                                if q.mark == "done" { Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.accent) }
                            }
                        }
                        .accessibilityIdentifier("physics-1b-q")
                    }
                } header: {
                    SectionTitle(title: "\(u.code) \(u.title)" + (u.taught ? "" : " · not taught yet"))
                }
            }
        }
        .navigationTitle("1B practice")
        .accessibilityIdentifier("physics-1b-page")
        .task {
            do {
                let v = try await PhysicsPaper.call("physics1b", [("id", .string(workstreamId))], folder: store.folder)
                units = v["units"]?.array?.map(PhysicsPaper.B1Unit.init) ?? []
            } catch {
                problem = "\(error)"
            }
        }
    }
}

fileprivate extension Array {
    /// The element at i, or nil when i is outside the array.
    subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil }
}
