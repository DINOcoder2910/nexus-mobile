import NexusCore
import PDFKit
import SwiftUI

/// Nexus PDF on the iPad and iPhone (Dec 20 2026; the laptop's nexus desktop/src/pdf/): Nexus's own PDF reader and editor over the
/// screen, for any PDF (the data folder's, one from the Files app, one opened in Nexus from another app). Tabs for several PDFs,
/// a start page with the recent ones, find, the pages or the PDF's contents at the side, highlight, draw, text, sign, comments with
/// replies, shapes, stamps, measuring, Pages (turn, take out, copy, add, move, extract), Save into the PDF itself (each save keeps
/// the copy it replaces: Earlier copies) and Print or save. Its marks are the laptop's (NexusCore PdfMarks), so the two edit each
/// other's.
@MainActor @Observable
final class NexusPdf {
    static let shared = NexusPdf()

    var shown = false
    var tabs: [PdfTab] = []
    /// the tab in front; nil shows the start page
    var activeId: UUID?
    var problem: String?
    /// what follows once Nexus PDF is closed (the board it was opened from comes back, PdfCards.openSource)
    @ObservationIgnored var afterClose: (() -> Void)?
    /// Make a PDF is open (PdfMake.swift)
    var making = false

    var active: PdfTab? { tabs.first { $0.id == activeId } }

    /// Opens a PDF in a tab of its own (the one already open, when it is), and shows Nexus PDF.
    func open(_ url: URL, root: URL?, scoped: Bool = false, page: Int? = nil) {
        let path = url.standardizedFileURL.path
        if let t = tabs.first(where: { $0.url.standardizedFileURL.path == path }) {
            activeId = t.id
            if let page { t.go(page: page) }
        } else {
            let t = PdfTab(url: url, root: root, scoped: scoped)
            t.startPage = page
            tabs.append(t)
            activeId = t.id
            PdfRecents.add(t)
        }
        shown = true
    }

    /// A PDF of the data folder ("classes/chem/files/Test.pdf").
    func open(path: String, root: URL, page: Int? = nil) {
        open(root.appendingPathComponent(path), root: root, page: page)
    }

    /// A document made here (combined, extracted, from pictures) that has no file yet: Save asks where it goes.
    func open(made doc: PDFDocument, name: String, root: URL?) {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("nexus-pdf-\(UUID().uuidString.prefix(8))").appendingPathComponent(name)
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        doc.write(to: url)
        openMade(url, root: root)
    }

    /// the same for one that is a file's bytes already (PDFKit writing it again would lose its layers)
    func open(made data: Data, name: String, root: URL?) {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("nexus-pdf-\(UUID().uuidString.prefix(8))").appendingPathComponent(name)
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: url)
        openMade(url, root: root)
    }

    private func openMade(_ url: URL, root: URL?) {
        let t = PdfTab(url: url, root: root, scoped: false)
        t.unsaved = true
        tabs.append(t)
        activeId = t.id
        shown = true
    }

    func showStart() {
        activeId = nil
        shown = true
    }

    func close(_ t: PdfTab) {
        guard let i = tabs.firstIndex(where: { $0.id == t.id }) else { return }
        tabs.remove(at: i)
        t.closed()
        if activeId == t.id { activeId = tabs.isEmpty ? nil : tabs[min(i, tabs.count - 1)].id }
    }
}

/// What the pen, the highlighter and the rest do on the page.
enum PdfTool: String, CaseIterable, Identifiable {
    case select, highlight, draw, eraser, text, note, shape, stamp, sign, image, measure, edit
    var id: String { rawValue }
    var title: String {
        switch self {
        case .select: return "Select"
        case .highlight: return "Highlight"
        case .draw: return "Draw"
        case .eraser: return "Eraser"
        case .text: return "Text"
        case .note: return "Comment"
        case .shape: return "Shapes"
        case .stamp: return "Stamp"
        case .sign: return "Sign"
        case .image: return "Image"
        case .measure: return "Measure"
        case .edit: return "Edit"
        }
    }
    var icon: String {
        switch self {
        case .select: return "cursorarrow"
        case .highlight: return "highlighter"
        case .draw: return "pencil.tip"
        case .eraser: return "eraser"
        case .text: return "textformat"
        case .note: return "text.bubble"
        case .shape: return "square.on.circle"
        case .stamp: return "seal"
        case .sign: return "signature"
        case .image: return "photo"
        case .measure: return "ruler"
        case .edit: return "character.cursor.ibeam"
        }
    }
    /// the tools that take a finger's (or the Pencil's) drag on the page instead of scrolling it
    var drags: Bool { [.highlight, .draw, .eraser, .shape, .measure].contains(self) }
}

enum PdfShape: String, CaseIterable, Identifiable {
    case rect, ellipse, cloud, line, arrow, polyline, polygon, callout
    var id: String { rawValue }
    var kind: PdfMark.Kind { PdfMark.Kind(rawValue: rawValue) ?? .rect }
    var title: String { PdfMark.kindName[kind] ?? rawValue }
    var icon: String {
        switch self {
        case .rect: return "rectangle"
        case .ellipse: return "circle"
        case .cloud: return "cloud"
        case .line: return "line.diagonal"
        case .arrow: return "arrow.up.right"
        case .polyline: return "point.topleft.down.to.point.bottomright.curvepath"
        case .polygon: return "pentagon"
        case .callout: return "text.bubble"
        }
    }
    /// made by taps, one point each, ended with Done
    var byTaps: Bool { self == .polyline || self == .polygon }
}

enum PdfMeasure: String, CaseIterable, Identifiable {
    case distance, perimeter, area
    var id: String { rawValue }
    var kind: PdfMark.Kind { PdfMark.Kind(rawValue: rawValue) ?? .distance }
    var title: String { PdfMark.kindName[kind] ?? rawValue }
}

/// what the highlighter does to the words it goes over
enum PdfTextStyle: String, CaseIterable, Identifiable {
    case highlight, underline, strike, squiggly
    var id: String { rawValue }
    var title: String { self == .highlight ? "Highlight" : (PdfMark.kindName[PdfMark.Kind(rawValue: rawValue) ?? .underline] ?? rawValue) }
    var icon: String {
        switch self {
        case .highlight: return "highlighter"
        case .underline: return "underline"
        case .strike: return "strikethrough"
        case .squiggly: return "scribble"
        }
    }
}

enum PdfLayout: String, CaseIterable, Identifiable {
    case continuous, single, twoUp
    var id: String { rawValue }
    var title: String { self == .continuous ? "Scroll" : self == .single ? "One page at a time" : "Side by side" }
}

/// One open PDF.
@MainActor @Observable
final class PdfTab: Identifiable {
    let id = UUID()
    private(set) var url: URL
    /// the data folder, when there is one (Save to Nexus, Send to your laptop)
    let root: URL?
    /// a file from outside the app (the Files app), reached through its security scope
    let scoped: Bool
    var doc: PDFDocument?
    var problem: String?
    var locked = false
    var dirty = false
    /// made here, with no file of its own yet
    var unsaved = false
    var startPage: Int?
    /// the card whose words are lit once the page shows (PdfCards.swift)
    var startCard: CardNote?
    @ObservationIgnored lazy var cards = PdfCards(self)

    let undo = UndoManager()
    var canUndo = false
    var canRedo = false
    /// bumped on every change to the marks, so the Comments list reads them again
    var revision = 0

    var tool: PdfTool = .select { didSet { if tool != oldValue { endPending(); selected = nil } } }
    var shape: PdfShape = .rect
    var measure: PdfMeasure = .distance
    var textStyle: PdfTextStyle = .highlight
    var colors: [PdfTool: String] = [.highlight: "#ffd54f", .draw: "#1d2650", .shape: "#d93025", .note: "#ffd54a", .text: "#111111", .measure: "#d93025"]
    var widths: [PdfTool: Double] = [.draw: 2, .shape: 2, .measure: 1]
    var opacity = 1.0
    var textSize = 14.0
    var stampId = "approved"
    var scale = PdfMark.Scale()
    var press = true

    /// the mark picked with Select (its id)
    var selected: String?
    /// a polygon's, lines' or measurement's points so far (page space) and its page
    var pending: [Double] = []
    var pendingPage: Int?

    var find = ""
    var found: [PDFSelection] = []
    var foundAt = 0
    var page = 0
    var pageCount = 0
    var dark = false
    var layout: PdfLayout = .continuous
    @ObservationIgnored weak var view: PDFView?
    /// Prepare form, while it is open
    var form: PdfFormDraft?
    /// the form's scripts (number and date formats, sums) by field name and the order its sums are worked out in, read when it
    /// opens and written back on every save (PDFKit keeps neither)
    var formScripts: [String: PdfFormPatch.Script] = [:]
    var formOrder: [String] = []
    /// Edit (round 3, PdfEdit.swift): the page's own words, pictures and links, read for this revision of the PDF, page by page
    @ObservationIgnored var editInfo: [Int: PdfEditPage] = [:]
    @ObservationIgnored var editRevision = -1
    @ObservationIgnored var editLoading: Set<Int> = []
    /// a page's lines and pictures came in (the layer over the pages draws again)
    var editTick = 0
    /// a Pages tool open (header and footer, watermark, crop, bookmarks…: PdfPageTools.swift)
    var pageTool: PdfPageTool?
    /// its mind map or its translation, over the page (PdfReader.swift)
    var reading: PdfReading?
    /// Show beside (iPad): the open PDF in the other half (this one: another place in it), and whether that half is on the left
    var besideId: UUID?
    var besideFirst = false
    var editKind: PdfEditKind = .content
    /// the next tap puts new words there (Words), or the next drag makes a link (Links)
    var editAdding = false
    var editLook = PdfEditLook()
    var pickedPicture: PdfPicturePick?
    /// a change being worked out ("Changing the words…") and what came of the last one
    var busy: String?
    var notice: String?
    // signed with a digital ID (PdfSeal.swift): PDFKit writes the whole file anew, which breaks every signature
    /// the signed PDF's own bytes while nothing has been changed since: what is saved, shared, printed and signed again
    @ObservationIgnored var exactData: Data?
    /// what `doc` was read from, when it has layers: the pages are written from it (PdfLayersPanel.swift)
    @ObservationIgnored var source: PdfSource?
    var sealed = false
    /// its signatures, once they are checked (nil: it has none, or not yet)
    var signs: [PdfSign]?
    @ObservationIgnored var signsTurn = 0
    /// he said to change it anyway, or it is the copy made to be changed
    @ObservationIgnored var changeAnyway = false
    @ObservationIgnored var waitingChanges: [(PdfTab) -> Void] = []
    /// Sign with a digital ID is open (for a field of the form, or a new box), and the box is being put on the page
    var signing: PdfSignAsk?
    var placing: PdfSignLook?
    /// Send for others to sign: the boxes are being put on the pages (PdfRequestBoxes.swift)
    var asking: PdfAskDraft?

    // layers (PdfLayersPanel.swift): the ones it has and which show; `flat`: the pages shown are a flattened copy, the whole PDF is `under`
    var layers: PdfLayers?
    var layersBusy = false
    @ObservationIgnored var under: PdfUnder?
    @ObservationIgnored var flat = false
    @ObservationIgnored var layersTurn = 0
    @ObservationIgnored var layersHis: [String: Bool] = [:]

    var name: String { (url.lastPathComponent as NSString).deletingPathExtension }
    /// the path inside the data folder, when it is there
    var dataPath: String? {
        guard let root else { return nil }
        let r = root.resolvingSymlinksInPath().standardizedFileURL.path, f = url.resolvingSymlinksInPath().standardizedFileURL.path
        return f.hasPrefix(r + "/") ? String(f.dropFirst(r.count + 1)) : nil
    }
    var color: String {
        get { colors[tool] ?? "#d93025" }
        set { colors[tool] = newValue }
    }
    var width: Double {
        get { widths[tool] ?? 2 }
        set { widths[tool] = newValue }
    }

    init(url: URL, root: URL?, scoped: Bool) {
        self.url = url
        self.root = root
        self.scoped = scoped
        load()
    }

    func load() {
        let access = scoped && url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        guard let d = PDFDocument(url: url) else {
            problem = FileManager.default.fileExists(atPath: url.path) ? "This file isn't a PDF Nexus can read." : "\(url.lastPathComponent) isn't there any more."
            return
        }
        problem = nil
        locked = d.isLocked
        let raw = readFile()
        sealFile()
        if !d.isLocked { _ = PdfMarkAnnotation.takeMarks(d, found: raw.map(PdfAnnots.read) ?? []) }
        doc = d
        let data = raw.map { Data($0) }
        source = data.flatMap { PdfSource(d, $0) }
        pageCount = d.pageCount
        undo.removeAllActions()
        refreshUndo()
        layersFresh(data)
    }

    /// the file's bytes (not for a PDF over 80 MB), with the form's scripts read from them; PDFKit keeps neither those nor the
    /// marks' own keys, which are read from these bytes too
    private func readFile() -> [UInt8]? {
        formScripts = [:]
        formOrder = []
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        guard size < 80_000_000, let data = try? Data(contentsOf: url, options: .mappedIfSafe) else { return nil }
        let bytes = [UInt8](data)
        let r = PdfFormPatch.read(bytes)
        formScripts = r.scripts
        formOrder = r.order
        return bytes
    }

    /// marks taken off a document made from `data` (Undo, a tool's result), their keys read from those bytes
    static func take(_ d: PDFDocument, _ data: Data?) {
        _ = PdfMarkAnnotation.takeMarks(d, found: data.map { PdfAnnots.read([UInt8]($0)) } ?? [])
    }

    /// the PDF as Save writes it: PDFKit's file with the form's scripts put back as Acrobat keeps them, and one with layers whole
    /// (a signed one nothing was changed in: its own bytes, untouched)
    func bytes() -> Data? {
        endTyping()
        if let exactData { return exactData }
        guard let d = wholeDoc(), let plain = d.dataRepresentation() else { return nil }
        var data = PdfMarkAnnotation.stamped(d, plain)
        if !formScripts.isEmpty || hasForm, let more = PdfFormPatch.apply([UInt8](data), scripts: formScripts, order: formOrder) { data = Data(more) }
        guard let from = flat ? under.flatMap({ PdfSource(d, $0.data) }) : source else { return data }
        return PdfLayerList.data(d, from: [from], saved: data) ?? data
    }

    func unlock(_ password: String) -> Bool {
        guard let d = doc, d.unlock(withPassword: password) else { return false }
        locked = false
        _ = PdfMarkAnnotation.takeMarks(d, found: readFile().map(PdfAnnots.read) ?? [])
        pageCount = d.pageCount
        revision += 1
        return true
    }

    func closed() { view = nil }

    func go(page i: Int) {
        guard let d = doc, let p = d.page(at: max(0, min(d.pageCount - 1, i))) else { return }
        view?.go(to: p)
    }

    func refreshUndo() {
        canUndo = undo.canUndo
        canRedo = undo.canRedo
    }

    // MARK: marks

    /// the marks found so far by id (a long PDF isn't looked through page by page each time the picked mark is drawn)
    @ObservationIgnored private var byId: [String: PdfMarkAnnotation] = [:]

    func annotation(_ id: String) -> PdfMarkAnnotation? {
        if let a = byId[id], a.page != nil, a.page?.document === doc { return a }
        guard let d = doc else { return nil }
        let found = PdfMarkAnnotation.marks(d).first { $0.mark.id == id }
        byId[id] = found
        return found
    }

    var selectedMark: PdfMark? { selected.flatMap { annotation($0)?.mark } }

    /// a new mark onto its page (Undo takes it off)
    func add(_ m: PdfMark, name: String? = nil) {
        guard let p = doc?.page(at: m.page), !held({ $0.add(m, name: name) }) else { return }
        p.addAnnotation(PdfMarkAnnotation(m))
        changed(name ?? ("Add " + m.name.lowercased())) { [weak self] in self?.remove(m.id, register: true) }
    }

    func remove(_ id: String, register: Bool = true) {
        guard let a = annotation(id), let p = a.page, !held({ $0.remove(id, register: register) }) else { return }
        let m = a.mark
        p.removeAnnotation(a)
        if selected == id { selected = nil }
        if register { changed("Delete " + m.name.lowercased()) { [weak self] in self?.add(m) } }
    }

    /// the mark as it is now (moved, sized, recoloured, written in, answered)
    func change(_ m: PdfMark, name: String = "Change") {
        guard let a = annotation(m.id) else { return }
        let old = a.mark
        guard old != m, !held({ $0.change(m, name: name) }) else { return }
        var next = m
        next.mod = PdfMark.now()
        a.update(next)
        changed(name) { [weak self] in self?.change(old, name: name) }
    }

    func reply(to id: String, _ text: String) {
        guard var m = annotation(id)?.mark, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        m.replies.append(.init(author: PdfMark.me, text: text.trimmingCharacters(in: .whitespacesAndNewlines)))
        change(m, name: "Reply")
    }

    /// a plain annotation (a highlight, a text box), the kind the laptop's pdf.js makes, onto a page
    func addPlain(_ a: PDFAnnotation, on page: PDFPage, name: String) {
        guard !held({ [weak self] t in if t === self { t.addPlain(a, on: page, name: name) } }) else { return }
        page.addAnnotation(a)
        changed(name) { [weak self] in self?.removePlain(a, name: name) }
    }

    func removePlain(_ a: PDFAnnotation, name: String = "Delete") {
        guard let page = a.page, !held({ [weak self] t in if t === self { t.removePlain(a, name: name) } }) else { return }
        page.removeAnnotation(a)
        changed(name) { [weak self] in self?.addPlain(a, on: page, name: name) }
    }

    /// The words picked, marked the way the highlighter is set: a plain highlight (as the laptop's), or an underline, strikethrough
    /// or squiggle mark of Nexus's.
    func mark(_ sel: PDFSelection, as style: PdfTextStyle, color: String? = nil) {
        guard let d = doc, !held({ [weak self] t in if t === self { t.mark(sel, as: style, color: color) } }) else { return }
        let c = color ?? colors[.highlight] ?? "#ffd54f"
        // (the lines of one highlight have the same second on them: PdfLights.joined)
        let now = Date()
        undo.beginUndoGrouping()
        defer { undo.endUndoGrouping(); refreshUndo() }
        for p in sel.pages {
            let lines = sel.selectionsByLine().filter { $0.pages.contains(p) }
            let boxes = lines.map { $0.bounds(for: p) }.filter { $0.width > 0.5 && $0.height > 0.5 }
            guard !boxes.isEmpty else { continue }
            let words = lines.compactMap(\.string).joined(separator: " ")
            if style == .highlight {
                for b in boxes {
                    let a = PDFAnnotation(bounds: b, forType: .highlight, withProperties: nil)
                    a.color = PdfMarkAnnotation.ui(c).withAlphaComponent(0.5)
                    a.contents = nil
                    a.userName = PdfMark.me
                    a.modificationDate = now
                    addPlain(a, on: p, name: "Highlight")
                }
            } else {
                var quads: [Double] = []
                for b in boxes { quads += [b.minX, b.maxY, b.maxX, b.maxY, b.minX, b.minY, b.maxX, b.minY] }
                let kind = PdfMark.Kind(rawValue: style.rawValue) ?? .underline
                let tone = style == .strike ? "#d93025" : (color ?? (style == .underline ? "#1a73e8" : "#d93025"))
                add(PdfMark(page: d.index(for: p), kind: kind, color: tone, width: 1, quads: quads, quote: words), name: style.title)
            }
        }
    }

    private func changed(_ name: String, undoing: @escaping () -> Void) {
        unseal()
        undo.registerUndo(withTarget: self) { _ in undoing() }
        undo.setActionName(name)
        dirty = true
        revision += 1
        refreshUndo()
    }

    func undoLast() { undo.undo(); revision += 1; refreshUndo(); dirty = true }
    func redoLast() { undo.redo(); revision += 1; refreshUndo(); dirty = true }

    // MARK: points in progress (polygons, lines, perimeter and area)

    func endPending() {
        pending = []
        pendingPage = nil
    }

    /// Done on a polygon, lines, perimeter or area: the mark from the points tapped
    func finishPending() {
        defer { endPending() }
        guard let page = pendingPage, pending.count >= 4 else { return }
        if tool == .measure {
            guard measure == .distance || pending.count >= (measure == .area ? 6 : 4) else { return }
            add(PdfMark(page: page, kind: measure.kind, color: colors[.measure] ?? "#d93025", width: widths[.measure] ?? 1, pts: pending, scale: scale))
        } else if tool == .shape {
            guard shape != .polygon || pending.count >= 6 else { return }
            add(PdfMark(page: page, kind: shape.kind, color: colors[.shape] ?? "#d93025", width: widths[.shape] ?? 2, pts: pending))
        }
    }

    // MARK: find

    func runFind() {
        guard let d = doc else { return }
        let q = find.trimmingCharacters(in: .whitespaces)
        found = q.isEmpty ? [] : d.findString(q, withOptions: [.caseInsensitive, .diacriticInsensitive])
        foundAt = 0
        showFound()
    }

    func step(_ by: Int) {
        guard !found.isEmpty else { return }
        foundAt = (foundAt + by + found.count) % found.count
        showFound()
    }

    func showFound() {
        for (i, s) in found.enumerated() { s.color = i == foundAt ? UIColor.systemOrange : UIColor.systemYellow.withAlphaComponent(0.6) }
        view?.highlightedSelections = found.isEmpty ? nil : found
        if foundAt < found.count { view?.go(to: found[foundAt]) }
    }

    // MARK: saving

    /// Writes the PDF into its own file (the marks in it as real annotations), keeping the copy it replaces first.
    func save() throws {
        guard doc != nil, !unsaved else { return }
        if form != nil { finishForm() }
        guard let data = bytes() else { throw PdfError.write }
        let access = scoped && url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        PdfVersions.keep(url)
        try FolderAccess.writeData(url, data)
        dirty = false
        if exactData == nil { seal(data) }
    }

    /// after Save as: the tab is that file from now on
    func moved(to u: URL) {
        url = u
        unsaved = false
        dirty = false
        if exactData == nil, sealed, let data = bytes() { seal(data) }
    }

    /// An earlier copy put back: the PDF as it was then (the one it replaces kept too), opened again.
    func putBack(_ v: PdfVersions.Version) throws {
        let access = scoped && url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        PdfVersions.keep(url)
        try FolderAccess.writeData(url, try Data(contentsOf: v.url))
        changeAnyway = false
        load()
        view?.document = doc
        dirty = false
        revision += 1
    }

    // MARK: pages (Organize)

    /// A change to the pages, with Undo putting the whole PDF back as it was.
    func pages(_ name: String, _ change: @escaping (PDFDocument) -> Void) {
        guard doc != nil, !held({ $0.pages(name, change) }) else { return }
        let before = bytes()
        exactData = nil
        wholeBack()
        guard let d = doc else { return }
        change(d)
        pageCount = d.pageCount
        if let before {
            undo.registerUndo(withTarget: self) { t in t.restore(before, name: name) }
            undo.setActionName(name)
        }
        dirty = true
        revision += 1
        refreshUndo()
        layersFresh()
    }

    /// A whole new document in this tab (a tool's result: OCR'd, redacted, compressed…), shown as a change not yet saved; Undo
    /// puts the one before back.
    /// `data`: the bytes it was read from. `signed`: they were just signed, and are kept as they are.
    func replace(with d: PDFDocument, from data: Data, name: String, signed: Bool = false) {
        guard signed || !held({ $0.replace(with: d, from: data, name: name) }) else { return }
        let before = bytes()
        exactData = nil
        let at = page
        Self.take(d, data)
        doc = d
        source = PdfSource(d, data)
        view?.document = d
        pageCount = d.pageCount
        stay(at)
        if let before {
            undo.registerUndo(withTarget: self) { t in t.restore(before, name: name) }
            undo.setActionName(name)
        }
        dirty = true
        revision += 1
        refreshUndo()
        layersFresh(data)
        if signed { seal(data) }
    }

    private func restore(_ data: Data, name: String) {
        guard let d = PDFDocument(data: data) else { return }
        let now = bytes()
        let at = page
        Self.take(d, data)
        doc = d
        source = PdfSource(d, data)
        view?.document = d
        pageCount = d.pageCount
        stay(at)
        if let now { undo.registerUndo(withTarget: self) { t in t.restore(now, name: name) } }
        seal(data)
        dirty = true
        revision += 1
        refreshUndo()
        layersFresh(data)
    }

    /// back on the page that was in view after the whole document changed (PDFKit shows a new one from its top)
    private func stay(_ at: Int) {
        guard at > 0, let v = view, let d = doc, let p = d.page(at: min(at, d.pageCount - 1)) else { return }
        v.go(to: p)
    }

    /// the picked pages (from 0) of the whole PDF as a file of their own, with its layers
    func picked(_ pages: [Int]) -> Data? {
        endTyping()
        guard let d = wholeDoc(), let made = subset(pages, of: d)?.dataRepresentation() else { return nil }
        guard PdfLayerList.has(d), !d.isEncrypted, let all = bytes() else { return made }
        let list = pages.compactMap { i in d.page(at: i).map { PdfWhole.Page(from: (0, i), turn: $0.rotation) } }
        return PdfWhole.write([UInt8](made), pages: list, files: [[UInt8](all)]).map { Data($0) } ?? made
    }

    /// the picked pages (from 0) as a PDF of their own, with the layers that show (`of`: of this document instead)
    func subset(_ pages: [Int], of whole: PDFDocument? = nil) -> PDFDocument? {
        endTyping()
        guard let d = whole ?? doc, let data = d.dataRepresentation(), let copy = PDFDocument(data: data) else { return nil }
        let keep = Set(pages)
        for i in stride(from: copy.pageCount - 1, through: 0, by: -1) where !keep.contains(i) { copy.removePage(at: i) }
        // in the order picked
        let order = pages.filter { $0 < d.pageCount }
        if order != order.sorted() {
            let out = PDFDocument()
            let sortedKept = order.sorted()
            for (k, i) in order.enumerated() {
                if let pos = sortedKept.firstIndex(of: i), let p = copy.page(at: pos)?.copy() as? PDFPage { out.insert(p, at: k) }
            }
            return out
        }
        return copy
    }
}

enum PdfError: LocalizedError {
    case write
    var errorDescription: String? { "Nexus couldn't write this PDF." }
}

/// Each save keeps the copy it replaces (the laptop's pdf-versions), in this device's own storage: Earlier copies puts one back.
enum PdfVersions {
    struct Version: Identifiable {
        let url: URL
        let at: Date
        var id: URL { url }
    }
    static let keepCount = 20

    static func folder(for file: URL) -> URL {
        // FNV-1a of the file's path, as the laptop names its folders
        var h: UInt64 = 0xcbf29ce484222325
        for b in file.standardizedFileURL.path.utf8 { h ^= UInt64(b); h = h &* 0x100000001b3 }
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("pdf-versions", isDirectory: true).appendingPathComponent(String(format: "%016llx", h), isDirectory: true)
    }

    static func keep(_ file: URL) {
        let fm = FileManager.default
        guard fm.fileExists(atPath: file.path) else { return }
        let dir = folder(for: file)
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        try? file.path.write(to: dir.appendingPathComponent("path.txt"), atomically: true, encoding: .utf8)
        let ms = Int64(Date().timeIntervalSince1970 * 1000)
        try? fm.copyItem(at: file, to: dir.appendingPathComponent("\(ms).pdf"))
        for v in list(file).dropFirst(keepCount) { try? fm.removeItem(at: v.url) }
    }

    /// newest first
    static func list(_ file: URL) -> [Version] {
        let dir = folder(for: file)
        let names = (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []
        var out: [Version] = []
        for n in names where n.hasSuffix(".pdf") {
            guard let ms = Double(n.dropLast(4)) else { continue }
            out.append(Version(url: dir.appendingPathComponent(n), at: Date(timeIntervalSince1970: ms / 1000)))
        }
        return out.sorted { $0.at > $1.at }
    }
}

/// The PDFs opened lately, for the start page: a bookmark for each (a file from the Files app opens again without asking).
enum PdfRecents {
    struct Item: Codable, Identifiable, Hashable {
        var name: String
        var path: String
        var bookmark: Data?
        var at: Double
        var id: String { path }
    }
    static let key = "pdfRecents"

    static func all() -> [Item] {
        guard let d = UserDefaults.standard.data(forKey: key), let list = try? JSONDecoder().decode([Item].self, from: d) else { return [] }
        return list
    }

    @MainActor static func add(_ t: PdfTab) {
        guard !t.unsaved else { return }
        let access = t.scoped && t.url.startAccessingSecurityScopedResource()
        defer { if access { t.url.stopAccessingSecurityScopedResource() } }
        let mark = try? t.url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
        var list = all().filter { $0.path != t.url.standardizedFileURL.path }
        list.insert(Item(name: t.name, path: t.url.standardizedFileURL.path, bookmark: mark, at: Date().timeIntervalSince1970), at: 0)
        if let d = try? JSONEncoder().encode(Array(list.prefix(12))) { UserDefaults.standard.set(d, forKey: key) }
    }

    static func remove(_ item: Item) {
        let list = all().filter { $0.path != item.path }
        if let d = try? JSONEncoder().encode(list) { UserDefaults.standard.set(d, forKey: key) }
    }

    /// the file again (through its bookmark when it is outside the app), and whether it needs its security scope
    static func resolve(_ item: Item) -> (url: URL, scoped: Bool)? {
        if let b = item.bookmark {
            var stale = false
            if let u = try? URL(resolvingBookmarkData: b, options: [], relativeTo: nil, bookmarkDataIsStale: &stale) {
                return (u, !u.path.hasPrefix(FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].path))
            }
        }
        let u = URL(fileURLWithPath: item.path)
        return FileManager.default.fileExists(atPath: u.path) ? (u, false) : nil
    }
}

/// The signatures kept for next time (Sign), on this device: pictures with see-through backgrounds.
enum PdfSignatures {
    static var folder: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("pdf-signatures", isDirectory: true)
    }
    static func all() -> [URL] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        return names.filter { $0.hasSuffix(".png") }.sorted(by: >).map { folder.appendingPathComponent($0) }
    }
    @discardableResult
    static func keep(_ png: Data) -> URL? {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let u = folder.appendingPathComponent("\(Int64(Date().timeIntervalSince1970 * 1000)).png")
        return (try? png.write(to: u)) == nil ? nil : u
    }
    static func remove(_ u: URL) { try? FileManager.default.removeItem(at: u) }
}
