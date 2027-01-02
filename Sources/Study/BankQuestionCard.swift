import SwiftUI
import PDFKit
import NexusCore

/// One question in the bank's list shown in full, so a filtered set can be worked through without opening each one (Murtaza,
/// Dec 1: "its annoying to have to do that everytime ur solving"): its number, paper and sort, Done and Hard (tap again to take it
/// back), the question itself (cut from its board with your ink, or from its PDF when no board has it yet) which opens the board
/// at it when tapped, and under it the markscheme's part for it when Show markschemes is on. Folded, it is one line. Its own page
/// (BankQuestionView) is still one tap away for the rest (unit and type fixes, the data booklet, J and K).
struct BankQuestionCard: View {
    @Environment(NexusStore.self) private var store
    let workstreamId: String
    let r: BankRow
    /// the list is one paper's (where Back from a board comes to)
    let inPaper: String?
    let folded: Bool
    let showMs: Bool
    let fold: () -> Void
    let open: () -> Void

    @State private var mark: String?
    @State private var picture: UIImage?
    @State private var looked = false
    @State private var ms: BankLibrary.Spot?
    @State private var msLooked = false
    @State private var msPicture: UIImage?

    private var lib: BankLibrary { .shared }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            head
            // Hard: the Learn lesson for its unit, as the laptop's card has it
            if mark == "hard", let code = r.sort["topics"]?.array?.first?.string, !code.isEmpty {
                LearnTopicLink(workstreamId: workstreamId, code: code).padding(.leading, 26)
            }
            if !folded {
                if let stem = r.stem, r.paper.lowercased().hasSuffix(".pdf") { BankStem(root: store.folder, paper: r.paper, place: stem) }
                question
                RedPenPhotoButton(ask: RedPenAsk(workstreamId: workstreamId, paper: r.paper, q: r.q)).font(.nx(.callout)).foregroundStyle(Theme.accent)
                    .buttonStyle(.borderless).disabled(!lib.canWrite(store))
                if showMs { markscheme }
            }
        }
        .padding(.vertical, 4)
        .readsLearn(mark == "hard" ? store.workstream(workstreamId) : nil, store: store)
        .onChange(of: r.mark, initial: true) { _, m in mark = m }
        .task(id: folded ? "" : pictureKey) { if !folded { await draw() } }
        .task(id: showMs && !folded ? r.id : "") { if showMs && !folded { await lookUpMarkscheme() } }
    }

    // MARK: the line at the top

    private var head: some View {
        HStack(alignment: .center, spacing: 8) {
            Button(action: fold) {
                Image(systemName: folded ? "chevron.right" : "chevron.down").font(.nx(.caption, .semibold)).foregroundStyle(.secondary)
                    .frame(width: 18, height: 28)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(folded ? "Show the question" : "Fold the question")
            .accessibilityIdentifier("bank-card-fold-" + r.q)
            Button(action: open) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(BankRow.qName(r.q)).font(.nx(.callout, .semibold)).monospacedDigit()
                        Text(r.title).font(.nx(.caption)).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Text(r.meta.isEmpty ? "No unit yet" : r.meta).font(.nx(.caption)).foregroundStyle(Kit.muted).lineLimit(Device.isPhone ? 2 : 1).multilineTextAlignment(.leading)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Opens the question's page")
            .accessibilityIdentifier("bank-q-" + r.q)
            toggle("done", "Done", icon: "checkmark.circle")
            toggle("hard", "Hard", icon: "flame")
        }
    }

    /// Done or Hard, on or off (a question has one mark, so Hard takes Done's place and the other way round, as 1 2 3 do on its page).
    private func toggle(_ m: String, _ word: String, icon: String) -> some View {
        let on = mark == m
        return Button {
            mark = on ? nil : m
            lib.mark(store, workstreamId, paper: r.paper, q: r.q, on ? nil : m)
        } label: {
            // the iPhone's row keeps its width for the question: the two signs alone, a thumb wide
            Group {
                if Device.isPhone {
                    Image(systemName: on ? icon + ".fill" : icon).font(.system(size: 16, weight: .semibold)).frame(width: 38, height: 38)
                } else {
                    Label(word, systemImage: on ? icon + ".fill" : icon).font(.nx(.caption, .semibold)).labelStyle(.titleAndIcon)
                        .padding(.horizontal, 10).padding(.vertical, 6)
                }
            }
            .foregroundStyle(on ? Color.white : BankMarks.color(m))
            .background(on ? BankMarks.color(m) : BankMarks.color(m).opacity(0.12), in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
        }
        .accessibilityLabel(word)
        .sensoryFeedback(.selection, trigger: on)
        .buttonStyle(.borderless)
        .disabled(!lib.canWrite(store))
        .accessibilityValue(on ? "on" : "off")
        .accessibilityIdentifier("bank-card-\(m)-\(r.q)")
    }

    // MARK: the question

    @ViewBuilder
    private var question: some View {
        Button(action: write) {
            Group {
                if let picture {
                    Image(uiImage: picture).resizable().scaledToFit()
                        .background(Color.white)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Color.secondary.opacity(0.25), lineWidth: 1))
                } else if !looked {
                    ProgressView().frame(maxWidth: .infinity, minHeight: 90)
                } else {
                    Label("Write on it", systemImage: "pencil.and.scribble").font(.nx(.callout)).foregroundStyle(Theme.accent)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(BankRow.qName(r.q)): tap to write on it")
        .accessibilityIdentifier("bank-card-clip-" + r.q)
    }

    /// The board at the question (made from the paper the first time), and back to this list at it when the board closes.
    private func write() {
        lib.returnTo = (workstreamId, BankTarget(paper: r.paper, q: r.q, list: true, inPaper: inPaper))
        lib.lastAt = r.id
        if let p = r.place {
            // the list as it is shown: Next question on the board follows it
            let stops = (lib.shownRows[workstreamId + "|" + (inPaper ?? "")]?.rows ?? []).map { QuestionRun.Stop(paper: $0.paper, q: $0.q) }
            store.openBoard = .init(path: p.board, focus: BankQuestionView.union(p.rects),
                                    run: QuestionRun(workstream: workstreamId, stops: stops, now: .init(paper: r.paper, q: r.q)))
        } else if r.paper.lowercased().hasSuffix(".pdf") {
            store.writeOn(pdf: r.paper)
        } else {
            store.openBoard = .init(path: r.paper, focus: nil)
        }
    }

    private var pictureKey: String {
        let place = r.place.map { "\($0.board)|\($0.strokes)|\($0.rects)" } ?? ""
        return "\(r.id)|\(place)|\(r.from.map { "\($0.page) \($0.y)" } ?? "")|\(r.to.map { "\($0.page) \($0.y)" } ?? "")"
    }

    @MainActor
    private func draw() async {
        let key = pictureKey
        if let p = r.place {
            let drawn = await BankClip.board(key, root: store.folder, board: p.board, rects: p.rects, width: 900)
            guard !Task.isCancelled else { return }
            picture = drawn
        } else if let f = r.from, let t = r.to, r.paper.lowercased().hasSuffix(".pdf") {
            // the paper opened and drawn off the main thread
            let drawn = await BankClip.rememberedPDF(key, root: store.folder, path: r.paper, from: f, to: t, width: 900)
            guard !Task.isCancelled else { return }
            picture = drawn
        }
        looked = true
    }

    // MARK: the markscheme

    @ViewBuilder
    private var markscheme: some View {
        if let msPicture {
            VStack(alignment: .leading, spacing: 4) {
                Label(ms?.q.map { "Markscheme at \(BankRow.qName($0))" } ?? "Markscheme", systemImage: "checkmark.seal")
                    .font(.nx(.caption, .semibold)).foregroundStyle(Theme.accent)
                Image(uiImage: msPicture).resizable().scaledToFit()
                    .background(Color.white)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Theme.accent.opacity(0.35), lineWidth: 1))
                    .accessibilityLabel("The markscheme's part for \(BankRow.qName(r.q))")
                    .accessibilityIdentifier("bank-card-ms-" + r.q)
            }
        } else if !msLooked {
            ProgressView().frame(maxWidth: .infinity, minHeight: 44)
        } else {
            Text("No markscheme found for this question.").font(.nx(.caption)).foregroundStyle(.secondary)
                .accessibilityIdentifier("bank-card-no-ms-" + r.q)
        }
    }

    private func lookUpMarkscheme() async {
        if msLooked { return }
        let d = await lib.question(workstreamId, paper: r.paper, q: r.q, folder: store.folder)
        guard !Task.isCancelled else { return }
        ms = d?.markscheme
        if let m = ms {
            // to the next answer's start, else the rest of its page
            let to = m.to ?? (m.page, 1.0)
            let drawn = await BankClip.rememberedPDF("ms|\(m.path)|\(m.page)|\(m.y)|\(to.page)|\(to.y)", root: store.folder, path: m.path,
                                                     from: (m.page, m.y), to: to, width: 900)
            guard !Task.isCancelled else { return }
            msPicture = drawn
        }
        msLooked = true
    }
}

extension BankClip {
    @MainActor private static var pictures: [(key: String, image: UIImage)] = []

    /// A picture drawn once for the list (the last few dozen kept), drawn again only when what it shows changed.
    @MainActor
    static func remembered(_ key: String, _ make: () -> UIImage?) -> UIImage? {
        if let i = pictures.firstIndex(where: { $0.key == key }) { return pictures[i].image }
        guard let image = make() else { return nil }
        pictures.append((key, image))
        // the last few dozen, and no more than about 250 MB of them all (tall pictures add up fast: Dec 15 2026)
        while pictures.count > 60 || (pictures.count > 1 && keptBytes() > keepBytes) { pictures.removeFirst() }
        return image
    }

    /// how many bytes the kept pictures may take together
    static let keepBytes: Int = 250_000_000

    /// what the kept pictures take (width x height x 4 at their scale)
    @MainActor private static func keptBytes() -> Int {
        var n: Int = 0
        for p in pictures {
            let w: Int = Int(p.image.size.width * p.image.scale)
            let h: Int = Int(p.image.size.height * p.image.scale)
            n += w * h * 4
        }
        return n
    }

    /// Forget the list's pictures (a board was written on).
    @MainActor static func forgetPictures() { pictures = [] }

    /// A picture already kept under `key`, or nil.
    @MainActor
    static func picture(_ key: String) -> UIImage? { pictures.first(where: { $0.key == key })?.image }

    /// The key a question's place in its paper is kept under (the list's card uses the same, so either screen's drawing
    /// serves the other).
    static func paperKey(_ r: BankRow, from f: (page: Int, y: Double), to t: (page: Int, y: Double)) -> String {
        "\(r.id)||\(f.page) \(f.y)|\(t.page) \(t.y)"
    }

    /// `remembered` for part of a PDF, opened and drawn off the main thread (a paper's part can take long enough to stall
    /// the screen); the picture comes back on the main actor and is kept like the others.
    @MainActor
    static func rememberedPDF(_ key: String, root: URL, path: String, from: (page: Int, y: Double), to: (page: Int, y: Double), width: CGFloat,
                              sides: Bool = false) async -> UIImage? {
        if let i = picture(key) { return i }
        let image = await Task.detached(priority: .userInitiated) {
            let drawn = BankClip.pdf(root: root, path: path, from: from, to: to, width: width)
            return sides ? drawn.map { BankClip.trimSides($0) } : drawn
        }.value
        guard let image else { return nil }
        return remembered(key) { image }
    }

    /// Part of a PDF as a picture: from a place on one page to a place on the same or a later page (each page's part under the
    /// last), `width` points wide. A question's place in its paper before any board has it, and a markscheme's part. At most a
    /// few pages (PdfSpan: a textbook question sorted over most of the book made a picture of gigabytes and the app was ended,
    /// Dec 15 2026); a cut one ends with a line saying the rest is on its board.
    static func pdf(root: URL, path: String, from: (page: Int, y: Double), to: (page: Int, y: Double), width: CGFloat) -> UIImage? {
        guard let doc = PDFDocument(url: root.appendingPathComponent(path)), doc.pageCount > 0 else { return nil }
        let span = PdfSpan.parts(pageCount: doc.pageCount, aspect: { i in
            guard let box = doc.page(at: i)?.bounds(for: .mediaBox), box.width > 0, box.height > 0 else { return nil }
            return Double(box.height / box.width)
        }, from: from, to: to, width: Double(width))
        var parts: [(page: PDFPage, box: CGRect, a: Double, b: Double)] = []
        for p in span.parts {
            guard let page = doc.page(at: p.page) else { continue }
            parts.append((page, page.bounds(for: .mediaBox), p.top, p.bottom))
        }
        guard !parts.isEmpty else { return nil }
        let gap = CGFloat(PdfSpan.gap)
        let more: CGFloat = span.cut ? 44 : 0
        let heights = parts.map { CGFloat($0.b - $0.a) * $0.box.height * (width / $0.box.width) }
        let total = heights.reduce(0, +) + gap * CGFloat(parts.count - 1) + more
        let format = UIGraphicsImageRendererFormat()
        format.scale = 2
        let full = UIGraphicsImageRenderer(size: CGSize(width: width, height: max(1, total)), format: format).image { ctx in
            let cg = ctx.cgContext
            UIColor.white.setFill()
            cg.fill(CGRect(x: 0, y: 0, width: width, height: total))
            var y: CGFloat = 0
            for (k, p) in parts.enumerated() {
                let h = heights[k], s = width / p.box.width
                cg.saveGState()
                cg.clip(to: CGRect(x: 0, y: y, width: width, height: h))
                // the part's top at y: PDF space runs up from the page's foot
                cg.translateBy(x: 0, y: y + s * (p.box.maxY - CGFloat(p.a) * p.box.height))
                cg.scaleBy(x: s, y: -s)
                cg.translateBy(x: -p.box.minX, y: 0)
                p.page.draw(with: .mediaBox, to: cg)
                cg.restoreGState()
                y += h + gap
            }
            if span.cut {
                let words = NSAttributedString(string: "The rest of it is on its board: open it to see all of it.", attributes: [
                    .font: UIFont.italicSystemFont(ofSize: 22), .foregroundColor: UIColor.darkGray])
                words.draw(at: CGPoint(x: 16, y: total - more + 8))
            }
        }
        return trimBottom(full)
    }
}
