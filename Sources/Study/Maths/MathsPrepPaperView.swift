import SwiftUI
import NexusCore

/// One practice test (every subject's, the bank's Tests; Maths' practice papers are its tests), as the laptop's TestPage (Tests.tsx):
/// your instructions and the marks line (when on) at its top; each question is its place on its own paper's board, so writing on
/// the test lands on that paper (a paper with no board yet gets it as the test opens: every paper is a board). Before it starts, what it holds and Start the clock; while it is sat,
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
    /// "PDF to send": the test and its markscheme being made, then shared
    @State private var making: String?
    @State private var shared: SharedFiles?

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
        .sheet(item: $shared) { ShareFiles(urls: $0.urls) }
        .alert("Throw this paper away?", isPresented: $throwAway) {
            Button("Keep it", role: .cancel) {}
            Button("Throw it away", role: .destructive) {
                lib.change(store, workstreamId, "testsRemove", [("paper", .string(paper))], file: file) { v in
                    if v != nil { dismiss() }
                }
            }
            .accessibilityIdentifier("mp-remove-yes")
        } message: {
            Text("Its questions go back into the bank for the next paper.")
        }
    }

    private var file: String { MathsPrepLibrary.testsFile(store, workstreamId) }

    /// the test and its markscheme as two PDFs (the laptop's backend draws them, as on the laptop), into the share sheet
    private func sendPdf() {
        let folder = store.folder, id = workstreamId, key = paper
        making = "Making the PDFs…"
        Task { @MainActor in
            let got: Result<[URL], Error> = await Task.detached(priority: .userInitiated) {
                do {
                    let v = try await SharedBackend.shared.job("testsPdf", [("id", .string(id)), ("paper", .string(key)), ("to", .string("chat"))], folder: folder)
                    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("test-pdf-\(UUID().uuidString)")
                    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                    var urls: [URL] = []
                    for f in v["files"]?.array ?? [] {
                        guard let name = f["name"]?.string, let b64 = f["data"]?.string, let data = Data(base64Encoded: b64) else { continue }
                        let url = dir.appendingPathComponent((name as NSString).lastPathComponent)
                        try data.write(to: url)
                        urls.append(url)
                    }
                    return .success(urls)
                } catch { return .failure(error) }
            }.value
            making = nil
            switch got {
            case .success(let urls) where !urls.isEmpty: shared = SharedFiles(urls: urls)
            case .success: store.toast = .init(message: "The PDFs came back empty.")
            case .failure(let e): store.toast = .init(message: "The PDFs couldn't be made: \(e)")
            }
        }
    }
    /// the subjects whose missing paper boards a test made (or tried to) while the app runs
    nonisolated(unsafe) private static var boardsTried: Set<String> = []

    private func load() async {
        switch await MathsPrepLibrary.read("testsPaper", workstreamId, [("paper", .string(paper))], folder: store.folder) {
        case .success(let v):
            let got = MathsPrepPaper(v)
            p = got; failed = nil
            // a question whose paper has no board yet: those papers get theirs now (one call each), then it reads again
            let need = got.questions.filter { $0.place == nil && $0.isPdf }.map(\.paper)
            if !need.isEmpty, !Self.boardsTried.contains(paper), lib.canWrite(store) {
                Self.boardsTried.insert(paper)
                if await BankView.makeBoards(Array(Set(need)).sorted(), store: store, workstreamId: workstreamId) { lib.version += 1 }
            }
        case .failure(let e): failed = "\(e)"
        }
    }

    private func clock(_ what: String) {
        lib.change(store, workstreamId, "testsClock", [("paper", .string(paper)), ("do", .string(what)), ("at", .number(MathsPrepLibrary.nowMs))], file: file)
    }
    private var bookName: String { p?.subject == "maths" || MathsPrepLibrary.isMaths(store.snapshot.workstreams[workstreamId]?.name ?? "") ? "Formula booklet" : "Data booklet" }

    private func go(_ d: Int) {
        guard let n = p?.questions.count, n > 0 else { return }
        i = max(0, min(n - 1, i + d))
    }

    // MARK: the toolbar: the clock while it is sat, the marks once finished

    /// in the order every tool has: the paper's clock and its ways round, then the one main action
    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolBarItems {
            if let p, p.started {
                if p.ended {
                    Text("\(p.markedCount) of \(p.questions.count) marked · took \(MathsPrepLibrary.clock(p.used))")
                        .font(.nx(.callout)).foregroundStyle(.secondary)
                        .accessibilityIdentifier("mp-marked")
                } else {
                    clockFace(p)
                    Button { clock(p.running != nil ? "pause" : "start") } label: {
                        Label(p.running != nil ? "Pause" : "Go on", systemImage: p.running != nil ? "pause.fill" : "play.fill")
                    }
                    .accessibilityIdentifier("mp-pause")
                }
                Button { go(-1) } label: { Label("The previous question", systemImage: "chevron.up") }
                    .disabled(i <= 0).keyboardShortcut("k", modifiers: []).accessibilityIdentifier("mp-prev")
                Button { go(1) } label: { Label("The next question", systemImage: "chevron.down") }
                    .disabled(i >= p.questions.count - 1).keyboardShortcut("j", modifiers: []).accessibilityIdentifier("mp-next")
            }
        } claude: { } main: {
            if let p, p.started {
                if p.ended {
                    Button { sendPdf() } label: { Label(making ?? "PDF to send", systemImage: "doc.richtext") }
                        .disabled(making != nil).accessibilityIdentifier("mp-send-pdf")
                } else {
                    Button("Finish") { sure = true }
                        .buttonStyle(KitButtonStyle(kind: .primary, small: true))
                        .accessibilityIdentifier("mp-finish")
                }
            }
        } more: { }
    }

    private func clockFace(_ p: MathsPrepPaper) -> some View {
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
    }

    // MARK: before the clock starts

    private func intro(_ p: MathsPrepPaper) -> some View {
        let calc = p.calc == "N" ? "no calculator" : p.calc == "C" ? "calculator" : ""
        let facts = [p.showMarks ? "\(p.marks) marks" : "", "\(p.minutes) minutes", MathsPrepLibrary.plural(p.questions.count, "question"), calc].filter { !$0.isEmpty }
        let papers = p.questions.reduce(into: [String]()) { if !$0.contains($1.paper) { $0.append($1.paper) } }
        return List {
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    Text(p.title).font(.nx(size: 20, .semibold, display: true))
                    Text(facts.joined(separator: " · "))
                        .font(.nx(.callout)).foregroundStyle(.secondary)
                }
                .padding(.vertical, 4)
                FlowRow(spacing: 28) {
                    ForEach(p.sectionKeys, id: \.self) { k in
                        let list = p.questions.filter { $0.section == k }
                        sectionFacts(p.sectionName(k), MathsPrepLibrary.plural(list.count, "question"), p.showMarks ? list.reduce(0) { $0 + $1.marks } : nil)
                    }
                }
                .padding(.vertical, 4)
                instructions(p)
                FlowRow(spacing: 6) {
                    Chip(text: p.source, color: Theme.accent).accessibilityIdentifier("test-source")
                    ForEach(papers, id: \.self) { x in Chip(text: p.paperTitles[x] ?? MathsPrepLibrary.nameOf(x), color: Kit.muted) }
                }
                // its chips stay elements of their own (a List row of plain text can be read as one, hiding test-source)
                .accessibilityElement(children: .contain)
            } footer: {
                Text("Write each answer on the question itself, here or full screen: it is the question's own board, so your working stays on its paper too. The booklet is one tap away. The markscheme stays hidden until you finish; then you mark each question against it."
                     + (p.showMarks && p.questions.contains(where: \.guessed) ? " A question marked ≈ had no marks printed: its marks are a guess until you mark it." : ""))
            }
            .accessibilityIdentifier("mp-intro")
            Section {
                Button { clock("start") } label: {
                    Label("Start the clock", systemImage: "clock").font(.nx(.body, .semibold)).frame(maxWidth: .infinity)
                }
                .mainButton().tint(Theme.accent)
                .disabled(!lib.canWrite(store))
                .listRowInsets(EdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 12))
                .accessibilityIdentifier("mp-start")
                Button { sendPdf() } label: {
                    HStack {
                        Label(making ?? "PDF to send", systemImage: "doc.richtext")
                        if making != nil { Spacer(); ProgressView() }
                    }
                }
                .disabled(making != nil)
                .accessibilityIdentifier("mp-send-pdf")
                Button(role: .destructive) { throwAway = true } label: { Label("Throw it away", systemImage: "trash") }
                    .accessibilityIdentifier("mp-remove")
            } footer: {
                Text("PDF to send makes the test as a PDF, with its markscheme as a second one, for a friend or to print.")
            }
        }
        .listStyle(.insetGrouped)
    }

    private func sectionFacts(_ title: String, _ what: String, _ marks: Int?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.nx(.callout, .semibold))
            Text(marks.map { "\(what), \($0) marks" } ?? what).font(.nx(.caption)).foregroundStyle(.secondary)
        }
        .accessibilityIdentifier("test-sec")
    }

    /// Your instructions and the marks line (when on), at the top of the test.
    @ViewBuilder
    private func instructions(_ p: MathsPrepPaper) -> some View {
        if !p.instructions.isEmpty || p.showMarks {
            VStack(alignment: .leading, spacing: 4) {
                if !p.instructions.isEmpty { Text(p.instructions).font(.nx(.callout)).accessibilityIdentifier("test-own-instructions") }
                if p.showMarks { Text(p.marksLine).font(.nx(.footnote)).foregroundStyle(.secondary).accessibilityIdentifier("test-marks-line") }
            }
            .padding(.vertical, 8).padding(.horizontal, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Kit.hover, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("test-instructions")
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
                ForEach(p.sectionKeys, id: \.self) { s in
                    let list = p.questions.filter { $0.section == s }
                    if !list.isEmpty {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(p.sectionName(s)).font(.nx(size: 12, .semibold)).foregroundStyle(Kit.faint).padding(.horizontal, 6).padding(.bottom, 4)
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
                if p.showMarks { Text("[\(x.guessed ? "≈" : "")\(x.marks)]").font(.nx(.caption)).foregroundStyle(Kit.faint) }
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
        .accessibilityLabel("Question \(x.n)" + (p.showMarks ? ", \(x.marks) marks" : "") + (x.mark.map { ", \($0.got) of \($0.of)" } ?? (x.strokes > 0 ? ", written on" : "")))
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
        var meta: [String] = [p.sectionName(q.section)]
        if p.showMarks || marking { meta.append((q.guessed ? "≈ " : "") + MathsPrepLibrary.plural(q.marks, "mark")) }
        meta += Array(q.topics.prefix(2))
        if marking { meta.append("from \(q.title ?? MathsPrepLibrary.nameOf(q.paper)), \(BankRow.qName(q.key))") }
        return ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if marking && p.markedCount >= p.questions.count { MathsPrepResults(p: p) }
                if !marking && i == 0 { instructions(p) }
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
                        lib.change(store, workstreamId, "testsMark", args, file: file)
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
                            .mainButton().tint(Theme.accent)
                            .accessibilityIdentifier("mp-write")
                        if q.place != nil {
                            Button { write(q, solve: true) } label: { Label("Solve full screen", systemImage: "arrow.up.left.and.arrow.down.right") }
                                .softButton()
                                .keyboardShortcut("f", modifiers: [])
                                .accessibilityIdentifier("mp-solve")
                        }
                        Button { book.toggle() } label: { Label(book ? "Hide the \(bookName.lowercased())" : bookName, systemImage: "book.pages") }
                            .softButton()
                            .keyboardShortcut("d", modifiers: [])
                            .accessibilityIdentifier("mp-booklet")
                        if i < p.questions.count - 1 {
                            Button { go(1) } label: { Label("Next question", systemImage: "chevron.down") }
                                .softButton()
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
            let drawn = await BankClip.board(key, root: store.folder, board: p.board, rects: p.rects, width: 900)
            guard !Task.isCancelled else { return }
            picture = drawn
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

/// A marked paper's score, its time and how each topic went (Maths' five topics; any other subject's units, weakest first).
struct MathsPrepResults: View {
    let p: MathsPrepPaper

    /// (name, got, of) for each topic or unit the marked questions ask.
    private var rows: [(String, Int, Int)] {
        if MathsPrepLibrary.isMaths(p.subject) || p.subject.isEmpty {
            var per = Array(repeating: (got: 0, of: 0), count: 6)
            for q in p.questions {
                let t = MathsPrepLibrary.topicOf(q.topics.first ?? "")
                if let m = q.mark, t >= 1, t <= 5 { per[t].got += m.got; per[t].of += m.of }
            }
            return (1..<6).filter { per[$0].of > 0 }.map { ("\($0)  \(MathsPrepLibrary.topicShort[$0 - 1])", per[$0].got, per[$0].of) }
        }
        var order: [String] = []
        var per: [String: (Int, Int)] = [:]
        for q in p.questions {
            guard let m = q.mark else { continue }
            let u = q.topics.first ?? "No unit"
            if per[u] == nil { order.append(u) }
            let x = per[u] ?? (0, 0)
            per[u] = (x.0 + m.got, x.1 + m.of)
        }
        return order.map { ($0, per[$0]!.0, per[$0]!.1) }
            .sorted { MathsPrepLibrary.pct($0.1, $0.2) < MathsPrepLibrary.pct($1.1, $1.2) }
            .prefix(8).map { $0 }
    }

    var body: some View {
        let lost = p.questions.filter { ($0.mark?.got ?? 0) < ($0.mark?.of ?? 0) }.count
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                (Text("\(p.got)").font(.nx(size: 32, .bold, display: true)) + Text("/\(p.of)").font(.nx(size: 20, .semibold, display: true)).foregroundStyle(Kit.faint))
                    .monospacedDigit()
                    .accessibilityIdentifier("mp-score")
                Text("\(MathsPrepLibrary.pct(p.got, p.of))% · \(MathsPrepLibrary.clock(p.used)) of \(p.minutes) min").font(.nx(.callout)).foregroundStyle(.secondary)
            }
            ForEach(rows, id: \.0) { r in
                HStack(spacing: 10) {
                    // the name gives way before the bar does (the paper's column is narrow beside the markscheme)
                    Text(r.0).font(.nx(.callout)).lineLimit(1).minimumScaleFactor(0.8)
                        .frame(minWidth: 96, maxWidth: 170, alignment: .leading)
                    MathsBar(got: Double(r.1), of: Double(r.2))
                        .frame(minWidth: 56)
                        .layoutPriority(1)
                    Text("\(MathsPrepLibrary.pct(r.1, r.2))%").font(.nx(.callout, .semibold)).monospacedDigit().frame(width: 44, alignment: .trailing)
                    Text("\(r.1)/\(r.2)").font(.nx(.caption)).foregroundStyle(Kit.faint).monospacedDigit().frame(width: 50, alignment: .trailing)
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

/// files to hand to the share sheet (a test's PDFs)
struct SharedFiles: Identifiable {
    let id = UUID()
    let urls: [URL]
}

/// the share sheet for several files at once (AirDrop, Messages, WhatsApp, Files…)
struct ShareFiles: UIViewControllerRepresentable {
    let urls: [URL]
    func makeUIViewController(context: Context) -> UIActivityViewController { UIActivityViewController(activityItems: urls, applicationActivities: nil) }
    func updateUIViewController(_ vc: UIActivityViewController, context: Context) {}
}
