import NexusCore
import PDFKit
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

/// Make a PDF on the iPad (round 3, the laptop's desktop/src/pdf/edit/Make.tsx, Acrobat's "Create PDF"): photos (a page each),
/// camera photos, what is copied, a note written here (Markdown), files (Word, Excel, PowerPoint, PDFs, pictures, Markdown, HTML)
/// and web pages, in one PDF in the order listed. The laptop's own code makes it (PdfEngine); it opens in a new tab, and Save puts
/// it where he wants it.
struct PdfMakeSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(NexusStore.self) private var store

    struct Item: Identifiable {
        let id = UUID()
        var name: String
        var icon: String
        /// what the engine takes: kind (picture, pdf, docx, xlsx, pptx, html, md) and data (base64) or text, with a title
        var arg: [String: Any]
    }
    @State private var items: [Item] = []
    @State private var name = "New PDF"
    @State private var paper = Locale.current.region?.identifier == "US" ? "letter" : "a4"
    @State private var fit = "page"
    @State private var busy: String?
    @State private var problem: String?
    @State private var photos: [PhotosPickerItem] = []
    @State private var choosingPhotos = false
    @State private var choosingFiles = false
    @State private var camera = false
    @State private var note: String?
    @State private var web: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    adds
                }
                Section {
                    if items.isEmpty {
                        Text("Nothing yet: add photos, files, a note or a web page").foregroundStyle(Kit.muted)
                    }
                    ForEach(items) { it in
                        Label(it.name, systemImage: it.icon).lineLimit(1).accessibilityIdentifier("pdf-make-item")
                    }
                    .onMove { items.move(fromOffsets: $0, toOffset: $1) }
                    .onDelete { items.remove(atOffsets: $0) }
                } header: {
                    HStack { Text("In this order"); Spacer(); if items.count > 1 { EditButton().font(.nx(.caption)) } }
                }
                Section("The PDF") {
                    TextField("Name", text: $name).accessibilityIdentifier("pdf-make-name")
                    Picker("Paper", selection: $paper) {
                        Text("A4").tag("a4")
                        Text("Letter").tag("letter")
                    }
                    Picker("Pictures", selection: $fit) {
                        Text("Fitted on the paper").tag("page")
                        Text("A page the picture's size").tag("picture")
                    }
                }
                if let problem { Section { Text(problem).foregroundStyle(.red) } }
            }
            .disabled(busy != nil)
            .overlay { if let busy { ProgressView(busy).padding(20).background(.regularMaterial, in: RoundedRectangle(cornerRadius: Kit.menuRadius)) } }
            .navigationTitle("Make a PDF")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Make") { make() }.disabled(items.isEmpty || busy != nil).accessibilityIdentifier("pdf-make-go")
                }
            }
        }
        .photosPicker(isPresented: $choosingPhotos, selection: $photos, maxSelectionCount: 100, matching: .images)
        .onChange(of: photos) { _, list in addPhotos(list) }
        .fileImporter(isPresented: $choosingFiles, allowedContentTypes: Self.types, allowsMultipleSelection: true) { r in
            if case .success(let urls) = r { addFiles(urls) }
        }
        .fullScreenCover(isPresented: $camera) {
            SnapCamera { img in
                camera = false
                if let img, let j = PdfEditPics.jpeg(img) { add("Photo", "camera", ["kind": "picture", "data": j.data.base64EncodedString()]) }
            }
            .ignoresSafeArea()
        }
        .sheet(isPresented: Binding(get: { note != nil }, set: { if !$0 { note = nil } })) { noteSheet }
        .alert("A web page", isPresented: Binding(get: { web != nil }, set: { if !$0 { web = nil } })) {
            TextField("https://…", text: Binding(get: { web ?? "" }, set: { web = $0 })).keyboardType(.URL).textInputAutocapitalization(.never)
            Button("Add") { if let w = web { fetch(w) }; web = nil }
            Button("Cancel", role: .cancel) { web = nil }
        } message: { Text("Its own words and pictures go in, without its menus.") }
    }

    private var adds: some View {
        let cols = [GridItem(.adaptive(minimum: 120), spacing: 8)]
        return LazyVGrid(columns: cols, alignment: .leading, spacing: 8) {
            source("Photos", "photo.on.rectangle", id: "pdf-make-photos") { choosingPhotos = true }
            if UIImagePickerController.isSourceTypeAvailable(.camera) { source("Camera", "camera", id: "pdf-make-camera") { camera = true } }
            source("Files", "doc", id: "pdf-make-files") { choosingFiles = true }
            source("Paste", "doc.on.clipboard", id: "pdf-make-paste") { paste() }
            source("A note", "square.and.pencil", id: "pdf-make-note") { note = "" }
            source("A web page", "globe", id: "pdf-make-web") { web = "" }
        }
        .softButton()
    }

    private func source(_ title: String, _ icon: String, id: String, _ act: @escaping () -> Void) -> some View {
        Button(action: act) { Label(title, systemImage: icon).frame(maxWidth: .infinity, alignment: .leading) }.accessibilityIdentifier(id)
    }

    private var noteSheet: some View {
        NavigationStack {
            TextEditor(text: Binding(get: { note ?? "" }, set: { note = $0 }))
                .font(.nx(.body))
                .padding(12)
                .accessibilityIdentifier("pdf-make-note-text")
                .navigationTitle("A note")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { note = nil } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Add") {
                            let t = note ?? ""
                            note = nil
                            guard !t.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
                            let first = t.split(separator: "\n").first.map { String($0).trimmingCharacters(in: CharacterSet(charactersIn: "# ")) } ?? "Note"
                            add(first.isEmpty ? "Note" : String(first.prefix(60)), "square.and.pencil", ["kind": "md", "text": t, "title": first])
                        }
                        .accessibilityIdentifier("pdf-make-note-add")
                    }
                }
        }
    }

    static let types: [UTType] = {
        var t: [UTType] = [.pdf, .image, .html, .plainText]
        for e in ["docx", "xlsx", "xlsm", "pptx", "md", "markdown"] { if let u = UTType(filenameExtension: e) { t.append(u) } }
        return t
    }()

    private func add(_ name: String, _ icon: String, _ arg: [String: Any]) {
        items.append(Item(name: name, icon: icon, arg: arg))
        if self.name == "New PDF" { self.name = (name as NSString).deletingPathExtension }
    }

    private func addPhotos(_ list: [PhotosPickerItem]) {
        guard !list.isEmpty else { return }
        photos = []
        Task {
            for it in list {
                if let d = try? await it.loadTransferable(type: Data.self), let j = PdfEditPics.jpeg(d) {
                    add("Photo \(items.count + 1)", "photo", ["kind": "picture", "data": j.data.base64EncodedString()])
                }
            }
        }
    }

    private func addFiles(_ urls: [URL]) {
        problem = nil
        for u in urls {
            let access = u.startAccessingSecurityScopedResource()
            defer { if access { u.stopAccessingSecurityScopedResource() } }
            guard let d = try? Data(contentsOf: u) else { continue }
            let ext = u.pathExtension.lowercased(), title = u.deletingPathExtension().lastPathComponent, file = u.lastPathComponent
            switch ext {
            case "pdf": add(file, "doc.richtext", ["kind": "pdf", "data": d.base64EncodedString(), "title": title])
            case "docx": add(file, "doc.text", ["kind": "docx", "data": d.base64EncodedString(), "title": title])
            case "xlsx", "xlsm": add(file, "tablecells", ["kind": "xlsx", "data": d.base64EncodedString(), "title": title])
            case "pptx": add(file, "rectangle.on.rectangle", ["kind": "pptx", "data": d.base64EncodedString(), "title": title])
            case "html", "htm": add(file, "globe", ["kind": "html", "text": String(decoding: d, as: UTF8.self), "title": title])
            case "md", "markdown", "txt": add(file, "text.alignleft", ["kind": "md", "text": String(decoding: d, as: UTF8.self), "title": title])
            case "doc", "xls", "ppt", "rtf", "odt":
                problem = "\(file): save it as .\(["xls": "xlsx", "ppt": "pptx"][ext] ?? "docx") first (the old Office format can't be read)"
            default:
                if let j = PdfEditPics.jpeg(d) { add(file, "photo", ["kind": "picture", "data": j.data.base64EncodedString()]) } else {
                    problem = "\(file) isn't a kind of file Nexus can make a PDF from"
                }
            }
        }
    }

    private func paste() {
        if WalletClipboard.holds { problem = WalletClipboard.refusal; return }
        let pb = UIPasteboard.general
        if let imgs = pb.images, !imgs.isEmpty {
            for img in imgs { if let j = PdfEditPics.jpeg(img) { add("Pasted picture", "photo", ["kind": "picture", "data": j.data.base64EncodedString()]) } }
        } else if let h = pb.data(forPasteboardType: UTType.html.identifier).map({ String(decoding: $0, as: UTF8.self) }) {
            add("Pasted words", "doc.on.clipboard", ["kind": "html", "text": h, "title": "Pasted"])
        } else if let t = pb.string, !t.isEmpty {
            add("Pasted words", "doc.on.clipboard", ["kind": "md", "text": t, "title": "Pasted"])
        } else {
            problem = "Nothing has been copied"
        }
    }

    private func fetch(_ raw: String) {
        let t = raw.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty, let url = URL(string: t.lowercased().hasPrefix("http") ? t : "https://" + t) else { return }
        busy = "Reading the page…"
        problem = nil
        Task {
            defer { busy = nil }
            do {
                let (data, resp) = try await URLSession.shared.data(from: url)
                let html = String(decoding: data, as: UTF8.self)
                let final = resp.url ?? url
                let r = try await PdfEngine.shared.call("webHtml", [html, final.absoluteString])
                let title = r["title"] as? String ?? final.host() ?? "Web page"
                add(title, "globe", ["kind": "html", "text": r["html"] as? String ?? html, "title": title])
            } catch {
                problem = "Couldn't read that page: \(error.localizedDescription)"
            }
        }
    }

    private func make() {
        let list = items.map(\.arg)
        let opts: [String: Any] = ["paper": paper, "fit": fit, "name": name]
        let clean = (name.trimmingCharacters(in: .whitespaces).isEmpty ? "New PDF" : name).components(separatedBy: CharacterSet(charactersIn: "\\/:*?\"<>|")).joined()
        busy = "Making the PDF…"
        problem = nil
        Task {
            defer { busy = nil }
            do {
                let r = try await PdfEngine.shared.call("make", [list, opts], within: 300)
                guard let s = r["pdf"] as? String, let d = Data(base64Encoded: s), let doc = PDFDocument(data: d) else { throw PdfEngine.Failure(message: "The PDF couldn't be made.") }
                NexusPdf.shared.open(made: doc, name: clean + ".pdf", root: store.folder)
                let n = doc.pageCount
                NexusPdf.shared.active?.notice = "\(clean).pdf made: \(n) page\(n == 1 ? "" : "s"). Save puts it where you want it."
                dismiss()
            } catch {
                problem = error.localizedDescription
            }
        }
    }
}
