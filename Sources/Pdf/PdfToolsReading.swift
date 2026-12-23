import AVFoundation
import NexusCore
import PDFKit
import SwiftUI
import UniformTypeIdentifiers

/// Nexus PDF's Claude and reading tools on the iPad and iPhone (the laptop's desktop/src/pdf/Reading.tsx): Ask Claude with the
/// pages it used, translate, flashcards, read aloud with each word marked on the page, a reading view, compare, and the
/// accessibility check. Claude goes through the app's one ClaudeClient (plan or API, as set); UI tests get ClaudeDemo's replies.
enum PdfTClaude {
    static let askSystem = "You answer questions about PDFs for a student. Answer from the pages given, briefly and plainly. After each point, say the page it came from as [p. N]. If the pages don't say, say so."
    static let translateSystem = "You translate PDFs. Translate the text you are given into the language asked for, keeping its paragraphs and headings. Give only the translation."
    static let cardsSystem = "You make flashcards from PDFs. Write 8 to 15 cards for the key ideas, one a line, as: question — answer. Nothing else."

    @MainActor
    static func ask(_ system: String, _ prompt: String, maxTokens: Int = 2048) async throws -> String {
        let req = ClaudeRequest(model: "sonnet", system: system, messages: [.user(prompt)], maxTokens: maxTokens, job: "Nexus PDF")
        let r = ClaudeDemo.active ? await ClaudeDemo.stream(req, onText: { _ in }) : try await ClaudeClient.shared.stream(req, onText: { _ in })
        return r.text
    }

    /// the pages an answer names ("[p. 3]", "[p. 2, 5]"), first to last
    static func cited(_ text: String) -> [Int] {
        guard let re = try? NSRegularExpression(pattern: #"\[p\.\s*([\d,\s-]+)\]"#) else { return [] }
        var out: [Int] = []
        let ns = text as NSString
        for m in re.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            for part in ns.substring(with: m.range(at: 1)).split(whereSeparator: { $0 == "," || $0 == " " || $0 == "-" }) {
                if let n = Int(part), n > 0, !out.contains(n) { out.append(n) }
            }
        }
        return out.sorted()
    }
}

struct PdfTAskView: View {
    let tab: PdfTab
    let close: () -> Void
    @State private var question = ""
    @State private var answer = ""
    @State private var busy = false
    @State private var problem: String?
    @State private var others: [(name: String, text: String)] = []
    @State private var adding = false

    private var reads: String {
        if others.isEmpty { return "Claude reads this PDF's text (a scan needs Recognise text first)." }
        let names: [String] = others.map { $0.name }
        return "Claude also reads " + names.joined(separator: ", ") + "."
    }

    var body: some View {
        Form {
            Section {
                TextField("Ask about this PDF", text: $question, axis: .vertical)
                    .accessibilityIdentifier("pdf-ask-question")
                    .onSubmit { run(question) }
                HStack {
                    Button("Ask") { run(question) }
                        .disabled(question.trimmingCharacters(in: .whitespaces).isEmpty || busy)
                        .accessibilityIdentifier("pdf-ask-go")
                    Spacer()
                    Button("Summarise it") { run("Summarise this PDF: its main points, each with its page.") }
                        .disabled(busy)
                        .accessibilityIdentifier("pdf-ask-summary")
                }
                .buttonStyle(.borderless)
            } footer: {
                Text(reads)
            }
            if busy { Section { PdfTBusy(text: "Claude is reading…") } }
            if let problem { Section { PdfTResult(text: problem, bad: true) } }
            if !answer.isEmpty {
                Section("Answer") {
                    Text(answer)
                        .font(.nx(.body))
                        .textSelection(.enabled)
                        .accessibilityIdentifier("pdf-ask-answer")
                    let pages = PdfTClaude.cited(answer).filter { $0 <= tab.pageCount }
                    if !pages.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack {
                                ForEach(pages, id: \.self) { n in
                                    Button("Page \(n)") {
                                        tab.go(page: n - 1)
                                        close()
                                    }
                                    .softButton()
                                    .accessibilityIdentifier("pdf-ask-page-\(n)")
                                }
                            }
                        }
                    }
                }
            }
            Section {
                Button { adding = true } label: { Label("Add other PDFs to ask about…", systemImage: "plus") }
            }
        }
        .fileImporter(isPresented: $adding, allowedContentTypes: [.pdf], allowsMultipleSelection: true) { r in
            guard case .success(let urls) = r else { return }
            for u in urls {
                let access = u.startAccessingSecurityScopedResource()
                defer { if access { u.stopAccessingSecurityScopedResource() } }
                if let d = PDFDocument(url: u) { others.append((u.deletingPathExtension().lastPathComponent, PdfTWork.pagesText(d, limit: 60_000))) }
            }
        }
    }

    private func run(_ q: String) {
        let q = q.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty, let d = tab.doc else { return }
        var prompt = "The PDF \"\(tab.name)\":\n" + PdfTWork.pagesText(d)
        for o in others { prompt += "\n\nAnother PDF, \"\(o.name)\" (cite it by name, not page):\n" + o.text }
        prompt += "\n\nQuestion: " + q
        busy = true
        problem = nil
        Task {
            defer { busy = false }
            do { answer = try await PdfTClaude.ask(PdfTClaude.askSystem, prompt) } catch { problem = error.localizedDescription }
        }
    }
}

struct PdfTTranslate: View {
    let tab: PdfTab
    let close: () -> Void
    @AppStorage("pdfTranslateInto") private var language = "English"
    @State private var text = ""
    @State private var busy = false
    @State private var problem: String?
    @State private var saved: String?

    var body: some View {
        Form {
            Section {
                HStack {
                    TextField("Into", text: $language).accessibilityIdentifier("pdf-translate-language")
                    Menu {
                        ForEach(PdfTranslation.languages, id: \.self) { l in Button(l) { language = l } }
                    } label: { Image(systemName: "chevron.up.chevron.down").frame(width: 36, height: 32) }
                        .accessibilityLabel("Languages")
                        .accessibilityIdentifier("pdf-translate-languages")
                }
                Button(Device.isPhone ? "Translate it in its layout" : "Translate beside the original") {
                    tab.reading = .translation(language.trimmingCharacters(in: .whitespaces))
                    close()
                }
                .disabled(busy || language.trimmingCharacters(in: .whitespaces).isEmpty)
                .accessibilityIdentifier("pdf-translate-beside")
            } footer: {
                Text("The same pages in the other language, pictures and tables where they were. A PDF over 30 pages starts with ten.")
            }
            Section {
                Button("Just the text") { run() }.disabled(busy || language.isEmpty).accessibilityIdentifier("pdf-translate-go")
            } footer: {
                Text("Claude translates the text page by page; long PDFs take a while.")
            }
            if busy { Section { PdfTBusy(text: "Translating…") } }
            if let problem { Section { PdfTResult(text: problem, bad: true) } }
            if !text.isEmpty {
                Section {
                    Button { save() } label: { Label("Save as Word", systemImage: "doc.richtext") }.accessibilityIdentifier("pdf-translate-save")
                    if let saved { PdfTResult(text: saved) }
                    Text(text).font(.nx(.body)).textSelection(.enabled).accessibilityIdentifier("pdf-translate-text")
                }
            }
        }
    }

    private func run() {
        guard let d = tab.doc else { return }
        // pieces of about 6000 letters, whole pages each (the laptop's chunks)
        var pieces: [String] = [], piece = ""
        for i in 0..<d.pageCount {
            let t = d.page(at: i)?.string ?? ""
            if !piece.isEmpty, piece.count + t.count > 6000 { pieces.append(piece); piece = "" }
            piece += (piece.isEmpty ? "" : "\n\n") + t
        }
        if !piece.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { pieces.append(piece) }
        guard !pieces.isEmpty else { problem = "This PDF has no text to translate (a scan needs Recognise text first)."; return }
        let lang = language
        busy = true
        problem = nil
        text = ""
        saved = nil
        Task {
            defer { busy = false }
            for p in pieces {
                do {
                    let t = try await PdfTClaude.ask(PdfTClaude.translateSystem, "Into \(lang):\n\n" + p, maxTokens: 8000)
                    text += (text.isEmpty ? "" : "\n\n") + t
                } catch {
                    problem = error.localizedDescription
                    return
                }
            }
        }
    }

    private func save() {
        // the translation as a one-page text PDF's blocks would be: paragraphs at blank lines
        let paras = text.components(separatedBy: "\n\n").map { $0.replacingOccurrences(of: "\n", with: " ") }
        var body = ""
        for p in paras where !p.trimmingCharacters(in: .whitespaces).isEmpty {
            body += "<w:p><w:r><w:t xml:space=\"preserve\">\(PdfTExport.esc(p))</w:t></w:r></w:p>"
        }
        let data = PdfTTranslate.docx(body)
        saved = PdfTOut.deliver([("\(tab.name) (\(language)).docx", data)], tab: tab).words
    }

    static func docx(_ body: String) -> Data {
        let head = "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>\n"
        let types = head + "<Types xmlns=\"http://schemas.openxmlformats.org/package/2006/content-types\"><Default Extension=\"rels\" ContentType=\"application/vnd.openxmlformats-package.relationships+xml\"/><Default Extension=\"xml\" ContentType=\"application/xml\"/><Override PartName=\"/word/document.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml\"/></Types>"
        let rels = head + "<Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\"><Relationship Id=\"rId1\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument\" Target=\"word/document.xml\"/></Relationships>"
        let document = head + "<w:document xmlns:w=\"http://schemas.openxmlformats.org/wordprocessingml/2006/main\"><w:body>\(body)<w:sectPr/></w:body></w:document>"
        return PdfTZip.make([("[Content_Types].xml", Data(types.utf8)), ("_rels/.rels", Data(rels.utf8)), ("word/document.xml", Data(document.utf8))])
    }
}

struct PdfTCards: View {
    let tab: PdfTab
    @State private var cards: [(String, String)] = []
    @State private var busy = false
    @State private var problem: String?
    @State private var copied = false

    var body: some View {
        Form {
            Section {
                Button("Make flashcards") { run() }.disabled(busy).accessibilityIdentifier("pdf-cards-go")
            } footer: {
                Text("Claude writes questions and answers from the PDF. Copy them into a Study deck (on the laptop, they go straight into one).")
            }
            if busy { Section { PdfTBusy(text: "Claude is writing cards…") } }
            if let problem { Section { PdfTResult(text: problem, bad: true) } }
            if !cards.isEmpty {
                Section("\(cards.count) cards") {
                    Button { copy() } label: { Label(copied ? "Copied" : "Copy them all", systemImage: "doc.on.doc") }.accessibilityIdentifier("pdf-cards-copy")
                    ForEach(Array(cards.enumerated()), id: \.offset) { _, c in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(c.0).font(.nx(.body, .medium))
                            Text(c.1).font(.nx(.callout)).foregroundStyle(Kit.muted)
                        }
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("pdf-cards-card")
                    }
                }
            }
        }
    }

    private func run() {
        guard let d = tab.doc else { return }
        let prompt = "The PDF \"\(tab.name)\":\n" + PdfTWork.pagesText(d, limit: 120_000)
        busy = true
        problem = nil
        Task {
            defer { busy = false }
            do {
                let t = try await PdfTClaude.ask(PdfTClaude.cardsSystem, prompt, maxTokens: 3000)
                cards = t.components(separatedBy: .newlines).compactMap { l in
                    let c = FlashcardSheet.split(l.trimmingCharacters(in: .whitespaces))
                    return c.0.isEmpty || c.1.isEmpty ? nil : (c.0, c.1)
                }
                if cards.isEmpty { problem = "Claude didn't give any cards; try again." }
            } catch { problem = error.localizedDescription }
        }
    }

    private func copy() {
        UIPasteboard.general.string = cards.map { "\($0.0) — \($0.1)" }.joined(separator: "\n")
        copied = true
    }
}

/// Speaks the PDF from the page in front, marking each word on the page as it is said (the PDF's own selection).
@MainActor
final class PdfTSpeaker: NSObject, ObservableObject, AVSpeechSynthesizerDelegate {
    private let synth = AVSpeechSynthesizer()
    @Published var speaking = false
    @Published var page = 0
    @Published var said = ""
    @Published var rate: Float = AVSpeechUtteranceDefaultSpeechRate
    weak var tab: PdfTab?
    private var text = ""

    override init() {
        super.init()
        synth.delegate = self
    }

    func start(_ tab: PdfTab, from p: Int) {
        self.tab = tab
        speaking = true
        speak(p)
    }

    func stop() {
        speaking = false
        synth.stopSpeaking(at: .immediate)
        tab?.view?.clearSelection()
    }

    private func speak(_ p: Int) {
        guard speaking, let d = tab?.doc else { return }
        var i = p
        // the next page with words on it
        while i < d.pageCount, (d.page(at: i)?.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { i += 1 }
        guard i < d.pageCount, let pg = d.page(at: i) else { stop(); return }
        page = i
        text = pg.string ?? ""
        tab?.go(page: i)
        let u = AVSpeechUtterance(string: text)
        u.rate = rate
        synth.speak(u)
    }

    private func word(_ r: NSRange) {
        guard let t = tab, let d = t.doc, let pg = d.page(at: page), let sel = pg.selection(for: r) else { return }
        t.view?.setCurrentSelection(sel, animate: false)
        said = (text as NSString).substring(with: r)
    }

    nonisolated func speechSynthesizer(_ s: AVSpeechSynthesizer, willSpeakRangeOfSpeechString r: NSRange, utterance: AVSpeechUtterance) {
        Task { @MainActor in self.word(r) }
    }

    nonisolated func speechSynthesizer(_ s: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in
            guard self.speaking else { return }
            self.speak(self.page + 1)
        }
    }
}

struct PdfTAloud: View {
    let tab: PdfTab
    @StateObject private var speaker = PdfTSpeaker()

    private var whereNow: String {
        let page = "Page \(speaker.page + 1)"
        return speaker.said.isEmpty ? page : page + ": “" + speaker.said + "”"
    }

    var body: some View {
        Form {
            Section {
                if speaker.speaking {
                    Button { speaker.stop() } label: { Label("Stop", systemImage: "stop.fill") }.accessibilityIdentifier("pdf-aloud-stop")
                    Text(whereNow)
                        .font(.nx(.callout)).foregroundStyle(Kit.muted)
                        .accessibilityIdentifier("pdf-aloud-where")
                } else {
                    Button { speaker.start(tab, from: tab.page) } label: { Label("Read from page \(tab.page + 1)", systemImage: "play.fill") }
                        .accessibilityIdentifier("pdf-aloud-go")
                }
                HStack {
                    Image(systemName: "tortoise")
                    Slider(value: $speaker.rate, in: AVSpeechUtteranceMinimumSpeechRate...AVSpeechUtteranceMaximumSpeechRate)
                    Image(systemName: "hare")
                }
                .foregroundStyle(Kit.muted)
            } footer: {
                Text("Each word is marked on the page as it is read; a new speed starts with the next page.")
            }
        }
        .onDisappear { speaker.stop() }
    }
}

struct PdfTReflow: View {
    let tab: PdfTab
    @AppStorage("nexus-pdf-reflow-size") private var size = 19.0

    var body: some View {
        let blocks = tab.doc.map(PdfTExport.blocks) ?? []
        ScrollView {
            LazyVStack(alignment: .leading, spacing: size * 0.8) {
                ForEach(Array(blocks.enumerated()), id: \.offset) { _, b in
                    switch b {
                    case .heading(let t): Text(t).font(.nx(size: size * 1.3, .semibold))
                    case .para(let t): Text(t).font(.nx(size: size)).lineSpacing(size * 0.35)
                    case .pageBreak: Divider()
                    }
                }
                if blocks.isEmpty { Text("This PDF has no text to show (a scan needs Recognise text first).").foregroundStyle(Kit.muted) }
            }
            .textSelection(.enabled)
            .frame(maxWidth: 680, alignment: .leading)
            .padding(24)
            .frame(maxWidth: .infinity)
            .accessibilityIdentifier("pdf-reflow")
        }
        .background(Kit.paper)
        .toolbar {
            ToolbarItemGroup(placement: .bottomBar) {
                Button { size = max(13, size - 2) } label: { Image(systemName: "textformat.size.smaller") }.accessibilityLabel("Smaller text")
                Button { size = min(40, size + 2) } label: { Image(systemName: "textformat.size.larger") }.accessibilityLabel("Bigger text")
            }
        }
    }
}

struct PdfTCompare: View {
    let tab: PdfTab
    @State private var diff: [PdfTWork.Diff] = []
    @State private var against = ""
    @State private var picking = false
    @State private var problem: String?

    private var added: Int { diff.filter { if case .added = $0 { return true } else { return false } }.count }
    private var removed: Int { diff.filter { if case .removed = $0 { return true } else { return false } }.count }

    private var summary: String {
        let a = added, r = removed
        if a == 0 && r == 0 { return "The words are the same." }
        let words = a == 1 ? "1 word" : "\(a) words"
        return "\(words) added, \(r) taken out."
    }

    var body: some View {
        Form {
            Section {
                Button("Compare with the saved file") { compareSaved() }.disabled(tab.unsaved).accessibilityIdentifier("pdf-compare-saved")
                Button("Compare with another PDF…") { picking = true }.accessibilityIdentifier("pdf-compare-other")
            } footer: {
                Text("Word by word: what this PDF has that the other doesn't is green, what it lost is struck through in red.")
            }
            if let problem { Section { PdfTResult(text: problem, bad: true) } }
            if !against.isEmpty {
                Section("Against \(against)") {
                    Text(summary)
                        .font(.nx(.callout, .medium))
                        .accessibilityIdentifier("pdf-compare-count")
                    if added + removed > 0 { Text(shown).font(.nx(.body)).textSelection(.enabled).accessibilityIdentifier("pdf-compare-text") }
                }
            }
        }
        .fileImporter(isPresented: $picking, allowedContentTypes: [.pdf]) { r in
            guard case .success(let u) = r else { return }
            let access = u.startAccessingSecurityScopedResource()
            defer { if access { u.stopAccessingSecurityScopedResource() } }
            guard let other = PDFDocument(url: u) else { problem = "Nexus couldn't read that PDF."; return }
            compare(other, name: u.deletingPathExtension().lastPathComponent)
        }
    }

    /// the changes with a few words around each; long runs of the same words shortened
    private var shown: AttributedString {
        var out = AttributedString()
        var k = 0
        while k < diff.count && k < 8000 {
            switch diff[k] {
            case .same:
                // a run of unchanged words: keep 6 at each end
                var e = k
                while e < diff.count, case .same = diff[e] { e += 1 }
                let run = diff[k..<e].compactMap { (x: PdfTWork.Diff) -> String? in if case .same(let s) = x { return s } else { return nil } }
                let text = run.count > 14 ? run.prefix(6).joined(separator: " ") + " … " + run.suffix(6).joined(separator: " ") : run.joined(separator: " ")
                out += AttributedString(text + " ")
                k = e
            case .added(let w):
                var a = AttributedString(w + " ")
                a.backgroundColor = Color.green.opacity(0.25)
                out += a
                k += 1
            case .removed(let w):
                var a = AttributedString(w + " ")
                a.foregroundColor = Color.red
                a.strikethroughStyle = Text.LineStyle.single
                out += a
                k += 1
            }
        }
        return out
    }

    private func compareSaved() {
        let access = tab.scoped && tab.url.startAccessingSecurityScopedResource()
        defer { if access { tab.url.stopAccessingSecurityScopedResource() } }
        guard let saved = PDFDocument(url: tab.url) else { problem = "Nexus couldn't read the saved file."; return }
        compare(saved, name: "the saved file")
    }

    private func compare(_ other: PDFDocument, name: String) {
        guard let d = tab.doc else { return }
        problem = nil
        diff = PdfTWork.diff(PdfTWork.plainText(other), PdfTWork.plainText(d))
        against = name
    }
}

struct PdfTAccess: View {
    let tab: PdfTab

    var body: some View {
        let checks = tab.doc.map(PdfTWork.accessibility) ?? []
        Form {
            Section {
                ForEach(checks) { c in
                    Label(c.words, systemImage: c.ok ? "checkmark.circle" : "exclamationmark.circle")
                        .foregroundStyle(c.ok ? Kit.ink : Color.orange)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(c.words)
                        .accessibilityIdentifier("pdf-access-\(c.id)")
                }
            } footer: {
                Text("What a screen reader needs from a PDF. Recognise text gives scanned pages their words.")
            }
        }
    }
}
