import SwiftUI
import PDFKit
import NexusCore

/// One question of the question bank, as the laptop's `BankQuestion.tsx` has it: its place on the paper's board (a picture of the
/// board there, ink included; tap it to write there), what it was sorted as and by whom, the markscheme at this question one tap
/// away (M), and the marks: 1 Done, 2 Hard, 3 Review later. J and K go to the next and the previous question of the paper; B keeps
/// your place in it (the bookmark Study shows). The laptop writes in a live clip of the board; here the board opens at the question.
/// Everything it shows is the laptop's backend's `bankQuestion` (BankLibrary).
struct BankQuestionView: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.horizontalSizeClass) private var size
    private let folds = PhoneFolds("bank-question")
    let workstreamId: String
    let paper: String
    @State var q: String

    @State private var showMs = false
    /// the data booklet beside the question (D), in place of the markscheme (BookletPane)
    @State private var showBook = false
    @State private var hasBooklet = false
    /// the question as the backend has it (nil while it is asked for)
    @State private var detail: BankLibrary.Question?
    @State private var loaded = false
    @State private var clip: UIImage?
    @State private var clipKey = ""
    /// counts the boards closed over this page: each may have new ink, so the picture is made again
    @State private var looks = 0

    init(workstreamId: String, paper: String, q: String) {
        self.workstreamId = workstreamId
        self.paper = paper
        _q = State(initialValue: q)
    }

    private var lib: BankLibrary { BankLibrary.shared }
    private var ms: BankLibrary.Spot? { detail?.markscheme }

    var body: some View {
        let d = detail?.q == q ? detail : nil
        let order = d?.order ?? []
        let i = order.firstIndex(of: q) ?? 0
        let bookmark = lib.bank(workstreamId)?.papers.first { $0.path == paper }?.bookmark
        Group {
            if let d {
                if size == .regular && showBook {
                    HStack(spacing: 0) {
                        page(d, order: order, i: i).frame(minWidth: 380)
                        Divider().ignoresSafeArea()
                        BookletPane(subject: workstreamId, close: { showBook = false })
                    }
                } else if size == .regular && showMs, let ms {
                    HStack(spacing: 0) {
                        page(d, order: order, i: i).frame(minWidth: 380)
                        Divider().ignoresSafeArea()
                        MarkschemePane(root: store.folder, spot: ms, close: { showMs = false })
                    }
                } else {
                    page(d, order: order, i: i)
                }
            } else if !loaded {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                EmptyNote(title: "This question isn't in the bank", detail: "The laptop may have sorted the paper again: open it from the bank.", icon: "questionmark.circle")
            }
        }
        .navigationTitle(d?.label ?? BankRow.qName(q))
        .navigationBarTitleDisplayMode(.inline)
        .phoneName(d?.label ?? BankRow.qName(q), taken: 226)
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button { go(order, i - 1) } label: { Label("Previous question", systemImage: "chevron.up") }
                    .disabled(i <= 0).keyboardShortcut("k", modifiers: []).accessibilityIdentifier("bq-prev")
                Text("\(i + 1) of \(order.count)").font(.nx(.callout)).foregroundStyle(.secondary).monospacedDigit()
                    .accessibilityIdentifier("bq-count")
                Button { go(order, i + 1) } label: { Label("Next question", systemImage: "chevron.down") }
                    .disabled(i >= order.count - 1).keyboardShortcut("j", modifiers: []).accessibilityIdentifier("bq-next")
                Button { keepPlace() } label: { Label("Keep my place", systemImage: bookmark == q ? "bookmark.fill" : "bookmark") }
                    .keyboardShortcut("b", modifiers: []).accessibilityIdentifier("bq-bookmark")
            }
        }
        .sheet(isPresented: Binding(get: { showMs && size != .regular && ms != nil }, set: { if !$0 { showMs = false } })) {
            if let ms {
                NavigationStack {
                    MarkschemePane(root: store.folder, spot: ms, close: { showMs = false })
                }
                .presentationDetents([.medium, .large])
            }
        }
        .sheet(isPresented: Binding(get: { showBook && size != .regular }, set: { if !$0 { showBook = false } })) {
            BookletPane(subject: workstreamId, close: { showBook = false })
                .presentationDetents([.medium, .large])
                .presentationBackgroundInteraction(.enabled(upThrough: .medium))
        }
        .task(id: "\(q)|\(lib.version)") {
            let got = await lib.question(workstreamId, paper: paper, q: q, folder: store.folder)
            guard !Task.isCancelled, got == nil || got?.q == q else { return }
            detail = got
            loaded = true
            // it is in: the "Opening…" sign for it goes (BankView's show, OpeningSign.swift)
            BoardOpening.shared.done(BoardOpening.questionKey(paper, q))
        }
        .task { hasBooklet = !BookletShelf.list(store, first: workstreamId).isEmpty }
        .task(id: "\(q)|\(placeKey(d))|\(clip == nil)|\(looks)") { await renderClip(d) }
        .studyRefresh(store)
        .task { lib.refresh(workstreamId, store: store) }
        .onAppear { lib.returnTo = nil; followBoard() }
        // on the iPhone the board covers this page, which stays: back here, nothing to go back to
        .onChange(of: store.openBoard == nil) { _, closed in
            if closed {
                lib.returnTo = nil
                followBoard()
                BankClip.forget()
                BankClip.forgetPictures()
                clipKey = ""
                looks += 1
                lib.refresh(workstreamId, store: store)
            }
        }
    }

    @ViewBuilder
    private func page(_ d: BankLibrary.Question, order: [String], i: Int) -> some View {
        let r = d.row
        let place = d.place
        let mark = d.mark
        let facts = d.facts
        List {
            Section {
                VStack(alignment: .leading, spacing: 4) {
                    Text(r.topics.isEmpty ? "No unit yet" + (r.meta.isEmpty ? "" : " · " + r.meta) : r.meta)
                        .font(.nx(.callout, .medium))
                    Text(Self.sortedBy(r)).font(.nx(.caption)).foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("bq-facts")
                if let via = d.markVia, let m = mark, let cut = via.range(of: "#", options: .backwards) {
                    // marked on another copy of this question: the mark is shared, the working is there
                    let vp = String(via[..<cut.lowerBound]), vq = String(via[cut.upperBound...])
                    let where_ = ((vp as NSString).lastPathComponent as NSString).deletingPathExtension + " " + BankRow.qName(vq)
                    let said = "\(BankRow.markWord[m] ?? m) on \(where_): your working is there"
                    NavigationLink {
                        BankQuestionView(workstreamId: workstreamId, paper: vp, q: vq)
                    } label: {
                        Label(said, systemImage: "checkmark.circle").font(.nx(.callout))
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(said)
                    .accessibilityAddTraits(.isButton)
                    .accessibilityIdentifier("bq-via")
                }
                if let same = r.same {
                    // a repeat (bank sort's repeats): one tap to the question it repeats, whose markscheme this one uses
                    let name = "Already in your bank as " + ((same.paper as NSString).lastPathComponent as NSString).deletingPathExtension + " " + BankRow.qName(same.q)
                    NavigationLink {
                        BankQuestionView(workstreamId: workstreamId, paper: same.paper, q: same.q)
                    } label: {
                        Label(name, systemImage: "link").font(.nx(.callout))
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(name)
                    .accessibilityAddTraits(.isButton)
                    .accessibilityIdentifier("bq-same")
                }
                if facts["kind"]?.string == "class" {
                    Button { store.openBoard = .init(path: paper, focus: nil) } label: {
                        Label {
                            Text("From \(facts["from"]?.string ?? BankRow.boardName(paper))" + (facts["classDate"]?.string.map { ", class \($0)" } ?? "")
                                 + (facts["course"]?.string.map { " · \($0)" } ?? ""))
                        } icon: { Image(systemName: "rectangle.on.rectangle") }
                        .font(.nx(.callout))
                    }
                    .accessibilityIdentifier("bq-from")
                }
            }
            Section {
                if let stem = r.stem, paper.lowercased().hasSuffix(".pdf") {
                    BankStem(root: store.folder, paper: paper, place: stem)
                        .listRowInsets(EdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 8))
                }
                if let place {
                    Button { writeHere(place) } label: {
                        Group {
                            if let clip {
                                Image(uiImage: clip).resizable().scaledToFit()
                                    .background(Color.white)
                                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                            } else {
                                ProgressView().frame(maxWidth: .infinity, minHeight: 120)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    .listRowInsets(EdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 8))
                    .accessibilityLabel("The question on its board: tap to write there")
                    .accessibilityIdentifier("bq-clip")
                    Button { writeHere(place) } label: { Label("Write on it", systemImage: "pencil.and.scribble") }
                        .accessibilityIdentifier("bq-board")
                    // as the laptop's Solve full screen (F): the whole screen is the board, the question across its width
                    Button { writeHere(place, solve: true) } label: {
                        Label("Solve full screen", systemImage: "arrow.up.left.and.arrow.down.right")
                    }
                    .keyboardShortcut("f", modifiers: [])
                    .accessibilityIdentifier("bq-solve")
                } else if paper.lowercased().hasSuffix(".pdf") {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("This paper has no board yet.").font(.nx(.callout)).foregroundStyle(.secondary)
                        Button { store.writeOn(pdf: paper) } label: { Label("Write on it", systemImage: "pencil.and.scribble") }
                            .mainButton().tint(Theme.accent)
                            .accessibilityIdentifier("bq-write")
                    }
                    .padding(.vertical, 4)
                }
            } header: {
                SectionTitle(title: place.map { $0.strokes > 0 ? "On its board · \(BankView.plural($0.strokes, "stroke"))" : "On its board" } ?? "The question")
            }
            Section {
                HStack(spacing: 8) {
                    ForEach(Array(BankRow.marks.enumerated()), id: \.element) { k, m in
                        // the same one again takes it back
                        Button { lib.mark(store, workstreamId, paper: paper, q: q, mark == m ? nil : m) } label: {
                            HStack(spacing: 6) {
                                // the key that does it: an iPhone has no keys, and the number pushed "Review later" out of its button
                                if !Device.isPhone {
                                    Text("\(k + 1)").font(.nx(.caption, .semibold)).padding(.horizontal, 5).padding(.vertical, 1)
                                        .background(.quaternary, in: RoundedRectangle(cornerRadius: 4))
                                }
                                Text(BankRow.markWord[m] ?? m).font(.nx(.callout, .medium)).lineLimit(1).minimumScaleFactor(0.75)
                            }
                            .padding(.horizontal, 6)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 9)
                            .foregroundStyle(mark == m ? Color.white : Color.primary)
                            .background(mark == m ? BankMarks.color(m) : Kit.hover, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }
                        .buttonStyle(.borderless)
                        .keyboardShortcut(KeyEquivalent(Character(String(k + 1))), modifiers: [])
                        .disabled(!lib.canWrite(store))
                        .accessibilityAddTraits(mark == m ? .isSelected : [])
                        .accessibilityIdentifier("bq-" + m)
                    }
                }
                .listRowInsets(EdgeInsets(top: 8, leading: 10, bottom: 8, trailing: 10))
                RedPenPhotoButton(ask: RedPenAsk(workstreamId: workstreamId, paper: paper, q: q)).disabled(!lib.canWrite(store))
                if mark == "hard" {
                    WhyPick(workstreamId: workstreamId, paper: paper, q: q, why: d.why)
                }
                if let ms {
                    Button { showMs.toggle(); if showMs { showBook = false } } label: {
                        Label(showMs ? "Hide the markscheme" : "Markscheme" + (ms.q.map { " at \(BankRow.qName($0))" } ?? ""), systemImage: "checkmark.seal")
                    }
                    .keyboardShortcut("m", modifiers: [])
                    .accessibilityIdentifier("bq-ms")
                } else {
                    Text("No markscheme found for this paper.").font(.nx(.callout)).foregroundStyle(.secondary)
                }
                // as the laptop's Data booklet (D): this subject's IB data booklet, or another subject's, beside the question
                if hasBooklet {
                    Button { showBook.toggle(); if showBook { showMs = false } } label: {
                        Label(showBook ? "Hide the data booklet" : "Data booklet", systemImage: "book.pages")
                    }
                    .keyboardShortcut("d", modifiers: [])
                    .accessibilityIdentifier("bq-booklet")
                }
            } header: {
                SectionTitle(title: "How did it go?")
            } footer: {
                if let m = mark, let at = d.markedAt { Text("\(BankRow.markWord[m] ?? m), \(BankView.when(at)). Tap it again to take it back.") }
            }
            Section {
                BankAsk(paper: paper, title: BoardOpening.name(paper), q: q, unit: r.topics.first, marks: r.marks ?? 0, marked: mark == "done" || mark == "hard")
            }
            Section {
                if folds.shows("fix", size, startsOpen: false) { fixRows(r) }
            } header: {
                FoldTitle("Sorted wrong? Change it", held: folds("fix", startsOpen: false))
            } footer: {
                if folds.shows("fix", size, startsOpen: false) { Text("Your change is kept when the laptop sorts the paper again.") }
            }
        }
        .contentMargins(.bottom, Device.isPhone ? PhonePlus.room : 0, for: .scrollContent)
        .listStyle(.insetGrouped)
    }

    @ViewBuilder
    private func fixRows(_ r: BankRow) -> some View {
        let b = lib.bank(workstreamId)
        Picker("Unit", selection: Binding(get: { r.topics.first ?? "" }, set: { u in
            lib.fix(store, workstreamId, paper: paper, q: q, [("topics", u.isEmpty ? nil : JSONValue.array([.string(u)]))])
        })) {
            Text(r.fixed.contains("topics") ? "As sorted" : (r.topics.first.map { "\($0) (as sorted)" } ?? "None")).tag("")
            ForEach(b?.units ?? [], id: \.code) { u in Text("\(u.code) \(u.title)").tag(u.code) }
        }
        .disabled(!lib.canWrite(store))
        .accessibilityIdentifier("bq-fix-unit")
        Picker("Type", selection: Binding(get: { r.type }, set: { t in lib.fix(store, workstreamId, paper: paper, q: q, [("type", .string(t))]) })) {
            ForEach(b?.types ?? BankRow.types, id: \.self) { t in Text(BankRow.typeWord[t] ?? t).tag(t) }
        }
        .disabled(!lib.canWrite(store))
        .accessibilityIdentifier("bq-fix-type")
    }

    static func sortedBy(_ r: BankRow) -> String {
        if r.by == "repeat" { return "Not sorted again: the same question is already in your bank" + (r.fixed.isEmpty ? "" : ", changed by you") }
        let by = ["decider": "the decision model", "claude": "Claude", "decider+claude": "the decision model and Claude", "none": "nobody yet"][r.by] ?? r.by
        var s = "Sorted by \(by)"
        if let sure = r.sure, r.by != "claude" { s += " (\(Int((sure * 100).rounded()))% sure)" }
        if !r.fixed.isEmpty { s += ", changed by you" }
        return s
    }

    // MARK: actions

    private func go(_ order: [String], _ to: Int) {
        guard order.indices.contains(to) else { return }
        clip = nil
        q = order[to]
    }

    private func keepPlace() {
        lib.bookmark(store, workstreamId, paper: paper, q: q)
        let name = ((paper as NSString).lastPathComponent as NSString).deletingPathExtension
        store.toast = .init(message: "Your place in \(name) is \(BankRow.qName(q)).")
    }

    /// The board, opened at the question (and back to this question when it closes). `solve`: full screen, the question across
    /// the width with room under it, as the laptop's Solve full screen.
    private func writeHere(_ place: BankLibrary.Place, solve: Bool = false) {
        lib.returnTo = (workstreamId, BankTarget(paper: paper, q: q))
        NavTrace.note("write here \(q)")
        lib.movedTo = nil
        let run = QuestionRun(workstream: workstreamId, stops: (detail?.order ?? []).map { .init(paper: paper, q: $0) }, now: .init(paper: paper, q: q))
        store.openBoard = .init(path: place.board, focus: Self.union(place.rects), solve: solve, run: run)
    }

    /// On the board he went on to another question of this paper: this page goes on to it too.
    private func followBoard() {
        guard store.openBoard == nil, let m = lib.movedTo else { return }
        lib.movedTo = nil
        if m.paper == paper, m.q != q { clip = nil; q = m.q }
    }

    static func union(_ rects: [[Double]]) -> CGRect? {
        rects.map { CGRect(x: $0[0], y: $0[1], width: $0[2] - $0[0], height: $0[3] - $0[1]) }.reduce(CGRect?.none) { a, r in a.map { $0.union(r) } ?? r }
    }

    private func placeKey(_ d: BankLibrary.Question?) -> String {
        guard let p = d?.place else { return "" }
        return "\(p.board)|\(p.strokes)|\(p.rects)"
    }

    /// The question's place on its board as a picture: the printout's pages there with the ink, each part of the place under the last.
    private func renderClip(_ d: BankLibrary.Question?) async {
        let key = placeKey(d)
        guard let d, let place = d.place else { return }
        if key != clipKey || clip == nil {
            let drawn = await BankClip.board(key, root: store.folder, board: place.board, rects: place.rects, width: 900)
            guard !Task.isCancelled else { return }
            clipKey = key
            clip = drawn
            if drawn != nil { return } // (the picture in starts this again, for the next one)
        }
        // the next question's picture made ready while he reads this one
        guard clip != nil, let i = d.order.firstIndex(of: d.q), i + 1 < d.order.count,
              let next = await lib.question(workstreamId, paper: paper, q: d.order[i + 1], folder: store.folder), let p = next.place,
              !Task.isCancelled else { return }
        _ = await BankClip.board(placeKey(next), root: store.folder, board: p.board, rects: p.rects, width: 900)
    }
}

/// A picture of part of a board (BoardExport's drawing: the printouts from the PDF, the items, the ink).
enum BankClip {
    @MainActor private static var cached: (path: String, board: BoardController)?

    /// The picture made off the main thread (BoardPictures), kept under `key`. Only what the board's views have to draw (a picture,
    /// a shape or typed text on the question) comes back here for it, the board itself still read on another thread.
    @MainActor
    static func board(_ key: String, root: URL, board path: String, rects: [[Double]], width: CGFloat) async -> UIImage? {
        if let i = picture(key) { return i }
        switch await BoardPictures.shared.picture(root: root, board: path, rects: boxes(rects), width: width) {
        case .image(let i): return remembered(key) { i }
        case .nothing: return nil
        case .needsViews:
            var read: BoardRead?
            if cached?.path != path || cached?.board.root != root {
                let url = root.appendingPathComponent(path, isDirectory: true), mark = MarkView.size
                read = await Task.detached(priority: .userInitiated) { BoardController.read(url, pad: 1200, markSize: mark) }.value
            }
            guard !Task.isCancelled else { return nil }
            return remembered(key) { image(root: root, board: path, rects: rects, width: width, read: read) }
        }
    }

    private static func boxes(_ rects: [[Double]]) -> [CGRect] {
        rects.map { CGRect(x: $0[0], y: $0[1], width: $0[2] - $0[0], height: $0[3] - $0[1]) }.filter { $0.width > 1 && $0.height > 1 }
    }

    /// The picture from a board opened out of sight (`board` asks for it only when it has to).
    @MainActor
    static func image(root: URL, board path: String, rects: [[Double]], width: CGFloat, read: BoardRead? = nil) -> UIImage? {
        let rs = boxes(rects)
        guard let widest = rs.map(\.width).max() else { return nil }
        let b: BoardController
        if let c = cached, c.path == path, c.board.root == root {
            b = c.board
        } else {
            b = BoardController(root: root, path: path, focus: nil)
            b.replay = true // read-only, nothing logged
            b.readAlready = read
            b.view.frame = CGRect(x: 0, y: 0, width: 1024, height: 768)
            b.view.layoutIfNeeded()
            b.poll?.invalidate()
            cached = (path, b)
        }
        let k = width / widest
        let gap: CGFloat = 10
        let total = rs.reduce(0) { $0 + $1.height * k } + gap * CGFloat(max(0, rs.count - 1))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 2
        let full = UIGraphicsImageRenderer(size: CGSize(width: width, height: max(1, total)), format: format).image { ctx in
            var y: CGFloat = 0
            for r in rs {
                let h = r.height * k
                let page = CGRect(x: 0, y: 0, width: r.width * k, height: h)
                ctx.cgContext.saveGState()
                ctx.cgContext.translateBy(x: 0, y: y)
                ctx.cgContext.clip(to: page)
                BoardExport.draw(b, r, in: ctx.cgContext, k: k, page: page)
                ctx.cgContext.restoreGState()
                y += h + gap
            }
        }
        return trimBottom(full)
    }

    /// The picture without the blank paper under what is there (the last question of a page runs to the page's foot), keeping a
    /// little margin.
    static func trimBottom(_ image: UIImage) -> UIImage {
        guard let cg = image.cgImage, cg.width > 0, cg.height > 0 else { return image }
        let w = cg.width, h = cg.height
        var px = [UInt8](repeating: 0, count: w * h * 4)
        let drawn = px.withUnsafeMutableBytes { buf -> Bool in
            guard let ctx = CGContext(data: buf.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            ctx.setFillColor(UIColor.white.cgColor)
            ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard drawn else { return image }
        // the bitmap's first row is the picture's top; the last row with anything darker than near-white is its foot
        var last = -1
        for row in stride(from: h - 1, through: 0, by: -1) {
            let base = row * w * 4
            var ink = false
            for x in stride(from: 0, to: w, by: 2) where px[base + x * 4] < 235 || px[base + x * 4 + 1] < 235 || px[base + x * 4 + 2] < 235 {
                ink = true
                break
            }
            if ink { last = row; break }
        }
        let keep = min(h, max(last + Int(40 * image.scale), Int(120 * image.scale)))
        guard last >= 0, keep < h - Int(20 * image.scale), let cut = cg.cropping(to: CGRect(x: 0, y: 0, width: w, height: keep)) else { return image }
        return UIImage(cgImage: cut, scale: image.scale, orientation: .up)
    }

    /// The picture without the paper's blank side margins, for the iPhone, where a whole page's width makes its words tiny. Never under
    /// `least` of the width, so a short question isn't blown up.
    static func trimSides(_ image: UIImage, least: Double = 0.62) -> UIImage {
        guard let cg = image.cgImage, cg.width > 0, cg.height > 0 else { return image }
        // looked at small and grey: only where the ink starts and stops matters
        let w = 450
        let h = max(1, cg.height * w / cg.width)
        var px = [UInt8](repeating: 255, count: w * h)
        let drawn = px.withUnsafeMutableBytes { buf -> Bool in
            guard let ctx = CGContext(data: buf.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w,
                                      space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            let all = CGRect(x: 0, y: 0, width: w, height: h)
            ctx.setFillColor(gray: 1, alpha: 1)
            ctx.fill(all)
            ctx.draw(cg, in: all)
            return true
        }
        guard drawn else { return image }
        var first = w
        var last = -1
        for row in 0..<h {
            let base = row * w
            for x in 0..<w where px[base + x] < 225 {
                if x < first { first = x }
                if x > last { last = x }
            }
        }
        guard last > first else { return image }
        let pad = 14
        let left = max(0, first - pad)
        let wide = max(last + pad - left, Int(Double(w) * least))
        let right = min(w, left + wide)
        guard right - left < w - 10 else { return image }
        let k = Double(cg.width) / Double(w)
        let part = CGRect(x: Double(left) * k, y: 0, width: Double(right - left) * k, height: Double(cg.height))
        guard let cut = cg.cropping(to: part.integral) else { return image }
        return UIImage(cgImage: cut, scale: image.scale, orientation: .up)
    }

    /// Forget the board read for pictures (a board written on since shows its new ink).
    @MainActor static func forget() { cached = nil }
}

/// The markscheme at a question: its PDF, scrolled to where the answer starts.
struct MarkschemePane: View {
    let root: URL
    let spot: BankLibrary.Spot
    let close: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Label(spot.q.map { "Markscheme at \(BankRow.qName($0))" } ?? "Markscheme", systemImage: "checkmark.seal")
                    .font(.nx(.callout, .semibold))
                Spacer()
                Button(action: close) { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Close the markscheme")
            }
            .padding(.horizontal, 14).padding(.vertical, 10)
            PdfSpotView(url: root.appendingPathComponent(spot.path), page: spot.page, y: spot.y)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("bq-ms-pane")
    }
}

/// A PDF shown from a place: a page and how far down it.
struct PdfSpotView: UIViewRepresentable {
    let url: URL
    let page: Int
    let y: Double

    final class Coordinator { var shown = "" }
    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> PDFView {
        let v = PDFView()
        v.autoScales = true
        v.displayMode = .singlePageContinuous
        v.displayDirection = .vertical
        v.backgroundColor = Kit.ui.rests
        return v
    }

    func updateUIView(_ v: PDFView, context: Context) {
        let key = "\(url.path)|\(page)|\(y)"
        guard context.coordinator.shown != key else { return }
        context.coordinator.shown = key
        if v.document?.documentURL != url { v.document = PDFDocument(url: url) }
        guard let p = v.document?.page(at: page) else { return }
        let box = p.bounds(for: .mediaBox)
        let at = CGPoint(x: box.minX, y: min(box.maxY, box.maxY - CGFloat(y) * box.height + 24))
        DispatchQueue.main.async { v.go(to: PDFDestination(page: p, at: at)) }
    }
}

/// Why a Hard question lost marks: a tap for the reason, kept on its mark (the laptop's `Why.tsx`); Cram names the commonest.
struct WhyPick: View {
    @Environment(NexusStore.self) private var store
    let workstreamId: String
    let paper: String
    let q: String
    let why: String?
    @State private var picked: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Why did it lose marks?").font(.nx(.callout)).foregroundStyle(.secondary)
            FlowRow(spacing: 6) { buttons }
        }
        .padding(.vertical, 4)
        .onAppear { picked = why }
        .onChange(of: why) { _, w in picked = w }
    }

    private var buttons: some View {
        ForEach(BankLibrary.whys, id: \.id) { w in
            let on = picked == w.id
            Button {
                let to: String? = on ? nil : w.id
                picked = to
                BankLibrary.shared.why(store, workstreamId, paper: paper, q: q, to)
            } label: {
                Text(w.word).font(.nx(.callout, .medium)).lineLimit(1)
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .foregroundStyle(on ? Color.white : Color.primary)
                    .background(on ? BankMarks.color("hard") : Kit.hover, in: Capsule())
            }
            .buttonStyle(.borderless)
            .disabled(!BankLibrary.shared.canWrite(store))
            .accessibilityAddTraits(on ? .isSelected : [])
            .accessibilityIdentifier("why-" + w.id)
        }
    }
}
