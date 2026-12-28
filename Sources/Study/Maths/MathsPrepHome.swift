import SwiftUI
import NexusCore

/// A subject's Tests (Dec 14 2026; Maths' were its Practice papers), as the laptop's Question bank › Tests (Tests.tsx) has them:
/// Make a test (TestMakerView: papers, units, so many of each kind, a note to Claude, the test's own instructions), the tests in
/// progress and marked, the questions to redo; Maths adds how each unit goes and the no-calculator drill. Everything comes from
/// the laptop's backend (`mathsPrepHome` for Maths, `testsHome` for any other subject; MathsPrepLibrary).
struct MathsPrepHome: View {
    @Environment(NexusStore.self) private var store
    let workstreamId: String
    /// the question bank's Tests tab: the bank's bar stays
    var embedded = false

    @State private var home: MathsPrepHomeData?
    @State private var failed: String?
    @State private var making = false
    @State private var openPaper: String?
    @State private var openRedo: String?
    @State private var drill = false

    private var lib: MathsPrepLibrary { MathsPrepLibrary.shared }

    private var maths: Bool { MathsPrepLibrary.isMaths(store.snapshot.workstreams[workstreamId]?.name ?? "") }

    var body: some View {
        Group {
            if let h = home {
                list(h)
            } else if let failed {
                EmptyNote(title: maths ? "Practice papers can't open" : "Tests can't open", detail: failed, icon: "exclamationmark.triangle")
            } else {
                LoadingNote(what: maths ? "Opening your papers" : "Opening your tests", page: true)
            }
        }
        .toolNamed(!embedded, maths ? "Practice papers" : "Tests", id: workstreamId, here: "maths-papers")
        .toolbar {
            if maths && !embedded {
                ToolbarItem(placement: .primaryAction) {
                    Button { drill = true } label: { Label("No-calculator drill", systemImage: "gauge.with.dots.needle.67percent") }
                        .accessibilityIdentifier("mp-drill")
                }
            }
        }
        .sheet(isPresented: $making) { TestMakerView(workstreamId: workstreamId) { key in openPaper = key } }
        .task(id: lib.version) { await load() }
        .navigationDestination(item: $openPaper) { key in MathsPrepPaperView(workstreamId: workstreamId, paper: key) }
        .navigationDestination(item: $openRedo) { id in MathsPrepRedoView(workstreamId: workstreamId, redoId: id) }
        .navigationDestination(isPresented: $drill) { MathsDrillView(workstreamId: workstreamId) }
    }

    private func load() async {
        switch await MathsPrepLibrary.read(maths ? "mathsPrepHome" : "testsHome", workstreamId, folder: store.folder) {
        case .success(let v): home = MathsPrepHomeData(v); failed = nil
        case .failure(let e): failed = "\(e)"
        }
    }

    @ViewBuilder
    private func list(_ h: MathsPrepHomeData) -> some View {
        let going = h.papers.filter { !$0.done }
        let done = h.papers.filter(\.done)
        BankTabList(on: embedded) {
            Section {
                Text("Tests made from your question bank: the papers, units and kinds you pick, against the clock. The markscheme waits until you finish, then you mark each question. Questions you lose marks on come back to redo.")
                    .font(.nx(.callout)).foregroundStyle(.secondary)
                    .accessibilityIdentifier("mp-lede")
            }
            if !embedded { make(h) }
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
            if maths { byTopic(h) }
            if maths { Section {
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
            } }
        }
        .toolbar { if embedded { ToolbarItem(placement: .topBarTrailing) { makeButton.controlSize(.small) } } }
        .refreshable { await load() }
    }

    // MARK: make a test

    private func make(_ h: MathsPrepHomeData) -> some View {
        Section {
            makeButton
            .listRowInsets(EdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 12))
        } footer: {
            Text((h.sl ? "SL: HL-only questions are left out. " : "") + "Pick the papers, the units and how many of each kind; questions you have written on or marked done are left out.")
        }
    }

    private var makeButton: some View {
        Button { making = true } label: {
            Label("Make a test", systemImage: "doc.text").font(.nx(embedded ? .subheadline : .body, .semibold)).frame(maxWidth: embedded ? nil : .infinity)
        }
        .mainButton().tint(Theme.accent)
        .disabled(!lib.canWrite(store))
        .accessibilityIdentifier("mp-make")
    }

    // MARK: the papers

    @ViewBuilder
    private func score(_ p: MathsPrepRow) -> some View {
        if p.done { MathsBar(got: Double(p.got), of: Double(p.of), width: 54) }
        Text(p.state).font(.nx(.callout, p.done ? .medium : .regular)).foregroundStyle(p.done ? Kit.ink : Kit.muted).lineLimit(1)
    }

    private func paperRow(_ p: MathsPrepRow, today: String) -> some View {
        Button { openPaper = p.id } label: {
            HStack(spacing: 12) {
                Image(systemName: p.done ? "checkmark.seal" : p.running != nil ? "clock" : "doc.text")
                    .foregroundStyle(p.done ? Theme.accent : .secondary).frame(width: 22)
                VStack(alignment: .leading, spacing: 2) {
                    Text(p.title).font(.nx(.body, .medium)).foregroundStyle(Kit.ink).lineLimit(1)
                    Text([BankView.when(p.made).capitalizedFirst, p.kindWords.isEmpty ? MathsPrepLibrary.plural(p.questions, "question") : p.kindWords, "\(p.marks) marks", "\(p.minutes) min"].joined(separator: " · "))
                        .font(.nx(.caption)).foregroundStyle(.secondary).lineLimit(1)
                    // where it's from: its source and the papers its questions came from
                    Text(([p.source] + p.paperNames.prefix(3)).joined(separator: " · ") + (p.paperNames.count > 3 ? " +\(p.paperNames.count - 3)" : ""))
                        .font(.nx(.caption)).foregroundStyle(Kit.faint).lineLimit(1)
                        .accessibilityIdentifier("test-source")
                    // under the words on the iPhone: beside them both were cut ("Quick set,…", "10 of 12 · 8…")
                    if Device.isPhone { HStack(spacing: 10) { score(p) }.padding(.top, 4) }
                }
                Spacer(minLength: 8)
                if !Device.isPhone { score(p) }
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
                            .frame(minWidth: Device.isPhone ? 150 : 120, maxWidth: 190, alignment: .leading)
                        MathsBar(got: Double(t.got), of: Double(t.of))
                        Text(t.of > 0 ? "\(MathsPrepLibrary.pct(t.got, t.of))%" : "–").font(.nx(.callout, .semibold)).monospacedDigit()
                            .frame(width: 44, alignment: .trailing)
                        // (the iPhone has room for the topic's name or for this)
                        if !Device.isPhone {
                            Text(t.of > 0 ? "\(t.got)/\(t.of)" : "not tried").font(.nx(.caption)).foregroundStyle(Kit.faint).monospacedDigit()
                                .frame(width: 58, alignment: .trailing)
                        }
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("mp-res-\(t.n)")
                }
                if !h.weakest.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Losing most marks in").font(.nx(.caption, .medium)).foregroundStyle(.secondary)
                        FlowRow(spacing: 6) {
                            ForEach(h.weakest, id: \.code) { w in
                                (Text("\(w.code) \(h.unitTitle(w.code)) ") + Text("\(w.got)/\(w.of)").foregroundStyle(Kit.faint))
                                    .font(.nx(.callout))
                                    .padding(.horizontal, 10).padding(.vertical, 5)
                                    .background(Kit.hover, in: RoundedRectangle(cornerRadius: Kit.chipRadius, style: .continuous))
                                    .accessibilityIdentifier("mp-weak")
                            }
                        }
                    }
                    .padding(.vertical, 4)
                }
            } else {
                Text("Mark a paper and how you do in each unit shows here, with the units you lose most marks in.")
                    .font(.nx(.callout)).foregroundStyle(.secondary)
            }
        } header: {
            HStack {
                SectionTitle(title: "By unit")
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
