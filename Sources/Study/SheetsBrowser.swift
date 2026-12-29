import SwiftUI
import QuickLook
import NexusCore

/// Practice sheets: the sheets folder as the laptop's Study tab lists it (StudySheets: one sheet per sheet folder, its paper, markscheme
/// and marked copies), as the one table (DataTable, page "sheets", its columns and views in NexusCore StudySheetsTable): under its unit
/// folders, A to Z, by marks or without a markscheme, filtered and sorted by anything. A sheet opens its paper; its other files open from
/// their own buttons, and a unit on a row filters by it. On the iPad it stands beside the rest of Study with its name and Find over it
/// (`embedded`); the iPhone has it as a page.
struct SheetsBrowser: View {
    @Environment(NexusStore.self) private var store
    let workstreamId: String
    var embedded = false
    /// only one unit's to begin with ("Show them in Practice sheets"): a place of its own, so the whole list stays as he left it
    var unit: String?

    @State private var table: TableState
    @State private var preview: URL?
    @State private var pdf: PdfOpen?

    init(workstreamId: String, embedded: Bool = false, unit: String? = nil) {
        self.workstreamId = workstreamId
        self.embedded = embedded
        self.unit = unit
        _table = State(initialValue: TableState.of("sheets", Self.place(workstreamId, unit)))
    }
    private static func place(_ id: String, _ unit: String?) -> String { unit.map { "\(id)/\($0)" } ?? id }

    private var study: StudyLibrary.Study? { StudyLibrary.shared.study(workstreamId) }

    var body: some View {
        let all = study?.sheets.sheets ?? []
        let spec = spec
        VStack(spacing: 0) {
            if embedded { head(all.count) }
            // (with no sheets the note says it all)
            DataTable(spec, rows: all, loaded: !all.isEmpty) {
                if all.isEmpty { Section { none.listRowBackground(Color.clear) } }
            } lead: {
                if all.isEmpty { none }
            } menu: { _ in
                EmptyView()
            } row: { s in
                SheetRow(sheet: s, root: store.folder, onUnit: { only(unit: $0) }, workstreamId: workstreamId) { open($0) }
            }
        }
        .onAppear {
            guard let unit, !table.isChanged(spec) else { return }
            if table.at(spec) != "unit" { table.go("unit") }
            only(unit: unit)
        }
        .quickLookPreview($preview)
        .pdfPage($pdf)
        .navigationTitle(embedded ? "" : "Practice sheets")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var spec: TableSpec<StudySheets.Sheet> {
        TableSpec(page: "sheets", one: "sheet", many: "sheets",
                  columns: StudySheets.columns(study?.sheets.groups ?? [], units: unitNames),
                  views: StudySheets.views.map { TablePageView(id: $0.id, name: $0.name, look: $0.look, empty: $0.empty) },
                  of: Self.place(workstreamId, unit), findPrompt: "Search sheets", ownFind: embedded,
                  find: { StudySheets.found($0, $1) },
                  open: { SheetRow.openFirst($0, store) { open($0) } })
    }

    /// The units' names from units.yaml, for the ones the sheets carry.
    private var unitNames: [String: String] {
        var out: [String: String] = [:]
        for t in study?.themes ?? [] {
            out[t.code] = t.name.sub
            for u in t.units { out[u.code] = u.title }
        }
        return out
    }

    private var none: some View {
        EmptyNote(title: "No sheets yet", detail: "Upload a sheet, or file them in \(study?.config.sheets ?? "files") on the laptop.", icon: "doc.on.doc")
    }

    private func open(_ url: URL) { PdfOpen.route(url, root: store.folder, pdf: $pdf, preview: $preview) }

    /// Only one unit's sheets: the condition on the units, in place of the one there was.
    private func only(unit code: String) {
        let spec = spec
        var look = table.look(spec)
        look.filter = StudySheets.only(unit: code, look.filter, in: study?.sheets.sheets ?? [])
        table.set(look, spec)
    }

    /// Over the iPad's list: its name, how many, and Find.
    private func head(_ total: Int) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Text("Practice sheets").font(.nx(.title3, .semibold))
                Text(sheetCount(total)).font(.nx(.callout)).foregroundStyle(.secondary)
                Spacer()
            }
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Search sheets", text: Binding(get: { table.q }, set: { table.q = $0 }))
                    .textFieldStyle(.plain)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .accessibilityIdentifier("study-sheets-search")
                if !table.q.isEmpty {
                    Button { table.q = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                        .buttonStyle(.plain).accessibilityLabel("Clear").accessibilityIdentifier("study-sheets-clear")
                }
            }
            .padding(.horizontal, 10).padding(.vertical, 7)
            .background(Kit.hover, in: RoundedRectangle(cornerRadius: 9))
        }
        .padding(.horizontal, 16).padding(.top, 12).padding(.bottom, 10)
        .background(Kit.page)
    }
}

/// One sheet: its title (opens the paper), its kind and facts, syllabus and markscheme, the units it covers (each narrows the list
/// to that unit), its files, and the notes kept when it was uploaded.
struct SheetRow: View {
    @Environment(NexusStore.self) private var store
    let sheet: StudySheets.Sheet
    let root: URL
    var onUnit: ((String) -> Void)?
    /// The subject, for the tag button that says what the sheet is (SheetLabelView); nil: no button.
    var workstreamId: String? = nil
    let open: (URL) -> Void

    @State private var labelling = false

    var body: some View {
        let s = sheet
        let facts = StudySheets.factsLine(s)
        let extra = Self.extraDetails(s)
        let files = Self.ordered(s)
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Button { openFirst() } label: {
                    Text(s.title).font(.nx(.body, .medium)).foregroundStyle(.primary).multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.borderless)
                // what it is, in his words: its name, kind, units, who it's from (SheetLabels)
                if let id = workstreamId, let book = StudyLibrary.shared.study(id)?.labels, book.ready {
                    let mine = book.labels[SheetLabels.paper(of: s)]?.isSet == true
                    Button { labelling = true } label: {
                        Image(systemName: mine ? "tag.fill" : "tag").foregroundStyle(mine ? Theme.accent : .secondary)
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel(mine ? "What it is: you labelled it" : "Say what this sheet is")
                    .accessibilityIdentifier("sheet-label")
                    .sheet(isPresented: $labelling) {
                        SheetLabelView(workstreamId: id, paper: SheetLabels.paper(of: s), shown: s.title).environment(store)
                    }
                }
            }
            Text(([s.kind, facts] + (extra.isEmpty ? [] : [extra.joined(separator: ", ")])).filter { !$0.isEmpty }.joined(separator: " · "))
                .font(.nx(.caption)).foregroundStyle(.secondary)
            FlowRow(spacing: 6) {
                if let e = s.era { Chip(text: e == "2025" ? "2025" : "pre-2025", color: e == "2025" ? Theme.planned : Theme.soon) }
                Chip(text: s.ms == "only" ? "MS only" : s.ms == "none" ? "no MS" : "MS")
                ForEach(Array(shownCodes(s).prefix(4)), id: \.self) { c in
                    if let onUnit {
                        Button { onUnit(c) } label: { Chip(text: c, color: Theme.accent) }.buttonStyle(.borderless)
                            .accessibilityLabel("Only \(c)")
                    } else {
                        Chip(text: c, color: Theme.accent)
                    }
                }
            }
            let paper = paperPDF
            if files.count > 1 || paper != nil {
                FlowRow(spacing: 6) {
                    // Write on it: the paper's board, made the first time (Your board once it has one)
                    if let paper {
                        let made = store.madeBoard(pdf: paper) != nil
                        Button { store.writeOn(pdf: paper) } label: {
                            HStack(spacing: 4) {
                                Image(systemName: made ? "scribble.variable" : "pencil.and.scribble").imageScale(.small)
                                Text(made ? "Your board" : "Write on it")
                            }
                            .font(.nx(.caption, .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 5)
                            .background(Theme.accent, in: Capsule())
                            .fixedSize()
                        }
                        .buttonStyle(.borderless)
                        .disabled(store.snapshot.readOnlyReason != nil && !made)
                        .accessibilityIdentifier(made ? "sheet-board" : "sheet-write")
                    }
                    if files.count > 1 { ForEach(files, id: \.file.path) { f in
                        // drawn like the chips: a system bordered button in this layout came out as a tall pill without its words
                        Button { open(root.appendingPathComponent(f.file.path)) } label: {
                            HStack(spacing: 4) {
                                Image(systemName: f.file.role == "ms" ? "checkmark.seal" : f.file.role == "marked" ? "pencil" : "doc").imageScale(.small)
                                Text(f.label)
                            }
                            .font(.nx(.caption, .medium))
                            .foregroundStyle(Theme.accent)
                            .lineLimit(1)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 5)
                            .background(Theme.accent.opacity(0.12), in: Capsule())
                            .fixedSize()
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel("Open " + f.label)
                    } }
                }
            }
            if !s.notes.isEmpty {
                Label { WrittenLine(s.notes) } icon: { Image(systemName: "info.circle") }.font(.nx(.caption)).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 3)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("study-sheet")
    }

    /// The sheet's paper as a PDF (nil for a markscheme-only sheet or a Word paper).
    private var paperPDF: String? { Self.paperPDF(sheet) }
    private static func paperPDF(_ sheet: StudySheets.Sheet) -> String? {
        sheet.files.first { $0.role == "paper" && $0.path.lowercased().hasSuffix(".pdf") }?.path
    }

    /// The sheet opened: its paper on its board (every paper is a board, Dec 14 2026), else its first file.
    private func openFirst() { Self.openFirst(sheet, store, open) }
    static func openFirst(_ sheet: StudySheets.Sheet, _ store: NexusStore, _ open: (URL) -> Void) {
        if let paper = paperPDF(sheet), store.madeBoard(pdf: paper) != nil || store.snapshot.readOnlyReason == nil { store.writeOn(pdf: paper); return }
        guard let f = sheet.files.first(where: { $0.role == "paper" }) ?? sheet.files.first else { return }
        open(store.folder.appendingPathComponent(f.path))
    }

    /// The codes, a theme left out when one of its units is there.
    private func shownCodes(_ s: StudySheets.Sheet) -> [String] {
        s.codes.filter { c in !StudySheets.isTheme(c) || !s.codes.contains { $0.hasPrefix(c + ".") } }
    }

    /// The files in pairs, each paper with its markscheme ("Paper 1", "Markscheme 1", "Paper 2", ...), papers first.
    static func ordered(_ s: StudySheets.Sheet) -> [(file: StudySheets.File, label: String)] {
        var stems: [String] = []
        for f in s.files { let st = StudySheets.stemOf(f.name); if !stems.contains(st) { stems.append(st) } }
        let order = ["paper": 0, "ms": 1, "marked": 2]
        let many = { (role: String) in s.files.filter { $0.role == role }.count > 1 }
        let files = s.files.enumerated().sorted { a, b in
            let sa = stems.firstIndex(of: StudySheets.stemOf(a.element.name)) ?? 0, sb = stems.firstIndex(of: StudySheets.stemOf(b.element.name)) ?? 0
            if sa != sb { return sa < sb }
            let ra = order[a.element.role] ?? 3, rb = order[b.element.role] ?? 3
            if ra != rb { return ra < rb }
            let c = a.element.name.localizedCompare(b.element.name)
            return c == .orderedSame ? a.offset < b.offset : c == .orderedAscending
        }.map(\.element)
        var nth: [String: Int] = [:]
        return files.map { f in
            nth[f.role, default: 0] += 1
            let name = f.role == "ms" ? "Markscheme" : f.role == "marked" ? "Marked copy" : "Paper"
            let word = f.name.range(of: #"\.docx?$"#, options: [.regularExpression, .caseInsensitive]) != nil ? " (Word)" : ""
            return (f, name + (many(f.role) ? " \(nth[f.role]!)" : "") + word)
        }
    }

    /// The parts of the details the kind and the facts line do not already say ("large question bank" stays; "SL & HL", "40 mk" go).
    static let said: Set<String> = ["hl", "sl", "&", "+", "and", "test", "mcq", "paper", "2", "structured", "question", "questions", "bank", "worksheet", "worked", "set", "mock", "exam", "only", "ms", "no"]
    static func extraDetails(_ s: StudySheets.Sheet) -> [String] {
        s.details.map { d -> String in
            let x = d.replacingOccurrences(of: #"\b[0-9]+\s*(mk|pp?|min|Q)\b"#, with: "", options: .regularExpression)
            return x.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression).trimmingCharacters(in: .whitespaces)
        }.filter { x in
            !x.isEmpty && x.lowercased().components(separatedBy: CharacterSet(charactersIn: " \t\n,")).contains { !$0.isEmpty && !said.contains($0) }
        }
    }
}

/// Small views in rows that wrap onto the next line when they don't fit.
/// It wraps in place where it wrapped when it was measured: iOS rounds the width it gives to whole pixels, and a row that just fits
/// wrapped in one and not in the other, so its height was wrong.
struct FlowRow: Layout {
    /// where the lines begin, for the widths it was asked about
    typealias Cache = [(width: CGFloat, starts: Set<Int>)]
    func makeCache(subviews: Subviews) -> Cache { [] }

    var spacing: CGFloat = 6

    /// a view's own size, or wrapped to the row's width when it is wider than a whole row
    private static func size(_ v: LayoutSubview, _ width: CGFloat) -> CGSize {
        let s = v.sizeThatFits(.unspecified)
        return s.width > width ? v.sizeThatFits(ProposedViewSize(width: width, height: nil)) : s
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) -> CGSize {
        let w = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, line: CGFloat = 0, widest: CGFloat = 0
        var starts = Set<Int>()
        for (i, v) in subviews.enumerated() {
            let s = Self.size(v, w)
            if x > 0 && x + s.width > w { y += line + spacing; x = 0; line = 0; starts.insert(i) }
            x += s.width + spacing
            line = max(line, s.height)
            widest = max(widest, x - spacing)
        }
        let width: CGFloat = proposal.width ?? widest
        cache.removeAll { abs($0.width - width) < 0.01 }
        if cache.count > 7 { cache.removeFirst() }
        cache.append((width, starts))
        return CGSize(width: width, height: y + line)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) {
        let measured = cache.filter { abs($0.width - bounds.width) < 1 }.min { abs($0.width - bounds.width) < abs($1.width - bounds.width) }?.starts
        var x = bounds.minX, y = bounds.minY, line: CGFloat = 0
        for (i, v) in subviews.enumerated() {
            let s = Self.size(v, bounds.width)
            if measured?.contains(i) ?? (x > bounds.minX && x + s.width > bounds.maxX) { y += line + spacing; x = bounds.minX; line = 0 }
            v.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(s))
            x += s.width + spacing
            line = max(line, s.height)
        }
    }
}
