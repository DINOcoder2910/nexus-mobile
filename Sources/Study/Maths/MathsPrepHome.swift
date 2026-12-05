import SwiftUI
import NexusCore

/// A maths subject's Practice papers, as the laptop's Study › Practice papers (Maths.tsx) has it: make a paper from the question bank
/// (its length, calculator or not, the topics or one unit), the papers in progress and marked, the questions to redo, how each topic
/// goes, and the no-calculator drill. Everything comes from the laptop's backend (`mathsPrepHome`, MathsPrepLibrary).
struct MathsPrepHome: View {
    @Environment(NexusStore.self) private var store
    let workstreamId: String

    @State private var home: MathsPrepHomeData?
    @State private var failed: String?
    @State private var length = "full"
    @State private var calc = "N"
    @State private var topics: [String] = []
    @State private var openPaper: String?
    @State private var openRedo: String?
    @State private var drill = false
    @State private var makeProblem: String?

    private var lib: MathsPrepLibrary { MathsPrepLibrary.shared }

    static let lengths: [(key: String, name: String, sub: String)] = [
        ("full", "Full paper", "110 marks · 2 h"), ("a", "Section A", "short · 1 h"), ("b", "Section B", "long · 1 h"),
        ("half", "Half paper", "55 marks · 1 h"), ("short", "Quick set", "25 marks · 30 min"),
    ]
    static let calcs: [(key: String, name: String)] = [("N", "No calculator"), ("C", "Calculator"), ("", "Either")]

    var body: some View {
        Group {
            if let h = home {
                list(h)
            } else if let failed {
                EmptyNote(title: "Practice papers can't open", detail: failed, icon: "exclamationmark.triangle")
            } else {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .navigationTitle("Practice papers")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { drill = true } label: { Label("No-calculator drill", systemImage: "gauge.with.dots.needle.67percent") }
                    .accessibilityIdentifier("mp-drill")
            }
        }
        .task(id: lib.version) { await load() }
        .navigationDestination(item: $openPaper) { key in MathsPrepPaperView(workstreamId: workstreamId, paper: key) }
        .navigationDestination(item: $openRedo) { id in MathsPrepRedoView(workstreamId: workstreamId, redoId: id) }
        .navigationDestination(isPresented: $drill) { MathsDrillView(workstreamId: workstreamId) }
    }

    private func load() async {
        switch await MathsPrepLibrary.read("mathsPrepHome", workstreamId, folder: store.folder) {
        case .success(let v): home = MathsPrepHomeData(v); failed = nil
        case .failure(let e): failed = "\(e)"
        }
    }

    @ViewBuilder
    private func list(_ h: MathsPrepHomeData) -> some View {
        let going = h.papers.filter { !$0.done }
        let done = h.papers.filter(\.done)
        List {
            Section {
                Text("Papers made from your question bank: short questions, then long ones, against the clock. The markscheme waits until you finish, then you mark each question. Questions you lose marks on come back to redo.")
                    .font(.nx(.callout)).foregroundStyle(.secondary)
                    .accessibilityIdentifier("mp-lede")
            }
            make(h)
            if !going.isEmpty {
                Section {
                    ForEach(going) { p in paperRow(p, today: h.today) }
                } header: { SectionTitle(title: "In progress", count: going.count) }
            }
            if !done.isEmpty {
                Section {
                    ForEach(done) { p in paperRow(p, today: h.today) }
                } header: { SectionTitle(title: "Marked", count: done.count) }
            }
            redo(h)
            byTopic(h)
            Section {
                Button { drill = true } label: {
                    Label {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("No-calculator drill").font(.nx(.body, .medium))
                            Text("Three-minute rounds of exact values, logs, surds, derivatives and more: four answers each.")
                                .font(.nx(.caption)).foregroundStyle(.secondary)
                        }
                    } icon: { Image(systemName: "gauge.with.dots.needle.67percent") }
                }
                .accessibilityIdentifier("mp-drill-row")
            }
        }
        .listStyle(.insetGrouped)
        .refreshable { await load() }
    }

    // MARK: make a paper

    @ViewBuilder
    private func make(_ h: MathsPrepHomeData) -> some View {
        Section {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 132), spacing: 8)], spacing: 8) {
                ForEach(Self.lengths, id: \.key) { l in
                    let on = length == l.key
                    Button { length = l.key } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(l.name).font(.nx(.callout, .semibold)).foregroundStyle(on ? Theme.accent : Kit.ink)
                            Text(l.sub).font(.nx(.caption)).foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 12).padding(.vertical, 9)
                        .background(on ? Kit.page : Kit.hover, in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous).stroke(on ? Theme.accent : .clear, lineWidth: 1.5))
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(on ? .isSelected : [])
                    .accessibilityIdentifier("mp-len-" + l.key)
                }
            }
            .padding(.vertical, 4)
            Picker("Calculator", selection: $calc) {
                ForEach(Self.calcs, id: \.key) { c in Text(c.name).tag(c.key) }
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("mp-calc")
            VStack(alignment: .leading, spacing: 8) {
                Text("Topics").font(.nx(.caption, .medium)).foregroundStyle(.secondary)
                FlowRow(spacing: 6) {
                    chip("All five", on: topics.isEmpty, id: "mp-top-all") { topics = [] }
                    ForEach(h.topics, id: \.n) { t in
                        let k = String(t.n)
                        chip("\(t.n) \(t.name)", on: topics.contains(k), id: "mp-top-\(k)") { toggle(k) }
                    }
                    Menu {
                        ForEach(h.units, id: \.code) { u in
                            Button("\(u.code) \(u.title)") { topics = [u.code] }
                        }
                    } label: {
                        // its own text and chevron (a Label in a menu shows only its icon), at its own size inside the flow
                        HStack(spacing: 4) {
                            Text("Or one unit…")
                            Image(systemName: "chevron.up.chevron.down").font(.caption)
                        }
                        .font(.nx(.callout)).foregroundStyle(Kit.ink)
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .background(Kit.hover, in: RoundedRectangle(cornerRadius: Kit.chipRadius, style: .continuous))
                    }
                    .menuStyle(.button)
                    .buttonStyle(.plain)
                    .fixedSize()
                    .accessibilityIdentifier("mp-unit")
                    ForEach(topics.filter { $0.contains(".") }, id: \.self) { u in
                        chip("\(u) \(h.unitTitle(u))  ✕", on: true, id: "mp-unit-on") { toggle(u) }
                    }
                }
            }
            .padding(.vertical, 4)
            Button(action: makePaper) {
                Label("Make the paper", systemImage: "doc.text").font(.nx(.body, .semibold)).frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent).tint(Theme.accent)
            .disabled(!lib.canWrite(store))
            .listRowInsets(EdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 12))
            .accessibilityIdentifier("mp-make-go")
        } header: {
            SectionTitle(title: "Make a paper")
        } footer: {
            VStack(alignment: .leading, spacing: 4) {
                if let makeProblem { Text(makeProblem).foregroundStyle(Theme.late).accessibilityIdentifier("mp-make-problem") }
                Text((h.sl ? "SL: HL-only questions are left out. " : "") + "Questions you have written on or marked done are left out.")
            }
        }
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

    private func toggle(_ t: String) {
        if let i = topics.firstIndex(of: t) { topics.remove(at: i) } else { topics.append(t) }
    }

    private func makePaper() {
        let args: [(String, JSONValue)] = [("length", .string(length)), ("calc", .string(calc)), ("topics", .array(topics.map { .string($0) }))]
        lib.change(store, workstreamId, "mathsPrepMake", args) { v in
            if let key = v?["paper"]?.string {
                makeProblem = nil
                openPaper = key
            } else {
                makeProblem = lib.problem
            }
        }
    }

    // MARK: the papers

    private func paperRow(_ p: MathsPrepRow, today: String) -> some View {
        Button { openPaper = p.id } label: {
            HStack(spacing: 12) {
                Image(systemName: p.done ? "checkmark.seal" : p.running != nil ? "clock" : "doc.text")
                    .foregroundStyle(p.done ? Theme.accent : .secondary).frame(width: 22)
                VStack(alignment: .leading, spacing: 2) {
                    Text(p.title).font(.nx(.body, .medium)).foregroundStyle(Kit.ink).lineLimit(1)
                    Text([BankView.when(p.made).capitalizedFirst, MathsPrepLibrary.plural(p.questions, "question"), "\(p.marks) marks", "\(p.minutes) min"].joined(separator: " · "))
                        .font(.nx(.caption)).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 8)
                if p.done { MathsBar(got: Double(p.got), of: Double(p.of), width: 54) }
                Text(p.state).font(.nx(.callout, p.done ? .medium : .regular)).foregroundStyle(p.done ? Kit.ink : Kit.muted).lineLimit(1)
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("mp-paper")
    }

    // MARK: to redo

    @ViewBuilder
    private func redo(_ h: MathsPrepHomeData) -> some View {
        let due = h.redo.filter(\.due)
        Section {
            if h.redo.isEmpty {
                Text("Questions you lose marks on in a paper come back here three days later, until you get them in full.")
                    .font(.nx(.callout)).foregroundStyle(.secondary)
            }
            ForEach(h.redo) { r in
                Button { openRedo = r.id } label: {
                    HStack(spacing: 12) {
                        Text(BankRow.qName(r.key)).font(.nx(.callout, .semibold)).monospacedDigit()
                            .padding(.horizontal, 7).frame(minWidth: 30, minHeight: 28)
                            .background(Kit.hover, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        VStack(alignment: .leading, spacing: 2) {
                            (Text(r.topics.prefix(2).map { "\($0) \(h.unitTitle($0))".trimmingCharacters(in: .whitespaces) }.joined(separator: ", "))
                                .font(.nx(.callout, .medium)).foregroundStyle(Kit.ink)
                             + Text(" · \(r.got) of \(r.of) last time").font(.nx(.callout)).foregroundStyle(Kit.faint))
                                .lineLimit(1)
                            Text((r.due ? "Ready to redo" : "Back in \(MathsPrepLibrary.plural(r.inDays, "day"))") + " · " + MathsPrepLibrary.nameOf(r.paper))
                                .font(.nx(.caption)).foregroundStyle(.secondary).lineLimit(1)
                        }
                        Spacer(minLength: 4)
                        if r.due { Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary) }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(!r.due)
                .opacity(r.due ? 1 : 0.6)
                .accessibilityIdentifier("mp-redo-q")
                .accessibilityValue(r.due ? "due" : "later")
            }
        } header: {
            HStack {
                SectionTitle(title: "To redo")
                Spacer()
                if !h.redo.isEmpty { Text(due.isEmpty ? "none ready yet" : "\(due.count) ready").font(.nx(.caption)).foregroundStyle(.secondary) }
            }
        }
    }

    // MARK: by topic

    @ViewBuilder
    private func byTopic(_ h: MathsPrepHomeData) -> some View {
        let any = h.topics.contains { $0.of > 0 }
        Section {
            if any {
                ForEach(h.topics, id: \.n) { t in
                    HStack(spacing: 10) {
                        Text("\(t.n)").font(.nx(.caption, .semibold)).foregroundStyle(.secondary).frame(width: 16)
                        Text(t.n >= 1 && t.n <= 5 ? MathsPrepLibrary.topicShort[t.n - 1] : t.name).font(.nx(.callout)).lineLimit(1)
                            .frame(minWidth: 120, maxWidth: 190, alignment: .leading)
                        MathsBar(got: Double(t.got), of: Double(t.of))
                        Text(t.of > 0 ? "\(MathsPrepLibrary.pct(t.got, t.of))%" : "–").font(.nx(.callout, .semibold)).monospacedDigit()
                            .frame(width: 44, alignment: .trailing)
                        Text(t.of > 0 ? "\(t.got)/\(t.of)" : "not tried").font(.nx(.caption)).foregroundStyle(Kit.faint).monospacedDigit()
                            .frame(width: 58, alignment: .trailing)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("mp-res-\(t.n)")
                }
                if !h.weakest.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Losing most marks in").font(.nx(.caption, .medium)).foregroundStyle(.secondary)
                        FlowRow(spacing: 6) {
                            ForEach(h.weakest, id: \.code) { w in
                                Button { topics = [w.code] } label: {
                                    (Text("\(w.code) \(h.unitTitle(w.code)) ") + Text("\(w.got)/\(w.of)").foregroundStyle(Kit.faint))
                                        .font(.nx(.callout))
                                        .padding(.horizontal, 10).padding(.vertical, 5)
                                        .background(Kit.hover, in: RoundedRectangle(cornerRadius: Kit.chipRadius, style: .continuous))
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Make a paper on \(w.code)")
                                .accessibilityIdentifier("mp-weak")
                            }
                        }
                    }
                    .padding(.vertical, 4)
                }
            } else {
                Text("Mark a paper and how you do in each topic shows here, with the units you lose most marks in.")
                    .font(.nx(.callout)).foregroundStyle(.secondary)
            }
        } header: {
            HStack {
                SectionTitle(title: "By topic")
                Spacer()
                if any { Text("every marked question").font(.nx(.caption)).foregroundStyle(.secondary) }
            }
        }
    }
}

extension String {
    /// "today" -> "Today"
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}
