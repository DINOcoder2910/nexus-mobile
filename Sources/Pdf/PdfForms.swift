import NexusCore
import PDFKit
import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// Prepare form while it is open (round 6, the laptop's FormsLayer.tsx): the form's fields as they will be written, with their own
/// Undo, until Done writes them into the PDF (one change the tab's Undo takes back) or Cancel leaves the PDF as it was.
@MainActor @Observable final class PdfFormDraft {
    var fields: [PdfField]
    let before: [PdfField]
    /// the widget each field already in the PDF was read from
    let origs: [String: PDFAnnotation]
    var selected: String?
    /// the kind of field a tap puts in (nil: a tap picks one)
    var adding: PdfField.Kind?
    var past: [[PdfField]] = []
    var future: [[PdfField]] = []
    /// what Find fields did ("Found 6 fields")
    var note: String?
    var finding = false
    @ObservationIgnored private var lastEdit: (id: String, at: Date)?

    init(fields: [PdfField], origs: [String: PDFAnnotation]) {
        self.fields = fields
        before = fields
        self.origs = origs
    }

    var picked: PdfField? { selected.flatMap { id in fields.first { $0.id == id } } }

    /// a change with Undo; typing into one field's name or tip in a row is one change
    func edit(_ id: String? = nil, coalesce: Bool = false, _ body: (inout [PdfField]) -> Void) {
        let now = Date()
        let same: Bool = {
            guard coalesce, let l = lastEdit else { return false }
            return l.id == (id ?? "") && now.timeIntervalSince(l.at) < 1.5
        }()
        if !same {
            past.append(fields)
            future.removeAll()
        }
        lastEdit = coalesce ? (id ?? "", now) : nil
        body(&fields)
    }
    func set(_ id: String, coalesce: Bool = false, _ body: (inout PdfField) -> Void) {
        guard let k = fields.firstIndex(where: { $0.id == id }) else { return }
        edit(id, coalesce: coalesce) { body(&$0[k]) }
    }
    func undo() {
        guard let p = past.popLast() else { return }
        future.append(fields)
        fields = p
        if let s = selected, !fields.contains(where: { $0.id == s }) { selected = nil }
    }
    func redo() {
        guard let f = future.popLast() else { return }
        past.append(fields)
        fields = f
    }
    func remove(_ id: String) {
        edit { $0.removeAll { $0.id == id } }
        if selected == id { selected = nil }
    }
    /// a new field, `at` its middle (page space)
    func add(_ kind: PdfField.Kind, page: Int, at: CGPoint) {
        let (w, h) = kind.size
        var f = PdfField(kind: kind, page: page, rect: [at.x - w / 2, at.y - h / 2, at.x + w / 2, at.y + h / 2])
        let used = Set(fields.map(\.name))
        if kind == .radio {
            // a radio button joins the group picked just before, else starts one
            if let p = picked, p.kind == .radio { f.name = p.name } else { f.name = PdfForms.freeName(kind.base, used: used, numbered: true) }
            f.on = "Choice\(fields.filter { $0.kind == .radio && $0.name == f.name }.count + 1)"
        } else {
            f.name = PdfForms.freeName(kind.base, used: used, numbered: true)
        }
        edit { $0.append(f) }
        selected = f.id
    }
    /// keeps every field Find fields put in
    func keepFound() { edit { for k in $0.indices { $0[k].found = false } } }
}

extension PdfTab {
    static func isWidget(_ a: PDFAnnotation) -> Bool { a.type == "Widget" && !(a is PdfMarkAnnotation) }

    func flags(_ a: PDFAnnotation) -> Int { (a.value(forAnnotationKey: .widgetFieldFlags) as? NSNumber)?.intValue ?? 0 }

    /// the form's fields as the PDF has them now, one per widget, page by page and top to bottom
    func readFields() -> (fields: [PdfField], origs: [String: PDFAnnotation]) {
        guard let d = doc else { return ([], [:]) }
        var out: [PdfField] = []
        var origs: [String: PDFAnnotation] = [:]
        for i in 0..<d.pageCount {
            guard let p = d.page(at: i) else { continue }
            let ws = p.annotations.filter(Self.isWidget).sorted { $0.bounds.maxY != $1.bounds.maxY ? $0.bounds.maxY > $1.bounds.maxY : $0.bounds.minX < $1.bounds.minX }
            for a in ws {
                let kind: PdfField.Kind
                switch a.widgetFieldType {
                case .text: kind = .text
                case .button:
                    switch a.widgetControlType {
                    case .checkBoxControl: kind = .check
                    case .radioButtonControl: kind = .radio
                    default: kind = .button
                    }
                case .choice: kind = a.isListChoice ? .list : .dropdown
                case .signature: kind = .signature
                default: continue
                }
                let b = a.bounds
                var f = PdfField(kind: kind, name: a.fieldName ?? "", page: i, rect: [b.minX, b.minY, b.maxX, b.maxY])
                f.format = nil
                let ff = flags(a)
                f.tip = a.value(forAnnotationKey: PDFAnnotationKey(rawValue: "/TU")) as? String ?? ""
                f.readOnly = a.isReadOnly || ff & 1 != 0
                f.required = ff & 2 != 0
                f.border = (a.border?.lineWidth ?? 0) > 0
                f.multiline = a.isMultiline
                f.maxLen = a.maximumLength
                f.options = a.choices ?? []
                f.editable = ff & (1 << 18) != 0
                f.multi = ff & (1 << 21) != 0
                if kind == .check || kind == .radio { f.on = a.buttonWidgetStateString.isEmpty ? "Yes" : a.buttonWidgetStateString }
                if let s = formScripts[f.name] {
                    let fmt = PdfForms.parseFormat(s.F)
                    if kind == .text, case .date? = fmt { f.kind = .date }
                    f.format = fmt
                    f.calc = PdfForms.parseCalc(s.C)
                    f.script = s.C != nil && f.calc == nil
                }
                out.append(f)
                origs[f.id] = a
            }
        }
        return (out, origs)
    }

    /// Prepare form: the fields read, their widgets hidden while the draft draws them
    func startForm() {
        guard form == nil, doc != nil, !held({ $0.startForm() }) else { return }
        tool = .select
        wholeBack()
        let r = readFields()
        for a in r.origs.values { a.shouldDisplay = false }
        form = PdfFormDraft(fields: r.fields, origs: r.origs)
    }

    func cancelForm() {
        guard let f = form else { return }
        for a in f.origs.values { a.shouldDisplay = true }
        form = nil
        view?.setNeedsDisplay()
        if layers?.plain == false { showLayers() }
    }

    /// Done: the draft written into the PDF as Acrobat keeps a form, as one change Undo takes back
    func finishForm() {
        guard let draft = form, let d = doc else { return }
        let given = PdfForms.nameAll(draft.fields.filter { $0.name.isEmpty }, keep: draft.fields.filter { !$0.name.isEmpty })
        let fields = draft.fields.map { f in given.first { $0.id == f.id } ?? f }
        let before = bytes()
        exactData = nil
        let oldScripts = formScripts, oldOrder = formOrder
        let was = Dictionary(draft.before.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        for b in draft.before where !fields.contains(where: { $0.id == b.id }) {
            if let a = draft.origs[b.id] { a.page?.removeAnnotation(a) }
            formScripts[b.name] = PdfFormPatch.Script()
        }
        for f in fields {
            guard let page = d.page(at: f.page) else { continue }
            if let a = draft.origs[f.id] {
                if let b = was[f.id], b != f {
                    write(f, into: a, page: page)
                    if b.name != f.name { formScripts[b.name] = PdfFormPatch.Script() }
                    if !f.script { formScripts[f.name] = PdfForms.script(f) }
                }
            } else {
                page.addAnnotation(make(f))
                formScripts[f.name] = PdfForms.script(f)
            }
        }
        for a in draft.origs.values { a.shouldDisplay = true }
        formScripts = formScripts.filter { name, s in !s.isEmpty || fields.contains { $0.name == name } || oldScripts[name] != nil }
        formOrder = PdfForms.calcOrder(fields.map { f in
            var g = f
            if f.script || (f.calc == nil && formScripts[f.name]?.C != nil) { g.script = true }
            return g
        })
        form = nil
        if let before {
            undo.registerUndo(withTarget: self) { t in t.restoreForm(before, scripts: oldScripts, order: oldOrder) }
            undo.setActionName("Prepare form")
        }
        dirty = true
        revision += 1
        refreshUndo()
        view?.setNeedsDisplay()
        recalc()
        layersFresh()
    }

    private func restoreForm(_ data: Data, scripts: [String: PdfFormPatch.Script], order: [String]) {
        let now = bytes(), nowScripts = formScripts, nowOrder = formOrder
        guard let d = PDFDocument(data: data) else { return }
        Self.take(d, data)
        doc = d
        source = PdfSource(d, data)
        view?.document = d
        formScripts = scripts
        formOrder = order
        if let now { undo.registerUndo(withTarget: self) { t in t.restoreForm(now, scripts: nowScripts, order: nowOrder) } }
        seal(data)
        dirty = true
        revision += 1
        refreshUndo()
        layersFresh(data)
    }

    /// a new widget for a field
    private func make(_ f: PdfField) -> PDFAnnotation {
        let a = PDFAnnotation(bounds: Self.rect(f), forType: .widget, withProperties: nil)
        switch f.kind {
        case .text, .date: a.widgetFieldType = .text
        case .check: a.widgetFieldType = .button; a.widgetControlType = .checkBoxControl
        case .radio: a.widgetFieldType = .button; a.widgetControlType = .radioButtonControl
        case .button: a.widgetFieldType = .button; a.widgetControlType = .pushButtonControl; a.caption = f.name
        case .dropdown, .list: a.widgetFieldType = .choice; a.isListChoice = f.kind == .list
        case .signature: a.widgetFieldType = .signature
        }
        a.backgroundColor = UIColor(red: 0.85, green: 0.9, blue: 1, alpha: 0.35)
        write(f, into: a, page: nil)
        return a
    }

    static func rect(_ f: PdfField) -> CGRect { CGRect(x: f.rect[0], y: f.rect[1], width: f.rect[2] - f.rect[0], height: f.rect[3] - f.rect[1]) }

    private func write(_ f: PdfField, into a: PDFAnnotation, page: PDFPage?) {
        a.bounds = Self.rect(f)
        if let page, let now = a.page, now !== page {
            now.removeAnnotation(a)
            page.addAnnotation(a)
        }
        a.fieldName = f.name
        a.setValue(f.tip as NSString, forAnnotationKey: PDFAnnotationKey(rawValue: "/TU"))
        if f.tip.isEmpty { a.removeValue(forAnnotationKey: PDFAnnotationKey(rawValue: "/TU")) }
        a.isReadOnly = f.readOnly
        if f.border {
            let b = PDFBorder()
            b.lineWidth = 1
            a.border = b
            a.color = UIColor(white: 0.45, alpha: 1)
        } else {
            a.border = nil
        }
        switch f.kind {
        case .text, .date:
            a.isMultiline = f.multiline
            a.maximumLength = f.maxLen
            a.font = UIFont(name: "Helvetica", size: f.size > 0 ? f.size : min(12, max(7, (f.rect[3] - f.rect[1]) * 0.6)))
        case .check, .radio:
            a.buttonWidgetStateString = f.on.isEmpty ? "Yes" : f.on
        case .dropdown, .list:
            a.choices = f.options
        default: break
        }
        var ff = flags(a)
        ff = f.required ? ff | 2 : ff & ~2
        ff = f.readOnly ? ff | 1 : ff & ~1
        if f.kind == .dropdown { ff = f.editable ? ff | (1 << 18) : ff & ~(1 << 18) }
        if f.kind == .list { ff = f.multi ? ff | (1 << 21) : ff & ~(1 << 21) }
        if ff != flags(a) { a.setValue(NSNumber(value: ff), forAnnotationKey: .widgetFieldFlags) }
    }

    // MARK: Find fields

    /// the fields each page asks for (all pages of a form up to 40; else this page)
    func findFields() async {
        guard let draft = form, let d = doc else { return }
        draft.finding = true
        let pages = d.pageCount <= 40 ? Array(0..<d.pageCount) : [page]
        var found: [PdfField] = []
        for i in pages {
            guard let p = d.page(at: i) else { continue }
            let taken = draft.fields.filter { $0.page == i }.map(\.rect)
            found += Self.find(on: p, index: i, taken: taken)
            await Task.yield()
        }
        let named = PdfForms.nameAll(found, keep: draft.fields)
        draft.edit { $0 += named }
        draft.note = named.isEmpty ? "No empty boxes or lines to write on were found." : "Found \(named.count) field\(named.count == 1 ? "" : "s"). Look them over, then Done."
        draft.finding = false
    }

    /// one page drawn as dark and light pixels (2 a point, without its annotations) and its words, for PdfForms.findFields
    static func find(on p: PDFPage, index: Int, taken: [[Double]]) -> [PdfField] {
        guard let cg = p.pageRef else { return [] }
        let box = p.bounds(for: .cropBox)
        let S = 2.0
        let W = max(1, Int(box.width * S)), H = max(1, Int(box.height * S))
        guard W * H < 40_000_000, let cx = CGContext(data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: W,
                                                     space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return [] }
        cx.setFillColor(gray: 1, alpha: 1)
        cx.fill(CGRect(x: 0, y: 0, width: W, height: H))
        cx.scaleBy(x: S, y: S)
        cx.translateBy(x: -box.minX, y: -box.minY)
        cx.drawPDFPage(cg)
        guard let raw = cx.data else { return [] }
        let px = raw.bindMemory(to: UInt8.self, capacity: W * H)
        var dark = [UInt8](repeating: 0, count: W * H)
        for k in 0..<(W * H) where px[k] < 150 { dark[k] = 1 }
        return PdfForms.findFields(.init(dark: dark, w: W, h: H, scale: S, x0: box.minX, y0: box.minY), items: items(p), page: index, taken: taken)
    }

    /// the page's words as runs on one line (as pdf.js gives its text items), in page space: PDFKit's own lines of the page's text,
    /// each cut where a wide gap or a run of spaces parts it (a character's index in `page.string` doesn't always match
    /// `characterBounds(at:)`'s, CI Dec 21, so each line is read through its own selection)
    static func items(_ p: PDFPage) -> [PdfForms.Item] {
        guard let all = p.selection(for: p.bounds(for: .cropBox)) else { return [] }
        var out: [PdfForms.Item] = []
        for line in all.selectionsByLine().prefix(2000) {
            let text = (line.string ?? "").trimmingCharacters(in: .newlines)
            let b = line.bounds(for: p)
            guard !text.trimmingCharacters(in: .whitespaces).isEmpty, b.width > 0 else { continue }
            // phrases parted by three spaces or a tab, placed along the line by their share of its letters
            let chars = Array(text)
            let per = b.width / CGFloat(max(1, chars.count))
            var k = 0
            while k < chars.count {
                while k < chars.count, chars[k] == " " || chars[k] == "\t" { k += 1 }
                var e = k
                while e < chars.count {
                    if chars[e] == "\t" { break }
                    if e + 2 < chars.count, chars[e] == " ", chars[e + 1] == " ", chars[e + 2] == " " { break }
                    e += 1
                }
                if e > k {
                    out.append(PdfForms.Item(str: String(chars[k..<e]), x: b.minX + per * CGFloat(k), y: b.minY, w: per * CGFloat(e - k), h: b.height))
                }
                k = e
            }
        }
        return out
    }

    // MARK: filling in

    /// each widget by its field's name
    func widgets() -> [String: [PDFAnnotation]] {
        guard let d = doc else { return [:] }
        var out: [String: [PDFAnnotation]] = [:]
        for i in 0..<d.pageCount { for a in d.page(at: i)?.annotations ?? [] where Self.isWidget(a) { out[a.fieldName ?? "", default: []].append(a) } }
        return out
    }

    /// what a field holds now: its words, a ticked box's value (or Off), a list's picks
    static func value(_ ws: [PDFAnnotation]) -> PdfForms.Value {
        guard let a = ws.first else { return .one("") }
        if a.widgetFieldType == .button {
            let on = ws.first { $0.buttonWidgetState == .onState }
            return .one(on.map { $0.buttonWidgetStateString.isEmpty ? "Yes" : $0.buttonWidgetStateString } ?? "Off")
        }
        return .one(a.widgetStringValue ?? "")
    }

    /// sums worked out again after a field changed (the ones others add up first), as Acrobat does while a form is filled in
    func recalc() {
        let calcs = formScripts.compactMap { name, s in PdfForms.parseCalc(s.C).map { (name, $0, PdfForms.parseFormat(s.F)) } }
        guard !calcs.isEmpty else { return }
        let ws = widgets()
        var values = ws.mapValues { Self.value($0).first }
        let order = formOrder + calcs.map(\.0).filter { !formOrder.contains($0) }
        var changed = false
        for name in order {
            guard let hit = calcs.first(where: { $0.0 == name }), let targets = ws[name] else { continue }
            let c = hit.1, fmt = hit.2
            var sep = 0
            if case .number(_, let s, _)? = fmt { sep = s }
            let v = PdfForms.value(PdfForms.calculate(c, values: values, sep: sep), fmt)
            values[name] = v
            for a in targets where a.widgetStringValue != v { a.widgetStringValue = v; changed = true }
        }
        if changed { exactData = nil; dirty = true }
    }

    /// The box being typed in closed: PDFKit puts what was typed into the form only then, so without this the last answer was
    /// missing from Save, Print and Form data when they were pressed straight after typing it.
    func endTyping() {
        guard form == nil, let v = view, Self.typing(in: v) else { return }
        v.endEditing(true)
        recalc()
    }
    private static func typing(in v: UIView) -> Bool { v.subviews.contains { ($0.isFirstResponder && $0 is UITextInput) || typing(in: $0) } }

    /// the form's data, field by field
    func formValues() -> [PdfForms.FieldValue] {
        endTyping()
        return widgets().sorted { $0.key < $1.key }.compactMap { name, ws in
            guard !name.isEmpty, let a = ws.first else { return nil }
            let kind: PdfField.Kind = a.widgetFieldType == .button ? (a.widgetControlType == .radioButtonControl ? .radio : .check)
                : a.widgetFieldType == .choice ? (a.isListChoice ? .list : .dropdown) : a.widgetFieldType == .signature ? .signature : .text
            if kind == .signature || a.widgetControlType == .pushButtonControl { return nil }
            return PdfForms.FieldValue(name: name, kind: kind, value: Self.value(ws))
        }
    }

    /// values put into the fields by name (Clear: each field empty), as one change with Undo; says how many it filled
    @discardableResult
    func fill(_ values: [String: PdfForms.Value]?, name: String) -> (filled: Int, unknown: [String]) {
        guard doc != nil else { return (0, []) }
        let before = bytes()
        exactData = nil
        let ws = widgets()
        var filled = 0
        for (field, list) in ws where !field.isEmpty {
            let v: PdfForms.Value
            if let values { guard let x = values[field] else { continue }; v = x } else { v = .one("") }
            let one = v.first
            if list[0].widgetFieldType == .button {
                for a in list where a.widgetControlType != .pushButtonControl {
                    let on = a.buttonWidgetStateString.isEmpty ? "Yes" : a.buttonWidgetStateString
                    let tick = a.widgetControlType == .radioButtonControl ? one == on : (["yes", "on", "true", "1", "x", "✓"].contains(one.lowercased()) || one == on)
                    a.buttonWidgetState = tick ? .onState : .offState
                }
            } else {
                for a in list where !(a.isReadOnly && values != nil) { a.widgetStringValue = one }
            }
            filled += 1
        }
        let unknown = values.map { $0.keys.filter { ws[$0] == nil }.sorted() } ?? []
        if let before {
            undo.registerUndo(withTarget: self) { t in t.restoreForm(before, scripts: t.formScripts, order: t.formOrder) }
            undo.setActionName(name)
        }
        dirty = true
        refreshUndo()
        recalc()
        return (filled, unknown)
    }

    var hasForm: Bool {
        guard let d = doc else { return false }
        for i in 0..<d.pageCount where d.page(at: i)?.annotations.contains(where: Self.isWidget) == true { return true }
        return false
    }

    /// a date field's format, when the field is one
    func dateFormat(_ a: PDFAnnotation) -> String? {
        guard a.widgetFieldType == .text, let s = formScripts[a.fieldName ?? ""], case .date(let fmt)? = PdfForms.parseFormat(s.F) else { return nil }
        return fmt
    }
}

// MARK: the page while preparing

/// The fields drawn over the pages while Prepare form is open: each box with its name, the picked one with a corner to size it,
/// the ones Find fields put in dashed until they're looked at.
final class PdfFormOverlay: UIView {
    weak var pdf: PDFView?
    weak var tab: PdfTab?

    override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = false
        backgroundColor = .clear
        isUserInteractionEnabled = false
        contentMode = .redraw
    }
    required init?(coder: NSCoder) { nil }

    override func draw(_ rect: CGRect) {
        guard let pdf, let t = tab, let draft = t.form, let d = t.doc, let cx = UIGraphicsGetCurrentContext() else { return }
        let accent = Kit.ui.accent
        for page in pdf.visiblePages {
            let i = d.index(for: page)
            for f in draft.fields where f.page == i {
                let r = pdf.convert(PdfTab.rect(f), from: page)
                let picked = f.id == draft.selected
                let colour = f.found ? UIColor.systemOrange : accent
                cx.setFillColor(colour.withAlphaComponent(picked ? 0.18 : 0.08).cgColor)
                cx.fill(r)
                cx.setStrokeColor(colour.cgColor)
                cx.setLineWidth(picked ? 2 : 1)
                cx.setLineDash(phase: 0, lengths: f.found ? [4, 3] : [])
                if f.kind == .radio { cx.strokeEllipse(in: r) } else { cx.stroke(r) }
                cx.setLineDash(phase: 0, lengths: [])
                let label = f.name.isEmpty ? f.kind.base : f.name
                let attrs: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 10, weight: .medium), .foregroundColor: colour]
                (label as NSString).draw(at: CGPoint(x: r.minX + 2, y: r.minY - 13), withAttributes: attrs)
                if picked {
                    let c = CGPoint(x: r.maxX, y: r.maxY)
                    cx.setFillColor(UIColor.white.cgColor)
                    cx.fillEllipse(in: CGRect(x: c.x - 6, y: c.y - 6, width: 12, height: 12))
                    cx.setStrokeColor(accent.cgColor)
                    cx.setLineWidth(2)
                    cx.strokeEllipse(in: CGRect(x: c.x - 6, y: c.y - 6, width: 12, height: 12))
                }
            }
        }
    }
}

// MARK: the bar and the Fields panel

/// The bar over the page while Prepare form is open: the kinds of field a tap puts in, Find fields, Undo, Cancel and Done.
struct PdfFormBar: View {
    @Bindable var tab: PdfTab
    @Bindable var draft: PdfFormDraft
    /// on the iPhone, the Fields panel opens as a sheet
    var fields: (() -> Void)?

    private static let kinds: [(PdfField.Kind, String)] = [(.text, "character.cursor.ibeam"), (.check, "checkmark.square"), (.radio, "largecircle.fill.circle"),
                                                    (.dropdown, "chevron.down.square"), (.list, "list.bullet.rectangle"), (.date, "calendar"),
                                                    (.signature, "signature")]

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                if fields == nil { Text("Prepare form").font(.nx(.headline)) }
                Spacer(minLength: 4)
                Button { Task { await tab.findFields() } } label: {
                    if draft.finding {
                        ProgressView()
                    } else if fields == nil {
                        Label("Find fields", systemImage: "wand.and.rays")
                    } else {
                        Image(systemName: "wand.and.rays")
                    }
                }
                .accessibilityLabel("Find fields")
                .disabled(draft.finding)
                .accessibilityIdentifier("pdf-find-fields")
                Button { draft.undo() } label: { Image(systemName: "arrow.uturn.backward") }
                    .disabled(draft.past.isEmpty).accessibilityLabel("Undo").accessibilityIdentifier("pdf-form-undo")
                Button { draft.redo() } label: { Image(systemName: "arrow.uturn.forward") }
                    .disabled(draft.future.isEmpty).accessibilityLabel("Redo").accessibilityIdentifier("pdf-form-redo")
                if let fields {
                    Button { fields() } label: { Image(systemName: "list.bullet") }.accessibilityLabel("Fields").accessibilityIdentifier("pdf-fields-open")
                }
                Button("Cancel") { tab.cancelForm() }.accessibilityIdentifier("pdf-form-cancel")
                Button("Done") { tab.finishForm() }.mainButton().accessibilityIdentifier("pdf-form-done")
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    Text("Tap the page to add:").font(.nx(.caption)).foregroundStyle(.secondary)
                    ForEach(Self.kinds, id: \.0) { k, icon in
                        Button { draft.adding = draft.adding == k ? nil : k } label: {
                            Label(k.label, systemImage: icon).font(.nx(.subheadline))
                                .padding(.horizontal, 10).padding(.vertical, 5)
                                .background(draft.adding == k ? Theme.accent.opacity(0.18) : Color.clear, in: Capsule())
                        }
                        .accessibilityIdentifier("pdf-field-kind-\(k.rawValue)")
                    }
                }
                .padding(.horizontal, 12).padding(.bottom, 8)
            }
            if let note = draft.note {
                Text(note).font(.nx(.caption)).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 12).padding(.bottom, 6).accessibilityIdentifier("pdf-form-note")
            }
        }
    }
}

/// The form's fields: every one in a list (Required, Take out) and the picked one's settings, as Acrobat's field properties.
struct PdfFieldsPanel: View {
    @Bindable var tab: PdfTab
    @Bindable var draft: PdfFormDraft
    /// the iPhone's sheet: a Done that closes it (a tap behind a sheet, or a swipe that scrolls the settings, is no way out)
    var close: (() -> Void)? = nil

    var body: some View {
        // The picked field's settings are their own Form, not sections under the rows (PR 158 run 2).
        VStack(spacing: 0) {
            if draft.picked != nil || close != nil {
                HStack {
                    if draft.picked != nil {
                        Button { draft.selected = nil } label: { Label("All fields", systemImage: "chevron.left") }
                            .accessibilityIdentifier("pdf-fields-back")
                    }
                    Spacer()
                    if let close {
                        Button("Done", action: close).fontWeight(.semibold).accessibilityIdentifier("pdf-fields-close")
                    }
                }
                .font(.nx(.subheadline)).padding(.horizontal, 16).padding(.vertical, 8)
            }
            if let f = draft.picked {
                Form { PdfFieldProps(draft: draft, field: f) }.id(f.id)
            } else {
                rows
            }
        }
    }

    private var rows: some View {
        List {
            Section {
                if draft.fields.isEmpty {
                    Text("No fields yet. Find fields puts one in each empty box and line, or tap the page with a kind picked above.")
                        .font(.nx(.footnote)).foregroundStyle(.secondary)
                }
                ForEach(draft.fields) { f in
                    Button { draft.selected = f.id; tab.go(page: f.page) } label: {
                        HStack {
                            Image(systemName: f.found ? "sparkles" : "rectangle.dashed").foregroundStyle(f.found ? .orange : .secondary)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(f.name.isEmpty ? f.kind.base : f.name).font(.nx(.subheadline)).lineLimit(1)
                                Text("\(f.kind.label) · page \(f.page + 1)\(f.required ? " · required" : "")").font(.nx(.caption)).foregroundStyle(.secondary)
                            }
                            Spacer()
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .listRowBackground(f.id == draft.selected ? Theme.accent.opacity(0.12) : Kit.rests)
                    .accessibilityIdentifier("pdf-field-row")
                    .swipeActions {
                        Button("Take out", role: .destructive) { draft.remove(f.id) }
                    }
                }
            } header: {
                HStack {
                    Text("Fields (\(draft.fields.count))")
                    Spacer()
                    if draft.fields.contains(where: \.found) {
                        Button("Keep all found") { draft.keepFound() }.font(.nx(.caption)).textCase(nil)
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
    }
}

/// The picked field's settings.
struct PdfFieldProps: View {
    @Bindable var draft: PdfFormDraft
    let field: PdfField

    private func bind<T>(_ key: WritableKeyPath<PdfField, T>, coalesce: Bool = false) -> Binding<T> {
        Binding(get: { (draft.picked ?? field)[keyPath: key] },
                set: { v in draft.set(field.id, coalesce: coalesce) { $0[keyPath: key] = v; $0.found = false } })
    }
    private var f: PdfField { draft.picked ?? field }
    private var clash: Bool { f.kind != .radio && draft.fields.contains { $0.id != f.id && $0.name == f.name && !f.name.isEmpty } }

    private enum FormatKind: String, CaseIterable { case anything = "Anything", number = "Number", percent = "Percent", date = "Date" }
    private var formatKind: Binding<FormatKind> {
        Binding(get: {
            switch f.format { case .number?: return .number; case .percent?: return .percent; case .date?: return .date; case nil: return .anything }
        }, set: { k in
            draft.set(field.id) {
                switch k {
                case .anything: $0.format = nil
                case .number: $0.format = .number(dec: 2, sep: 0, cur: "")
                case .percent: $0.format = .percent(dec: 0)
                case .date: $0.format = .date(PdfForms.dateFormats[0])
                }
                if $0.kind == .text || $0.kind == .date { $0.kind = k == .date ? .date : .text }
            }
        })
    }

    var body: some View {
        Section {
            TextField("Name", text: bind(\.name, coalesce: true)).accessibilityIdentifier("pdf-field-name")
            if clash { Text("Another field has that name").font(.nx(.caption)).foregroundStyle(.orange) }
            TextField("Tooltip", text: bind(\.tip, coalesce: true))
            Toggle("Required", isOn: bind(\.required)).accessibilityIdentifier("pdf-field-required")
            Toggle("Read only", isOn: bind(\.readOnly))
            Toggle("Border", isOn: bind(\.border))
        } header: {
            HStack {
                Text(f.kind.label)
                Spacer()
                Button(role: .destructive) { draft.remove(f.id) } label: { Label("Take out", systemImage: "trash") }
                    .font(.nx(.caption)).textCase(nil).accessibilityIdentifier("pdf-field-delete")
            }
        }
        if f.kind == .check || f.kind == .radio {
            Section("When it's ticked") {
                TextField("Its value", text: bind(\.on, coalesce: true)).accessibilityIdentifier("pdf-field-on")
                if f.kind == .radio {
                    Button("Another button in this group") {
                        let r = f.rect
                        draft.add(.radio, page: f.page, at: CGPoint(x: (r[0] + r[2]) / 2, y: (r[1] + r[3]) / 2 - 20))
                    }
                    .accessibilityIdentifier("pdf-radio-add")
                }
            }
        }
        if f.kind == .dropdown || f.kind == .list {
            Section("Choices, one a line") {
                TextEditor(text: Binding(get: { f.options.joined(separator: "\n") },
                                         set: { s in draft.set(field.id, coalesce: true) { $0.options = s.components(separatedBy: "\n") } }))
                    .frame(minHeight: 90).accessibilityIdentifier("pdf-field-options")
                if f.kind == .dropdown { Toggle("Can type an answer of their own", isOn: bind(\.editable)) }
                if f.kind == .list { Toggle("Several can be picked", isOn: bind(\.multi)) }
            }
        }
        if f.kind == .text || f.kind == .date {
            Section("Writing") {
                if f.kind == .text {
                    Toggle("Several lines", isOn: bind(\.multiline))
                    Stepper(f.maxLen == 0 ? "Most letters: any" : "Most letters: \(f.maxLen)", value: bind(\.maxLen), in: 0...500)
                }
                Picker("Format", selection: formatKind) { ForEach(FormatKind.allCases, id: \.self) { Text($0.rawValue).tag($0) } }
                    .accessibilityIdentifier("pdf-field-format")
                formatDetails
            }
            if f.kind == .text { calcSection }
        }
    }

    @ViewBuilder private var formatDetails: some View {
        switch f.format {
        case .number(let dec, let sep, let cur)?:
            Stepper("Decimals: \(dec)", value: Binding(get: { dec }, set: { v in draft.set(field.id) { $0.format = .number(dec: v, sep: sep, cur: cur) } }), in: 0...6)
            TextField("Money sign", text: Binding(get: { cur }, set: { v in draft.set(field.id, coalesce: true) { $0.format = .number(dec: dec, sep: sep, cur: v) } }))
            Picker("Written as", selection: Binding(get: { sep }, set: { v in draft.set(field.id) { $0.format = .number(dec: dec, sep: v, cur: cur) } })) {
                Text("1,234.56").tag(0)
                Text("1234.56").tag(1)
                Text("1.234,56").tag(2)
                Text("1234,56").tag(3)
            }
        case .percent(let dec)?:
            Stepper("Decimals: \(dec)", value: Binding(get: { dec }, set: { v in draft.set(field.id) { $0.format = .percent(dec: v) } }), in: 0...6)
        case .date(let fmt)?:
            Picker("Date as", selection: Binding(get: { fmt }, set: { v in draft.set(field.id) { $0.format = .date(v) } })) {
                ForEach(PdfForms.dateFormats + (PdfForms.dateFormats.contains(fmt) ? [] : [fmt]), id: \.self) { Text($0).tag($0) }
            }
            .accessibilityIdentifier("pdf-field-datefmt")
        case nil: EmptyView()
        }
    }

    private var others: [String] {
        var seen: [String] = []
        for g in draft.fields where g.id != f.id && g.kind == .text && !g.name.isEmpty && g.name != f.name && !seen.contains(g.name) { seen.append(g.name) }
        return seen
    }

    @ViewBuilder private var calcSection: some View {
        Section("Its value") {
            if f.script {
                Text("Worked out by the form's own script, which Nexus leaves as it is.").font(.nx(.footnote)).foregroundStyle(.secondary)
            } else {
                Picker("Value", selection: Binding(get: { f.calc?.op }, set: { op in
                    // read the draft before changing it: `f` reads draft.fields, which the change holds (exclusive access)
                    let of = f.calc?.of ?? []
                    draft.set(field.id) { g in g.calc = op.map { PdfField.Calc(op: $0, of: of) }; if op != nil { g.readOnly = true } }
                })) {
                    Text("Typed in").tag(PdfField.CalcOp?.none)
                    ForEach(PdfField.CalcOp.allCases, id: \.self) { Text($0.label + " of").tag(PdfField.CalcOp?.some($0)) }
                }
                .accessibilityIdentifier("pdf-field-calc")
                if let c = f.calc {
                    if others.isEmpty { Text("No other text fields yet").font(.nx(.footnote)).foregroundStyle(.secondary) }
                    ForEach(others, id: \.self) { n in
                        Toggle(n, isOn: Binding(get: { c.of.contains(n) }, set: { on in
                            draft.set(field.id) { $0.calc?.of = on ? (c.of + [n]) : c.of.filter { $0 != n } }
                        }))
                        .accessibilityIdentifier("pdf-field-calc-of")
                    }
                }
            }
        }
    }
}

// MARK: filling in: dates and the form's data

/// A date picked for a date field, written in its format.
struct PdfDateSheet: View {
    let tab: PdfTab
    let field: PDFAnnotation
    let fmt: String
    @State private var day = Date()
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            DatePicker("Date", selection: $day, displayedComponents: .date)
                .datePickerStyle(.graphical)
                .padding()
                .navigationTitle(field.fieldName ?? "Date")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Put it in") {
                            let c = Calendar.current.dateComponents([.year, .month, .day], from: day)
                            let s = PdfForms.date(year: c.year ?? 2000, month: c.month ?? 1, day: c.day ?? 1, fmt)
                            guard !tab.held({ $0.fill([field.fieldName ?? "": .one(s)], name: "Date") }) else { dismiss(); return }
                            tab.fill([field.fieldName ?? "": .one(s)], name: "Date")
                            dismiss()
                        }
                        .accessibilityIdentifier("pdf-date-done")
                    }
                }
        }
        .presentationDetents([.medium, .large])
    }
}

/// The form's data out (XFDF, FDF, JSON, CSV) and in, and Clear the form.
struct PdfFormDataSheet: View {
    let tab: PdfTab
    @State private var exportKind: PdfForms.DataKind?
    @State private var exportDoc = PdfDataFile(text: "")
    @State private var exporting = false
    @State private var importing = false
    @State private var said: String?
    @State private var answers: [PdfForms.FieldValue] = []
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section("The answers") {
                    if answers.isEmpty { Text("This PDF has no fields to fill in. Prepare form adds them.").font(.nx(.footnote)).foregroundStyle(.secondary) }
                    ForEach(answers, id: \.name) { v in
                        HStack {
                            Text(v.name).lineLimit(1)
                            Spacer()
                            Text(v.value.all.joined(separator: ", ")).foregroundStyle(.secondary).lineLimit(1)
                        }
                        .font(.nx(.subheadline))
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("pdf-form-value")
                    }
                }
                Section("Save the answers as") {
                    ForEach(PdfForms.DataKind.allCases, id: \.self) { k in
                        Button { export(k) } label: { Label(k.label, systemImage: "square.and.arrow.down") }
                            .accessibilityIdentifier("pdf-form-export-\(k.rawValue)")
                    }
                }
                Section {
                    Button { importing = true } label: { Label("Fill in from a data file…", systemImage: "square.and.arrow.up.on.square") }
                        .accessibilityIdentifier("pdf-form-import")
                    Button(role: .destructive) {
                        clear()
                    } label: { Label("Clear the form", systemImage: "eraser") }
                        .accessibilityIdentifier("pdf-form-clear")
                }
            }
            .safeAreaInset(edge: .bottom) {
                if let said {
                    Text(said).font(.nx(.footnote)).frame(maxWidth: .infinity, alignment: .leading).padding(12)
                        .background(.bar).accessibilityIdentifier("pdf-form-said")
                }
            }
            .onAppear { answers = tab.formValues() }
            .task {
                // (the box this sheet closed by opening over it may give its answer, and the sums their total, only now)
                try? await Task.sleep(for: .milliseconds(400))
                answers = tab.formValues()
            }
            .navigationTitle("Form data")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .fileExporter(isPresented: $exporting, document: exportDoc, contentType: exportDoc.type, defaultFilename: tab.name) { r in
            if case .success = r { said = "Saved." }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.xml, .json, .commaSeparatedText, .tabSeparatedText, .plainText, .data]) { r in
            guard case .success(let u) = r else { return }
            let access = u.startAccessingSecurityScopedResource()
            defer { if access { u.stopAccessingSecurityScopedResource() } }
            guard let d = try? Data(contentsOf: u) else { said = "That file couldn't be read."; return }
            let text = String(data: d, encoding: .utf8) ?? String(decoding: d, as: UTF8.self)
            do {
                fillIn(try PdfForms.readDataFile(text), from: u.lastPathComponent)
            } catch {
                said = "That file isn't form data Nexus can read (XFDF, FDF, JSON or CSV)."
            }
        }
    }

    private func clear() {
        guard !tab.held({ t in if t === tab { clear() } }) else { return }
        tab.fill(nil, name: "Clear the form")
        answers = tab.formValues()
        said = "Every field is empty again (Undo puts the answers back)."
    }

    private func fillIn(_ vals: [String: PdfForms.Value], from file: String) {
        guard !tab.held({ t in if t === tab { fillIn(vals, from: file) } else { t.fill(vals, name: "Fill in from \(file)") } }) else { return }
        let res = tab.fill(vals, name: "Fill in from \(file)")
        answers = tab.formValues()
        let missing = res.unknown.isEmpty ? "." : ". Not in this form: " + res.unknown.prefix(5).joined(separator: ", ") + (res.unknown.count > 5 ? "…" : ".")
        said = "Filled in \(res.filled) field\(res.filled == 1 ? "" : "s")" + missing
    }

    private func export(_ k: PdfForms.DataKind) {
        let text = PdfForms.dataFile(k, tab.formValues(), pdfName: tab.url.lastPathComponent)
        exportDoc = PdfDataFile(text: text, kind: k)
        exporting = true
    }
}

/// a form's data as a file to save
struct PdfDataFile: FileDocument {
    static var readableContentTypes: [UTType] { [.xml, .json, .commaSeparatedText, .plainText] }
    var text: String
    var kind: PdfForms.DataKind = .json
    init(text: String, kind: PdfForms.DataKind = .json) { self.text = text; self.kind = kind }
    init(configuration: ReadConfiguration) throws { text = String(decoding: configuration.file.regularFileContents ?? Data(), as: UTF8.self) }
    var type: UTType {
        switch kind {
        case .xfdf: return UTType(filenameExtension: "xfdf") ?? .xml
        case .fdf: return UTType(filenameExtension: "fdf") ?? .data
        case .json: return .json
        case .csv: return .commaSeparatedText
        }
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: Data(text.utf8)) }
}
