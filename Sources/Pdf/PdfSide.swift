import NexusCore
import PDFKit
import SwiftUI

/// The side of Nexus PDF: the pages small (press one to go there), the PDF's own contents (its bookmarks), and Comments: every
/// comment and mark, Nexus's and the ones the PDF came with (a teacher's from Acrobat), to find in, show one kind of, jump to and
/// answer; ⋯ there copies them all or makes a comment summary PDF.
struct PdfSide: View {
    enum Pane: String, CaseIterable, Identifiable {
        case pages, contents, comments, layers
        var id: String { rawValue }
        var title: String { rawValue.capitalized }
    }
    @Bindable var tab: PdfTab
    @Binding var pane: Pane

    /// Layers shows only when the PDF has some
    private var panes: [Pane] { Pane.allCases.filter { $0 != .layers || tab.layers != nil } }
    private var shown: Pane { panes.contains(pane) ? pane : .pages }

    var body: some View {
        VStack(spacing: 0) {
            Picker("Side", selection: Binding(get: { shown }, set: { pane = $0 })) { ForEach(panes) { Text($0.title).tag($0) } }
                .pickerStyle(.segmented)
                .padding(8)
                .accessibilityIdentifier("pdf-side-pane")
            Divider()
            switch shown {
            case .pages: PdfThumbs(tab: tab)
            case .contents: PdfContents(tab: tab)
            case .comments: PdfComments(tab: tab)
            case .layers: PdfLayersPanel(tab: tab)
            }
        }
        .background(Kit.rests)
    }
}

/// The pages small, one under the other, the one on screen outlined and kept in sight. Only the pages in sight are drawn. (PDFKit's
/// own strip draws the page on screen larger, over its neighbours and the tabs above.)
private struct PdfThumbs: View {
    let tab: PdfTab

    var body: some View {
        ScrollViewReader { r in
            ScrollView {
                LazyVStack(spacing: 14) { ForEach(0..<tab.pageCount, id: \.self) { i in page(i) } }
                    .padding(.vertical, 14)
                    .frame(maxWidth: .infinity)
            }
            .onAppear { r.scrollTo(tab.page) }
            .onChange(of: tab.page) { _, p in withAnimation(Kit.snap) { r.scrollTo(p) } }
        }
    }

    private func page(_ i: Int) -> some View {
        let here = i == tab.page
        return Button { tab.go(page: i) } label: {
            VStack(spacing: 6) {
                PdfPageThumb(doc: tab.doc, index: i, version: tab.revision)
                    .aspectRatio(PdfOrganize.aspect(tab.doc?.page(at: i)), contentMode: .fit)
                    .frame(maxWidth: 140, maxHeight: 200)
                    .overlay(RoundedRectangle(cornerRadius: 4).stroke(here ? Theme.accent : .clear, lineWidth: 2.5).padding(-3))
                Text("\(i + 1)").font(.nx(.caption, here ? .semibold : .regular)).foregroundStyle(here ? Theme.accent : Kit.muted)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .id(i)
        .accessibilityLabel("Page \(i + 1)")
        .accessibilityAddTraits(here ? .isSelected : [])
        .accessibilityIdentifier("pdf-thumb-\(i + 1)")
    }
}

/// The PDF's bookmarks (its outline), each opening where it points.
private struct PdfContents: View {
    let tab: PdfTab
    struct Row: Identifiable {
        let id: Int
        let title: String
        let depth: Int
        let outline: PDFOutline
    }

    var body: some View {
        let rows = Self.rows(tab.doc?.outlineRoot)
        if rows.isEmpty {
            Text("This PDF has no contents of its own. Its pages are under Pages.").font(.nx(.subheadline)).foregroundStyle(Kit.muted)
                .padding(20).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        } else {
            List(plain: true, rows) { r in
                Button { go(r.outline) } label: {
                    Text(r.title).font(.nx(.subheadline, r.depth == 0 ? .semibold : .regular)).padding(.leading, CGFloat(r.depth) * 14)
                }
            }
            .listStyle(.plain)
        }
    }

    private func go(_ o: PDFOutline) {
        if let d = o.destination { tab.view?.go(to: d) } else if let a = o.action as? PDFActionGoTo { tab.view?.go(to: a.destination) }
    }

    static func rows(_ root: PDFOutline?) -> [Row] {
        var out: [Row] = []
        func walk(_ o: PDFOutline, _ depth: Int) {
            for i in 0..<o.numberOfChildren {
                guard let c = o.child(at: i) else { continue }
                out.append(Row(id: out.count, title: c.label ?? "Untitled", depth: depth, outline: c))
                if depth < 5 { walk(c, depth + 1) }
            }
        }
        if let root { walk(root, 0) }
        return out
    }
}

/// One comment or mark in the Comments list.
struct PdfCommentItem: Identifiable {
    let id: String
    let page: Int
    let kind: String
    let group: PdfMark.Group
    let author: String
    let text: String
    let quote: String
    let at: Date?
    let replies: [PdfMark.Reply]
    /// a mark of Nexus's (else one the PDF came with)
    let mine: Bool
    let bounds: CGRect
    let color: UIColor
    /// what a card is made from (words marked, with their own words found)
    var light: PdfLight? = nil

    /// everything on the pages a person would call a comment or a mark, page by page and down each page
    @MainActor static func all(_ doc: PDFDocument?) -> [PdfCommentItem] {
        guard let doc else { return [] }
        var out: [PdfCommentItem] = []
        for i in 0..<doc.pageCount {
            guard let p = doc.page(at: i) else { continue }
            var items: [PdfCommentItem] = []
            // (a highlight over several lines may be an annotation a line: one row)
            var lines: [ObjectIdentifier: [PDFAnnotation]] = [:]
            var later: Set<ObjectIdentifier> = []
            for parts in PdfLights.joined(p.annotations) {
                lines[ObjectIdentifier(parts[0])] = parts
                for a in parts.dropFirst() { later.insert(ObjectIdentifier(a)) }
            }
            for a in p.annotations where !later.contains(ObjectIdentifier(a)) {
                if let m = a as? PdfMarkAnnotation {
                    let k = m.mark
                    items.append(.init(id: k.id, page: i, kind: k.name, group: k.group, author: k.author, text: k.kind.isMeasure ? k.measureWords : k.text,
                                       quote: k.quote ?? "", at: k.mod > 0 ? Date(timeIntervalSince1970: k.mod / 1000) : nil, replies: k.replies,
                                       mine: true, bounds: m.bounds, color: PdfMarkAnnotation.ui(k.color), light: PdfLights.of(k)))
                    continue
                }
                let type = a.type ?? ""
                guard let g = Self.groupOf(type) else { continue }
                let light: PdfLight? = lines[ObjectIdentifier(a)].flatMap { PdfLights.of($0, page: p, index: i) }
                let words = (a.contents ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                items.append(.init(id: "a\(i)-\(Int(a.bounds.minX))-\(Int(a.bounds.minY))-\(type)", page: i, kind: Self.nameOf(type), group: g, author: a.userName ?? "",
                                   text: words, quote: light?.words.quote ?? "", at: a.modificationDate, replies: [], mine: false, bounds: light?.bounds ?? a.bounds,
                                   color: a.color, light: light))
            }
            out += items.sorted { $0.bounds.maxY > $1.bounds.maxY }
        }
        return out
    }

    static func groupOf(_ type: String) -> PdfMark.Group? {
        switch type {
        case "Text", "FreeText": return .notes
        case "Highlight", "Underline", "StrikeOut", "Squiggly", "Caret": return .text
        case "Square", "Circle", "Line", "Polygon", "PolyLine": return .shapes
        case "Stamp": return .stamps
        case "Ink": return .drawings
        case "FileAttachment": return .files
        default: return nil
        }
    }
    static func nameOf(_ type: String) -> String {
        ["Text": "Note", "FreeText": "Text box", "Highlight": "Highlight", "Underline": "Underline", "StrikeOut": "Strikethrough", "Squiggly": "Squiggly",
         "Caret": "Insert", "Square": "Rectangle", "Circle": "Ellipse", "Line": "Line", "Polygon": "Polygon", "PolyLine": "Lines", "Stamp": "Stamp",
         "Ink": "Drawing", "FileAttachment": "Attached file"][type] ?? type
    }
}

extension PdfMark.Kind {
    var isMeasure: Bool { self == .distance || self == .perimeter || self == .area }
}

private struct PdfComments: View {
    @Bindable var tab: PdfTab
    @State private var query = ""
    @State private var only: PdfMark.Group?
    @State private var open: String?
    @State private var summary: PdfFile?
    @State private var exporting = false

    var body: some View {
        let _ = tab.revision
        let all = PdfCommentItem.all(tab.doc)
        let shown = all.filter { i in
            (only == nil || i.group == only) &&
                (query.isEmpty || (i.text + " " + i.quote + " " + i.author + " " + i.kind).localizedCaseInsensitiveContains(query))
        }
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                TextField("Find in comments", text: $query).textFieldStyle(.kit).font(.nx(.subheadline))
                Menu {
                    Picker("Show", selection: $only) {
                        Text("Everything").tag(PdfMark.Group?.none)
                        ForEach(PdfMark.Group.allCases, id: \.self) { g in Text(g.rawValue.capitalized).tag(PdfMark.Group?.some(g)) }
                    }
                    Divider()
                    Button { UIPasteboard.general.string = Self.words(all) } label: { Label("Copy them all", systemImage: "doc.on.doc") }
                    Button { makeSummary(all) } label: { Label("Comment summary PDF…", systemImage: "doc.text") }
                    if tab.cards.on {
                        Divider()
                        Button { tab.cards.makeAll() } label: { Label("Make cards from all highlights", systemImage: "note.text.badge.plus") }
                            .disabled(!all.contains { $0.light != nil })
                            .accessibilityIdentifier("pdf-cards-all")
                        Button { tab.cards.askBoard(all.compactMap(\.light)) } label: { Label("Put them all on a board…", systemImage: "rectangle.on.rectangle") }
                            .disabled(!all.contains { $0.light != nil })
                            .accessibilityIdentifier("pdf-cards-board")
                    }
                } label: { Image(systemName: only == nil ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill").frame(width: 30, height: 30) }
                    .accessibilityLabel("Show and more")
                    .accessibilityIdentifier("pdf-comments-more")
            }
            .padding(8)
            if shown.isEmpty {
                Text(all.isEmpty ? "No comments or marks yet. Comment, Highlight, Draw and the other tools put them here." : "None match.")
                    .font(.nx(.subheadline)).foregroundStyle(Kit.muted).padding(20).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            } else {
                List(plain: true, shown) { i in row(i) }
                    .listStyle(.plain)
            }
        }
        .sheet(item: Binding(get: { open.map { PdfAskID(id: $0) } }, set: { open = $0?.id })) { a in PdfCommentSheet(tab: tab, id: a.id) }
        .fileExporter(isPresented: $exporting, document: summary ?? PdfFile(data: Data()), contentType: .pdf, defaultFilename: tab.name + " comments") { _ in }
    }

    /// a highlight's row can be held for its card and its boards, or dragged onto a board
    @ViewBuilder
    private func row(_ i: PdfCommentItem) -> some View {
        if tab.cards.on, let light = i.light {
            HStack(alignment: .top, spacing: 0) {
                plainRow(i)
                    .contextMenu { PdfCardMenu(tab: tab, light: light) }
                    .onDrag { tab.cards.provider(light) }
                PdfCardMark(tab: tab, light: light)
            }
            .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 4))
        } else {
            plainRow(i)
        }
    }

    private func plainRow(_ i: PdfCommentItem) -> some View {
        Button { go(i) } label: {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Circle().fill(Color(uiColor: i.color)).frame(width: 8, height: 8)
                    Text(i.kind).font(.nx(.caption, .semibold))
                    Text("p. \(i.page + 1)").font(.nx(.caption)).foregroundStyle(Kit.muted)
                    Spacer()
                    if !i.author.isEmpty { Text(i.author).font(.nx(.caption)).foregroundStyle(Kit.muted).lineLimit(1) }
                }
                if !i.quote.isEmpty { Text("“" + i.quote + "”").font(.nx(.caption)).foregroundStyle(Kit.muted).lineLimit(2) }
                if !i.text.isEmpty { Text(written: i.text, links: false).font(.nx(.subheadline)).lineLimit(4) }
                ForEach(i.replies) { r in
                    Text(written: (r.author.isEmpty ? "" : r.author + ": ") + r.text, links: false).font(.nx(.caption)).padding(.leading, 12).lineLimit(3)
                }
                if i.mine {
                    Text(i.replies.isEmpty ? "Reply" : "\(i.replies.count) repl\(i.replies.count == 1 ? "y" : "ies") · Reply")
                        .font(.nx(.caption, .medium)).foregroundStyle(Theme.accent)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("pdf-comment-row")
    }

    private func go(_ i: PdfCommentItem) {
        guard let p = tab.doc?.page(at: i.page) else { return }
        tab.view?.go(to: i.bounds, on: p)
        if i.mine {
            tab.tool = .select
            tab.selected = i.id
            if i.group == .notes { open = i.id }
        }
    }

    static func words(_ all: [PdfCommentItem]) -> String {
        var lines: [String] = []
        for i in all {
            var s = "p. \(i.page + 1) · \(i.kind)" + (i.author.isEmpty ? "" : " · " + i.author)
            if !i.quote.isEmpty { s += "\n  “\(i.quote)”" }
            if !i.text.isEmpty { s += "\n  " + i.text }
            for r in i.replies { s += "\n    " + (r.author.isEmpty ? "" : r.author + ": ") + r.text }
            lines.append(s)
        }
        return lines.joined(separator: "\n\n")
    }

    /// every comment as a PDF of its own (A4), page by page, as Acrobat's comment summary
    private func makeSummary(_ all: [PdfCommentItem]) {
        let page = CGRect(x: 0, y: 0, width: 595, height: 842)
        let title = tab.name
        let data = UIGraphicsPDFRenderer(bounds: page).pdfData { ctx in
            var y: CGFloat = 800
            func newPage() { ctx.beginPage(); y = 50 }
            func put(_ s: String, _ font: UIFont, _ color: UIColor = .black, indent: CGFloat = 0) {
                let attr = NSAttributedString(string: s, attributes: [.font: font, .foregroundColor: color])
                let h = attr.boundingRect(with: CGSize(width: 495 - indent, height: 2000), options: [.usesLineFragmentOrigin], context: nil).height
                if y + h > 800 { newPage() }
                attr.draw(with: CGRect(x: 50 + indent, y: y, width: 495 - indent, height: h + 2), options: [.usesLineFragmentOrigin], context: nil)
                y += h + 4
            }
            newPage()
            put("Comments on " + title, .boldSystemFont(ofSize: 18))
            y += 6
            for i in all {
                put("Page \(i.page + 1) · \(i.kind)" + (i.author.isEmpty ? "" : " · " + i.author), .boldSystemFont(ofSize: 11), .darkGray)
                if !i.quote.isEmpty { put("“" + i.quote + "”", .italicSystemFont(ofSize: 11), .darkGray, indent: 10) }
                if !i.text.isEmpty { put(i.text, .systemFont(ofSize: 12), indent: 10) }
                for r in i.replies { put((r.author.isEmpty ? "" : r.author + ": ") + r.text, .systemFont(ofSize: 11), indent: 24) }
                y += 6
            }
        }
        summary = PdfFile(data: data)
        exporting = true
    }
}

struct PdfAskID: Identifiable { let id: String }
