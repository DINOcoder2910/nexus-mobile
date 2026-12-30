import NexusCore
import PDFKit
import SwiftUI

/// Nexus PDF's All tools (⋯ › All tools…) on the iPad and iPhone, the laptop's desktop/src/pdf/Tools.tsx (rounds 4, 5 and 7 of
/// "every Acrobat feature", Dec 20 2026): Convert (recognise text, export, make smaller), Protect (password, take it off, redact,
/// remove hidden information, digital signatures) and Claude and reading (Ask Claude, translate, flashcards, read aloud, reading
/// view, compare, accessibility). A result that changes the PDF shows as an unsaved change with Undo (`tab.replace`); a file it
/// makes goes beside the PDF when the PDF is in the data folder, and to the share sheet otherwise.
struct PdfAllTools: View {
    static let available = true
    let tab: PdfTab
    @Environment(\.dismiss) private var dismiss

    enum Kind: String, Hashable, CaseIterable {
        case ocr, export, compress, clean, archive, protect, unlock, redact, scrub, digital, signatures, ask, translate, cards, aloud, reflow, compare, access, syllabus
        // reading (PdfMindMapView.swift): opens over the PDF, so its row has no page of its own here
        case map
        // many PDFs at once (PdfSteps.swift)
        case steps
        // Send for others to sign (PdfRequests.swift): its own sheet, once this one is closed
        case others

        var title: String {
            switch self {
            case .ocr: return "Recognise text"
            case .export: return "Export"
            case .compress: return "Make smaller"
            case .clean: return "Straighten and clean scans"
            case .archive: return "Archive copy (PDF/A)"
            case .protect: return "Password"
            case .unlock: return "Take the password off"
            case .redact: return "Redact"
            case .scrub: return "Remove hidden information"
            case .digital: return "Sign with a digital ID"
            case .others: return "Send for others to sign"
            case .signatures: return "Digital signatures"
            case .ask: return "Ask Claude"
            case .translate: return "Translate"
            case .cards: return "Flashcards"
            case .aloud: return "Read aloud"
            case .reflow: return "Reading view"
            case .compare: return "Compare"
            case .access: return "Accessibility check"
            case .syllabus: return "Make a course from it"
            case .map: return "Mind map"
            case .steps: return "Same steps on many PDFs"
            }
        }
        var line: String {
            switch self {
            case .ocr: return "Scanned pages searchable and selectable (OCR)"
            case .export: return "Word, Excel, text, Markdown, web page, pictures"
            case .compress: return "Lighter pictures, smaller file"
            case .clean: return "Level pages, white paper, no specks"
            case .archive: return "A copy that looks the same in many years"
            case .protect: return "A copy that needs a password to open"
            case .unlock: return "You know it; save it without one"
            case .redact: return "Black out words for good: found words, emails, phone numbers"
            case .scrub: return "Hidden layers, author and app details, attached files"
            case .digital: return "Shows who signed, and any change after"
            case .others: return "Boxes for each person, sent from your own email"
            case .signatures: return "Who signed it, and fields still to sign"
            case .ask: return "Summary, questions answered with the page"
            case .translate: return "Beside the original in its own layout, or just the text"
            case .cards: return "Questions and answers to learn it"
            case .aloud: return "Each word marked as it is read"
            case .reflow: return "Just the text, as big as you like"
            case .compare: return "What changed from the saved file or another PDF"
            case .access: return "Tags, language, title, text, form names"
            case .syllabus: return "A university syllabus: its units, deadlines and grading"
            case .map: return "Its points as branches, each with its page"
            case .steps: return "A list of tools, set once, run on each; originals kept"
            }
        }
        var icon: String {
            switch self {
            case .ocr: return "text.viewfinder"
            case .export: return "square.and.arrow.down"
            case .compress: return "archivebox"
            case .clean: return "wand.and.rays"
            case .archive: return "building.columns"
            case .protect: return "lock"
            case .unlock: return "lock.open"
            case .redact: return "rectangle.fill"
            case .scrub: return "eye.slash"
            case .digital: return "key"
            case .others: return "paperplane"
            case .signatures: return "checkmark.seal"
            case .ask: return "sparkles"
            case .translate: return "character.bubble"
            case .cards: return "rectangle.on.rectangle"
            case .aloud: return "speaker.wave.2"
            case .reflow: return "text.justify.left"
            case .compare: return "arrow.left.arrow.right"
            case .access: return "accessibility"
            case .syllabus: return "graduationcap"
            case .map: return "point.3.connected.trianglepath.dotted"
            case .steps: return "list.bullet.rectangle"
            }
        }
    }

    var body: some View {
        NavigationStack {
            List {
                Section("Convert") { ForEach([Kind.ocr, .export, .compress, .clean, .archive, .steps], id: \.self, content: row) }
                Section("Protect") { ForEach([Kind.protect, .unlock, .redact, .scrub, .digital, .others, .signatures], id: \.self, content: row) }
                Section("Claude and reading") { ForEach([Kind.ask, .map, .translate, .cards, .aloud, .reflow, .compare, .access, .syllabus], id: \.self, content: row) }
            }
            .navigationTitle("All tools")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() }.accessibilityIdentifier("pdf-all-done") }
            }
            .navigationDestination(for: Kind.self) { k in
                tool(k)
                    .navigationTitle(k.title)
                    .navigationBarTitleDisplayMode(.inline)
            }
        }
    }

    @ViewBuilder private func row(_ k: Kind) -> some View {
        if k == .map {
            Button { tab.reading = .mindMap; dismiss() } label: { rowLabel(k).contentShape(Rectangle()) }
                .buttonStyle(.plain)
                .accessibilityIdentifier("pdf-all-map")
        } else if k == .others {
            Button { PdfRequests.shared.start(tab); dismiss() } label: { rowLabel(k).contentShape(Rectangle()) }
                .buttonStyle(.plain)
                .accessibilityIdentifier("pdf-all-others")
        } else {
            NavigationLink(value: k) { rowLabel(k) }.accessibilityIdentifier("pdf-all-" + k.rawValue)
        }
    }

    private func rowLabel(_ k: Kind) -> some View {
        HStack(spacing: 12) {
            Image(systemName: k.icon)
                .foregroundStyle(Theme.accent)
                .frame(width: 34, height: 34)
                .background(Kit.accentWash, in: RoundedRectangle(cornerRadius: Kit.chipRadius))
            VStack(alignment: .leading, spacing: 2) {
                Text(k.title).font(.nx(.body, .medium))
                Text(k.line).font(.nx(.footnote)).foregroundStyle(Kit.muted)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 2)
    }

    @ViewBuilder private func tool(_ k: Kind) -> some View {
        let close = { dismiss() }
        switch k {
        case .ocr: PdfTOcr(tab: tab)
        case .export: PdfTExportView(tab: tab)
        case .compress: PdfTCompress(tab: tab)
        case .clean: PdfTClean(tab: tab)
        case .archive: PdfTArchive(tab: tab, close: close)
        case .protect: PdfTProtect(tab: tab, close: close)
        case .unlock: PdfTUnlock(tab: tab)
        case .redact: PdfTRedact(tab: tab)
        case .scrub: PdfTScrub(tab: tab)
        case .digital: PdfTDigital(tab: tab, ask: PdfSignAsk(), close: close)
        case .signatures: PdfTSignatures(tab: tab, close: close)
        case .ask: PdfTAskView(tab: tab, close: close)
        case .translate: PdfTTranslate(tab: tab, close: close)
        case .cards: PdfTCards(tab: tab)
        case .aloud: PdfTAloud(tab: tab)
        case .reflow: PdfTReflow(tab: tab)
        case .compare: PdfTCompare(tab: tab)
        case .access: PdfTAccess(tab: tab)
        case .syllabus: PdfTSyllabus(tab: tab, close: close)
        case .map, .others: EmptyView()
        case .steps: PdfStepsView(tab: tab, close: close)
        }
    }
}

// MARK: shared parts

/// What a tool says when it's done (or why it couldn't), where a test and the eye find it.
struct PdfTResult: View {
    let text: String
    var bad = false
    var body: some View {
        Label(text, systemImage: bad ? "exclamationmark.triangle" : "checkmark.circle")
            .font(.nx(.callout))
            .foregroundStyle(bad ? Color.orange : Theme.accent)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(text)
            .accessibilityIdentifier("pdf-all-result")
    }
}

/// The running tool: one at a time, its words while it works.
struct PdfTBusy: View {
    let text: String
    var body: some View {
        HStack(spacing: 10) {
            ProgressView()
            Text(text).font(.nx(.callout)).foregroundStyle(Kit.muted)
        }
        .accessibilityIdentifier("pdf-all-busy")
    }
}

/// PDFKit drops a Nexus mark's own keys (/NM, /NexusMark) whenever it writes or opens a file, so a tool's new PDF gets them back
/// from the marks open now (matched by page and box, NexusCore PdfAnnots), and the tab takes them as Nexus marks again.
@MainActor
enum PdfTMarks {
    static func list(_ tab: PdfTab) -> [PdfAnnots.Mark] {
        guard let d = tab.doc else { return [] }
        var out: [PdfAnnots.Mark] = []
        for i in 0..<d.pageCount {
            for case let a as PdfMarkAnnotation in d.page(at: i)?.annotations ?? [] {
                let b = a.bounds
                out.append(PdfAnnots.Mark(page: i, rect: [b.minX, b.minY, b.maxX, b.maxY], nm: a.mark.pdfName, json: a.mark.json))
            }
        }
        return out
    }

    /// the tool's PDF, its marks' keys written back, in the tab as an unsaved change with Undo
    static func apply(_ tab: PdfTab, _ out: Data, _ marks: [PdfAnnots.Mark], name: String) -> Bool {
        let data = marks.isEmpty ? out : PdfAnnots.stamp([UInt8](out), marks: marks).map { Data($0) } ?? out
        guard let d = PDFDocument(data: data) else { return false }
        tab.replace(with: d, from: data, name: name)
        return true
    }
}

/// Where a made file goes: beside the PDF when it is in the data folder (as the laptop puts it beside), else the share sheet
/// (Save to Files, AirDrop, Mail).
@MainActor
enum PdfTOut {
    static func deliver(_ files: [(String, Data)], tab: PdfTab, folder: String? = nil) -> (words: String, url: URL?) {
        if tab.dataPath != nil, !tab.unsaved {
            var dir = tab.url.deletingLastPathComponent()
            if let folder { dir = free(dir, folder) }
            var first: URL?
            for (name, data) in files {
                let u = folder == nil ? free(dir, name) : dir.appendingPathComponent(name)
                if (try? FolderAccess.writeData(u, data)) == nil { return ("Nexus couldn't write \(name).", nil) }
                if first == nil { first = u }
            }
            let shown = folder.map { $0 + "/" } ?? first?.lastPathComponent ?? ""
            return ("Saved \(shown) beside the PDF.", first)
        }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("nexus-pdf-out-\(UUID().uuidString.prefix(6))", isDirectory: true)
        let into = folder.map { dir.appendingPathComponent($0, isDirectory: true) } ?? dir
        try? FileManager.default.createDirectory(at: into, withIntermediateDirectories: true)
        var urls: [URL] = []
        for (name, data) in files {
            let u = into.appendingPathComponent(name)
            if (try? data.write(to: u)) != nil { urls.append(u) }
        }
        guard let first = urls.first else { return ("Nexus couldn't write the file.", nil) }
        PdfShare.present(folder == nil ? first : into)
        return ("Made \(folder ?? first.lastPathComponent): choose where it goes.", first)
    }

    /// "Name.docx", or "Name (2).docx" when that is taken
    static func free(_ dir: URL, _ name: String) -> URL {
        let base = (name as NSString).deletingPathExtension, ext = (name as NSString).pathExtension
        var u = dir.appendingPathComponent(name)
        var n = 2
        while FileManager.default.fileExists(atPath: u.path) {
            u = dir.appendingPathComponent(ext.isEmpty ? "\(base) (\(n))" : "\(base) (\(n)).\(ext)")
            n += 1
        }
        return u
    }

    static func mb(_ n: Int) -> String {
        n < 1_000_000 ? "\(max(1, n / 1000)) KB" : String(format: "%.1f MB", Double(n) / 1_000_000)
    }
}

// MARK: Convert

struct PdfTOcr: View {
    let tab: PdfTab
    @State private var busy = false
    @State private var result: String?
    /// what went wrong, when that is what `result` says (no tick beside it)
    @State private var failed: String?

    var body: some View {
        Form {
            Section {
                Text("Pages that are pictures (scans, photos of pages) get their words recognised and laid invisibly over them, so you can search, pick and copy the text, and Read aloud and Ask Claude can read it. The pages look the same.")
                    .font(.nx(.callout)).foregroundStyle(Kit.muted)
            }
            Section {
                if busy { PdfTBusy(text: "Reading the pages…") } else {
                    Button("Recognise text") { run() }.accessibilityIdentifier("pdf-all-run")
                }
                if let result { PdfTResult(text: result, bad: result == failed) }
            }
        }
    }

    private func run() {
        guard !tab.held({ t in if t === tab { run() } }), let data = tab.bytes() else { return }
        let marks = PdfTMarks.list(tab)
        busy = true
        Task {
            defer { busy = false }
            do {
                let (out, n) = try await Task.detached { try PdfTWork.recognise(data) }.value
                if n == 0 { result = "Every page already has text: nothing to recognise."; return }
                guard PdfTMarks.apply(tab, out, marks, name: "Recognise text") else { return }
                result = "Recognised the text on \(n) page\(n == 1 ? "" : "s"). Save keeps it."
            } catch { failed = error.localizedDescription; result = failed }
        }
    }
}

struct PdfTExportView: View {
    let tab: PdfTab
    @State private var busy: PdfTExport?
    @State private var result: String?

    var body: some View {
        Form {
            Section {
                ForEach(PdfTExport.allCases) { f in
                    Button { run(f) } label: { Label(f.title, systemImage: f.icon) }
                        .disabled(busy != nil)
                        .accessibilityIdentifier("pdf-export-" + f.rawValue)
                }
            } footer: {
                Text("Headings come from the bigger letters; a scanned PDF needs Recognise text first. A file goes beside the PDF when it is in your data folder.")
            }
            if let busy { Section { PdfTBusy(text: "Making the \(busy.title) file…") } }
            if let result { Section { PdfTResult(text: result) } }
        }
    }

    private func run(_ f: PdfTExport) {
        guard let data = tab.bytes() else { return }
        let name = tab.name
        busy = f
        Task {
            defer { busy = nil }
            let files: [(String, Data)] = await Task.detached {
                guard let d = PDFDocument(data: data) else { return [] }
                return f.files(d, name: name)
            }.value
            guard !files.isEmpty else { result = "Nexus couldn't read this PDF."; return }
            result = PdfTOut.deliver(files, tab: tab, folder: f == .pictures ? name + " pages" : nil).words
        }
    }
}

struct PdfTCompress: View {
    let tab: PdfTab
    @State private var busy = false
    @State private var result: String?
    /// what went wrong, when that is what `result` says (no tick beside it)
    @State private var failed: String?

    var body: some View {
        Form {
            Section {
                Text("Pictures are saved as JPEG and sized for screens; the text stays text. It never makes the file bigger.")
                    .font(.nx(.callout)).foregroundStyle(Kit.muted)
            }
            Section {
                if busy { PdfTBusy(text: "Making it smaller…") } else {
                    Button("Make smaller") { run() }.accessibilityIdentifier("pdf-all-run")
                }
                if let result { PdfTResult(text: result, bad: result == failed) }
            }
        }
    }

    private func run() {
        guard !tab.held({ t in if t === tab { run() } }), let data = tab.bytes() else { return }
        let marks = PdfTMarks.list(tab)
        busy = true
        Task {
            defer { busy = false }
            do {
                let out = try await Task.detached { try PdfTWork.compress(data) }.value
                if out.count >= data.count { result = "It is already as small as Nexus can make it (\(PdfTOut.mb(data.count)))."; return }
                guard PdfTMarks.apply(tab, out, marks, name: "Make smaller") else { return }
                result = "\(PdfTOut.mb(data.count)) → \(PdfTOut.mb(out.count)). Save keeps it."
            } catch { failed = error.localizedDescription; result = failed }
        }
    }
}

// MARK: Protect

struct PdfTProtect: View {
    let tab: PdfTab
    let close: () -> Void
    @State private var password = ""
    @State private var again = ""
    @State private var owner = ""
    @State private var result: String?
    /// what went wrong, when that is what `result` says (no tick beside it)
    @State private var failed: String?
    @State private var made: URL?

    var body: some View {
        Form {
            Section {
                SecureField("Password to open it", text: $password).accessibilityIdentifier("pdf-protect-password")
                SecureField("The same again", text: $again).accessibilityIdentifier("pdf-protect-again")
            } footer: {
                Text("Nexus saves a locked copy beside this PDF (or where you choose) and leaves this one as it is. Nobody can open the copy without the password, Nexus included: keep it somewhere safe.")
            }
            Section {
                SecureField("Password to change it (optional)", text: $owner)
            }
            Section {
                Button("Save a locked copy") { run() }
                    .disabled(password.isEmpty || password != again)
                    .accessibilityIdentifier("pdf-all-run")
                if !password.isEmpty && !again.isEmpty && password != again {
                    PdfTResult(text: "The two passwords aren't the same.", bad: true)
                }
                if let result { PdfTResult(text: result, bad: result == failed) }
                if let made, made.pathExtension == "pdf", tab.dataPath != nil {
                    Button("Open the locked copy") {
                        close()
                        NexusPdf.shared.open(made, root: tab.root)
                    }
                    .accessibilityIdentifier("pdf-protect-open")
                }
            }
        }
    }

    private func run() {
        guard let data = tab.bytes() else { return }
        do {
            let out = try PdfTWork.protect(data, open: password, owner: owner)
            let r = PdfTOut.deliver([(tab.name + " (locked).pdf", out)], tab: tab)
            result = r.words + (PdfLayerList.has(tab.doc) ? " In that copy its layers are part of the pages." : "")
            made = r.url
        } catch { failed = error.localizedDescription; result = failed }
    }
}

struct PdfTUnlock: View {
    let tab: PdfTab
    @State private var password = ""
    @State private var result: String?
    /// what went wrong, when that is what `result` says (no tick beside it)
    @State private var failed: String?

    var body: some View {
        Form {
            if tab.doc?.isEncrypted == true {
                Section {
                    SecureField("Its password", text: $password).accessibilityIdentifier("pdf-unlock-password")
                } footer: {
                    Text("Save then writes it without a password.")
                }
                Section {
                    Button("Take the password off") { run() }.disabled(password.isEmpty).accessibilityIdentifier("pdf-all-run")
                    if let result { PdfTResult(text: result, bad: result == failed) }
                }
            } else {
                Section { PdfTResult(text: result ?? "This PDF has no password.") }
            }
        }
    }

    private func run() {
        guard !tab.held({ t in if t === tab { run() } }), let data = tab.bytes() else { return }
        let marks = PdfTMarks.list(tab)
        do {
            let out = try PdfTWork.unlock(data, password: password)
            if PDFDocument(data: out)?.isLocked != false { result = "Nexus couldn't take the password off."; return }
            let layered = PdfLayerList.has(tab.doc)
            guard PdfTMarks.apply(tab, out, marks, name: "Take the password off") else { return }
            result = "The password is off. Save keeps it that way." + (layered ? " Its layers are part of the pages now." : "")
        } catch { failed = error.localizedDescription; result = failed }
    }
}

struct PdfTRedact: View {
    let tab: PdfTab
    @State private var words = ""
    @State private var picked: Set<Int> = []
    @State private var found: [Int: [CGRect]] = [:]
    @State private var looked = false
    @State private var busy = false
    @State private var result: String?
    /// what went wrong, when that is what `result` says (no tick beside it)
    @State private var failed: String?
    @FocusState private var typing: Bool

    private var count: Int { found.values.reduce(0) { $0 + $1.count } }

    private var foundWords: String {
        let n = count, pages = found.count
        if n == 0 { return "Nothing found." }
        let places = n == 1 ? "1 place" : "\(n) places"
        let onPages = pages == 1 ? "1 page" : "\(pages) pages"
        return "\(places) on \(onPages)."
    }

    var body: some View {
        Form {
            // the words, Find, Redact and what came of it at the top, above the keyboard (on the iPhone the keyboard covered a
            // result further down and an off-screen row isn't there for a test: PR 160 run 2)
            Section {
                TextField("Words to black out, a comma between them", text: $words, axis: .vertical)
                    .focused($typing)
                    .accessibilityIdentifier("pdf-redact-words")
                    .onChange(of: words) { looked = false }
                Button("Find") { look() }
                    .disabled(words.trimmingCharacters(in: .whitespaces).isEmpty && picked.isEmpty)
                    .accessibilityIdentifier("pdf-redact-find")
                if looked {
                    Text(foundWords)
                        .font(.nx(.callout))
                        .accessibilityIdentifier("pdf-redact-count")
                }
                if busy { PdfTBusy(text: "Blacking out and reading the pages again…") } else if looked && count > 0 {
                    Button("Redact \(count) place\(count == 1 ? "" : "s")", role: .destructive) { run() }.accessibilityIdentifier("pdf-all-run")
                }
                if let result { PdfTResult(text: result, bad: result == failed) }
            } footer: {
                Text("Redacting is for good: those pages become pictures with the words blacked out (their other words recognised again, so the page can still be searched), and the hidden words are nowhere in the file.\(tab.layers?.hidden.isEmpty == false ? " The layers hidden now are taken out of the PDF too." : "") Undo puts them back until you save.")
            }
            Section("Also find") {
                ForEach(PdfTWork.patterns) { p in
                    Toggle(p.label, isOn: Binding(get: { picked.contains(p.id) }, set: { on in
                        if on { picked.insert(p.id) } else { picked.remove(p.id) }
                        looked = false
                    }))
                    .accessibilityIdentifier("pdf-redact-pattern-\(p.id)")
                }
            }
        }
    }

    private func look() {
        guard let d = tab.doc else { return }
        typing = false
        let list = words.split(whereSeparator: { $0 == "," || $0 == "\n" }).map(String.init)
        found = PdfTWork.find(d, words: list, patterns: PdfTWork.patterns.filter { picked.contains($0.id) })
        looked = true
        result = nil
        if let first = found.keys.min() { tab.go(page: first) }
    }

    private func run() {
        guard !tab.held({ t in if t === tab { run() } }) else { return }
        let boxes = found, n = count
        // marks under a black box go with what they marked
        let marks = PdfTMarks.list(tab).filter { m in
            let r = CGRect(x: m.rect[0], y: m.rect[1], width: m.rect[2] - m.rect[0], height: m.rect[3] - m.rect[1])
            return !(boxes[m.page] ?? []).contains { $0.intersects(r) }
        }
        busy = true
        Task {
            defer { busy = false }
            do {
                let data = try await tab.redactable()
                let out = try await Task.detached { try PdfTWork.redact(data, boxes: boxes) }.value
                guard PdfTMarks.apply(tab, out, marks, name: "Redact") else { return }
                found = [:]
                looked = false
                result = "Blacked out \(n) place\(n == 1 ? "" : "s") for good. Save keeps it."
            } catch { failed = error.localizedDescription; result = failed }
        }
    }
}

struct PdfTScrub: View {
    let tab: PdfTab
    @State private var result: String?
    /// what went wrong, when that is what `result` says (no tick beside it)
    @State private var failed: String?
    @State private var busy = false

    var body: some View {
        Form {
            Section {
                Text("Takes out what a PDF carries that you don't see: the author, the app that made it, its dates and keywords, files attached to it, and layers that are hidden. What the pages show stays.")
                    .font(.nx(.callout)).foregroundStyle(Kit.muted)
            }
            Section {
                if busy { PdfTBusy(text: "Taking it out…") } else {
                    Button("Remove hidden information") { run() }.accessibilityIdentifier("pdf-all-run")
                }
                if let result { PdfTResult(text: result, bad: result == failed) }
            }
        }
    }

    private func run() {
        guard !tab.held({ t in if t === tab { run() } }) else { return }
        let marks = PdfTMarks.list(tab)
        busy = true
        Task {
            defer { busy = false }
            do {
                let less = try await tab.unhidden()
                let (out, n) = try PdfTWork.scrub(less.data)
                guard PdfTMarks.apply(tab, out, marks, name: "Remove hidden information") else { return }
                let took = PdfTWork.scrubbed(n, layers: less.took)
                result = took.isEmpty ? "There was nothing hidden to take out." : "Took out \(took). Save keeps it."
            } catch { failed = error.localizedDescription; result = failed }
        }
    }
}
