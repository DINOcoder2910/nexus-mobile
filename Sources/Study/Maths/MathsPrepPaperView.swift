import SwiftUI
import NexusCore

/// One practice paper, as the laptop's PaperPage (Maths.tsx): before it starts, what it holds and Start the clock; while it is sat,
/// the clock (pause, go on, finish), the questions down the side by section with their marks, each question on its own board
/// (tap the picture or Write on it; Solve full screen, F) and the formula booklet beside it (D); once finished, the markscheme beside
/// each question and a button per mark, then the score by topic. J and K go to the next and the previous question.
struct MathsPrepPaperView: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.horizontalSizeClass) private var size
    @Environment(\.dismiss) private var dismiss
    let workstreamId: String
    let paper: String

    @State private var p: MathsPrepPaper?
    @State private var failed: String?
    @State private var i = 0
    @State private var book = false
    @State private var sure = false
    @State private var throwAway = false

    private var lib: MathsPrepLibrary { MathsPrepLibrary.shared }

    var body: some View {
        Group {
            if let p {
                if !p.started { intro(p) } else { sitting(p) }
            } else if let failed {
                EmptyNote(title: "This paper can't open", detail: failed, icon: "exclamationmark.triangle")
            } else {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .navigationTitle(p?.title ?? "Practice paper")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { toolbar }
        .task(id: "\(paper)|\(lib.version)") { await load() }
        .onAppear { lib.returnTo = nil }
        // on the iPhone the board covers this page, which stays: back here, its new writing is read again
        .onChange(of: store.openBoard == nil) { _, closed in
            if closed {
                lib.returnTo = nil
                BankClip.forget()
                BankClip.forgetPictures()
                lib.version += 1
            }
        }
        .sheet(isPresented: Binding(get: { book && size != .regular }, set: { if !$0 { book = false } })) {
            BookletPane(subject: workstreamId, close: { book = false })
                .presentationDetents([.medium, .large])
                .presentationBackgroundInteraction(.enabled(upThrough: .medium))
        }
        .alert("Finish and mark it?", isPresented: $sure) {
            Button("Not yet", role: .cancel) {}
            Button("Finish") { i = 0; clock("finish") }.accessibilityIdentifier("mp-finish-yes")
        } message: {
            Text("The clock stops and the markscheme shows beside each question.")
        }
        .alert("Throw this paper away?", isPresented: $throwAway) {
            Button("Keep it", role: .cancel) {}
            Button("Throw it away", role: .destructive) {
                lib.change(store, workstreamId, "mathsPrepRemove", [("paper", .string(paper))]) { v in
                    if v != nil { dismiss() }
                }
            }
            .accessibilityIdentifier("mp-remove-yes")
        } message: {
            Text("Its questions go back into the bank for the next paper.")
        }
    }

    private func load() async {
        switch await MathsPrepLibrary.read("mathsPrepPaper", workstreamId, [("paper", .string(paper))], folder: store.folder) {
        case .success(let v): p = MathsPrepPaper(v); failed = nil
        case .failure(let e): failed = "\(e)"
        }
    }

    private func clock(_ what: String) {
        lib.change(store, workstreamId, "mathsPrepClock", [("paper", .string(paper)), ("do", .string(what)), ("at", .number(MathsPrepLibrary.nowMs))])
    }

    private func go(_ d: Int) {
        guard let n = p?.questions.count, n > 0 else { return }
        i = max(0, min(n - 1, i + d))
    }

    // MARK: the toolbar: the clock while it is sat, the marks once finished

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .primaryAction) {
            if let p, p.started {
                if !p.ended {
                    TimelineView(.periodic(from: .now, by: 1)) { ctx in
                        let left = p.left(at: ctx.date)
                        let tint: Color = left < 0 ? Theme.late : left < 300 ? Theme.soon : Kit.ink
                        HStack(spacing: 6) {
                            Image(systemName: "clock").foregroundStyle(p.running == nil ? Kit.muted : tint)
                            Text((left < 0 ? "+" : "") + MathsPrepLibrary.clock(abs(left))).font(.nx(size: 17, .semibold, display: true)).monospacedDigit()
                                .foregroundStyle(p.running == nil ? Kit.muted : tint)
                            Text(left < 0 ? "over" : p.running != nil ? "left" : "paused").font(.nx(.caption)).foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 10).padding(.vertical, 4)
                        .background(left < 0 ? Kit.lateWash : left < 300 ? Kit.warnWash : Kit.hover, in: Capsule())
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("mp-clock")
                        .accessibilityValue(p.running != nil ? "running" : "paused")
                    }
                    Button { clock(p.running != nil ? "pause" : "start") } label: {
                        Label(p.running != nil ? "Pause" : "Go on", systemImage: p.running != nil ? "pause.fill" : "play.fill")
                    }
                    .accessibilityIdentifier("mp-pause")
                    Button { sure = true } label: { Text("Finish").font(.nx(.body, .semibold)) }
                        .accessibilityIdentifier("mp-finish")
                } else {
                    Text("\(p.markedCount) of \(p.questions.count) marked · took \(MathsPrepLibrary.clock(p.used))")
                        .font(.nx(.callout)).foregroundStyle(.secondary)
                        .accessibilityIdentifier("mp-marked")
                }
                Button { go(-1) } label: { Label("The previous question", systemImage: "chevron.up") }
                    .disabled(i <= 0).keyboardShortcut("k", modifiers: []).accessibilityIdentifier("mp-prev")
                Button { go(1) } label: { Label("The next question", systemImage: "chevron.down") }
                    .disabled(i >= p.questions.count - 1).keyboardShortcut("j", modifiers: []).accessibilityIdentifier("mp-next")
            }
        }
    }

    // MARK: before the clock starts

    private func intro(_ p: MathsPrepPaper) -> some View {
        let a = p.questions.filter { $0.section == "A" }, b = p.questions.filter { $0.section == "B" }
        let calc = p.calc == "N" ? "no calculator" : p.calc == "C" ? "calculator" : "calculator or not"
        return List {
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    Text(p.title).font(.nx(size: 20, .semibold, display: true))
                    Text(["\(p.marks) marks", "\(p.minutes) minutes", MathsPrepLibrary.plural(p.questions.count, "question"), calc].joined(separator: " · "))
                        .font(.nx(.callout)).foregroundStyle(.secondary)
                }
                .padding(.vertical, 4)
                HStack(alignment: .top, spacing: 28) {
                    if !a.isEmpty { sectionFacts("Section A", MathsPrepLibrary.plural(a.count, "short question"), a.reduce(0) { $0 + $1.marks }) }
                    if !b.isEmpty { sectionFacts("Section B", MathsPrepLibrary.plural(b.count, "long question"), b.reduce(0) { $0 + $1.marks }) }
                }
                .padding(.vertical, 4)
            } footer: {
                Text("Write each answer on the question's own board, here or full screen. The formula booklet is one tap away. The markscheme stays hidden until you finish; then you mark each question against it."
                     + (p.questions.contains(where: \.guessed) ? " A question marked ≈ had no marks printed: its marks are a guess until you mark it." : ""))
            }
            .accessibilityIdentifier("mp-intro")
            Section {
                Button { clock("start") } label: {
                    Label("Start the clock", systemImage: "clock").font(.nx(.body, .semibold)).frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent).tint(Theme.accent)
                .disabled(!lib.canWrite(store))
                .listRowInsets(EdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 12))
                .accessibilityIdentifier("mp-start")
                Button(role: .destructive) { throwAway = true } label: { Label("Throw it away", systemImage: "trash") }
                    .accessibilityIdentifier("mp-remove")
            }
        }
        .listStyle(.insetGrouped)
    }

    private func sectionFacts(_ title: String, _ what: String, _ marks: Int) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.nx(.callout, .semibold))
            Text("\(what), \(marks) marks").font(.nx(.caption)).foregroundStyle(.secondary)
        }
    }

    // MARK: sitting it, then marking it

    @ViewBuilder
    private func sitting(_ p: MathsPrepPaper) -> some View {
        let n = p.questions.count
        if n == 0 {
            EmptyNote(title: "No questions in this paper", detail: nil, icon: "doc")
        } else {
            let q = p.questions[min(i, n - 1)]
            if size == .regular {
                HStack(spacing: 0) {
                    rail(p).frame(width: 150)
                    Divider().ignoresSafeArea()
                    main(p, q).frame(minWidth: 380)
                    if p.ended {
                        Divider().ignoresSafeArea()
                        markscheme(q).frame(minWidth: 300, idealWidth: 420, maxWidth: 480)
                    } else if book {
                        Divider().ignoresSafeArea()
                        BookletPane(subject: workstreamId, close: { book = false })
                            .frame(minWidth: 300, idealWidth: 420, maxWidth: 480)
                    }
                }
            } else {
                VStack(spacing: 0) {
                    railStrip(p)
                    Divider()
                    main(p, q)
                }
            }
        }
    }

    /// The questions by section, each with its marks and whether it is written on (or, marked, what it got).
    private func rail(_ p: MathsPrepPaper) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(["A", "B"], id: \.self) { s in
                    let list = p.questions.filter { $0.section == s }
                    if !list.isEmpty {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("SECTION \(s)").font(.nx(size: 11, .semibold)).kerning(0.6).foregroundStyle(Kit.faint).padding(.horizontal, 6).padding(.bottom, 4)
                            ForEach(list) { x in railRow(p, x) }
                        }
                    }
                }
            }
            .padding(.horizontal, 8).padding(.vertical, 12)
        }
        .background(Kit.rests)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("mp-rail")
    }

    private func railRow(_ p: MathsPrepPaper, _ x: MathsPrepQuestion) -> some View {
        let k = p.questions.firstIndex { $0.n == x.n } ?? 0
        let on = k == i
        return Button { i = k } label: {
            HStack(spacing: 6) {
                Text("\(x.n)").font(.nx(.footnote, .semibold)).monospacedDigit()
                    .frame(minWidth: 26, minHeight: 26)
                    .foregroundStyle(on ? Kit.page : Kit.ink)
                    .background(on ? Theme.accent : Kit.hover, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                Text("[\(x.guessed ? "≈" : "")\(x.marks)]").font(.nx(.caption)).foregroundStyle(Kit.faint)
                Spacer(minLength: 2)
                if let m = x.mark {
                    Text("\(m.got)/\(m.of)").font(.nx(.caption, .semibold)).monospacedDigit().foregroundStyle(m.got >= m.of ? Theme.accent : Theme.late)
                } else {
                    Circle().fill(x.strokes > 0 ? Theme.accent : Kit.selected).frame(width: 7, height: 7)
                }
            }
            .padding(.horizontal, 6).padding(.vertical, 3)
            .background(on ? Kit.page : .clear, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Question \(x.n), \(x.marks) marks" + (x.mark.map { ", \($0.got) of \($0.of)" } ?? (x.strokes > 0 ? ", written on" : "")))
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier("mp-rq")
    }

    /// The iPhone's questions: one strip across the top.
    private func railStrip(_ p: MathsPrepPaper) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(p.questions) { x in
                    let k = p.questions.firstIndex { $0.n == x.n } ?? 0
                    Button { i = k } label: {
                        Text(x.mark.map { "\(x.n) · \($0.got)/\($0.of)" } ?? "\(x.n)").font(.nx(.footnote, .semibold)).monospacedDigit()
                            .padding(.horizontal, 10).frame(minHeight: 30)
                            .foregroundStyle(k == i ? Kit.page : Kit.ink)
                            .background(k == i ? Theme.accent : x.strokes > 0 ? Kit.accentWash : Kit.hover, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("mp-rq")
                }
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
        }
    }

    private func main(_ p: MathsPrepPaper, _ q: MathsPrepQuestion) -> some View {
        let marking = p.ended
        var meta: [String] = ["Section \(q.section)", (q.guessed ? "≈ " : "") + MathsPrepLibrary.plural(q.marks, "mark")]
        meta += Array(q.topics.prefix(2))
        if marking { meta.append("from \(q.title ?? MathsPrepLibrary.nameOf(q.paper)), \(BankRow.qName(q.key))") }
        return ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if marking && p.markedCount >= p.questions.count { MathsPrepResults(p: p) }
                VStack(alignment: .leading, spacing: 3) {
                    Text("Question \(q.n)").font(.nx(size: 19, .semibold, display: true))
                    Text(meta.joined(separator: " · ")).font(.nx(.callout)).foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("mp-qh")
                MathsQuestionPicture(q: q, write: { write(q, solve: false) })
                    .id("\(p.id)#\(q.n)")
                if marking {
                    MathsMarkBox(q: q) { got, of in
                        var args: [(String, JSONValue)] = [("paper", .string(paper)), ("n", .number(Double(q.n))), ("of", .number(Double(of)))]
                        args.append(("got", got.map { .number(Double($0)) } ?? .null))
                        lib.change(store, workstreamId, "mathsPrepMark", args)
                    }
                    .id("mark\(q.n)")
                    // below full marks: why, kept on the bank's mark (Cram counts it)
                    if let g = q.mark?.got, g < (q.mark?.of ?? q.marks) {
                        WhyPick(workstreamId: workstreamId, paper: q.paper, q: q.parts.first ?? q.key, why: nil).id("why\(q.n)")
                    }
                    if size != .regular { msParts(q) }
                } else {
                    FlowRow(spacing: 8) {
                        Button { write(q, solve: false) } label: { Label("Write on it", systemImage: "pencil.and.scribble") }
                            .buttonStyle(.borderedProminent).tint(Theme.accent)
                            .accessibilityIdentifier("mp-write")
                        if q.place != nil {
                            Button { write(q, solve: true) } label: { Label("Solve full screen", systemImage: "arrow.up.left.and.arrow.down.right") }
                                .buttonStyle(.bordered)
                                .keyboardShortcut("f", modifiers: [])
                                .accessibilityIdentifier("mp-solve")
                        }
                        Button { book.toggle() } label: { Label(book ? "Hide the formula booklet" : "Formula booklet", systemImage: "book.pages") }
                            .buttonStyle(.bordered)
                            .keyboardShortcut("d", modifiers: [])
                            .accessibilityIdentifier("mp-booklet")
                        if i < p.questions.count - 1 {
                            Button { go(1) } label: { Label("Next question", systemImage: "chevron.down") }
                                .buttonStyle(.bordered)
                                .accessibilityIdentifier("mp-next2")
                        }
                    }
                    .font(.nx(.callout))
                }
            }
            .padding(16)
            .frame(maxWidth: 860, alignment: .leading)
        }
    }

    /// The markscheme's part for each part of the question.
    private func markscheme(_ q: MathsPrepQuestion) -> some View {
        ScrollView {
            msParts(q).padding(12)
        }
        .background(Kit.rests)
    }

    private func msParts(_ q: MathsPrepQuestion) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            ForEach(q.parts, id: \.self) { part in
                MathsMsPart(workstreamId: workstreamId, paper: q.paper, q: part, many: q.parts.count > 1)
            }
        }
        .id("ms\(q.paper)#\(q.key)")
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("mp-ms-pane")
    }

    /// The question's board at the question (made from the paper the first time), and back to this paper when it closes.
    private func write(_ q: MathsPrepQuestion, solve: Bool) {
        lib.returnTo = (workstreamId, paper)
        if let place = q.place {
            store.openBoard = .init(path: place.board, focus: BankQuestionView.union(place.rects), solve: solve)
        } else if q.isPdf {
            store.writeOn(pdf: q.paper)
        } else {
            store.openBoard = .init(path: q.paper, focus: nil)
        }
    }
}

/// A question as a picture: its place on its board with the ink, or, before it has a board, its part of the paper's PDF.
struct MathsQuestionPicture: View {
    @Environment(NexusStore.self) private var store
    let q: MathsPrepQuestion
    let write: () -> Void
    @State private var picture: UIImage?
    @State private var looked = false

    private var key: String {
        let place = q.place.map { "\($0.board)|\($0.strokes)|\($0.rects)" } ?? ""
        return "mp|\(q.paper)#\(q.key)|\(place)|\(q.from.map { "\($0.page) \($0.y)" } ?? "")"
    }

    var body: some View {
        Button(action: write) {
            Group {
                if let picture {
                    Image(uiImage: picture).resizable().scaledToFit()
                        .background(Color.white)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Color.secondary.opacity(0.25), lineWidth: 1))
                } else if !looked {
                    ProgressView().frame(maxWidth: .infinity, minHeight: 140)
                } else {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Its paper has no board to write on yet.").font(.nx(.callout)).foregroundStyle(.secondary)
                        Label("Write on it", systemImage: "pencil.and.scribble").font(.nx(.callout, .medium)).foregroundStyle(Theme.accent)
                    }
                    .frame(maxWidth: .infinity, minHeight: 80, alignment: .leading)
                    .padding(14)
                    .background(Kit.rests, in: RoundedRectangle(cornerRadius: Kit.surfaceRadius, style: .continuous))
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Question \(q.n): tap to write on it")
        .accessibilityIdentifier(q.place != nil ? "mp-clip" : "mp-pdf")
        .task(id: key) { await draw() }
    }

    @MainActor
    private func draw() async {
        if let p = q.place {
            picture = BankClip.remembered(key) { BankClip.image(root: store.folder, board: p.board, rects: p.rects, width: 900) }
        } else if let f = q.from, q.isPdf {
            let t = q.to ?? (f.page, 1.0)
            // the paper opened and drawn off the main thread
            let drawn = await BankClip.rememberedPDF(key, root: store.folder, path: q.paper, from: f, to: t, width: 900)
            guard !Task.isCancelled else { return }
            picture = drawn
        }
        looked = true
    }
}

/// Marks for one question: a button per mark (the same again takes it back), and its out-of when the paper didn't print it.
struct MathsMarkBox: View {
    let q: MathsPrepQuestion
    let set: (Int?, Int) -> Void
    @State private var of: Int

    init(q: MathsPrepQuestion, set: @escaping (Int?, Int) -> Void) {
        self.q = q
        self.set = set
        _of = State(initialValue: max(1, q.mark?.of ?? q.marks))
    }

    var body: some View {
        let got = q.mark?.got
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Marks").font(.nx(.callout, .medium))
                Spacer()
                Stepper("out of \(of)", value: Binding(get: { of }, set: { v in
                    of = v
                    if let g = got { set(min(g, v), v) }
                }), in: 1...40)
                .font(.nx(.callout)).foregroundStyle(.secondary).fixedSize()
                .accessibilityIdentifier("mp-of")
            }
            FlowRow(spacing: 5) {
                ForEach(0...of, id: \.self) { k in
                    let on = got == k
                    Button { set(on ? nil : k, of) } label: {
                        Text("\(k)").font(.nx(.callout, .semibold)).monospacedDigit()
                            .frame(minWidth: 36, minHeight: 36)
                            .foregroundStyle(on ? Kit.page : Kit.ink)
                            .background(on ? Theme.accent : Kit.hover, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(on ? .isSelected : [])
                    .accessibilityIdentifier("mp-m-\(k)")
                }
            }
        }
        .padding(14)
        .background(Kit.rests, in: RoundedRectangle(cornerRadius: Kit.surfaceRadius, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("mp-markbox")
    }
}

/// The markscheme's part for one part of a question (bank.rs `bankQuestion`'s markscheme), as a picture of the PDF there.
struct MathsMsPart: View {
    @Environment(NexusStore.self) private var store
    let workstreamId: String
    let paper: String
    let q: String
    let many: Bool
    @State private var picture: UIImage?
    @State private var looked = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("Markscheme" + (many ? " · \(BankRow.qName(q))" : ""), systemImage: "checkmark.seal")
                .font(.nx(.caption, .semibold)).foregroundStyle(Theme.accent)
            if let picture {
                Image(uiImage: picture).resizable().scaledToFit()
                    .background(Color.white)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Theme.accent.opacity(0.35), lineWidth: 1))
                    .accessibilityIdentifier("mp-ms-part")
            } else if !looked {
                Text("Finding it…").font(.nx(.caption)).foregroundStyle(.secondary)
            } else {
                Text("No markscheme found for \(BankRow.qName(q)): mark it from your own working or the teacher's answers.")
                    .font(.nx(.caption)).foregroundStyle(.secondary)
                    .accessibilityIdentifier("mp-no-ms")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("mp-ms")
        .task(id: paper + "#" + q) {
            let d = await BankLibrary.shared.question(workstreamId, paper: paper, q: q, folder: store.folder)
            guard !Task.isCancelled else { return }
            if let m = d?.markscheme {
                let to = m.to ?? (m.page, 1.0)
                let drawn = await BankClip.rememberedPDF("ms|\(m.path)|\(m.page)|\(m.y)|\(to.page)|\(to.y)", root: store.folder, path: m.path,
                                                         from: (m.page, m.y), to: to, width: 900)
                guard !Task.isCancelled else { return }
                picture = drawn
            }
            looked = true
        }
    }
}

/// A marked paper's score, its time and how each topic went.
struct MathsPrepResults: View {
    let p: MathsPrepPaper

    var body: some View {
        var per = Array(repeating: (got: 0, of: 0), count: 6)
        for q in p.questions {
            let t = MathsPrepLibrary.topicOf(q.topics.first ?? "")
            if let m = q.mark, t >= 1, t <= 5 { per[t].got += m.got; per[t].of += m.of }
        }
        let lost = p.questions.filter { ($0.mark?.got ?? 0) < ($0.mark?.of ?? 0) }.count
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                (Text("\(p.got)").font(.nx(size: 32, .bold, display: true)) + Text("/\(p.of)").font(.nx(size: 20, .semibold, display: true)).foregroundStyle(Kit.faint))
                    .monospacedDigit()
                    .accessibilityIdentifier("mp-score")
                Text("\(MathsPrepLibrary.pct(p.got, p.of))% · \(MathsPrepLibrary.clock(p.used)) of \(p.minutes) min").font(.nx(.callout)).foregroundStyle(.secondary)
            }
            ForEach(1..<6) { t in
                if per[t].of > 0 {
                    HStack(spacing: 10) {
                        Text("\(t)").font(.nx(.caption, .semibold)).foregroundStyle(.secondary).frame(width: 16)
                        // the name gives way before the bar does (the paper's column is narrow beside the markscheme)
                        Text(MathsPrepLibrary.topicShort[t - 1]).font(.nx(.callout)).lineLimit(1).minimumScaleFactor(0.8)
                            .frame(minWidth: 96, maxWidth: 150, alignment: .leading)
                        MathsBar(got: Double(per[t].got), of: Double(per[t].of))
                            .frame(minWidth: 56)
                            .layoutPriority(1)
                        Text("\(MathsPrepLibrary.pct(per[t].got, per[t].of))%").font(.nx(.callout, .semibold)).monospacedDigit().frame(width: 44, alignment: .trailing)
                        Text("\(per[t].got)/\(per[t].of)").font(.nx(.caption)).foregroundStyle(Kit.faint).monospacedDigit().frame(width: 50, alignment: .trailing)
                    }
                }
            }
            Text(lost > 0 ? "\(MathsPrepLibrary.plural(lost, "question")) lost marks: they come back under To redo in three days." : "Full marks on every question.")
                .font(.nx(.callout)).foregroundStyle(.secondary)
        }
        .padding(16)
        .background(Kit.rests, in: RoundedRectangle(cornerRadius: Kit.surfaceRadius, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("mp-results-paper")
    }
}
