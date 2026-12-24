import NexusCore
import PDFKit
import PhotosUI
import SwiftUI

/// Nexus PDF's start page: open any PDF (from Files, iCloud, a USB drive…), the ones opened lately, Combine PDFs into one, a PDF
/// from photos, and Make a PDF from photos, files, notes and web pages (PdfMake.swift).
struct PdfStart: View {
    @Environment(NexusStore.self) private var store
    @State private var recents = PdfRecents.all()
    @State private var opening = false
    @State private var combining = false
    @State private var photos: [PhotosPickerItem] = []
    @State private var choosingPhotos = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Nexus PDF").font(.nx(size: 28, .semibold, display: true))
                    Text("Read, mark up, sign, fill in and arrange any PDF. Marks save into the PDF, so the laptop and every other app see them.")
                        .font(.nx(.subheadline)).foregroundStyle(Kit.muted)
                }
                // (two by two on the iPhone: four in a row broke their words)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: Device.isPhone ? 2 : 4), spacing: 12) {
                    action("Open a PDF…", "doc.badge.plus", id: "pdf-open") { opening = true }
                    action("Combine PDFs…", "doc.on.doc", id: "pdf-combine") { combining = true }
                    action("PDF from photos…", "photo.on.rectangle", id: "pdf-from-photos") { choosingPhotos = true }
                    action("Make a PDF…", "doc.badge.gearshape", id: "pdf-make") { NexusPdf.shared.making = true }
                }
                PdfRequestsHome()
                if !recents.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Lately").font(.nx(.headline))
                        ForEach(recents) { r in recentRow(r) }
                    }
                }
            }
            .padding(24)
            .frame(maxWidth: 760, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .background(Kit.rests)
        .fileImporter(isPresented: $opening, allowedContentTypes: [.pdf], allowsMultipleSelection: true) { r in
            if case .success(let urls) = r { for u in urls { NexusPdf.shared.open(u, root: store.folder, scoped: true) } }
        }
        .fileImporter(isPresented: $combining, allowedContentTypes: [.pdf], allowsMultipleSelection: true) { r in
            if case .success(let urls) = r { combine(urls) }
        }
        .photosPicker(isPresented: $choosingPhotos, selection: $photos, maxSelectionCount: 50, matching: .images)
        .onChange(of: photos) { _, items in fromPhotos(items) }
        .onAppear { recents = PdfRecents.all() }
    }

    private func action(_ title: String, _ icon: String, id: String, _ act: @escaping () -> Void) -> some View {
        Button(action: act) {
            VStack(alignment: .leading, spacing: 10) {
                Image(systemName: icon).font(.title2).foregroundStyle(Theme.accent)
                Text(title).font(.nx(.subheadline, .semibold)).foregroundStyle(Kit.ink)
            }
            .frame(maxWidth: .infinity, minHeight: 86, alignment: .leading)
            .padding(14)
            .background(Kit.page, in: RoundedRectangle(cornerRadius: Kit.surfaceRadius))
            .overlay(RoundedRectangle(cornerRadius: Kit.surfaceRadius).stroke(Kit.line))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
    }

    private func recentRow(_ r: PdfRecents.Item) -> some View {
        Button {
            guard let found = PdfRecents.resolve(r) else {
                PdfRecents.remove(r)
                recents = PdfRecents.all()
                NexusPdf.shared.problem = "“\(r.name)” isn't there any more."
                return
            }
            NexusPdf.shared.open(found.url, root: store.folder, scoped: found.scoped)
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "doc.richtext").font(.title3).foregroundStyle(Kit.muted).frame(width: 28)
                VStack(alignment: .leading, spacing: 2) {
                    Text(r.name).font(.nx(.body)).foregroundStyle(Kit.ink).lineLimit(1)
                    Text(Self.place(r.path, root: store.folder)).font(.nx(.caption)).foregroundStyle(Kit.muted).lineLimit(1)
                }
                Spacer()
                Text(Date(timeIntervalSince1970: r.at).formatted(.relative(presentation: .named))).font(.nx(.caption)).foregroundStyle(Kit.muted)
            }
            .padding(12)
            .background(Kit.page, in: RoundedRectangle(cornerRadius: Kit.controlRadius))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("pdf-recent")
        .contextMenu {
            Button("Take off this list", role: .destructive) { PdfRecents.remove(r); recents = PdfRecents.all() }
        }
    }

    /// where a file is, in words: "Chemistry › files" for the data folder's, else its folder's name
    static func place(_ path: String, root: URL) -> String {
        let r = root.standardizedFileURL.path
        let dir = (path as NSString).deletingLastPathComponent
        if dir.hasPrefix(r) {
            let inside = String(dir.dropFirst(r.count)).split(separator: "/").suffix(2).joined(separator: " › ")
            return inside.isEmpty ? "Nexus" : "Nexus › " + inside
        }
        return (dir as NSString).lastPathComponent
    }

    private func combine(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        let out = PDFDocument()
        var layered: [Data] = []
        for u in urls {
            let access = u.startAccessingSecurityScopedResource()
            defer { if access { u.stopAccessingSecurityScopedResource() } }
            guard let d = PDFDocument(url: u) else { continue }
            if PdfLayerList.has(d), let data = try? Data(contentsOf: u) { layered.append(data) }
            for i in 0..<d.pageCount { if let p = d.page(at: i)?.copy() as? PDFPage { out.insert(p, at: out.pageCount) } }
        }
        guard out.pageCount > 0 else { NexusPdf.shared.problem = "Those files had no pages Nexus could read."; return }
        guard !layered.isEmpty, let joined = out.dataRepresentation() else {
            NexusPdf.shared.open(made: out, name: "Combined.pdf", root: store.folder)
            return
        }
        // (PDFKit leaves the lists of layers behind)
        let folder = store.folder, from = layered
        Task { @MainActor in
            let kept = await PdfLayerList.kept(joined, from: from)
            NexusPdf.shared.open(made: PDFDocument(data: kept) ?? out, name: "Combined.pdf", root: folder)
        }
    }

    /// each photo a page, A4 wide, in the order picked
    private func fromPhotos(_ items: [PhotosPickerItem]) {
        guard !items.isEmpty else { return }
        photos = []
        Task {
            var images: [UIImage] = []
            for it in items { if let d = try? await it.loadTransferable(type: Data.self), let ui = UIImage(data: d) { images.append(ui) } }
            guard !images.isEmpty else { return }
            let out = PDFDocument()
            for ui in images {
                let k = min(1, 1800 / max(ui.size.width, ui.size.height))
                let size = CGSize(width: ui.size.width * k, height: ui.size.height * k)
                let format = UIGraphicsImageRendererFormat.preferred()
                format.scale = 1
                format.preferredRange = .standard
                let small = UIGraphicsImageRenderer(size: size, format: format).image { _ in ui.draw(in: CGRect(origin: .zero, size: size)) }
                if let p = PDFPage(image: small) { out.insert(p, at: out.pageCount) }
            }
            NexusPdf.shared.open(made: out, name: "Photos.pdf", root: store.folder)
        }
    }
}
