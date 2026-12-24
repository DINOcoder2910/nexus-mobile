import NexusCore
import PDFKit
import SwiftUI

/// Print or save (the laptop's Print.tsx, as the iPad does it): which pages (all, this one, a pick like "1-3, 6", odd or even only),
/// the pages shown as they will come out, then Print (AirPrint, black and white, two-sided; copies and paper in iPadOS's own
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
                    sheetsPreview
                }
                Section("Print") {
                    Toggle("Black and white", isOn: $bw)
                    Toggle("Two-sided", isOn: $twoSided)
                    Button { printIt() } label: { Label("Print…", systemImage: "printer") }
                        .disabled(pages.isEmpty)
                        .accessibilityIdentifier("pdf-print-go")
                }
                Section("Save") {
                    TextField("Name", text: $name).accessibilityIdentifier("pdf-print-name")
                    Button { saveAs() } label: { Label("Save as a PDF…", systemImage: "square.and.arrow.down") }.disabled(pages.isEmpty)
                    if store.snapshot.isDataFolder && !places.isEmpty {
                        Picker("Class or project", selection: $place) {
                            ForEach(places, id: \.folder) { p in Text(p.name).tag(p.folder) }
                        }
                        Button { toNexus() } label: { Label("Save to Nexus", systemImage: "tray.and.arrow.down") }
                            .disabled(pages.isEmpty)
                            .accessibilityIdentifier("pdf-print-nexus")
                        Button { toLaptop() } label: { Label("Send to your laptop", systemImage: "laptopcomputer") }
                            .disabled(pages.isEmpty)
                            .accessibilityIdentifier("pdf-print-laptop")
                    }
                    Button { share() } label: { Label("Share…", systemImage: "square.and.arrow.up") }.disabled(pages.isEmpty)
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

    private func data() -> Data? {
        let ps = pages
        if ps.count == tab.pageCount && ps == Array(0..<tab.pageCount) { return tab.bytes() }
        return tab.subset(ps)?.dataRepresentation()
    }

    private func printIt() {
        guard let d = data() else { return }
        let info = UIPrintInfo(dictionary: nil)
        info.jobName = name.isEmpty ? tab.name : name
        info.outputType = bw ? .grayscale : .general
        info.duplex = twoSided ? .longEdge : .none
        let c = UIPrintInteractionController.shared
        c.printInfo = info
        c.printingItem = d
        c.present(animated: true) { _, done, _ in if done { said = "Sent to the printer." } }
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
