import NexusCore
import PDFKit
import PhotosUI
import SwiftUI

// Edit's Pages tools on the iPad (round 3, the laptop's desktop/src/pdf/edit/PageTools.tsx): header and footer, page numbers, Bates
// numbers, watermark and background (each with a preview), crop pages, page labels, bookmarks, split and flatten. Each is the
// laptop's own code in PdfEngine; the PDF changes as one step with Undo (split makes new PDFs instead).

enum PdfPageTool: String, CaseIterable, Identifiable {
    case header, numbers, bates, watermark, background, crop, labels, bookmarks, split, flatten
    var id: String { rawValue }
    var title: String {
        switch self {
        case .header: return "Header and footer"
        case .numbers: return "Page numbers"
        case .bates: return "Bates numbers"
        case .watermark: return "Watermark"
        case .background: return "Background"
        case .crop: return "Crop pages"
        case .labels: return "Page labels"
        case .bookmarks: return "Bookmarks"
        case .split: return "Split"
        case .flatten: return "Flatten"
        }
    }
    var icon: String {
        switch self {
        case .header: return "rectangle.topthird.inset.filled"
        case .numbers: return "number"
        case .bates: return "number.square"
        case .watermark: return "drop"
        case .background: return "paintbrush"
        case .crop: return "crop"
        case .labels: return "tag"
        case .bookmarks: return "bookmark"
        case .split: return "scissors"
        case .flatten: return "square.stack.3d.down.forward"
        }
    }
}

/// The Pages menu's items (in Edit's bar and under ⋯).
struct PdfPagesMenu: View {
    let tab: PdfTab
    var body: some View {
        Section {
            ForEach([PdfPageTool.header, .numbers, .bates, .watermark, .background]) { item($0) }
        }
        Section {
            ForEach([PdfPageTool.crop, .labels, .bookmarks]) { item($0) }
        }
        Section {
            ForEach([PdfPageTool.split, .flatten]) { item($0) }
        }
    }
    private func item(_ t: PdfPageTool) -> some View {
        Button { tab.pageTool = t } label: { Label(t.title + "…", systemImage: t.icon) }.accessibilityIdentifier("pdf-pt-" + t.rawValue)
    }
}

/// Which pages a tool works on: all, the one in view, or some ("1-3, 6").
struct PdfPagesChoice: Equatable {
    enum Which: String, CaseIterable { case all, this, picked }
    var which = Which.all
    var words = ""
    @MainActor func pages(_ tab: PdfTab) -> [Int] {
        switch which {
        case .all: return Array(0..<tab.pageCount)
        case .this: return [tab.page]
        case .picked: return PdfPageRange.pages(words, count: tab.pageCount)
        }
    }
}

private struct PagesRow: View {
    @Binding var choice: PdfPagesChoice
    var body: some View {
        Picker("Pages", selection: $choice.which) {
            Text("All").tag(PdfPagesChoice.Which.all)
            Text("This one").tag(PdfPagesChoice.Which.this)
            Text("Some").tag(PdfPagesChoice.Which.picked)
        }
        .pickerStyle(.segmented)
        .accessibilityIdentifier("pdf-pt-pages")
        if choice.which == .picked {
            TextField("1-3, 6", text: $choice.words).keyboardType(.numbersAndPunctuation)
        }
    }
}

/// A page of the PDF as a tool would leave it, drawn small (the tool's settings worked out on the PDF a moment after each change).
private struct PdfToolPreview: View {
    let image: UIImage?
    var body: some View {
        HStack {
            Spacer()
            Group {
                if let image {
                    Image(uiImage: image).resizable().scaledToFit()
                        .overlay(Rectangle().stroke(Kit.line))
                } else {
                    ProgressView()
                }
            }
            .frame(height: 260)
            .accessibilityIdentifier("pdf-pt-preview")
            Spacer()
        }
        .listRowBackground(Color.clear)
    }

    static func image(_ data: Data, page: Int) -> UIImage? {
        guard let d = PDFDocument(data: data), let p = d.page(at: max(0, min(d.pageCount - 1, page))) else { return nil }
        return p.thumbnail(of: CGSize(width: 400, height: 520), for: .cropBox)
    }
}

/// The open tool's sheet.
struct PdfPageToolSheet: View {
    @Environment(\.dismiss) private var dismiss
    let tab: PdfTab
    let tool: PdfPageTool
    /// the PDF as it was when the sheet opened, for the previews
    @State private var input: String?

    var body: some View {
        NavigationStack {
            Group {
                switch tool {
                case .header, .numbers, .bates: PdfStampTool(tab: tab, tool: tool, input: input, done: { dismiss() })
                case .watermark, .background: PdfMarkTool(tab: tab, tool: tool, input: input, done: { dismiss() })
                case .crop: PdfCropTool(tab: tab, done: { dismiss() })
                case .labels: PdfLabelsTool(tab: tab, done: { dismiss() })
                case .bookmarks: PdfBookmarksTool(tab: tab, done: { dismiss() })
                case .split: PdfSplitTool(tab: tab, done: { dismiss() })
                case .flatten: PdfFlattenTool(tab: tab, done: { dismiss() })
                }
            }
            .navigationTitle(tool.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
        .onAppear { input = tab.bytes()?.base64EncodedString() }
    }
}

private func keepButton(_ title: String = "Put in", _ act: @escaping () -> Void) -> some ToolbarContent {
    ToolbarItem(placement: .confirmationAction) { Button(title, action: act).accessibilityIdentifier("pdf-pt-keep") }
}

private func today() -> String {
    let f = DateFormatter()
    f.dateStyle = .medium
    return f.string(from: Date())
}

// MARK: header and footer, page numbers, Bates numbers

private enum PdfSpot: String, CaseIterable, Identifiable {
    case tl, tc, tr, bl, bc, br
    var id: String { rawValue }
    var title: String {
        switch self {
        case .tl: return "Top left"
        case .tc: return "Top middle"
        case .tr: return "Top right"
        case .bl: return "Bottom left"
        case .bc: return "Bottom middle"
        case .br: return "Bottom right"
        }
    }
}

private struct PdfStampTool: View {
    let tab: PdfTab
    let tool: PdfPageTool
    let input: String?
    let done: () -> Void

    struct Settings: Equatable {
        var text: [String: String] = [:]
        var spot = "bc"
        var style = "{n}"
        var size = 10.0
        var color = "#111111"
        var family = PdfFontFamily.sans
        var margin = 36.0
        var first = 1
        var prefix = ""
        var start = 1
        var digits = 6
        var suffix = ""
        var pages = PdfPagesChoice()
    }
    @State private var s = Settings()
    @State private var preview: UIImage?

    var body: some View {
        Form {
            PdfToolPreview(image: preview)
            switch tool {
            case .header:
                Section {
                    ForEach(PdfSpot.allCases) { sp in
                        TextField(sp.title, text: Binding(get: { s.text[sp.rawValue] ?? "" }, set: { s.text[sp.rawValue] = $0 }))
                            .accessibilityIdentifier("pdf-pt-text-" + sp.rawValue)
                    }
                } header: { Text("Words") } footer: { Text("{n} the page's number, {total} how many, {date} today, {file} the PDF's name") }
            case .numbers:
                Section("Page numbers") {
                    Picker("Where", selection: $s.spot) { ForEach(PdfSpot.allCases) { Text($0.title).tag($0.rawValue) } }
                    Picker("Looks like", selection: $s.style) {
                        ForEach(["{n}", "Page {n}", "Page {n} of {total}", "{n} / {total}", "- {n} -"], id: \.self) { Text($0.replacingOccurrences(of: "{n}", with: "3").replacingOccurrences(of: "{total}", with: "12")).tag($0) }
                    }
                    Stepper("First number \(s.first)", value: $s.first, in: 0...9999)
                }
            default:
                Section("Bates numbers") {
                    TextField("Before the number", text: $s.prefix)
                    Stepper("First number \(s.start)", value: $s.start, in: 0...999_999)
                    Stepper("Digits \(s.digits)", value: $s.digits, in: 1...12)
                    TextField("After the number", text: $s.suffix)
                    Picker("Where", selection: $s.spot) { ForEach(PdfSpot.allCases) { Text($0.title).tag($0.rawValue) } }
                }
            }
            Section("Looks like") {
                Picker("Font", selection: $s.family) { ForEach(PdfFontFamily.allCases) { Text($0.title).tag($0) } }
                Stepper("Size \(Int(s.size))", value: $s.size, in: 6...48)
                Stepper("From the edge \(Int(s.margin)) pt", value: $s.margin, in: 6...144, step: 6)
                PdfColours(color: $s.color)
            }
            Section("Pages") { PagesRow(choice: $s.pages) }
        }
        .toolbar { keepButton { apply() } }
        .task(id: s) {
            try? await Task.sleep(for: .milliseconds(350))
            guard let input, !Task.isCancelled else { return }
            if let d = try? await PdfEngine.shared.pdf("header", [input, arg()]) { preview = PdfToolPreview.image(d, page: s.pages.pages(tab).first ?? 0) }
        }
        .onAppear { if tool == .header && s.text.isEmpty { s.text = ["tc": "", "br": "{n}"] } }
    }

    private func arg() -> [String: Any] {
        var text: [String: String] = [:]
        switch tool {
        case .header: text = s.text
        case .numbers: text = [s.spot: s.style]
        default: text = [s.spot: "{bates}"]
        }
        var a: [String: Any] = ["pages": s.pages.pages(tab), "text": text, "size": s.size, "color": PdfTab.editRGB(s.color), "family": s.family.rawValue,
                                "margin": s.margin, "first": s.first, "file": tab.name, "date": today()]
        if tool == .bates { a["bates"] = ["prefix": s.prefix, "start": s.start, "digits": s.digits, "suffix": s.suffix] as [String: Any] }
        return a
    }

    private func apply() {
        let a = arg()
        let what = tool.title
        tab.runEdit("Adding \(what.lowercased())…", name: what) { b in (try await PdfEngine.shared.pdf("header", [b, a]), "\(what) added") }
        done()
    }
}

// MARK: watermark and background

private struct PdfMarkTool: View {
    let tab: PdfTab
    let tool: PdfPageTool
    let input: String?
    let done: () -> Void

    struct Settings: Equatable {
        var usePicture = false
        var text = "DRAFT"
        var size = 60.0
        var color = "#999999"
        var family = PdfFontFamily.sans
        var bold = true
        var picture: String?
        var scale = 0.5
        var opacity = 0.3
        var angle = 45.0
        var behind = false
        var pages = PdfPagesChoice()
    }
    @State private var s = Settings()
    @State private var preview: UIImage?
    @State private var photo: PhotosPickerItem?

    private var isWatermark: Bool { tool == .watermark }

    var body: some View {
        Form {
            PdfToolPreview(image: preview)
            if isWatermark {
                Section {
                    Picker("Put in", selection: $s.usePicture) {
                        Text("Words").tag(false)
                        Text("A picture").tag(true)
                    }
                    .pickerStyle(.segmented)
                    if s.usePicture {
                        PhotosPicker(selection: $photo, matching: .images) { Label(s.picture == nil ? "Pick a picture…" : "Another picture…", systemImage: "photo") }
                        Slider(value: $s.scale, in: 0.1...1) { Text("Size") }
                    } else {
                        TextField("Words", text: $s.text).accessibilityIdentifier("pdf-pt-watermark-text")
                        Picker("Font", selection: $s.family) { ForEach(PdfFontFamily.allCases) { Text($0.title).tag($0) } }
                        Toggle("Bold", isOn: $s.bold)
                        Stepper("Size \(Int(s.size))", value: $s.size, in: 12...200, step: 4)
                        PdfColours(color: $s.color)
                    }
                }
                Section("Goes") {
                    Stepper("Angle \(Int(s.angle))°", value: $s.angle, in: -90...90, step: 15)
                    Picker("Goes", selection: $s.behind) {
                        Text("Over the page").tag(false)
                        Text("Behind the words").tag(true)
                    }
                    .pickerStyle(.segmented)
                }
            } else {
                Section {
                    Picker("Put in", selection: $s.usePicture) {
                        Text("A colour").tag(false)
                        Text("A picture").tag(true)
                    }
                    .pickerStyle(.segmented)
                    if s.usePicture {
                        PhotosPicker(selection: $photo, matching: .images) { Label(s.picture == nil ? "Pick a picture…" : "Another picture…", systemImage: "photo") }
                    } else {
                        ColorPicker("Colour", selection: Binding(get: { Color(uiColor: PdfMarkAnnotation.ui(s.color)) },
                                                                set: { s.color = Self.hex($0) }), supportsOpacity: false)
                    }
                }
            }
            Section {
                VStack(alignment: .leading) {
                    Text("See-through \(Int((1 - s.opacity) * 100))%").font(.nx(.subheadline))
                    Slider(value: $s.opacity, in: 0.05...1)
                }
            }
            Section("Pages") { PagesRow(choice: $s.pages) }
        }
        .toolbar { keepButton { apply() } }
        .onAppear { if !isWatermark { s.color = "#fff7d6"; s.opacity = 1 } }
        .onChange(of: photo) { _, item in
            guard let item else { return }
            photo = nil
            Task { if let d = try? await item.loadTransferable(type: Data.self), let j = PdfEditPics.jpeg(d) { s.picture = j.data.base64EncodedString() } }
        }
        .task(id: s) {
            try? await Task.sleep(for: .milliseconds(350))
            guard let input, !Task.isCancelled, let a = arg() else { return }
            if let d = try? await PdfEngine.shared.pdf(isWatermark ? "mark" : "back", [input, a]) { preview = PdfToolPreview.image(d, page: s.pages.pages(tab).first ?? 0) }
        }
    }

    static func hex(_ c: Color) -> String {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(c).getRed(&r, green: &g, blue: &b, alpha: &a)
        return PdfTab.editHex([Double(r), Double(g), Double(b)].map { min(1, max(0, $0)) })
    }

    private func arg() -> [String: Any]? {
        var a: [String: Any] = ["pages": s.pages.pages(tab), "opacity": s.opacity]
        if s.usePicture {
            guard let p = s.picture else { return nil }
            a["img"] = ["data": p, "png": false] as [String: Any]
            a["scale"] = s.scale
        } else if isWatermark {
            guard !s.text.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
            a["text"] = s.text
            a["size"] = s.size
            a["color"] = PdfTab.editRGB(s.color)
            a["family"] = s.family.rawValue
            a["bold"] = s.bold
        } else {
            a["color"] = PdfTab.editRGB(s.color)
        }
        if isWatermark {
            a["angle"] = s.angle
            a["behind"] = s.behind
        }
        return a
    }

    private func apply() {
        guard let a = arg() else { return }
        let fn = isWatermark ? "mark" : "back", what = tool.title
        tab.runEdit("Adding the \(what.lowercased())…", name: what) { b in (try await PdfEngine.shared.pdf(fn, [b, a]), "\(what) added") }
        done()
    }
}

// MARK: crop

private struct PdfCropTool: View {
    let tab: PdfTab
    let done: () -> Void
    /// left, top, right, bottom as parts of the page he sees, top left first
    @State private var box: [Double] = [0.05, 0.05, 0.95, 0.95]
    @State private var trim = false
    @State private var pages = PdfPagesChoice(which: .this)
    @State private var image: UIImage?

    var body: some View {
        Form {
            Section {
                if let image {
                    GeometryReader { g in
                        let fit = Self.fit(image.size, in: g.size)
                        ZStack(alignment: .topLeading) {
                            Image(uiImage: image).resizable().frame(width: fit.width, height: fit.height).overlay(Rectangle().stroke(Kit.line))
                            cropFrame(fit)
                        }
                        .frame(width: fit.width, height: fit.height)
                        .coordinateSpace(name: "crop")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                    .frame(height: 340)
                    .accessibilityIdentifier("pdf-pt-crop-box")
                }
                Button { trimWhite() } label: { Label("Trim white edges", systemImage: "crop") }.accessibilityIdentifier("pdf-pt-trim")
            } footer: { Text(trim ? "Each page is cut to its own words and pictures." : "Drag the corners to the part to keep.") }
            Section("Pages") { PagesRow(choice: $pages) }
        }
        .toolbar { keepButton("Crop") { apply() } }
        .onAppear { image = tab.doc?.page(at: tab.page)?.thumbnail(of: CGSize(width: 500, height: 640), for: .cropBox) }
    }

    static func fit(_ s: CGSize, in r: CGSize) -> CGSize {
        let k = min(r.width / max(1, s.width), r.height / max(1, s.height))
        return CGSize(width: s.width * k, height: s.height * k)
    }

    private func cropFrame(_ size: CGSize) -> some View {
        let x0 = CGFloat(box[0]) * size.width, y0 = CGFloat(box[1]) * size.height
        let x1 = CGFloat(box[2]) * size.width, y1 = CGFloat(box[3]) * size.height
        return ZStack(alignment: .topLeading) {
            Rectangle().stroke(Theme.accent, lineWidth: 2)
                .background(Theme.accent.opacity(0.08))
                .frame(width: max(4, x1 - x0), height: max(4, y1 - y0))
                .offset(x: x0, y: y0)
            handle(at: CGPoint(x: x0, y: y0), size: size) { x, y in box[0] = min(x, box[2] - 0.05); box[1] = min(y, box[3] - 0.05) }
            handle(at: CGPoint(x: x1, y: y1), size: size) { x, y in box[2] = max(x, box[0] + 0.05); box[3] = max(y, box[1] + 0.05) }
        }
    }

    private func handle(at p: CGPoint, size: CGSize, _ moved: @escaping (Double, Double) -> Void) -> some View {
        Circle().fill(.white).overlay(Circle().stroke(Theme.accent, lineWidth: 2)).frame(width: 22, height: 22)
            .offset(x: p.x - 11, y: p.y - 11)
            .gesture(DragGesture(coordinateSpace: .named("crop")).onChanged { g in
                trim = false
                let x = Double(min(size.width, max(0, g.location.x)) / max(1, size.width))
                let y = Double(min(size.height, max(0, g.location.y)) / max(1, size.height))
                moved(x, y)
            })
    }

    private func trimWhite() {
        guard let page = tab.doc?.page(at: tab.page), let b = Self.inked(page) else { return }
        box = b
        trim = true
    }

    /// the part of the page (as he sees it) with anything on it, a little room kept round it
    static func inked(_ page: PDFPage) -> [Double]? {
        let img = page.thumbnail(of: CGSize(width: 400, height: 520), for: .cropBox)
        guard let cg = img.cgImage else { return nil }
        let w = cg.width, h = cg.height
        guard w > 0, h > 0, let cx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(),
                                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        cx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        guard let px = cx.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
        var minX = w, minY = h, maxX = -1, maxY = -1
        for y in 0..<h {
            for x in 0..<w {
                let i = (y * w + x) * 4
                if Int(px[i]) + Int(px[i + 1]) + Int(px[i + 2]) < 700 {
                    minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y)
                }
            }
        }
        guard maxX > minX, maxY > minY else { return nil }
        let pad = 6.0
        return [max(0, (Double(minX) - pad) / Double(w)), max(0, (Double(minY) - pad) / Double(h)),
                min(1, (Double(maxX) + pad) / Double(w)), min(1, (Double(maxY) + pad) / Double(h))]
    }

    private func apply() {
        let list = pages.pages(tab)
        var boxes: [[String: Any]] = []
        for i in list {
            var b = box
            if trim, let page = tab.doc?.page(at: i), let t = Self.inked(page) { b = t }
            boxes.append(["page": i, "box": b])
        }
        let n = list.count
        tab.runEdit("Cropping…", name: "Crop pages") { b in (try await PdfEngine.shared.pdf("cropTo", [b, boxes]), n == 1 ? "Page cropped" : "\(n) pages cropped") }
        done()
    }
}

// MARK: page labels

private struct PdfLabelsTool: View {
    let tab: PdfTab
    let done: () -> Void
    struct LabelRange: Identifiable, Equatable {
        let id = UUID()
        var from = 1
        var style = "D"
        var prefix = ""
        var start = 1
    }
    @State private var ranges = [LabelRange()]

    static let styles = ["D", "r", "R", "a", "A", ""]
    static func styleName(_ s: String) -> String {
        switch s {
        case "D": return "1, 2, 3"
        case "r": return "i, ii, iii"
        case "R": return "I, II, III"
        case "a": return "a, b, c"
        case "A": return "A, B, C"
        default: return "No number"
        }
    }

    var body: some View {
        Form {
            ForEach($ranges) { $r in
                Section {
                    Stepper("From page \(r.from)", value: $r.from, in: 1...max(1, tab.pageCount))
                    Picker("Looks like", selection: $r.style) { ForEach(Self.styles, id: \.self) { Text(Self.styleName($0)).tag($0) } }
                    TextField("Before the number", text: $r.prefix)
                    Stepper("First number \(r.start)", value: $r.start, in: 1...9999)
                    if ranges.count > 1 {
                        Button("Take this out", role: .destructive) { ranges.removeAll { $0.id == r.id } }
                    }
                }
            }
            Section {
                Button { ranges.append(LabelRange(from: min(tab.pageCount, (ranges.last?.from ?? 0) + 1))) } label: { Label("Another range", systemImage: "plus") }
                    .accessibilityIdentifier("pdf-pt-label-add")
            } footer: {
                Text(shown()).accessibilityIdentifier("pdf-pt-labels-preview")
            }
        }
        .toolbar { keepButton("Keep") { apply() } }
        .onAppear {
            // roman numbers for the first pages, as front matter usually has
            if ranges.count == 1 && tab.pageCount > 2 { ranges = [LabelRange(from: 1, style: "r"), LabelRange(from: 3, style: "D")] }
        }
    }

    private func shown() -> String {
        let n = min(6, tab.pageCount)
        var names: [String] = []
        for i in 0..<n { names.append(Self.label(ranges, i)) }
        let more = tab.pageCount > 6 ? "…" : ""
        return "Pages show as " + names.joined(separator: ", ") + more
    }

    /// what page `i` (from 0) shows as (the laptop's labelOf)
    static func label(_ rs: [LabelRange], _ i: Int) -> String {
        guard let r = rs.filter({ $0.from - 1 <= i }).max(by: { $0.from < $1.from }) else { return String(i + 1) }
        let n = r.start + i - (r.from - 1)
        func roman(_ v: Int) -> String {
            var x = v, s = ""
            let table: [(Int, String)] = [(1000, "m"), (900, "cm"), (500, "d"), (400, "cd"), (100, "c"), (90, "xc"), (50, "l"), (40, "xl"), (10, "x"), (9, "ix"), (5, "v"), (4, "iv"), (1, "i")]
            for (k, c) in table {
                while x >= k { s += c; x -= k }
            }
            return s
        }
        func alpha(_ v: Int) -> String {
            let ch = Character(UnicodeScalar(UInt8(97 + (max(1, v) - 1) % 26)))
            return String(repeating: String(ch), count: (v - 1) / 26 + 1)
        }
        let body: String
        switch r.style {
        case "D": body = String(n)
        case "r": body = roman(n)
        case "R": body = roman(n).uppercased()
        case "a": body = alpha(n)
        case "A": body = alpha(n).uppercased()
        default: body = ""
        }
        return r.prefix + body
    }

    private func apply() {
        let list: [[String: Any]] = ranges.map { ["from": $0.from - 1, "style": $0.style, "prefix": $0.prefix, "start": $0.start] }
        tab.runEdit("Labelling the pages…", name: "Page labels") { b in (try await PdfEngine.shared.pdf("labels", [b, list]), "Page labels set") }
        done()
    }
}

// MARK: bookmarks

private struct PdfBookmarksTool: View {
    let tab: PdfTab
    let done: () -> Void
    struct Row: Identifiable, Equatable {
        let id = UUID()
        var title: String
        var page: Int
        var level: Int
    }
    @State private var rows: [Row] = []

    var body: some View {
        Form {
            Section {
                if rows.isEmpty { Text("No bookmarks yet").foregroundStyle(Kit.muted) }
                ForEach($rows) { $r in
                    HStack(spacing: 8) {
                        TextField("Title", text: $r.title).padding(.leading, CGFloat(r.level) * 18)
                        Stepper("p. \(r.page + 1)", value: $r.page, in: 0...max(0, tab.pageCount - 1)).fixedSize()
                        Menu {
                            Button { move(r.id, -1) } label: { Label("Up", systemImage: "arrow.up") }
                            Button { move(r.id, 1) } label: { Label("Down", systemImage: "arrow.down") }
                            Button { level(r.id, 1) } label: { Label("In a level (under the one above)", systemImage: "increase.indent") }
                            Button { level(r.id, -1) } label: { Label("Out a level", systemImage: "decrease.indent") }
                            Button(role: .destructive) { rows.removeAll { $0.id == r.id } } label: { Label("Take it out", systemImage: "trash") }
                        } label: { Image(systemName: "ellipsis.circle") }
                    }
                }
            }
            Section {
                Button { rows.append(Row(title: "Page \(tab.page + 1)", page: tab.page, level: rows.last?.level ?? 0)) } label: {
                    Label("Add one for this page", systemImage: "bookmark")
                }
                .accessibilityIdentifier("pdf-pt-bookmark-add")
            }
        }
        .toolbar { keepButton("Keep") { apply() } }
        .onAppear { rows = Self.read(tab.doc?.outlineRoot, level: 0, doc: tab.doc) }
    }

    static func read(_ o: PDFOutline?, level: Int, doc: PDFDocument?) -> [Row] {
        guard let o, let doc else { return [] }
        var out: [Row] = []
        for k in 0..<o.numberOfChildren {
            guard let c = o.child(at: k) else { continue }
            let p = (c.destination?.page ?? (c.action as? PDFActionGoTo)?.destination.page).map { doc.index(for: $0) } ?? 0
            out.append(Row(title: c.label ?? "", page: p, level: level))
            out += read(c, level: level + 1, doc: doc)
        }
        return out
    }

    private func move(_ id: UUID, _ by: Int) {
        guard let i = rows.firstIndex(where: { $0.id == id }) else { return }
        let j = i + by
        guard j >= 0 && j < rows.count else { return }
        rows.swapAt(i, j)
        fixLevels()
    }
    private func level(_ id: UUID, _ by: Int) {
        guard let i = rows.firstIndex(where: { $0.id == id }) else { return }
        rows[i].level = max(0, rows[i].level + by)
        fixLevels()
    }
    /// no bookmark deeper than one under the one above it
    private func fixLevels() {
        for i in rows.indices { rows[i].level = i == 0 ? 0 : min(rows[i].level, rows[i - 1].level + 1) }
    }

    /// the rows as the nested list the engine writes
    static func tree(_ rows: ArraySlice<Row>, level: Int) -> [[String: Any]] {
        var out: [[String: Any]] = []
        var i = rows.startIndex
        while i < rows.endIndex {
            let r = rows[i]
            var j = i + 1
            while j < rows.endIndex && rows[j].level > level { j += 1 }
            out.append(["title": r.title, "page": r.page, "kids": tree(rows[(i + 1)..<j], level: level + 1)])
            i = j
        }
        return out
    }

    private func apply() {
        let list = Self.tree(rows[...], level: 0)
        tab.runEdit("Writing the bookmarks…", name: "Bookmarks") { b in (try await PdfEngine.shared.pdf("bookmarks", [b, list]), "Bookmarks kept") }
        done()
    }
}

// MARK: split

private struct PdfSplitTool: View {
    @Environment(NexusStore.self) private var store
    @Environment(SyncService.self) private var sync
    let tab: PdfTab
    let done: () -> Void
    enum By: String { case every, size, bookmarks }
    @State private var by = By.every
    @State private var every = 1
    @State private var megabytes = 5.0
    @State private var working = false

    private var tops: [Int] {
        guard let o = tab.doc?.outlineRoot, let d = tab.doc else { return [] }
        return (0..<o.numberOfChildren).compactMap { o.child(at: $0)?.destination?.page }.map { d.index(for: $0) }
    }

    var body: some View {
        Form {
            Section {
                Picker("Split", selection: $by) {
                    Text("Every so many pages").tag(By.every)
                    Text("Under a size").tag(By.size)
                    Text("At each top bookmark").tag(By.bookmarks)
                }
                .pickerStyle(.inline)
                .labelsHidden()
                switch by {
                case .every: Stepper("Every \(every) page\(every == 1 ? "" : "s")", value: $every, in: 1...max(1, tab.pageCount))
                case .size: Stepper("Under \(PdfMark.nice(megabytes)) MB", value: $megabytes, in: 0.5...500, step: 0.5)
                case .bookmarks: Text(tops.isEmpty ? "This PDF has no bookmarks" : "\(tops.count) parts").foregroundStyle(Kit.muted)
                }
            } footer: {
                Text(tab.dataPath != nil ? "The parts are saved beside it, named after it." : "The parts open as new PDFs: Save puts each where you want it.")
            }
        }
        .disabled(working)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Split") { apply() }.disabled(working || (by == .bookmarks && tops.isEmpty)).accessibilityIdentifier("pdf-pt-keep")
            }
        }
    }

    private func apply() {
        guard let data = tab.bytes() else { return }
        working = true
        let arg: [String: Any]
        switch by {
        case .every: arg = ["every": every]
        case .size: arg = ["size": Int(megabytes * 1_000_000)]
        case .bookmarks: arg = ["starts": tops]
        }
        Task {
            defer { working = false }
            do {
                let r = try await PdfEngine.shared.call("parts", [data.base64EncodedString(), arg], within: 180)
                let parts = (r["parts"] as? [String] ?? []).compactMap { Data(base64Encoded: $0) }
                save(parts)
                done()
            } catch {
                tab.notice = error.localizedDescription
            }
        }
    }

    private func save(_ parts: [Data]) {
        let name = tab.name
        if let path = tab.dataPath {
            let dir = tab.url.deletingLastPathComponent()
            let folder = (path as NSString).deletingLastPathComponent
            var touched: [String] = []
            for (k, d) in parts.enumerated() {
                var file = "\(name) (part \(k + 1)).pdf"
                var n = 2
                while FileManager.default.fileExists(atPath: dir.appendingPathComponent(file).path) { file = "\(name) (part \(k + 1)) (\(n)).pdf"; n += 1 }
                if (try? FolderAccess.writeData(dir.appendingPathComponent(file), d)) != nil { touched.append(folder.isEmpty ? file : folder + "/" + file) }
            }
            store.didWrite(listChanged: true, touched: touched)
            sync.wake(touched: touched)
            tab.notice = "\(touched.count) PDFs made beside it"
        } else {
            for (k, d) in parts.prefix(20).enumerated() {
                if let doc = PDFDocument(data: d) { NexusPdf.shared.open(made: doc, name: "\(name) (part \(k + 1)).pdf", root: tab.root) }
            }
            tab.notice = parts.count > 20 ? "The first 20 of \(parts.count) parts opened" : "\(parts.count) parts opened"
        }
    }
}

// MARK: flatten

private struct PdfFlattenTool: View {
    let tab: PdfTab
    let done: () -> Void
    @State private var forms = true
    @State private var marks = true

    var body: some View {
        Form {
            Section {
                Toggle("Form fields, with what is filled in", isOn: $forms)
                Toggle("Comments, highlights, drawings, stamps and signatures", isOn: $marks)
            } footer: { Text("They become part of the pages: they look the same but can't be changed or picked any more. Links stay.") }
        }
        .toolbar {
            ToolbarItem(placement: .confirmationAction) { Button("Flatten") { apply() }.disabled(!forms && !marks).accessibilityIdentifier("pdf-pt-keep") }
        }
    }

    private func apply() {
        let what: [String: Any] = ["forms": forms, "marks": marks]
        tab.runEdit("Flattening…", name: "Flatten") { b in
            let r = try await PdfEngine.shared.call("flat", [b, what])
            guard let s = r["pdf"] as? String, let d = Data(base64Encoded: s) else { throw PdfEngine.Failure(message: "Nexus couldn't flatten it.") }
            let n = r["count"] as? Int ?? 0
            return (d, n == 0 ? "Nothing to flatten" : "\(n) thing\(n == 1 ? "" : "s") made part of the pages")
        }
        done()
    }
}
