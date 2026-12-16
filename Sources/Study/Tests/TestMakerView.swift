import SwiftUI
import NexusCore

/// Make a test from the question bank (the laptop's TestMaker.tsx, Dec 14 2026), in every subject: the papers to take questions
/// from, the units, how many of each kind (Multiple choice, Data-based, Paper 2…; each says how many are free), a note to Claude
/// on what to pick, the test's own instructions and whether the marks line shows. The usual pick is made at once; with a note,
/// Claude picks (a job on the laptop's backend, banktests.rs `testsMake`). The test opens when made, and writing on it lands on
/// each question's own board. "Or new questions written by Claude" is the bank's Practice paper (PracticePaperSheet).
struct TestMakerView: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let workstreamId: String
    /// the papers picked at the start (the bank's paper filter, or one paper)
    var start: [String] = []
    /// the test made: its key (MathsPrepPaperView opens it)
    let made: (String) -> Void

    @State private var pool: Pool?
    @State private var failed: String?
    @State private var papers: Set<String> = []
    @State private var units: Set<String> = []
    @State private var counts: [String: Int] = [:]
    @State private var doneToo = false
    @State private var note = ""
    @State private var instructions = ""
    @State private var showMarks = true
    @State private var title = ""
    @State private var busy = false
    @State private var problem: String?
    @State private var claudeNew = false

    struct Q { var p: Int; var k: String; var t: [String]; var m: Int; var free: Bool }
    struct Pool {
        var kinds: [(kind: String, label: String)]
        var papers: [(path: String, title: String)]
        var questions: [Q]
        var units: [(code: String, title: String)]
        init(_ v: JSONValue) {
            kinds = v["kinds"]?.array?.map { (kind: $0["kind"]?.string ?? "", label: $0["label"]?.string ?? "") } ?? []
            papers = v["papers"]?.array?.map { (path: $0["path"]?.string ?? "", title: $0["title"]?.string ?? "") } ?? []
            questions = v["questions"]?.array?.map { q in
                Q(p: Int(q["p"]?.number ?? 0), k: q["k"]?.string ?? "", t: q["t"]?.array?.compactMap(\.string) ?? [],
                  m: Int(q["m"]?.number ?? 0), free: q["free"]?.bool ?? false)
            } ?? []
            units = v["units"]?.array?.map { (code: $0["code"]?.string ?? "", title: $0["title"]?.string ?? "") } ?? []
        }
    }

    /// A question's unit is in the units picked: the same unit, one inside it, or (Maths) its topic number.
    static func unitOk(_ t: [String], _ picked: Set<String>) -> Bool {
        if picked.isEmpty { return true }
        return t.contains { u in
            picked.contains { p in
                u == p || u.hasPrefix(p + ".") || (p.allSatisfy(\.isNumber) && u.split(separator: ".").first.map(String.init) == p)
            }
        }
    }

    /// A unit's own name, never a stand-in that only repeats its number ("1.12 Unit 1.12", Dec 15).
    static func realTitle(_ code: String, _ t: String) -> String {
        let x = t.trimmingCharacters(in: .whitespaces)
        return x.isEmpty || x == code || x.lowercased() == "unit \(code)".lowercased() ? "" : x
    }

    /// The units the questions ask, by their names, in syllabus order: themes as the units list has them (Chemistry's S before
    /// R), each theme's units by number (1.2 before 1.12).
    static func shownUnits(_ p: Pool) -> [(code: String, title: String)] {
        let used = p.units.filter { u in p.questions.contains { q in unitOk(q.t, [u.code]) } }
        let theme = { (c: String) in String(c.split(separator: ".").first ?? "") }
        let order = used.map { theme($0.code) }.reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
        return used.map { (code: $0.code, title: realTitle($0.code, $0.title)) }.sorted { a, b in
            let ta = order.firstIndex(of: theme(a.code)) ?? 0, tb = order.firstIndex(of: theme(b.code)) ?? 0
            return ta != tb ? ta < tb : a.code.compare(b.code, options: .numeric) == .orderedAscending
        }
    }

    /// (free, all) of each kind for the papers and units picked.
    private func have(_ p: Pool) -> [String: (free: Int, all: Int)] {
        var h: [String: (free: Int, all: Int)] = [:]
        for q in p.questions {
            let path = q.p < p.papers.count ? p.papers[q.p].path : ""
            guard papers.isEmpty || papers.contains(path), Self.unitOk(q.t, units) else { continue }
            var x = h[q.k] ?? (0, 0)
            x.all += 1
            if q.free || doneToo { x.free += 1 }
            h[q.k] = x
        }
        return h
    }

    var body: some View {
        NavigationStack {
            Group {
                if let p = pool {
                    form(p)
                } else if let failed {
                    EmptyNote(title: "Can't make a test here", detail: failed, icon: "exclamationmark.triangle")
                } else {
                    ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .navigationTitle("Make a test")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }.accessibilityIdentifier("tmk-close")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(busy ? "Making…" : "Make the test") { make() }
                        .disabled(busy || total == 0 || !MathsPrepLibrary.shared.canWrite(store))
                        .accessibilityIdentifier("tm-make")
                }
            }
            .sheet(isPresented: $claudeNew) {
                PracticePaperSheet(workstreamId: workstreamId, units: pool?.units ?? [])
            }
        }
        .task { await load() }
    }

    private var total: Int { counts.values.reduce(0, +) }

    private func load() async {
        switch await MathsPrepLibrary.read("testsPool", workstreamId, folder: store.folder) {
        case .success(let v):
            let p = Pool(v)
            papers = Set(start.filter { s in p.papers.contains { $0.path == s } })
            pool = p
            // the first kind with free questions: five of it, or as many as it has
            let h = have(p)
            if let k = p.kinds.first(where: { (h[$0.kind]?.free ?? 0) > 0 }) { counts = [k.kind: min(5, h[k.kind]?.free ?? 0)] }
        case .failure(let e): failed = "\(e)"
        }
    }

    @ViewBuilder
    private func form(_ p: Pool) -> some View {
        let h = have(p)
        Form {
            Section {
                Text("Questions from your papers, the ones you haven't written on first. Writing on the test lands on each question's own board, so nothing is copied.")
                    .font(.nx(.callout)).foregroundStyle(.secondary)
                    .accessibilityIdentifier("tm-lede")
            }
            Section {
                Button { papers = [] } label: { check("Every paper", on: papers.isEmpty) }
                    .accessibilityIdentifier("tm-papers-all")
                ForEach(p.papers, id: \.path) { x in
                    Button {
                        if papers.contains(x.path) { papers.remove(x.path) } else { papers.insert(x.path) }
                    } label: { check(x.title, on: papers.contains(x.path)) }
                    .accessibilityIdentifier("tm-paper")
                }
            } header: { Text(papers.isEmpty ? "Papers: every one (\(p.papers.count))" : "Papers: \(papers.count) picked") }
            if !p.units.isEmpty {
                Section {
                    FlowRow(spacing: 6) {
                        chip("Every unit", on: units.isEmpty, id: "tm-units-all") { units = [] }
                        ForEach(Self.shownUnits(p), id: \.code) { u in
                            chip(u.title.isEmpty ? u.code : "\(u.code) \(u.title)", on: units.contains(u.code), id: "tm-unit-\(u.code)") {
                                if units.contains(u.code) { units.remove(u.code) } else { units.insert(u.code) }
                            }
                        }
                    }
                    .padding(.vertical, 4)
                } header: { Text(units.isEmpty ? "Units: every one" : "Units: \(units.count) picked") }
            }
            Section {
                ForEach(p.kinds, id: \.kind) { k in
                    let free = h[k.kind]?.free ?? 0, all = h[k.kind]?.all ?? 0
                    Stepper(value: Binding(get: { counts[k.kind] ?? 0 }, set: { counts[k.kind] = max(0, min($0, free)) }), in: 0...max(free, 0)) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(counts[k.kind] ?? 0) × \(k.label)").font(.nx(.body, .medium)).monospacedDigit()
                            Text(doneToo ? "\(all) in these papers" : "\(free) free, \(all - free) done or written on")
                                .font(.nx(.caption)).foregroundStyle(.secondary)
                        }
                    }
                    .disabled(free == 0)
                    .accessibilityIdentifier("tm-kind-\(k.kind.isEmpty ? "none" : k.kind)")
                }
                Toggle("Take questions I've done too", isOn: $doneToo).accessibilityIdentifier("tm-done-too")
            } header: { Text("How many of each") } footer: {
                Text(total == 0 ? "Pick how many questions of at least one kind." : MathsPrepLibrary.plural(total, "question"))
                    .accessibilityIdentifier("tm-sum")
            }
            Section {
                TextField("e.g. the hardest data questions on S2, nothing from the 2019 paper", text: $note, axis: .vertical)
                    .lineLimit(2...5)
                    .accessibilityIdentifier("tm-note")
            } header: { Text("A note to Claude on what to pick (optional)") } footer: {
                Text(note.trimmingCharacters(in: .whitespaces).isEmpty ? "Without a note the questions are picked the usual way, at once." : "Claude picks from these papers and units by your note.")
            }
            Section {
                TextField("Instructions at the top of the test", text: $instructions, axis: .vertical)
                    .lineLimit(2...5)
                    .accessibilityIdentifier("tm-instructions")
                Toggle("Show the marks line", isOn: $showMarks).accessibilityIdentifier("tm-show-marks")
                TextField("Name (optional)", text: $title).accessibilityIdentifier("tm-title")
            } header: { Text("On the test") }
            if let problem {
                Section {
                    Label(problem, systemImage: "exclamationmark.triangle").font(.nx(.callout)).foregroundStyle(Theme.late)
                        .accessibilityIdentifier("tm-problem")
                }
            }
            if !p.units.isEmpty {
                Section {
                    Button { claudeNew = true } label: {
                        Label("Or new questions written by Claude", systemImage: "doc.badge.plus")
                    }
                    .accessibilityIdentifier("tm-claude-new")
                }
            }
        }
        .accessibilityIdentifier("tm-list")  // UI checks scroll this list, not the Study page under the sheet
    }

    private func check(_ t: String, on: Bool) -> some View {
        HStack {
            Text(t).font(.nx(.callout)).foregroundStyle(Kit.ink).lineLimit(2)
            Spacer()
            if on { Image(systemName: "checkmark").foregroundStyle(Theme.accent) }
        }
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func chip(_ title: String, on: Bool, id: String, _ tap: @escaping () -> Void) -> some View {
        Button(action: tap) {
            Text(title).font(.nx(.callout, on ? .medium : .regular))
                .foregroundStyle(on ? Theme.accent : Kit.ink)
                .padding(.horizontal, 10).padding(.vertical, 5)
                .background(on ? Kit.accentWash : Kit.hover, in: RoundedRectangle(cornerRadius: Kit.chipRadius, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier(id)
    }

    private func make() {
        let kinds: [(String, JSONValue)] = counts.filter { $0.value > 0 }.sorted { $0.key < $1.key }.map { ($0.key, .number(Double($0.value))) }
        let n = note.trimmingCharacters(in: .whitespacesAndNewlines)
        let args: [(String, JSONValue)] = [
            ("papers", .array(papers.sorted().map { .string($0) })), ("units", .array(units.sorted().map { .string($0) })),
            ("kinds", .object(kinds)), ("doneToo", .bool(doneToo)), ("note", .string(n)),
            ("instructions", .string(instructions)), ("showMarks", .bool(showMarks)), ("title", .string(title)),
        ]
        busy = true
        problem = nil
        let lib = MathsPrepLibrary.shared, file = MathsPrepLibrary.testsFile(store, workstreamId)
        if n.isEmpty {
            lib.change(store, workstreamId, "testsMake", args, file: file) { v in
                busy = false
                if let key = v?["paper"]?.string { dismiss(); made(key) } else { problem = lib.problem }
            }
            return
        }
        // a note: Claude picks, on the laptop's backend (it goes on if the sheet is closed; a toast says when it's made)
        BackendClaude.install()
        let folder = store.folder, id = workstreamId, store = store
        store.toast = .init(message: "Claude is picking the questions by your note. The test opens when it's made.")
        Task { @MainActor in
            let got: Result<JSONValue, Error> = await Task.detached(priority: .userInitiated) {
                do { return .success(try await SharedBackend.shared.job("testsMake", [("id", .string(id))] + args, folder: folder)) } catch { return .failure(error) }
            }.value
            busy = false
            switch got {
            case .success(let v):
                if let w = store.snapshot.workstreams[id] { store.didWrite(touched: [w.folder + "/" + file]) } else { store.didWrite() }
                lib.version += 1
                if let msg = v["note"]?.string { store.toast = .init(message: msg) }
                if let key = v["paper"]?.string { dismiss(); made(key) }
            case .failure(let e):
                problem = "\(e)"
            }
        }
    }
}
