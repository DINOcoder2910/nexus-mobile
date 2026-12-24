import NexusCore
import PDFKit
import SwiftUI

/// The Layers tab of Nexus PDF's side (the laptop's Layers.tsx): the PDF's layers with their headings, an eye to show or hide each.
/// PDFKit can't be told which layers to show, so when any is hidden the pages on screen are a copy the engine flattened
/// (`layersFlat`: only what shows is in it), and the PDF itself stays whole beneath it (`PdfUnder`). What he hides is his view, not a
/// change: Save, the tools and Undo work on the whole PDF, with the marks, typed answers and highlights made on the copy put into it.
@MainActor
final class PdfUnder {
    private struct Was {
        let type: String
        let box: CGRect
    }
    /// the whole PDF, as it was when it came into the tab
    let data: Data
    private let base: [[Was]]
    /// its own annotations (not Nexus's marks) as they stand on the pages shown; nil where the copy shown has none for it
    private var on: [[PDFAnnotation?]]
    /// each of those by the one it took the place of, when the whole PDF was last put back on screen
    private(set) var stands: [ObjectIdentifier: PDFAnnotation] = [:]
    /// (kept, so that an identifier is never used twice)
    private var past: [PDFAnnotation] = []

    init(_ data: Data, _ doc: PDFDocument) {
        self.data = data
        var was: [[Was]] = [], now: [[PDFAnnotation?]] = []
        for i in 0..<doc.pageCount {
            let list = Self.own(doc.page(at: i))
            was.append(list.map { Was(type: $0.type ?? "", box: $0.bounds) })
            now.append(list.map { Optional($0) })
        }
        base = was
        on = now
    }

    private static func own(_ p: PDFPage?) -> [PDFAnnotation] { (p?.annotations ?? []).filter { !($0 is PdfMarkAnnotation) } }

    /// the same annotations on another copy of the PDF
    private func pair(_ d: PDFDocument) -> [[PDFAnnotation?]] {
        base.enumerated().map { i, was -> [PDFAnnotation?] in
            var list = Self.own(d.page(at: i))
            if list.count == was.count { return list.map { Optional($0) } }
            return was.map { w -> PDFAnnotation? in
                guard let k = list.firstIndex(where: { Self.same($0, w) }) else { return nil }
                return list.remove(at: k)
            }
        }
    }
    private static func same(_ a: PDFAnnotation, _ w: Was) -> Bool {
        let b = a.bounds
        return (a.type ?? "") == w.type && abs(b.minX - w.box.minX) < 1 && abs(b.minY - w.box.minY) < 1 && abs(b.width - w.box.width) < 1 && abs(b.height - w.box.height) < 1
    }

    /// Everything put on or taken off the pages shown (`d`), done to another copy of the PDF (`w`) too. `moving`: `w` is what is shown
    /// from now on, and gets the very same annotations, so Undo still knows them.
    func carry(from d: PDFDocument, to w: PDFDocument, moving: Bool) {
        var there = pair(w)
        for i in 0..<min(base.count, d.pageCount, w.pageCount) {
            guard let p = d.page(at: i), let q = w.page(at: i) else { continue }
            for a in q.annotations where a is PdfMarkAnnotation { q.removeAnnotation(a) }
            var known = Set<ObjectIdentifier>()
            for k in on[i].indices {
                guard let a = on[i][k] else { continue }
                known.insert(ObjectIdentifier(a))
                guard let b = there[i][k] else { continue }
                if a.page == nil {
                    q.removeAnnotation(b)
                    there[i][k] = a
                } else {
                    Self.values(a, b)
                    if moving {
                        stands[ObjectIdentifier(a)] = b
                        past.append(a)
                    }
                }
            }
            for a in p.annotations where !known.contains(ObjectIdentifier(a)) && a.type != "Popup" {
                if moving {
                    p.removeAnnotation(a)
                    q.addAnnotation(a)
                } else if let m = a as? PdfMarkAnnotation {
                    q.addAnnotation(PdfMarkAnnotation(m.mark))
                } else if let c = a.copy() as? PDFAnnotation {
                    q.addAnnotation(c)
                }
            }
        }
        if moving { on = there }
    }

    /// what may have been typed, ticked or written in it
    private static func values(_ a: PDFAnnotation, _ b: PDFAnnotation) {
        if a.contents != b.contents { b.contents = a.contents }
        guard PdfTab.isWidget(a) else { return }
        if a.widgetFieldType == .button {
            if a.buttonWidgetState != b.buttonWidgetState { b.buttonWidgetState = a.buttonWidgetState }
        } else if a.widgetStringValue != b.widgetStringValue {
            b.widgetStringValue = a.widgetStringValue
        }
    }
}

/// A PDF with layers that pages on screen, or on their way into a file, came from.
struct PdfSource {
    let ref: CGPDFDocument
    let data: Data

    /// nil when it has no layers (PDFKit's own writer does then) or a password (what is in it can't be taken over as it stands)
    init?(_ doc: PDFDocument, _ data: Data) {
        guard PdfLayerList.has(doc), !doc.isEncrypted, let ref = doc.documentRef else { return nil }
        self.ref = ref
        self.data = data
    }
}

/// PDFs with layers as files. PDFKit writes a PDF by drawing its pages anew, which loses the layers, and what is on a hidden one with
/// them, so these are put together from the PDFs their pages came from (NexusCore's PdfWhole).
enum PdfLayerList {
    static func has(_ d: PDFDocument?) -> Bool {
        guard let c = d?.documentRef?.catalog else { return false }
        var o: CGPDFDictionaryRef?
        return CGPDFDictionaryGetDictionary(c, "OCProperties", &o)
    }

    /// `doc` as a file, with the layers of the PDFs in `from`. `saved`: what PDFKit made of it, when that has been added to.
    /// `own`: it is the first of them, changed (its bookmarks and the like stay), not a new PDF. `clean`: see PdfWhole.
    static func data(_ doc: PDFDocument, from: [PdfSource], saved: Data? = nil, own: Bool = true, clean: Bool = false) -> Data? {
        guard let made = saved ?? doc.dataRepresentation() else { return nil }
        guard !from.isEmpty else { return made }
        let pages = (0..<doc.pageCount).map { i -> PdfWhole.Page in
            let p = doc.page(at: i), ref = p?.pageRef, home = ref?.document
            let file = home.flatMap { h in from.firstIndex { $0.ref === h } }
            return PdfWhole.Page(from: file.map { ($0, (ref?.pageNumber ?? 1) - 1) }, turn: p?.rotation ?? 0)
        }
        return PdfWhole.write([UInt8](made), pages: pages, files: from.map { [UInt8]($0.data) }, own: own ? 0 : nil, clean: clean).map { Data($0) } ?? made
    }
}

extension PdfTab {
    /// The whole PDF, whatever is shown of it; the document in the tab itself when nothing is hidden.
    func wholeDoc() -> PDFDocument? {
        guard flat, let u = under, let d = doc else { return doc }
        guard let w = PDFDocument(data: u.data) else { return nil }
        Self.take(w, u.data)
        u.carry(from: d, to: w, moving: false)
        return w
    }

    /// The PDF with only what shows in it, for printing (the laptop's `only`).
    func shownBytes() -> Data? {
        endTyping()
        guard flat, let d = doc, let plain = d.dataRepresentation() else { return bytes() }
        return PdfMarkAnnotation.stamped(d, plain)
    }

    /// The PDF to redact: only what shows is in it, so nothing on a hidden layer stays in the file unseen, or comes out on a page made a
    /// picture. Whether it has layers is asked of the PDF itself, as the list may not be read yet; when it can't be told, nothing is redacted.
    func redactable() async throws -> Data {
        guard let (data, set) = try await layersNow(or: "redact") else { throw PdfTWork.Failure.write }
        guard let set else { return data }
        return try await PdfEngine.shared.pdf("layersFlat", [data.base64EncodedString(), set.hidden])
    }

    /// The PDF for Remove hidden information: without its hidden layers, flattened to what shows (`took`); as it is when none is hidden.
    /// One that starts hidden and is shown now counts, as every other app would hide it.
    func unhidden() async throws -> (data: Data, took: Bool) {
        guard let (data, set) = try await layersNow(or: "take the hidden information out") else { throw PdfTWork.Failure.write }
        guard let set, !(set.hidden.isEmpty && set.start.isEmpty) else { return (data, false) }
        return (try await PdfEngine.shared.pdf("layersFlat", [data.base64EncodedString(), set.hidden]), true)
    }

    /// The PDF as Save writes it, with the ids in it of the layers hidden now and of those that start hidden; no ids when it has no layers
    private func layersNow(or then: String) async throws -> (Data, (hidden: [String], start: [String])?)? {
        guard let data = bytes() else { return nil }
        guard layers != nil || PdfLayerList.has(doc) || PdfLayerList.has(PDFDocument(data: data)) else { return (data, nil) }
        guard doc?.isEncrypted != true else {
            throw PdfEngine.Failure(message: "This PDF has a password and layers: take the password off first, then \(then).")
        }
        let l = layers, b = data.base64EncodedString()
        let start = try await PdfEngine.shared.call("layers", [b])["hidden"] as? [String] ?? []
        guard let l else { return (data, (start, start)) }
        return (data, (try await Self.layerIds(l, in: b), start))
    }

    /// The whole PDF back in the tab, before a change to its pages or its form; `layersFresh` or `showLayers` comes after.
    func wholeBack() {
        layersTurn += 1
        layersBusy = false
        guard flat, let u = under, let w = PDFDocument(data: u.data) else { return }
        Self.take(w, u.data)
        put(w, over: u, flat: false)
    }

    /// an annotation of the PDF's own as it stands on the pages now
    func standing(_ a: PDFAnnotation) -> PDFAnnotation {
        var now = a
        while let next = under?.stands[ObjectIdentifier(now)], next !== now { now = next }
        return now
    }

    /// Another document came into the tab (opened, changed by a tool, put back): its layers read, and what he hid hidden again.
    func layersFresh(_ given: @autoclosure () -> Data? = nil) {
        layersTurn += 1
        layersBusy = false
        flat = false
        under = nil
        guard let d = doc, !d.isLocked, !d.isEncrypted, PdfLayerList.has(d), let data = given() ?? bytes() else {
            layers = nil
            return
        }
        under = PdfUnder(data, d)
        let turn = layersTurn
        Task { @MainActor in
            let r = try? await PdfEngine.shared.call("layers", [data.base64EncodedString()])
            guard turn == layersTurn else { return }
            var l = PdfLayers(rows: PdfLayerRow.read(r?["rows"]), start: Set(r?["hidden"] as? [String] ?? []))
            guard !l.rows.isEmpty else { layers = nil; return }
            l.take(layersHis)
            layers = l
            if !l.plain { showLayers() }
        }
    }

    /// an eye pressed
    func setLayers(_ change: (inout PdfLayers) -> Void) {
        guard var l = layers else { return }
        change(&l)
        layers = l
        layersHis = l.his
        showLayers()
    }

    /// the pages drawn with the layers as they are set
    func showLayers() {
        guard form == nil, let u = under, let l = layers else { return }
        layersTurn += 1
        let turn = layersTurn
        layersBusy = true
        Task { @MainActor in
            defer { if turn == layersTurn { layersBusy = false } }
            var out = u.data
            if !l.plain {
                do { out = try await PdfEngine.shared.pdf("layersFlat", [u.data.base64EncodedString(), Array(l.hidden)]) } catch {
                    if turn == layersTurn { notice = "The layers can’t be shown that way: \(error.localizedDescription)" }
                    return
                }
            }
            guard turn == layersTurn, form == nil, let f = PDFDocument(data: out) else { return }
            Self.take(f, u.data)
            put(f, over: u, flat: !l.plain)
        }
    }

    /// another copy of the same PDF on screen, at the same place and size
    private func put(_ f: PDFDocument, over u: PdfUnder, flat isFlat: Bool) {
        guard let d = doc else { return }
        let v = view, at = page
        let scale = v?.scaleFactor ?? 1, fits = v?.autoScales ?? true
        // the pages are the same size, so the same offset is the same place (`currentDestination` read while a PDF had just opened
        // sent the iPhone to its second page)
        let offset = layout == .single ? nil : v.flatMap { PdfCanvasView.firstScroll(in: $0) }?.contentOffset
        u.carry(from: d, to: f, moving: true)
        doc = f
        source = isFlat ? nil : PdfSource(f, u.data)
        flat = isFlat
        found = []
        foundAt = 0
        v?.document = f
        if let v {
            if !fits { v.scaleFactor = scale }
            if let offset {
                v.layoutDocumentView()
                Self.scroll(v, to: offset)
                // (PDFKit lays a new document out once more after this turn)
                DispatchQueue.main.async { [weak self] in if self?.doc === f { Self.scroll(v, to: offset) } }
            } else if let p = f.page(at: max(0, min(at, f.pageCount - 1))) { v.go(to: p) }
        }
        revision += 1
    }

    private static func scroll(_ v: PDFView, to p: CGPoint) {
        guard let s = PdfCanvasView.firstScroll(in: v) else { return }
        let i = s.adjustedContentInset
        let mx = max(-i.left, s.contentSize.width - s.bounds.width + i.right), my = max(-i.top, s.contentSize.height - s.bounds.height + i.bottom)
        s.contentOffset = CGPoint(x: min(mx, max(-i.left, p.x)), y: min(my, max(-i.top, p.y)))
    }

    /// "Keep it this way": every app opens the PDF with these layers shown
    func keepLayers() {
        guard let l = layers else { return }
        runEdit("Keeping the layers this way…", name: "Keep the layers") { b in
            let ids = try await Self.layerIds(l, in: b)
            return (try await PdfEngine.shared.pdf("layersStart", [b, ids]), "The PDF starts with these layers now: Save writes it")
        }
    }

    /// only what is shown stays, as part of the page
    func flattenLayers() {
        guard let l = layers else { return }
        runEdit("Flattening the layers…", name: "Flatten layers") { b in
            let ids = try await Self.layerIds(l, in: b)
            return (try await PdfEngine.shared.pdf("layersFlat", [b, ids]), "Only what was shown is left: Save writes it")
        }
    }

    /// the hidden layers' ids in the PDF as Save writes it (PDFKit numbers its objects anew)
    private static func layerIds(_ l: PdfLayers, in b64: String) async throws -> [String] {
        let r = try await PdfEngine.shared.call("layers", [b64])
        guard let ids = l.ids(in: PdfLayerRow.read(r["rows"]), hidden: r["hidden"] as? [String] ?? []) else { throw PdfEngine.Failure(message: "Nexus couldn’t find the layers in the PDF as it is now.") }
        return ids
    }
}

struct PdfLayersPanel: View {
    let tab: PdfTab
    @State private var asking = false

    var body: some View {
        if let l = tab.layers {
            VStack(spacing: 0) {
                HStack(spacing: 14) {
                    Button("Show all") { tab.setLayers { $0.all(true) } }.disabled(l.allShown).accessibilityIdentifier("pdf-layers-all")
                    Button("Hide all") { tab.setLayers { $0.all(false) } }.disabled(l.allHidden).accessibilityIdentifier("pdf-layers-none")
                    Spacer()
                    if tab.layersBusy { ProgressView().controlSize(.small) }
                }
                .font(.nx(.subheadline))
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                List(plain: true, l.lines) { line in row(line, l) }
                    .listStyle(.plain)
                Divider()
                acts(l)
            }
            .alert("Flatten the layers?", isPresented: $asking) {
                Button("Cancel", role: .cancel) {}
                Button("Flatten") { tab.flattenLayers() }
            } message: { Text(l.flattenWords) }
        }
    }

    private func row(_ line: PdfLayers.Line, _ l: PdfLayers) -> some View {
        let r = line.row, lit = l.lit(r)
        return Button { tab.setLayers { $0.flip(r) } } label: {
            HStack(spacing: 8) {
                Image(systemName: lit ? "eye" : "eye.slash").foregroundStyle(lit ? Theme.accent : Kit.faint).frame(width: 26)
                Text(r.name).font(.nx(.subheadline, r.id == nil ? .semibold : .regular)).foregroundStyle(lit ? Kit.ink : Kit.muted).lineLimit(2)
                Spacer(minLength: 0)
                if r.locked { Image(systemName: "lock").font(.nx(.caption)).foregroundStyle(Kit.faint) }
            }
            .padding(.leading, CGFloat(line.depth) * 14)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(l.stuck(r))
        .accessibilityLabel(r.id != nil && r.locked ? "\(r.name): the PDF keeps this layer as it is" : (lit ? "Hide " : "Show ") + r.name)
        .accessibilityIdentifier("pdf-layer-\(line.id)")
    }

    private func acts(_ l: PdfLayers) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            if l.changed {
                Button { tab.setLayers { $0.hidden = $0.start } } label: { Label("As the PDF starts", systemImage: "arrow.uturn.backward") }
                    .accessibilityIdentifier("pdf-layers-reset")
                Button { tab.keepLayers() } label: { Label("Keep it this way", systemImage: "checkmark") }
                    .accessibilityHint("Every app opens the PDF with these layers shown")
                    .accessibilityIdentifier("pdf-layers-keep")
            }
            Button { asking = true } label: { Label("Flatten layers…", systemImage: "square.stack.3d.down.forward") }
                .accessibilityHint("Only what is shown stays, as part of the page")
                .accessibilityIdentifier("pdf-layers-flatten")
        }
        .font(.nx(.subheadline))
        .disabled(tab.busy != nil)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
    }
}
