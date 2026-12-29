import CoreText
import NexusCore
import PDFKit
import SwiftUI

/// A PDF being translated in its own layout (the laptop's Beside.tsx and translator.ts). The laptop's code in PdfEngine finds the
/// paragraphs, says what to ask and sets the answers in their places; Claude is asked from here, and each page comes back as a PDF
/// page. Ten pages first in a PDF over 30, the rest when asked; what was translated before Stop stays.
@MainActor
@Observable
final class PdfTranslation {
    let language: String
    var pages = 0
    var of = 0
    var running = false
    /// the loop below is still ending (an answer asked for before Stop is on its way): nothing new starts until it has
    var ending = false
    var trouble: String?
    var missing = 0
    /// the translated half: a page that isn't translated yet says so
    let doc = PDFDocument()
    var tick = 0
    /// the page he is on, from 1
    @ObservationIgnored var near = 1
    @ObservationIgnored private let key = UUID().uuidString
    @ObservationIgnored private var closed = false

    static let languages = ["English", "Spanish", "French", "German", "Hindi", "Urdu", "Arabic", "Chinese", "Japanese", "Korean", "Portuguese", "Italian"]

    init(_ language: String, of tab: PdfTab) {
        self.language = language
        near = tab.page + 1
        guard let d = tab.doc else { return }
        of = d.pageCount
        for i in 0..<d.pageCount { doc.insert(PdfWaitingPage(like: d.page(at: i)), at: i) }
    }

    var done: Bool { pages >= of && of > 0 }

    func start(_ tab: PdfTab) async {
        guard let data = tab.bytes() else { trouble = "Nexus couldn't read this PDF."; return }
        running = true
        do {
            _ = try await PdfEngine.shared.call("trStart", [key, data.base64EncodedString(), language, tab.name, near], within: 180)
            await loop()
        } catch { failed(error) }
    }

    func more() async {
        guard !running, !ending else { return }
        running = true
        trouble = nil
        do {
            _ = try await PdfEngine.shared.call("trMore", [key, near])
            await loop()
        } catch { failed(error) }
    }

    func stop() {
        guard running else { return }
        running = false
        Task { _ = try? await PdfEngine.shared.call("trStop", [key]) }
    }

    func close() {
        closed = true
        running = false
        Task { _ = try? await PdfEngine.shared.call("trEnd", []) }
    }

    /// the whole PDF with what is translated so far, to save
    func whole() async throws -> Data {
        let r = try await PdfEngine.shared.call("trWhole", [key], within: 240)
        guard let s = r["pdf"] as? String, let d = Data(base64Encoded: s) else { throw PdfEngine.Failure(message: "Nexus couldn't write the translation.") }
        return d
    }

    private func failed(_ e: Error) {
        running = false
        ending = false
        if !closed { trouble = e.localizedDescription }
    }

    private func loop() async {
        ending = true
        defer { ending = false }
        do {
            while !closed {
                let r = try await PdfEngine.shared.call("trStep", [key], within: 180)
                for p in r["fresh"] as? [Int] ?? [] where !closed { try await bring(p) }
                pages = r["pages"] as? Int ?? pages
                missing = r["missing"] as? Int ?? 0
                guard let ask = r["ask"] as? [String: Any], let prompt = ask["prompt"] as? String, let system = ask["system"] as? String else {
                    running = false
                    trouble = r["trouble"] as? String
                    return
                }
                do {
                    let text = try await PdfTClaude.ask(system, prompt, maxTokens: 12000)
                    if closed { return }
                    _ = try await PdfEngine.shared.call("trGive", [key, text, near])
                } catch {
                    if closed { return }
                    _ = try await PdfEngine.shared.call("trFail", [key, error.localizedDescription])
                }
            }
        } catch { failed(error) }
    }

    private func bring(_ p: Int) async throws {
        let r = try await PdfEngine.shared.call("trPage", [key, p], within: 180)
        guard let s = r["pdf"] as? String, let d = Data(base64Encoded: s), let one = PDFDocument(data: d), let page = one.page(at: 0)?.copy() as? PDFPage,
              p >= 1, p <= doc.pageCount else { return }
        // (put in before the old one goes, so a PDF of one page is never empty)
        doc.insert(page, at: p)
        doc.removePage(at: p - 1)
        tick += 1
    }
}

/// a page that isn't translated yet: its shape, with that said in the middle
final class PdfWaitingPage: PDFPage {
    init(like p: PDFPage?) {
        super.init()
        let b = p?.bounds(for: .cropBox) ?? CGRect(x: 0, y: 0, width: 595, height: 842)
        let turned = (p?.rotation ?? 0) % 180 != 0
        let size = turned ? CGSize(width: b.height, height: b.width) : b.size
        let box = CGRect(origin: .zero, size: size)
        setBounds(box, for: .mediaBox)
        setBounds(box, for: .cropBox)
    }

    override func draw(with box: PDFDisplayBox, to context: CGContext) {
        let b = bounds(for: box)
        context.saveGState()
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fill(b)
        let words = NSAttributedString(string: "Not translated yet", attributes: [
            NSAttributedString.Key(kCTFontAttributeName as String): CTFontCreateWithName("Helvetica" as CFString, 16, nil),
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(red: 0.55, green: 0.55, blue: 0.52, alpha: 1),
        ])
        let line = CTLineCreateWithAttributedString(words)
        let w = CTLineGetTypographicBounds(line, nil, nil, nil)
        context.textMatrix = .identity
        context.textPosition = CGPoint(x: b.midX - CGFloat(w) / 2, y: b.midY)
        CTLineDraw(line, context)
        context.restoreGState()
    }
}

/// The translation on the screen: on the iPad the original and the translated page side by side, scrolling and zooming together; on
/// the iPhone one page with a switch between the two.
struct PdfTranslationScreen: View {
    let tab: PdfTab
    let language: String
    let close: () -> Void
    @State private var job: PdfTranslation?
    @State private var link = PdfLink(same: true)
    @State private var share = 0.5
    @State private var translated = true
    @State private var saving = false
    @State private var said: String?
    @State private var bad = false

    var body: some View {
        VStack(spacing: 0) {
            head
            Divider()
            if let job {
                state(job)
                if Device.isPhone { one(job) } else { two(job) }
            } else {
                Spacer()
            }
        }
        .background(Kit.page)
        .task {
            guard job == nil else { return }
            let j = PdfTranslation(language, of: tab)
            job = j
            await j.start(tab)
        }
        .onDisappear { job?.close() }
    }

    private var head: some View {
        HStack(spacing: 10) {
            Button { close() } label: { Image(systemName: "chevron.left").font(.nx(.body, .semibold)).frame(width: 36, height: 36) }
                .accessibilityLabel("Back to the PDF")
                .accessibilityIdentifier("pdf-beside-close")
            Text(Device.isPhone ? language : "\(tab.name) in \(language)").font(.nx(.headline)).lineLimit(1)
            Spacer(minLength: 4)
            if let job {
                if job.running {
                    Button("Stop") { job.stop() }.softButton().accessibilityIdentifier("pdf-beside-stop")
                } else if !job.done || job.missing > 0 {
                    Button(job.trouble != nil || job.done ? "Try again" : "Translate the rest") {
                        near(job)
                        Task { await job.more() }
                    }
                    .softButton()
                    .disabled(job.ending)
                    .accessibilityIdentifier("pdf-beside-go")
                }
                Button("Save as PDF") { save(job) }
                    .softButton()
                    .disabled(job.pages == 0 || saving)
                    .accessibilityIdentifier("pdf-beside-save")
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Kit.rests)
    }

    @ViewBuilder private func state(_ job: PdfTranslation) -> some View {
        let words = line(job)
        if !words.isEmpty {
            HStack(spacing: 8) {
                if job.running || saving { ProgressView().controlSize(.small) }
                Text(words).font(.nx(.footnote)).foregroundStyle(job.trouble != nil || bad ? Color.red : Kit.muted)
                    .accessibilityIdentifier("pdf-beside-state")
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
        }
    }

    private func line(_ job: PdfTranslation) -> String {
        if saving { return "Writing the PDF…" }
        if let t = job.trouble { return "Stopped: \(t)" }
        if job.running { return job.of > 1 ? "Claude is translating… \(job.pages) of \(job.of) pages done" : "Claude is translating…" }
        if let said { return said }
        if !job.done { return "\(job.pages) of \(job.of) pages translated" }
        return job.missing > 0 ? "No translation came back for \(job.missing) of its paragraphs: they keep their own words" : ""
    }

    private func two(_ job: PdfTranslation) -> some View {
        GeometryReader { g in
            HStack(spacing: 0) {
                PdfReader(doc: tab.doc, page: tab.page, link: link, half: .left, id: "pdf-beside-original")
                    .frame(width: max(120, (g.size.width - 16) * share))
                PdfDivider(share: $share, whole: g.size.width)
                PdfReader(doc: job.doc, page: tab.page, link: link, half: .right, tick: job.tick, id: "pdf-beside-translated")
            }
        }
        .ignoresSafeArea(.container, edges: .bottom)
    }

    private func one(_ job: PdfTranslation) -> some View {
        VStack(spacing: 0) {
            Picker("Show", selection: $translated) {
                Text("Original").tag(false)
                Text("Translation").tag(true)
            }
            .pickerStyle(.segmented)
            .padding(8)
            .accessibilityIdentifier("pdf-beside-switch")
            // both are kept, so the switch stays at the same place
            ZStack {
                PdfReader(doc: tab.doc, page: tab.page, link: link, half: .left, id: "pdf-beside-original")
                    .opacity(translated ? 0 : 1).allowsHitTesting(!translated).accessibilityHidden(translated)
                PdfReader(doc: job.doc, page: tab.page, link: link, half: .right, tick: job.tick, id: "pdf-beside-translated")
                    .opacity(translated ? 1 : 0).allowsHitTesting(translated).accessibilityHidden(!translated)
            }
            .ignoresSafeArea(.container, edges: .bottom)
        }
    }

    private func near(_ job: PdfTranslation) { job.near = (link.page ?? tab.page) + 1 }

    private func save(_ job: PdfTranslation) {
        saving = true
        bad = false
        Task {
            defer { saving = false }
            do {
                let data = try await job.whole()
                said = PdfTOut.deliver([("\(tab.name) (\(job.language)).pdf", data)], tab: tab).words
            } catch {
                bad = true
                said = error.localizedDescription
            }
        }
    }
}
