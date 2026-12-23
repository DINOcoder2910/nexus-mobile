import NexusCore
import PDFKit
import SwiftUI

/// Print or save (the laptop's Print.tsx, as the iPad does it): which pages (all, this one, a pick like "1-3, 6", odd or even only),
/// the pages shown as they will come out, Booklet (folded and stapled) and Poster (one page over several sheets), then Print (AirPrint, black and white, two-sided; copies and paper in iPadOS's own
/// panel), Save as a PDF (Files), Save to Nexus (into a class's or project's files), Send to your laptop (Drop), or Share.
struct PdfPrintSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(NexusStore.self) private var store
    @Environment(SyncService.self) private var sync
    let tab: PdfTab

    enum Which: String, CaseIterable, Identifiable { case all, this, pick; var id: String { rawValue } }
    @AppStorage("pdfPrintBW") private var bw = false
    @AppStorage("pdfPrintTwoSided") private var twoSided = false
    @AppStorage("pdfPrintPlace") private var place = ""
    @State private var which: Which = .all
    @State private var pick = ""
    @State private var only: PdfPageRange.Only = .all
    @State private var name = ""
    @State private var exporting = false
    @State private var file = PdfFile(data: Data())
    @State private var said: String?
    // booklet and poster: the engine lays the sheets out as a PDF of their own, which is what is shown, printed, saved and sent
    enum Layout: String { case pages, booklet, poster }
    struct Laid {
        let data: Data
        let doc: PDFDocument
        let words: String
    }
    @AppStorage("pdfPrintLayout") private var layoutKey = Layout.pages.rawValue
    @AppStorage("pdfPrintRight") private var right = false
    @AppStorage("pdfPrintFold") private var fold = 0
    @AppStorage("pdfPrintSides") private var sidesKey = PdfSheetSides.both.rawValue
    @AppStorage("pdfPrintPaper") private var paper = "letter"
    @AppStorage("pdfPrintAcross") private var across = 2
    @AppStorage("pdfPrintWay") private var way = "auto"
    @State private var laid: Laid?
    @State private var laidProblem: String?

    private var layout: Layout { Layout(rawValue: layoutKey) ?? .pages }
    private var sides: PdfSheetSides { PdfSheetSides(rawValue: sidesKey) ?? .both }
    /// the page made into a poster: the first one picked, else the one in view
    private var posterPage: Int { which == .pick ? pages.first ?? tab.page : tab.page }
    /// everything the sheets depend on
    private var layKey: String {
        let ps = layout == .poster ? "\(posterPage)" : pages.map(String.init).joined(separator: ",")
        return [layoutKey, ps, "\(right)", "\(fold)", sidesKey, paper, "\(across)", way, "\(tab.revision)"].joined(separator: "|")
    }
    private var ready: Bool { layout == .pages ? !pages.isEmpty : laid != nil }

    private var pages: [Int] {
        switch which {
        case .all: return PdfPageRange.pages("", count: tab.pageCount, only: only)
        case .this: return [tab.page]
        case .pick: return PdfPageRange.pages(pick, count: tab.pageCount, only: only)
        }
    }

    struct Place: Hashable {
        let name: String
        let folder: String
    }

    private var places: [Place] {
        let ws = store.snapshot.workstreams.values.filter { !$0.finished && $0.kind != "school" }
        let classes = ws.filter { $0.kind == "class" }.sorted { $0.name < $1.name }
        let rest = ws.filter { $0.kind != "class" }.sorted { $0.name < $1.name }
        return (classes + rest).map { Place(name: $0.name, folder: $0.folder) }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Pages") {
                    Picker("Pages", selection: $which) {
                        Text("All \(tab.pageCount)").tag(Which.all)
                        Text("This one (\(tab.page + 1))").tag(Which.this)
                        Text("Pick").tag(Which.pick)
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("pdf-print-which")
                    if which == .pick {
                        TextField("Like 1-3, 6", text: $pick).keyboardType(.numbersAndPunctuation).accessibilityIdentifier("pdf-print-pick")
                    }
                    if which != .this {
                        Picker("Only", selection: $only) {
                            Text("Every page").tag(PdfPageRange.Only.all)
                            Text("Odd pages").tag(PdfPageRange.Only.odd)
                            Text("Even pages").tag(PdfPageRange.Only.even)
                        }
                    }
                    if layout == .pages { sheetsPreview }
                }
                layoutSection
                Section("Print") {
                    Toggle("Black and white", isOn: $bw)
                    if layout == .pages { Toggle("Two-sided", isOn: $twoSided) }
                    Button { printIt() } label: { Label("Print…", systemImage: "printer") }
                        .disabled(!ready)
                        .accessibilityIdentifier("pdf-print-go")
                }
                Section("Save") {
                    TextField("Name", text: $name).accessibilityIdentifier("pdf-print-name")
                    Button { saveAs() } label: { Label("Save as a PDF…", systemImage: "square.and.arrow.down") }.disabled(!ready)
                    if store.snapshot.isDataFolder && !places.isEmpty {
                        Picker("Class or project", selection: $place) {
                            ForEach(places, id: \.folder) { p in Text(p.name).tag(p.folder) }
                        }
                        Button { toNexus() } label: { Label("Save to Nexus", systemImage: "tray.and.arrow.down") }
                            .disabled(!ready)
                            .accessibilityIdentifier("pdf-print-nexus")
                        Button { toLaptop() } label: { Label("Send to your laptop", systemImage: "laptopcomputer") }
                            .disabled(!ready)
                            .accessibilityIdentifier("pdf-print-laptop")
                    }
                    Button { share() } label: { Label("Share…", systemImage: "square.and.arrow.up") }.disabled(!ready)
                }
                if let said {
                    Section { Text(said).foregroundStyle(Theme.accent).accessibilityIdentifier("pdf-print-said") }
                }
            }
            .navigationTitle("Print or save")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .onAppear {
                if name.isEmpty { name = tab.name }
                if place.isEmpty || !places.contains(where: { $0.folder == place }) { place = places.first?.folder ?? "" }
            }
            .task(id: layKey) { await layOut() }
            .fileExporter(isPresented: $exporting, document: file, contentType: .pdf, defaultFilename: PdfNames.clean(name)) { r in
                if case .success = r { said = "Saved." }
            }
        }
    }

    /// the sheets as they will come out, small
    private var sheetsPreview: some View {
        let ps = Array(pages.prefix(24))
        return VStack(alignment: .leading, spacing: 6) {
            Text(pages.isEmpty ? "No pages picked" : "\(pages.count) page\(pages.count == 1 ? "" : "s"): \(PdfPageRange.words(pages))")
                .font(.nx(.caption)).foregroundStyle(Kit.muted)
                .accessibilityIdentifier("pdf-print-count")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(ps, id: \.self) { i in
                        PdfPageThumb(doc: tab.doc, index: i)
                            .aspectRatio(PdfOrganize.aspect(tab.doc?.page(at: i)), contentMode: .fit)
                            .frame(height: 90)
                            .saturation(bw ? 0 : 1)
                    }
                }
                .padding(.vertical, 4)
            }
        }
    }

    // MARK: booklet and poster

    private var layoutSection: some View {
        Section("Layout") {
            Picker("Layout", selection: $layoutKey) {
                Text("Pages").tag(Layout.pages.rawValue)
                Text("Booklet").tag(Layout.booklet.rawValue)
                Text("Poster").tag(Layout.poster.rawValue)
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("pdf-print-layout")
            if layout == .booklet { bookletRows }
            if layout == .poster { posterRows }
            if layout != .pages {
                Picker("Paper", selection: $paper) {
                    Text("Letter").tag("letter")
                    Text("A4").tag("a4")
                    Text("Tabloid (11 × 17)").tag("tabloid")
                    Text("A3").tag("a3")
                }
                .accessibilityIdentifier("pdf-print-size")
                laidPreview
            }
        }
    }

    @ViewBuilder private var bookletRows: some View {
        Picker("Bound", selection: $right) {
            Text("On the left").tag(false)
            Text("On the right").tag(true)
        }
        .accessibilityIdentifier("pdf-print-bind")
        Picker("Folded", selection: $fold) {
            Text("All sheets together").tag(0)
            ForEach([1, 2, 3, 4, 5, 6, 8, 10], id: \.self) { k in Text("In folds of \(k) sheet\(k == 1 ? "" : "s")").tag(k) }
        }
        .accessibilityIdentifier("pdf-print-fold")
        Picker("Sides", selection: $sidesKey) {
            Text("Both, short-edge flip").tag(PdfSheetSides.both.rawValue)
            Text("Fronts only").tag(PdfSheetSides.fronts.rawValue)
            Text("Backs only").tag(PdfSheetSides.backs.rawValue)
        }
        .accessibilityIdentifier("pdf-print-sides")
    }

    @ViewBuilder private var posterRows: some View {
        Picker("Wide", selection: $across) {
            ForEach(1...6, id: \.self) { k in Text("\(k) sheet\(k == 1 ? "" : "s")").tag(k) }
        }
        .accessibilityIdentifier("pdf-print-across")
        Picker("Sheets", selection: $way) {
            Text("Turned to fit the page").tag("auto")
            Text("Portrait").tag("portrait")
            Text("Landscape").tag("landscape")
        }
        .accessibilityIdentifier("pdf-print-way")
    }

    /// the sheets the engine made, small
    private var laidPreview: some View {
        let many = laid?.doc.pageCount ?? 0
        return VStack(alignment: .leading, spacing: 6) {
            Text(laid?.words ?? laidProblem ?? (pages.isEmpty ? "No pages picked" : "Laying the pages out…"))
                .font(.nx(.caption)).foregroundStyle(Kit.muted)
                .accessibilityIdentifier("pdf-print-sum")
            if let laid {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(0..<min(many, 24), id: \.self) { i in
                            PdfPageThumb(doc: laid.doc, index: i)
                                .aspectRatio(PdfOrganize.aspect(laid.doc.page(at: i)), contentMode: .fit)
                                .frame(height: 110)
                                .saturation(bw ? 0 : 1)
                        }
                    }
                    .padding(.vertical, 4)
                }
                .id(laid.words + layKey)
                if many > 24 { Text("and \(many - 24) more").font(.nx(.caption)).foregroundStyle(Kit.muted) }
            }
        }
    }

    private func layOut() async {
        laid = nil
        laidProblem = nil
        let ps = pages, page = posterPage, kind = layout
        guard kind != .pages, !ps.isEmpty else { return }
        try? await Task.sleep(for: .milliseconds(250))
        guard !Task.isCancelled, let b64 = tab.shownBytes()?.base64EncodedString() else { return }
        do {
            let r: [String: Any]
            var words = ""
            if kind == .booklet {
                let list = sides.pick(PdfBooklet.sides(ps.count, right: right, fold: fold))
                let arg: [[String: Any]] = list.map { s in ["sheet": s.sheet, "back": s.back, "left": s.left ?? -1, "right": s.right ?? -1] }
                words = PdfSheetWords.booklet(pages: ps.count, sheets: Set(list.map(\.sheet)).count, sides: sides, fold: fold)
                r = try await PdfEngine.shared.call("booklet", [b64, ps, arg, paper], within: 180)
            } else {
                r = try await PdfEngine.shared.call("poster", [b64, page, across, paper, way], within: 180)
                words = PdfSheetWords.poster(page: page, cols: (r["cols"] as? NSNumber)?.intValue ?? 1, rows: (r["rows"] as? NSNumber)?.intValue ?? 1)
            }
            guard !Task.isCancelled else { return }
            guard let s = r["pdf"] as? String, let d = Data(base64Encoded: s), let doc = PDFDocument(data: d) else {
                laidProblem = "These pages can’t be laid out"
                return
            }
            laid = Laid(data: d, doc: doc, words: words)
        } catch {
            if !Task.isCancelled { laidProblem = error.localizedDescription }
        }
    }

    /// what is printed, saved or sent: the sheets of a booklet or a poster, else the pages picked (with the layers that show)
    /// (saved or sent with nothing hidden: with its layers, those that start hidden too, which a printer must not leave out)
    private func data(printing: Bool = false) -> Data? {
        if layout != .pages { return laid?.data }
        let ps = pages
        if !printing, tab.flat, tab.layers?.hidden.isEmpty == true {
            return ps == Array(0..<tab.pageCount) ? tab.bytes() : tab.subset(ps, of: tab.wholeDoc())?.dataRepresentation()
        }
        if ps.count == tab.pageCount && ps == Array(0..<tab.pageCount) { return tab.shownBytes() }
        return tab.subset(ps)?.dataRepresentation()
    }

    private func printIt() {
        guard let d = data(printing: true) else { return }
        let info = UIPrintInfo(dictionary: nil)
        info.jobName = name.isEmpty ? tab.name : name
        info.outputType = bw ? .grayscale : .general
        info.duplex = twoSided ? .longEdge : .none
        let fronts = layout == .booklet && sides == .fronts
        if layout != .pages, let first = laid?.doc.page(at: 0) {
            let b = first.bounds(for: .mediaBox)
            info.orientation = b.width > b.height ? .landscape : .portrait
            info.duplex = layout == .booklet && sides == .both ? .shortEdge : .none
        }
        let c = UIPrintInteractionController.shared
        c.printInfo = info
        c.printingItem = d
        c.present(animated: true) { _, done, _ in
            guard done else { return }
            // (the backs are printed after: the screen stays, ready for them)
            if fronts { sidesKey = PdfSheetSides.backs.rawValue }
            said = fronts ? "The fronts are printing. Put them back in the tray, then print the backs" : "Sent to the printer."
        }
    }

    private func saveAs() {
        guard let d = data() else { return }
        file = PdfFile(data: d)
        exporting = true
    }

    private func pdfName() -> String {
        let n = PdfNames.clean(name.isEmpty ? tab.name : name)
        return n.lowercased().hasSuffix(".pdf") ? n : n + ".pdf"
    }

    /// into the class's (or project's) files, beside what is there under a free name
    private func toNexus() {
        guard let d = data(), !place.isEmpty else { return }
        let rel = place + "/files"
        let dir = store.folder.appendingPathComponent(rel, isDirectory: true)
        let taken = Set((try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? [])
        let file = PdfNames.free(pdfName(), taken: taken)
        do {
            try FolderAccess.writeData(dir.appendingPathComponent(file), d)
            store.didWrite(listChanged: true, touched: [rel + "/" + file])
            sync.wake(touched: [rel + "/" + file])
            said = "Saved in " + (places.first { $0.folder == place }?.name ?? "Nexus") + " › files › " + file
        } catch {
            said = "Couldn't save it: \(error.localizedDescription)"
        }
    }

    /// through Drop, as the laptop's Send to iPad and iPhone comes here
    private func toLaptop() {
        guard let d = data() else { return }
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("nexus-send-\(UUID().uuidString.prefix(6))", isDirectory: true)
        try? FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        let u = tmp.appendingPathComponent(pdfName())
        guard (try? d.write(to: u)) != nil else { return }
        let made = DropView.copyIn([u], scoped: false, store: store, sync: sync)
        try? FileManager.default.removeItem(at: tmp)
        if !made.isEmpty { said = "In Drop: your laptop gets it at its next sync." }
    }

    /// AirDrop, Mail, Messages… with the pages picked, as a file of that name
    private func share() {
        guard let d = data() else { return }
        let u = FileManager.default.temporaryDirectory.appendingPathComponent("nexus-share", isDirectory: true).appendingPathComponent(pdfName())
        try? FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard (try? d.write(to: u)) != nil else { return }
        PdfShare.present(u)
    }
}

/// The share sheet for a file or a link, from whatever is on top (a sheet, Nexus PDF). In a menu use this in a Button, never a
/// `ShareLink`: the first one of a launch loads iOS's sharing while the finger is down, the hold is missed and the row opens instead.
@MainActor
enum PdfShare {
    static func present(_ u: URL) {
        guard let top = FilePicker.topController() else { return }
        let vc = UIActivityViewController(activityItems: [u], applicationActivities: nil)
        vc.popoverPresentationController?.sourceView = top.view
        vc.popoverPresentationController?.sourceRect = CGRect(x: top.view.bounds.midX, y: top.view.bounds.midY, width: 1, height: 1)
        vc.popoverPresentationController?.permittedArrowDirections = []
        top.present(vc, animated: true)
    }
}
