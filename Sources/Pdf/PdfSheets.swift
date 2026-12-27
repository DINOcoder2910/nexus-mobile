import NexusCore
import PDFKit
import PencilKit
import PhotosUI
import SwiftUI

/// A comment (or a callout's words, or any mark's note): its words, its replies, a new reply, Delete.
struct PdfCommentSheet: View {
    @Environment(\.dismiss) private var dismiss
    let tab: PdfTab
    let id: String
    @State private var words = ""
    @State private var reply = ""
    @State private var loaded = false
    @FocusState private var focus: Bool

    var body: some View {
        NavigationStack {
            Form {
                if let m = tab.annotation(id)?.mark {
                    if let q = m.quote, !q.isEmpty {
                        Section("On the words") { Text("“" + q + "”").font(.nx(.subheadline)).foregroundStyle(Kit.muted) }
                    }
                    Section(m.kind == .callout ? "Its words" : "Comment") {
                        TextField(m.kind == .callout ? "What the callout says" : "Write a comment", text: $words, axis: .vertical)
                            .lineLimit(3...10)
                            .focused($focus)
                            .accessibilityIdentifier("pdf-comment-text")
                        if !m.author.isEmpty || m.at > 0 {
                            Text([m.author, Self.when(m.at)].filter { !$0.isEmpty }.joined(separator: " · ")).font(.nx(.caption)).foregroundStyle(Kit.muted)
                        }
                    }
                    Section("Replies") {
                        ForEach(m.replies) { r in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(written: r.text).font(.nx(.subheadline))
                                Text([r.author, Self.when(r.at)].filter { !$0.isEmpty }.joined(separator: " · ")).font(.nx(.caption)).foregroundStyle(Kit.muted)
                            }
                            .accessibilityIdentifier("pdf-reply-row")
                        }
                        HStack {
                            TextField("Reply", text: $reply, axis: .vertical).lineLimit(1...5).accessibilityIdentifier("pdf-reply-field")
                            Button("Reply") { keepWords(); tab.reply(to: id, reply); reply = "" }
                                .disabled(reply.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                                .accessibilityIdentifier("pdf-reply-send")
                        }
                    }
                    Section {
                        Button("Delete " + m.name.lowercased(), role: .destructive) { tab.remove(id); dismiss() }
                    }
                } else {
                    Text("This comment isn't on the page any more.").foregroundStyle(Kit.muted)
                }
            }
            .navigationTitle(tab.annotation(id)?.mark.name ?? "Comment")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { keepWords(); dismiss() }.accessibilityIdentifier("pdf-comment-done")
                }
            }
            .onAppear {
                guard !loaded else { return }
                loaded = true
                words = tab.annotation(id)?.mark.text ?? ""
                if words.isEmpty { focus = true }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func keepWords() {
        guard var m = tab.annotation(id)?.mark, m.text != words else { return }
        m.text = words
        tab.change(m, name: "Comment")
    }

    static func when(_ ms: Double) -> String {
        guard ms > 0 else { return "" }
        return Date(timeIntervalSince1970: ms / 1000).formatted(date: .abbreviated, time: .shortened)
    }
}

/// A text box on the page (a plain PDF text box, as the laptop's Text makes): its words, size and colour.
struct PdfTextBoxSheet: View {
    @Environment(\.dismiss) private var dismiss
    let tab: PdfTab
    let page: Int
    let at: CGPoint
    let existing: PDFAnnotation?
    @State private var words = ""
    @State private var size = 14.0
    @State private var color = "#111111"
    @FocusState private var focus: Bool

    var body: some View {
        NavigationStack {
            Form {
                TextField("Words", text: $words, axis: .vertical).lineLimit(2...10).focused($focus).accessibilityIdentifier("pdf-textbox-words")
                Stepper("Size \(Int(size))", value: $size, in: 6...72, step: 1)
                PdfColours(color: $color)
                if let e = existing {
                    Button("Delete text box", role: .destructive) { tab.removePlain(e, name: "Delete text"); dismiss() }
                }
            }
            .navigationTitle(existing == nil ? "Text" : "Edit text")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { put(); dismiss() }.disabled(words.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        .accessibilityIdentifier("pdf-textbox-done")
                }
            }
            .onAppear {
                if let e = existing {
                    words = e.contents ?? ""
                    size = Double(e.font?.pointSize ?? 14)
                    color = PdfMarkAnnotation.hex(e.fontColor ?? .black)
                } else {
                    size = tab.textSize
                    color = tab.colors[.text] ?? "#111111"
                }
                focus = true
            }
        }
        .presentationDetents([.medium])
    }

    private func put() {
        guard let p = existing?.page ?? tab.doc?.page(at: page) else { return }
        let font = UIFont(name: "Helvetica", size: CGFloat(size)) ?? .systemFont(ofSize: CGFloat(size))
        let lines = words.components(separatedBy: "\n")
        var w: CGFloat = 20
        for l in lines { w = max(w, (l as NSString).size(withAttributes: [.font: font]).width) }
        let h = CGFloat(lines.count) * font.lineHeight + 6
        let origin = existing?.bounds.origin ?? CGPoint(x: at.x, y: at.y - h)
        let a = PDFAnnotation(bounds: CGRect(x: origin.x, y: origin.y, width: min(w + 10, p.bounds(for: .cropBox).width - 10), height: h), forType: .freeText, withProperties: nil)
        a.contents = words
        a.font = font
        a.fontColor = PdfMarkAnnotation.ui(color)
        a.color = .clear
        let b = PDFBorder()
        b.lineWidth = 0
        a.border = b
        a.userName = PdfMark.me
        a.modificationDate = Date()
        tab.undo.beginUndoGrouping()
        if let e = existing { tab.removePlain(e, name: "Edit text") }
        tab.addPlain(a, on: p, name: existing == nil ? "Add text" : "Edit text")
        tab.undo.endUndoGrouping()
        tab.refreshUndo()
        tab.textSize = size
        tab.colors[.text] = color
    }
}

/// Sign: draw a signature (the Pencil or a finger), type it, or take a picture of one; it is kept on this device for next time.
struct PdfSignSheet: View {
    @Environment(\.dismiss) private var dismiss
    /// signing with a digital ID instead (PdfDigital.swift)
    var digital: (() -> Void)?
    let done: (Data) -> Void
    enum Way: String, CaseIterable, Identifiable { case draw, type, picture; var id: String { rawValue } }
    @State private var way: Way = .draw
    @State private var kept: [URL] = PdfSignatures.all()
    @State private var canvas = PKCanvasView()
    @State private var typed = ""
    @State private var font = "SnellRoundhand-Bold"
    @State private var photo: PhotosPickerItem?
    @State private var keep = true

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 14) {
                if !kept.isEmpty {
                    Text("Yours").font(.nx(.subheadline, .semibold))
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 10) {
                            ForEach(kept, id: \.self) { u in
                                Button { if let d = try? Data(contentsOf: u) { done(d); dismiss() } } label: {
                                    Image(uiImage: UIImage(contentsOfFile: u.path) ?? UIImage()).resizable().scaledToFit()
                                        .frame(width: 150, height: 60).padding(6)
                                        .background(Color.white, in: RoundedRectangle(cornerRadius: Kit.chipRadius))
                                        .overlay(RoundedRectangle(cornerRadius: Kit.chipRadius).stroke(Kit.line))
                                }
                                .buttonStyle(.plain)
                                .accessibilityIdentifier("pdf-sign-kept")
                                .contextMenu { Button("Forget it", role: .destructive) { PdfSignatures.remove(u); kept = PdfSignatures.all() } }
                            }
                        }
                    }
                    Divider()
                }
                Picker("How", selection: $way) {
                    Text("Draw").tag(Way.draw)
                    Text("Type").tag(Way.type)
                    Text("Picture").tag(Way.picture)
                }
                .pickerStyle(.segmented)
                switch way {
                case .draw:
                    SignPad(canvas: canvas)
                        .frame(height: 190)
                        .background(Color.white, in: RoundedRectangle(cornerRadius: Kit.surfaceRadius))
                        .overlay(RoundedRectangle(cornerRadius: Kit.surfaceRadius).stroke(Kit.line))
                        .overlay(alignment: .bottomLeading) { Rectangle().fill(Kit.line).frame(height: 1).padding(.horizontal, 24).padding(.bottom, 44) }
                        .accessibilityIdentifier("pdf-sign-pad")
                    Button("Clear") { canvas.drawing = PKDrawing() }.font(.nx(.subheadline))
                case .type:
                    TextField("Your name", text: $typed).textFieldStyle(.kit).accessibilityIdentifier("pdf-sign-typed")
                    Picker("Style", selection: $font) {
                        ForEach(["SnellRoundhand-Bold", "Zapfino", "Noteworthy-Bold", "Bradley Hand"], id: \.self) { f in Text(typed.isEmpty ? "Signature" : typed).font(.custom(f, size: 22)).tag(f) }
                    }
                    .pickerStyle(.inline)
                    .frame(maxHeight: 200)
                case .picture:
                    PhotosPicker(selection: $photo, matching: .images) { Label("Choose a photo of your signature", systemImage: "photo") }
                    Text("On white paper works best.").font(.nx(.caption)).foregroundStyle(Kit.muted)
                }
                Toggle("Keep it for next time", isOn: $keep)
                if let digital {
                    Button(action: digital) { Label("With a digital ID…", systemImage: "key") }
                        .softButton().accessibilityIdentifier("pdf-sign-digital")
                    Text("A drawn signature is a picture. A digital one shows who signed, and shows it when the PDF is changed after.")
                        .font(.nx(.footnote)).foregroundStyle(Kit.muted)
                }
                Spacer(minLength: 0)
            }
            .padding(16)
            .navigationTitle("Sign")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Put it on") { finish() }.disabled(way == .picture).accessibilityIdentifier("pdf-sign-done")
                }
            }
            .onChange(of: photo) { _, item in
                guard let item else { return }
                Task {
                    if let d = try? await item.loadTransferable(type: Data.self), let ui = UIImage(data: d), let png = Self.inkOnly(ui) { use(png) }
                }
            }
        }
        .presentationDetents([.large])
    }

    private func finish() {
        switch way {
        case .draw:
            let b = canvas.drawing.bounds
            guard !b.isEmpty else { return }
            let img = canvas.drawing.image(from: b.insetBy(dx: -6, dy: -6), scale: 3)
            if let png = img.pngData() { use(png) }
        case .type:
            let name = typed.trimmingCharacters(in: .whitespaces)
            guard !name.isEmpty, let f = UIFont(name: font, size: 64) ?? UIFont(name: "SnellRoundhand", size: 64) else { return }
            let attr: [NSAttributedString.Key: Any] = [.font: f, .foregroundColor: UIColor(red: 0.07, green: 0.12, blue: 0.35, alpha: 1)]
            let size = (name as NSString).size(withAttributes: attr)
            let format = UIGraphicsImageRendererFormat()
            format.opaque = false
            format.scale = 2
            format.preferredRange = .standard
            let img = UIGraphicsImageRenderer(size: CGSize(width: size.width + 20, height: size.height + 10), format: format).image { _ in
                (name as NSString).draw(at: CGPoint(x: 10, y: 5), withAttributes: attr)
            }
            if let png = img.pngData() { use(png) }
        case .picture:
            break
        }
    }

    private func use(_ png: Data) {
        if keep { PdfSignatures.keep(png) }
        done(png)
        dismiss()
    }

    /// a photo of a signature on paper: the paper made see-through, only the ink kept
    static func inkOnly(_ ui: UIImage) -> Data? {
        let k = min(1, 1200 / max(ui.size.width, ui.size.height))
        let size = CGSize(width: (ui.size.width * k).rounded(), height: (ui.size.height * k).rounded())
        let w = Int(size.width), h = Int(size.height)
        guard w > 0, h > 0, let space = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: space,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        UIGraphicsPushContext(ctx)
        ctx.translateBy(x: 0, y: CGFloat(h))
        ctx.scaleBy(x: 1, y: -1)
        ui.draw(in: CGRect(origin: .zero, size: size))
        UIGraphicsPopContext()
        guard let px = ctx.data?.bindMemory(to: UInt8.self, capacity: w * h * 4) else { return nil }
        for i in 0..<(w * h) {
            let r = Int(px[i * 4]), g = Int(px[i * 4 + 1]), b = Int(px[i * 4 + 2])
            let light = (r * 299 + g * 587 + b * 114) / 1000
            // darker than the paper: kept, the lighter the more see-through
            let a = light > 200 ? 0 : light < 120 ? 255 : (200 - light) * 255 / 80
            px[i * 4] = UInt8(r * a / 255); px[i * 4 + 1] = UInt8(g * a / 255); px[i * 4 + 2] = UInt8(b * a / 255); px[i * 4 + 3] = UInt8(a)
        }
        guard let out = ctx.makeImage() else { return nil }
        return UIImage(cgImage: out).pngData()
    }
}

/// PencilKit's pad for drawing a signature: a dark pen, a finger allowed.
private struct SignPad: UIViewRepresentable {
    let canvas: PKCanvasView
    func makeUIView(context: Context) -> PKCanvasView {
        canvas.drawingPolicy = .anyInput
        canvas.tool = PKInkingTool(.pen, color: UIColor(red: 0.07, green: 0.12, blue: 0.35, alpha: 1), width: 4)
        canvas.backgroundColor = .clear
        canvas.isOpaque = false
        canvas.overrideUserInterfaceStyle = .light
        return canvas
    }
    func updateUIView(_ v: PKCanvasView, context: Context) {}
}

/// Earlier copies: each save kept the PDF it replaced; Put back makes one the PDF again (the one now kept too).
struct PdfVersionsSheet: View {
    @Environment(\.dismiss) private var dismiss
    let tab: PdfTab
    @State private var list: [PdfVersions.Version] = []

    var body: some View {
        NavigationStack {
            List {
                if list.isEmpty {
                    Text("None yet. Each Save keeps the copy it replaces here.").foregroundStyle(Kit.muted)
                }
                ForEach(list) { v in
                    HStack {
                        VStack(alignment: .leading) {
                            Text(v.at.formatted(date: .abbreviated, time: .shortened)).font(.nx(.body))
                            Text(ByteCountFormatter.string(fromByteCount: Int64((try? v.url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0), countStyle: .file))
                                .font(.nx(.caption)).foregroundStyle(Kit.muted)
                        }
                        Spacer()
                        Button("Put back") {
                            do { try tab.putBack(v); dismiss() } catch { NexusPdf.shared.problem = "Couldn't put it back: \(error.localizedDescription)" }
                        }
                        .softButton()
                    }
                }
            }
            .navigationTitle("Earlier copies")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .onAppear { list = PdfVersions.list(tab.url) }
        }
    }
}
