import NexusCore
import PDFKit
import SwiftUI
import UniformTypeIdentifiers

/// Pages (Organize): every page large. Press pages to pick them; drag one onto another to move it there; turn, copy, take out,
/// add a blank page or pages from another PDF, and Extract the picked ones to a PDF of their own, opened in a new tab. Undo
/// (in the PDF's bar) puts the pages back as they were.
struct PdfOrganize: View {
    @Environment(NexusStore.self) private var store
    @Bindable var tab: PdfTab
    /// Pages is laid over the PDF's window, not presented: a sheet asked for after a full-screen cover inside Nexus PDF's own
    /// cover never showed (Print or save, PR 158 runs 1-3)
    let close: () -> Void
    @State private var picked: Set<Int> = []
    @State private var adding = false
    @State private var version = 0

    private var columns: [GridItem] { [GridItem(.adaptive(minimum: Device.isPhone ? 110 : 170), spacing: 18)] }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVGrid(columns: columns, spacing: 22) {
                    ForEach(0..<tab.pageCount, id: \.self) { i in cell(i) }
                }
                .padding(20)
                .id(version)
            }
            .background(Kit.rests)
            .navigationTitle(picked.isEmpty ? "Pages" : "\(picked.count) picked")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(picked.count == tab.pageCount ? "Pick none" : "Pick all") {
                        picked = picked.count == tab.pageCount ? [] : Set(0..<tab.pageCount)
                    }
                }
                ToolbarItem(placement: .confirmationAction) { Button("Done") { close() }.accessibilityIdentifier("pdf-organize-done") }
                ToolbarItemGroup(placement: .bottomBar) { actions }
            }
            // (pages with layers come, and are drawn again, a moment after)
            .onChange(of: tab.revision) { version += 1 }
            .fileImporter(isPresented: $adding, allowedContentTypes: [.pdf], allowsMultipleSelection: true) { r in
                if case .success(let urls) = r { insert(urls) }
            }
        }
    }

    private func cell(_ i: Int) -> some View {
        let on = picked.contains(i)
        return VStack(spacing: 6) {
            PdfPageThumb(doc: tab.doc, index: i, version: version)
                .aspectRatio(Self.aspect(tab.doc?.page(at: i)), contentMode: .fit)
                .overlay(RoundedRectangle(cornerRadius: 4).stroke(on ? Theme.accent : Kit.line, lineWidth: on ? 3 : 1))
                .overlay(alignment: .topTrailing) {
                    if on { Image(systemName: "checkmark.circle.fill").font(.title2).foregroundStyle(Theme.accent).background(Circle().fill(.white)).padding(6) }
                }
            Text("\(i + 1)").font(.nx(.caption)).foregroundStyle(Kit.muted)
        }
        .contentShape(Rectangle())
        .onTapGesture { if on { picked.remove(i) } else { picked.insert(i) } }
        .draggable(String(i))
        .dropDestination(for: String.self) { items, _ in
            guard let s = items.first, let from = Int(s), from != i else { return false }
            move(from, to: i)
            return true
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Page \(i + 1)")
        .accessibilityValue(on ? "picked" : "")
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("pdf-organize-page")
    }

    @ViewBuilder
    private var actions: some View {
        let some = !picked.isEmpty
        Button { turn(-90) } label: { Label("Turn left", systemImage: "rotate.left") }.disabled(!some).accessibilityIdentifier("pdf-organize-left")
        Button { turn(90) } label: { Label("Turn right", systemImage: "rotate.right") }.disabled(!some).accessibilityIdentifier("pdf-organize-right")
        Button { copyPicked() } label: { Label("Copy", systemImage: "plus.square.on.square") }.disabled(!some)
        Button(role: .destructive) { takeOut() } label: { Label("Take out", systemImage: "trash") }.disabled(!some || picked.count >= tab.pageCount)
            .accessibilityIdentifier("pdf-organize-delete")
        Menu {
            Button { blank() } label: { Label("A blank page", systemImage: "doc") }
            Button { adding = true } label: { Label("Pages from another PDF…", systemImage: "doc.badge.plus") }
        } label: { Label("Add", systemImage: "plus") }
            .accessibilityIdentifier("pdf-organize-add")
        Button { extract() } label: { Label("Extract", systemImage: "doc.on.doc") }.disabled(!some).accessibilityIdentifier("pdf-organize-extract")
    }

    static func aspect(_ p: PDFPage?) -> CGFloat {
        guard let p else { return 0.75 }
        let b = p.bounds(for: .cropBox)
        let turned = p.rotation % 180 != 0
        let w = turned ? b.height : b.width, h = turned ? b.width : b.height
        return h > 0 ? w / h : 0.75
    }

    // MARK: changes

    private func done() { version += 1 }

    private func turn(_ by: Int) {
        let ps = picked
        tab.pages(by < 0 ? "Turn left" : "Turn right") { d in
            for i in ps { if let p = d.page(at: i) { p.rotation = ((p.rotation + by) % 360 + 360) % 360 } }
        }
        done()
    }

    private func copyPicked() {
        let ps = picked.sorted()
        tab.pages("Copy pages") { d in
            for i in ps.reversed() { if let p = d.page(at: i)?.copy() as? PDFPage { d.insert(p, at: (ps.last ?? i) + 1) } }
        }
        picked = []
        done()
    }

    private func takeOut() {
        let ps = picked.sorted(by: >)
        tab.pages("Take out pages") { d in for i in ps where d.pageCount > 1 { d.removePage(at: i) } }
        picked = []
        done()
    }

    private func blank() {
        let at = (picked.max() ?? (tab.pageCount - 1)) + 1
        tab.pages("Add a blank page") { d in
            let size = d.page(at: max(0, at - 1))?.bounds(for: .mediaBox) ?? CGRect(x: 0, y: 0, width: 595, height: 842)
            let p = PDFPage()
            p.setBounds(CGRect(origin: .zero, size: size.size), for: .mediaBox)
            d.insert(p, at: min(at, d.pageCount))
        }
        done()
    }

    private func move(_ from: Int, to: Int) {
        tab.pages("Move page") { d in
            guard let p = d.page(at: from) else { return }
            d.removePage(at: from)
            d.insert(p, at: min(to, d.pageCount))
        }
        picked = []
        done()
    }

    private func insert(_ urls: [URL]) {
        let at = (picked.max() ?? (tab.pageCount - 1)) + 1
        let files = urls.compactMap { u -> Data? in
            let access = u.startAccessingSecurityScopedResource()
            defer { if access { u.stopAccessingSecurityScopedResource() } }
            return try? Data(contentsOf: u)
        }
        if files.contains(where: { PdfLayerList.has(PDFDocument(data: $0)) }) { return insertLayered(files, at: at) }
        tab.pages("Add pages") { d in
            var k = at
            for f in files {
                guard let other = PDFDocument(data: f) else { continue }
                for i in 0..<other.pageCount {
                    if let p = other.page(at: i)?.copy() as? PDFPage { d.insert(p, at: min(k, d.pageCount)); k += 1 }
                }
            }
        }
        done()
    }

    /// the same for pages with layers, which PDFKit's own way of adding them to a PDF would lose
    private func insertLayered(_ files: [Data], at: Int) {
        let marks = PdfTMarks.list(tab)
        tab.runEdit("Adding the pages…", name: "Add pages") { b in
            guard let before = Data(base64Encoded: b), let d = PDFDocument(data: before) else { throw PdfError.write }
            // (the PDF itself first: it is the one that is changed)
            let own = PdfSource(d, before)
            var k = at, kept: [PDFDocument] = [], from = [own].compactMap { $0 }
            for f in files {
                guard let other = PDFDocument(data: f) else { continue }
                kept.append(other)
                if let s = PdfSource(other, f) { from.append(s) }
                for i in 0..<other.pageCount {
                    if let p = other.page(at: i)?.copy() as? PDFPage { d.insert(p, at: min(k, d.pageCount)); k += 1 }
                }
            }
            guard let out = PdfLayerList.data(d, from: from, own: own != nil) else { throw PdfError.write }
            _ = kept
            // PDFKit drops the marks' own keys as it writes
            let moved = marks.map { m in PdfAnnots.Mark(page: m.page >= at ? m.page + k - at : m.page, rect: m.rect, nm: m.nm, json: m.json) }
            return (moved.isEmpty ? out : PdfAnnots.stamp([UInt8](out), marks: moved).map { Data($0) } ?? out, "Pages added")
        }
    }

    /// the picked pages as a PDF beside this one ("Notes (pages 2-3).pdf"), opened in a tab; a PDF from outside Nexus gets a tab
    /// to save where you choose
    private func extract() {
        let ps = picked.sorted()
        guard let out = tab.picked(ps) else { return }
        let name = "\(tab.name) (pages \(PdfPageRange.words(ps))).pdf"
        if !tab.scoped && !tab.unsaved {
            let dir = tab.url.deletingLastPathComponent()
            let taken = Set((try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? [])
            let u = dir.appendingPathComponent(PdfNames.free(PdfNames.clean(name), taken: taken))
            if (try? FolderAccess.writeData(u, out)) != nil {
                if let root = tab.root, u.path.hasPrefix(root.path + "/") { store.didWrite(listChanged: true, touched: [String(u.path.dropFirst(root.path.count + 1))]) }
                close()
                NexusPdf.shared.open(u, root: tab.root)
                return
            }
        }
        close()
        NexusPdf.shared.open(made: out, name: PdfNames.clean(name), root: tab.root)
    }
}

/// One page small, drawn off the main thread's way (PDFKit's thumbnail), redrawn when the pages change.
struct PdfPageThumb: View {
    let doc: PDFDocument?
    let index: Int
    var version = 0
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            Color.white
            if let image { Image(uiImage: image).resizable().scaledToFit() }
        }
        .clipShape(RoundedRectangle(cornerRadius: 4))
        .shadow(color: .black.opacity(0.12), radius: 3, y: 1)
        .task(id: "\(index)-\(version)") {
            guard let p = doc?.page(at: index) else { return }
            image = p.thumbnail(of: CGSize(width: 360, height: 480), for: .cropBox)
        }
    }
}
