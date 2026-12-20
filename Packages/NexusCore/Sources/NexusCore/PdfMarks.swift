import Foundation

/// Nexus PDF's own marks on the iPad and iPhone (Dec 20 2026), the same marks as the laptop's (nexus desktop/src/pdf/marks.ts):
/// comments with replies, underline, strikethrough, squiggly, replace and insert marks, shapes, clouds, callouts, stamps (words or a
/// picture, a signature too), a pressure pen and measurements. Each mark is kept in page space (PDF points, y up, the page unturned)
/// and saved into the PDF as a real annotation that carries the mark itself as JSON in `/NexusMark` (its `/NM` is "nexus:<id>"), so
/// the laptop's Nexus PDF and this one each take the other's marks back off the page to move, change and answer, and every other
/// app (Acrobat, Preview, Edge) shows and lists them. `look` is how a mark is drawn, the same steps as the laptop's.
public struct PdfMark: Codable, Equatable, Sendable, Identifiable {
    public enum Kind: String, Codable, Sendable, CaseIterable {
        case note, underline, strike, squiggly, replace, insert
        case rect, ellipse, line, arrow, polyline, polygon, cloud, callout
        case stamp, ink, distance, perimeter, area, file, reply
    }
    public struct Reply: Codable, Equatable, Sendable, Identifiable {
        public var id: String
        public var author: String
        public var at: Double
        public var text: String
        public init(id: String = PdfMark.newId(), author: String, at: Double = PdfMark.now(), text: String) {
            self.id = id; self.author = author; self.at = at; self.text = text
        }
    }
    public struct Scale: Codable, Equatable, Sendable {
        public var page: Double
        public var pageUnit: String
        public var real: Double
        public var unit: String
        public init(page: Double = 1, pageUnit: String = "cm", real: Double = 1, unit: String = "cm") {
            self.page = page; self.pageUnit = pageUnit; self.real = real; self.unit = unit
        }
    }
    public struct Attached: Codable, Equatable, Sendable {
        public var name: String
        public var size: Double
        public var data: String?
        public init(name: String, size: Double, data: String? = nil) { self.name = name; self.size = size; self.data = data }
    }

    public var id: String
    /// from 0
    public var page: Int
    public var kind: Kind
    public var color: String
    public var fill: String?
    public var width: Double
    public var opacity: Double
    /// x1 y1 x2 y2 (x1 < x2, y1 < y2): shapes, stamps, notes, a callout's box
    public var rect: [Double]?
    /// x y pairs: lines, arrows, polylines, measurements, ink, an insert's caret, a callout's arrow tip
    public var pts: [Double]?
    /// the pen's pressure at each point of `pts` (0.5 for a finger or a mouse)
    public var press: [Double]?
    /// per line of words: upper left, upper right, lower left, lower right (PDF QuadPoints order)
    public var quads: [Double]?
    /// his words: the comment, the callout's text, an insert's or a replacement's words
    public var text: String
    /// the words a text mark is on
    public var quote: String?
    /// a callout's letter size
    public var size: Double?
    public var stamp: String?
    public var label: String?
    public var sub: String?
    /// a picture stamp (a signature, a photo) as a data URL
    public var img: String?
    public var file: Attached?
    public var scale: Scale?
    /// a reply to a comment that was already in the PDF (the laptop's pdf.js id, "12R")
    public var irt: String?
    public var author: String
    public var at: Double
    public var mod: Double
    public var replies: [Reply]

    public init(id: String = PdfMark.newId(), page: Int, kind: Kind, color: String, fill: String? = nil, width: Double = 2, opacity: Double = 1,
                rect: [Double]? = nil, pts: [Double]? = nil, press: [Double]? = nil, quads: [Double]? = nil, text: String = "",
                quote: String? = nil, size: Double? = nil, stamp: String? = nil, label: String? = nil, sub: String? = nil, img: String? = nil,
                scale: Scale? = nil, author: String = PdfMark.me, at: Double = PdfMark.now(), replies: [Reply] = []) {
        self.id = id; self.page = page; self.kind = kind; self.color = color; self.fill = fill; self.width = width; self.opacity = opacity
        self.rect = rect; self.pts = pts; self.press = press; self.quads = quads; self.text = text; self.quote = quote; self.size = size
        self.stamp = stamp; self.label = label; self.sub = sub; self.img = img; self.scale = scale
        self.author = author; self.at = at; self.mod = at; self.replies = replies
    }

    /// a JSON mark without the keys the laptop leaves out (an older mark, or one Acrobat kept) still reads
    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        page = (try? c.decode(Int.self, forKey: .page)) ?? 0
        kind = try c.decode(Kind.self, forKey: .kind)
        color = (try? c.decode(String.self, forKey: .color)) ?? "#e8453c"
        fill = try? c.decodeIfPresent(String.self, forKey: .fill)
        width = (try? c.decode(Double.self, forKey: .width)) ?? 2
        opacity = (try? c.decode(Double.self, forKey: .opacity)) ?? 1
        rect = try? c.decodeIfPresent([Double].self, forKey: .rect)
        pts = try? c.decodeIfPresent([Double].self, forKey: .pts)
        press = try? c.decodeIfPresent([Double].self, forKey: .press)
        quads = try? c.decodeIfPresent([Double].self, forKey: .quads)
        text = (try? c.decode(String.self, forKey: .text)) ?? ""
        quote = try? c.decodeIfPresent(String.self, forKey: .quote)
        size = try? c.decodeIfPresent(Double.self, forKey: .size)
        stamp = try? c.decodeIfPresent(String.self, forKey: .stamp)
        label = try? c.decodeIfPresent(String.self, forKey: .label)
        sub = try? c.decodeIfPresent(String.self, forKey: .sub)
        img = try? c.decodeIfPresent(String.self, forKey: .img)
        file = try? c.decodeIfPresent(Attached.self, forKey: .file)
        scale = try? c.decodeIfPresent(Scale.self, forKey: .scale)
        irt = try? c.decodeIfPresent(String.self, forKey: .irt)
        author = (try? c.decode(String.self, forKey: .author)) ?? ""
        at = (try? c.decode(Double.self, forKey: .at)) ?? 0
        mod = (try? c.decode(Double.self, forKey: .mod)) ?? at
        replies = (try? c.decode([Reply].self, forKey: .replies)) ?? []
    }

    // MARK: JSON, as /NexusMark holds it

    public var json: String {
        let e = JSONEncoder()
        e.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return (try? e.encode(self)).map { String(decoding: $0, as: UTF8.self) } ?? "{}"
    }
    public static func from(json: String) -> PdfMark? {
        try? JSONDecoder().decode(PdfMark.self, from: Data(json.utf8))
    }
    /// the annotation's `/NM` for a mark
    public var pdfName: String { "nexus:" + id }
    public static let marker = "/NexusMark"

    // MARK: names

    public static func newId() -> String {
        let chars = Array("abcdefghijklmnopqrstuvwxyz0123456789")
        return String((0..<8).map { _ in chars[Int.random(in: 0..<chars.count)] })
    }
    /// milliseconds, as the laptop's Date.now()
    public static func now() -> Double { (Date().timeIntervalSince1970 * 1000).rounded() }
    /// who a new mark or reply is by (the app sets the device owner's name)
    public static var me = ""

    public static let kindName: [Kind: String] = [
        .note: "Note", .underline: "Underline", .strike: "Strikethrough", .squiggly: "Squiggly", .replace: "Replace words", .insert: "Insert words",
        .rect: "Rectangle", .ellipse: "Ellipse", .line: "Line", .arrow: "Arrow", .polyline: "Lines", .polygon: "Polygon", .cloud: "Cloud", .callout: "Callout",
        .stamp: "Stamp", .ink: "Drawing", .distance: "Distance", .perimeter: "Perimeter", .area: "Area", .file: "Attached file", .reply: "Reply",
    ]
    public var name: String {
        if kind == .stamp, img != nil { return stamp == "signature" ? "Signature" : "Picture" }
        if kind == .stamp, let l = label, !l.isEmpty { return "Stamp · " + l.capitalized }
        return Self.kindName[kind] ?? kind.rawValue
    }
    /// the groups the Comments list shows one of
    public enum Group: String, CaseIterable, Sendable { case notes, text, shapes, stamps, drawings, measure, files }
    public var group: Group {
        switch kind {
        case .note, .reply, .callout: return .notes
        case .underline, .strike, .squiggly, .replace, .insert: return .text
        case .rect, .ellipse, .line, .arrow, .polyline, .polygon, .cloud: return .shapes
        case .stamp: return .stamps
        case .ink: return .drawings
        case .distance, .perimeter, .area: return .measure
        case .file: return .files
        }
    }
    public var movable: Bool { ![.underline, .strike, .squiggly, .replace, .reply].contains(kind) }
    public static let byCorners: Set<Kind> = [.rect, .ellipse, .cloud, .stamp, .callout, .ink]

    // MARK: stamps

    public struct StampDef: Sendable, Identifiable {
        public let id: String
        public let label: String
        public let tone: String
        public let dated: Bool
    }
    public static let stamps: [StampDef] = [
        .init(id: "approved", label: "APPROVED", tone: "#188038", dated: false),
        .init(id: "notapproved", label: "NOT APPROVED", tone: "#d93025", dated: false),
        .init(id: "draft", label: "DRAFT", tone: "#1a73e8", dated: false),
        .init(id: "final", label: "FINAL", tone: "#188038", dated: false),
        .init(id: "confidential", label: "CONFIDENTIAL", tone: "#d93025", dated: false),
        .init(id: "forcomment", label: "FOR COMMENT", tone: "#1a73e8", dated: false),
        .init(id: "done", label: "DONE", tone: "#188038", dated: false),
        .init(id: "redo", label: "REDO", tone: "#d93025", dated: false),
        .init(id: "received", label: "RECEIVED", tone: "#1a73e8", dated: true),
        .init(id: "reviewed", label: "REVIEWED", tone: "#188038", dated: true),
        .init(id: "date", label: "", tone: "#1a73e8", dated: true),
    ]
    /// the PDF's own stamp names, so Acrobat lists them as a stamp it knows
    public static let stampPdfName: [String: String] = [
        "approved": "Approved", "notapproved": "NotApproved", "draft": "Draft", "final": "Final", "confidential": "Confidential",
        "forcomment": "ForComment", "received": "Approved", "reviewed": "Approved", "date": "Approved", "done": "Approved", "redo": "NotApproved",
    ]
    /// a stamp mark, `at` its middle: as wide as its words, 28 points high (38 with a date line)
    public static func stampMark(_ def: StampDef, page: Int, at x: Double, _ y: Double, when: Date = Date()) -> PdfMark {
        let f = DateFormatter()
        f.dateFormat = "d MMM yyyy, h:mm a"
        let sub: String? = def.dated && !def.label.isEmpty ? [me, f.string(from: when)].filter { !$0.isEmpty }.joined(separator: ", ") : nil
        let label = def.label.isEmpty ? f.string(from: when) : def.label
        let h: Double = sub == nil ? 28 : 38
        let k = h / (sub == nil ? 28 : 38)
        let w = max(90, textWidth(label, 16 * k, true) + 26 * k)
        return PdfMark(page: page, kind: .stamp, color: def.tone, width: 2, rect: [x - w / 2, y - h / 2, x + w / 2, y + h / 2],
                       stamp: def.id, label: label, sub: sub)
    }

    // MARK: measuring

    public static let units = ["mm", "cm", "m", "km", "in", "ft", "yd", "mi"]
    static func pagePt(_ u: String) -> Double { u == "in" ? 72 : u == "mm" ? 72 / 25.4 : 72 / 2.54 }
    /// a length in page points as the scale's real units
    public static func realLength(_ pt: Double, _ s: Scale) -> Double { (pt / pagePt(s.pageUnit)) * (s.real / max(1e-9, s.page)) }
    public static func nice(_ v: Double) -> String {
        let s = abs(v) >= 100 ? String(format: "%.0f", v) : abs(v) >= 10 ? String(format: "%.1f", v) : String(format: "%.2f", v)
        guard s.contains(".") else { return s }
        var t = s
        while t.hasSuffix("0") { t.removeLast() }
        if t.hasSuffix(".") { t.removeLast() }
        return t
    }
    public static func scaleWords(_ s: Scale) -> String { "\(nice(s.page)) \(s.pageUnit) = \(nice(s.real)) \(s.unit)" }
    static func polyLen(_ p: [Double], closed: Bool) -> Double {
        var l = 0.0
        var i = 2
        while i + 1 < p.count { l += hypot(p[i] - p[i - 2], p[i + 1] - p[i - 1]); i += 2 }
        if closed && p.count >= 6 { l += hypot(p[0] - p[p.count - 2], p[1] - p[p.count - 1]) }
        return l
    }
    static func polyArea(_ p: [Double]) -> Double {
        var a = 0.0
        var i = 0
        while i + 1 < p.count {
            let j = (i + 2) % p.count
            a += p[i] * p[j + 1] - p[j] * p[i + 1]
            i += 2
        }
        return abs(a) / 2
    }
    /// what a measurement reads: "12.4 m", "36 m²"
    public var measureWords: String {
        let s = scale ?? Scale(), p = pts ?? []
        if kind == .area {
            let k = Self.realLength(1, s)
            return "\(Self.nice(Self.polyArea(p) * k * k)) \(s.unit)²"
        }
        return "\(Self.nice(Self.realLength(Self.polyLen(p, closed: false), s))) \(s.unit)"
    }

    // MARK: how a mark looks

    public enum Seg: Equatable, Sendable {
        case move(Double, Double)
        case line(Double, Double)
        case curve(Double, Double, Double, Double, Double, Double)
        case close
    }
    public struct Draw: Equatable, Sendable {
        public var segs: [Seg]
        public var stroke: String?
        public var fill: String?
        public var w: Double = 1
        public var fillAlpha: Double?
        public var dash: [Double]?
        public var round = false
    }
    /// one line of words, its baseline's left end at x y
    public struct Txt: Equatable, Sendable {
        public var x: Double
        public var y: Double
        public var size: Double
        public var text: String
        public var color: String
        public var bold = false
    }
    public struct Look: Equatable, Sendable {
        public var draws: [Draw]
        public var texts: [Txt]
        public var pic: (rect: [Double], src: String)?
        public var bbox: [Double]
        public static func == (a: Look, b: Look) -> Bool {
            a.draws == b.draws && a.texts == b.texts && a.bbox == b.bbox && a.pic?.rect == b.pic?.rect && a.pic?.src == b.pic?.src
        }
    }

    /// the width of words in Helvetica, in points at `size` (the app measures with the real font; this is the fallback)
    public static var measure: ((String, Double, Bool) -> Double)?
    public static func textWidth(_ s: String, _ size: Double, _ bold: Bool = false) -> Double {
        if let m = measure { return m(s, size, bold) }
        return Double(s.count) * size * (bold ? 0.6 : 0.55)
    }
    /// words broken into lines no wider than `w`
    public static func wrap(_ s: String, _ size: Double, _ w: Double) -> [String] {
        var out: [String] = []
        for para in s.components(separatedBy: "\n") {
            var line = ""
            for word in para.split(separator: " ", omittingEmptySubsequences: false).map(String.init) {
                let next = line.isEmpty ? word : line + " " + word
                if !line.isEmpty && textWidth(next, size) > w { out.append(line); line = word } else { line = next }
            }
            out.append(line)
        }
        return out
    }

    static func rectSegs(_ r: [Double], _ rad: Double = 0) -> [Seg] {
        let (x1, y1, x2, y2) = (r[0], r[1], r[2], r[3])
        if rad <= 0 { return [.move(x1, y1), .line(x2, y1), .line(x2, y2), .line(x1, y2), .close] }
        let k = rad * 0.4477
        return [.move(x1 + rad, y1), .line(x2 - rad, y1), .curve(x2 - k, y1, x2, y1 + k, x2, y1 + rad), .line(x2, y2 - rad),
                .curve(x2, y2 - k, x2 - k, y2, x2 - rad, y2), .line(x1 + rad, y2), .curve(x1 + k, y2, x1, y2 - k, x1, y2 - rad),
                .line(x1, y1 + rad), .curve(x1, y1 + k, x1 + k, y1, x1 + rad, y1), .close]
    }
    static func ellipseSegs(_ r: [Double]) -> [Seg] {
        let cx = (r[0] + r[2]) / 2, cy = (r[1] + r[3]) / 2, rx = (r[2] - r[0]) / 2, ry = (r[3] - r[1]) / 2, k = 0.5523
        return [.move(cx + rx, cy), .curve(cx + rx, cy + ry * k, cx + rx * k, cy + ry, cx, cy + ry),
                .curve(cx - rx * k, cy + ry, cx - rx, cy + ry * k, cx - rx, cy), .curve(cx - rx, cy - ry * k, cx - rx * k, cy - ry, cx, cy - ry),
                .curve(cx + rx * k, cy - ry, cx + rx, cy - ry * k, cx + rx, cy), .close]
    }
    static func polySegs(_ p: [Double], _ closed: Bool) -> [Seg] {
        var s: [Seg] = []
        var i = 0
        while i + 1 < p.count { s.append(i == 0 ? .move(p[i], p[i + 1]) : .line(p[i], p[i + 1])); i += 2 }
        if closed { s.append(.close) }
        return s
    }
    /// a cloud's edge: bumps of about `r` all the way round, each a curve bulging outwards
    static func cloudSegs(_ b: [Double], _ r: Double) -> [Seg] {
        let corners: [(Double, Double)] = [(b[0], b[1]), (b[2], b[1]), (b[2], b[3]), (b[0], b[3])]
        var pts: [(Double, Double)] = []
        for e in 0..<4 {
            let (ax, ay) = corners[e], (bx, by) = corners[(e + 1) % 4]
            let len = hypot(bx - ax, by - ay)
            let n = max(1, Int((len / (r * 2)).rounded()))
            for i in 0..<n {
                let t = Double(i) / Double(n)
                pts.append((ax + (bx - ax) * t, ay + (by - ay) * t))
            }
        }
        let cx = (b[0] + b[2]) / 2, cy = (b[1] + b[3]) / 2
        var s: [Seg] = [.move(pts[0].0, pts[0].1)]
        for i in 0..<pts.count {
            let (ax, ay) = pts[i], (bx, by) = pts[(i + 1) % pts.count]
            var nx = -(by - ay), ny = bx - ax
            let mx = (ax + bx) / 2, my = (ay + by) / 2
            if nx * (mx - cx) + ny * (my - cy) < 0 { nx = -nx; ny = -ny }
            let nl = hypot(nx, ny) == 0 ? 1 : hypot(nx, ny)
            let h = hypot(bx - ax, by - ay) * 0.66
            s.append(.curve(ax + (nx / nl) * h, ay + (ny / nl) * h, bx + (nx / nl) * h, by + (ny / nl) * h, bx, by))
        }
        s.append(.close)
        return s
    }
    static func head(_ fx: Double, _ fy: Double, _ tx: Double, _ ty: Double, _ w: Double) -> [Seg] {
        let a = atan2(ty - fy, tx - fx), l = max(7, w * 4), s = 0.45
        return [.move(tx, ty), .line(tx - l * cos(a - s), ty - l * sin(a - s)), .line(tx - l * cos(a + s), ty - l * sin(a + s)), .close]
    }
    static func caret(_ x: Double, _ y: Double, _ h: Double) -> [Seg] {
        [.move(x - h * 0.5, y - h * 0.9), .line(x, y), .line(x + h * 0.5, y - h * 0.9), .close]
    }
    static func quadsOf(_ q: [Double]) -> [[Double]] {
        var out: [[Double]] = []
        var i = 0
        while i + 7 < q.count { out.append(Array(q[i..<(i + 8)])); i += 8 }
        return out
    }
    static func boundsOf(_ draws: [Draw], _ texts: [Txt], _ extra: [Double]?) -> [Double] {
        var x1 = Double.infinity, y1 = Double.infinity, x2 = -Double.infinity, y2 = -Double.infinity
        func at(_ x: Double, _ y: Double, _ pad: Double) { x1 = min(x1, x - pad); y1 = min(y1, y - pad); x2 = max(x2, x + pad); y2 = max(y2, y + pad) }
        for d in draws {
            let pad = d.w / 2 + 1
            for s in d.segs {
                switch s {
                case .move(let x, let y), .line(let x, let y): at(x, y, pad)
                case .curve(let a, let b, let c, let e, let x, let y): at(a, b, pad); at(c, e, pad); at(x, y, pad)
                case .close: break
                }
            }
        }
        for t in texts { at(t.x, t.y - t.size * 0.25, 1); at(t.x + textWidth(t.text, t.size, t.bold), t.y + t.size, 1) }
        if let e = extra, e.count == 4 { at(e[0], e[1], 0); at(e[2], e[3], 0) }
        return x1.isFinite ? [x1, y1, x2, y2] : [0, 0, 1, 1]
    }

    /// how a mark is drawn, in page space: the same steps as the laptop's look() (marks.ts), for the screen and the saved PDF
    public var look: Look {
        var draws: [Draw] = []
        var texts: [Txt] = []
        var pic: (rect: [Double], src: String)?
        let c = color, w = width, p = pts ?? []
        switch kind {
        case .underline, .strike, .squiggly, .replace:
            for q in Self.quadsOf(quads ?? []) {
                let (ulx, uly, urx, ury, llx, lly, lrx, lry) = (q[0], q[1], q[2], q[3], q[4], q[5], q[6], q[7])
                let hgt = hypot(ulx - llx, uly - lly), lw = max(0.6, hgt * 0.07)
                let along = hypot(lrx - llx, lry - lly) == 0 ? 1 : hypot(lrx - llx, lry - lly)
                let ax = (lrx - llx) / along, ay = (lry - lly) / along
                let ux = (ulx - llx) / (hgt == 0 ? 1 : hgt), uy = (uly - lly) / (hgt == 0 ? 1 : hgt)
                if kind == .underline {
                    let o = hgt * 0.06
                    draws.append(Draw(segs: [.move(llx + ux * o, lly + uy * o), .line(lrx + ux * o, lry + uy * o)], stroke: c, w: lw))
                } else if kind == .squiggly {
                    let step = max(1.5, hgt * 0.12), amp = max(0.8, hgt * 0.06)
                    var segs: [Seg] = []
                    var t = 0.0
                    var i = 0
                    while t <= along {
                        let o = (i % 2 == 1 ? amp : -amp) + amp
                        let x = llx + ax * t + ux * o, y = lly + ay * t + uy * o
                        segs.append(i == 0 ? .move(x, y) : .line(x, y))
                        t += step; i += 1
                    }
                    draws.append(Draw(segs: segs, stroke: c, w: lw * 0.8))
                } else {
                    draws.append(Draw(segs: [.move((ulx + llx) / 2, (uly + lly) / 2), .line((urx + lrx) / 2, (ury + lry) / 2)], stroke: c, w: lw))
                }
            }
            if kind == .replace, let q = Self.quadsOf(quads ?? []).last {
                let hgt = hypot(q[0] - q[4], q[1] - q[5])
                draws.append(Draw(segs: Self.caret(q[6], q[7] - hgt * 0.05, max(5, hgt * 0.45)), fill: c))
            }
        case .insert:
            draws.append(Draw(segs: Self.caret(p.first ?? 0, p.count > 1 ? p[1] : 0, max(6, width * 3)), fill: c))
        case .note:
            let r = rect ?? [0, 0, 20, 20]
            let (x1, y1, x2, y2) = (r[0], r[1], r[2], r[3]), h = y2 - y1
            var body = Self.rectSegs([x1, y1 + h * 0.22, x2, y2], 3)
            body.removeLast(); body.append(.close)
            draws.append(Draw(segs: body, stroke: "#5f4500", fill: c, w: 0.8))
            draws.append(Draw(segs: [.move(x1 + h * 0.2, y1 + h * 0.24), .line(x1 + h * 0.18, y1), .line(x1 + h * 0.45, y1 + h * 0.24), .close],
                              stroke: "#5f4500", fill: c, w: 0.8))
            for f in [0.72, 0.56, 0.4] { draws.append(Draw(segs: [.move(x1 + h * 0.22, y1 + h * f), .line(x2 - h * 0.22, y1 + h * f)], stroke: "#5f4500", w: 0.9)) }
        case .file:
            let r = rect ?? [0, 0, 16, 20]
            let (x1, y1, x2, y2) = (r[0], r[1], r[2], r[3]), k = (x2 - x1) * 0.35
            draws.append(Draw(segs: [.move(x1, y1), .line(x2, y1), .line(x2, y2 - k), .line(x2 - k, y2), .line(x1, y2), .close], stroke: c, fill: "#ffffff", w: 1.2))
            draws.append(Draw(segs: [.move(x2 - k, y2), .line(x2 - k, y2 - k), .line(x2, y2 - k)], stroke: c, w: 1))
            for f in [0.55, 0.4, 0.25] { draws.append(Draw(segs: [.move(x1 + 3, y1 + (y2 - y1) * f), .line(x2 - 3, y1 + (y2 - y1) * f)], stroke: c, w: 0.8)) }
        case .rect: draws.append(Draw(segs: Self.rectSegs(rect ?? [0, 0, 1, 1]), stroke: c, fill: fill, w: w))
        case .ellipse: draws.append(Draw(segs: Self.ellipseSegs(rect ?? [0, 0, 1, 1]), stroke: c, fill: fill, w: w))
        case .cloud: draws.append(Draw(segs: Self.cloudSegs(rect ?? [0, 0, 1, 1], max(5, w * 3)), stroke: c, fill: fill, w: w))
        case .line, .polyline: draws.append(Draw(segs: Self.polySegs(p, false), stroke: c, w: w, round: true))
        case .arrow:
            draws.append(Draw(segs: Self.polySegs(p, false), stroke: c, w: w, round: true))
            if p.count >= 4 {
                let n = p.count
                draws.append(Draw(segs: Self.head(p[n - 4], p[n - 3], p[n - 2], p[n - 1], w), stroke: c, fill: c, w: min(w, 1)))
            }
        case .polygon: draws.append(Draw(segs: Self.polySegs(p, true), stroke: c, fill: fill, w: w))
        case .ink:
            let pr = press ?? []
            let even = pr.isEmpty || pr.allSatisfy { abs($0 - 0.5) < 0.01 }
            if p.count == 2 {
                draws.append(Draw(segs: [.move(p[0], p[1]), .line(p[0] + 0.01, p[1])], stroke: c, w: w, round: true))
            } else if even {
                draws.append(Draw(segs: Self.polySegs(p, false), stroke: c, w: w, round: true))
            } else {
                // a pen's pressure: each piece of the line as wide as it was pressed
                var i = 2
                while i + 1 < p.count {
                    let a = i / 2 - 1 < pr.count ? pr[i / 2 - 1] : 0.5, b = i / 2 < pr.count ? pr[i / 2] : 0.5
                    let f = 0.35 + 1.3 * ((a + b) / 2)
                    draws.append(Draw(segs: [.move(p[i - 2], p[i - 1]), .line(p[i], p[i + 1])], stroke: c, w: max(0.3, w * f), round: true))
                    i += 2
                }
            }
        case .callout:
            let r = rect ?? [0, 0, 120, 40], sz = size ?? 12, pad = 4.0
            draws.append(Draw(segs: Self.rectSegs(r), stroke: c, fill: fill ?? "#ffffff", w: max(0.5, w)))
            if p.count >= 2 {
                let (ax, ay) = (p[0], p[1])
                let ex = max(r[0], min(r[2], ax)), ey = max(r[1], min(r[3], ay))
                let from: (Double, Double) = ax >= r[0] && ax <= r[2] ? (ex, ay > r[3] ? r[3] : r[1]) : (ax < r[0] ? r[0] : r[2], ey)
                draws.append(Draw(segs: [.move(from.0, from.1), .line(ax, ay)], stroke: c, w: max(0.5, w), round: true))
                draws.append(Draw(segs: Self.head(from.0, from.1, ax, ay, max(0.5, w)), fill: c))
            }
            var y = r[3] - pad - sz * 0.9
            for line in Self.wrap(text, sz, r[2] - r[0] - pad * 2) {
                if y < r[1] { break }
                texts.append(Txt(x: r[0] + pad, y: y, size: sz, text: line, color: "#111111"))
                y -= sz * 1.2
            }
        case .stamp:
            let r = rect ?? [0, 0, 100, 28]
            if let img { pic = (r, img); break }
            let hasSub = !(sub ?? "").isEmpty, k = (r[3] - r[1]) / (hasSub ? 38 : 28), big = 16 * k
            draws.append(Draw(segs: Self.rectSegs([r[0] + k, r[1] + k, r[2] - k, r[3] - k], 5 * k), stroke: c, fill: c, w: 2 * k, fillAlpha: 0.07))
            let l = label ?? "", lw = Self.textWidth(l, big, true), cx = (r[0] + r[2]) / 2
            texts.append(Txt(x: cx - lw / 2, y: hasSub ? r[3] - 21 * k : r[1] + 8.5 * k, size: big, text: l, color: c, bold: true))
            if hasSub, let s = sub {
                let ss = 7.5 * k, sw = Self.textWidth(s, ss)
                texts.append(Txt(x: cx - sw / 2, y: r[1] + 7 * k, size: ss, text: s, color: c))
            }
        case .distance, .perimeter, .area:
            let closed = kind == .area
            draws.append(Draw(segs: Self.polySegs(p, closed), stroke: c, fill: closed ? c : nil, w: w, fillAlpha: closed ? 0.12 : nil, round: true))
            if kind == .distance && p.count >= 4 {
                let a = atan2(p[3] - p[1], p[2] - p[0]), t = 5.0
                for i in [0, 2] {
                    draws.append(Draw(segs: [.move(p[i] - sin(a) * t, p[i + 1] + cos(a) * t), .line(p[i] + sin(a) * t, p[i + 1] - cos(a) * t)], stroke: c, w: w))
                }
            }
            let words = measureWords, sz = 9.0, tw = Self.textWidth(words, sz, true)
            var lx = 0.0, ly = 0.0
            if kind == .area {
                let n = Double(max(1, p.count / 2))
                var i = 0
                while i + 1 < p.count { lx += p[i]; ly += p[i + 1]; i += 2 }
                lx /= n; ly /= n
            } else if kind == .distance {
                lx = ((p.first ?? 0) + (p.count > 2 ? p[2] : 0)) / 2
                ly = ((p.count > 1 ? p[1] : 0) + (p.count > 3 ? p[3] : 0)) / 2 + 6
            } else {
                lx = p.count >= 2 ? p[p.count - 2] : 0
                ly = (p.last ?? 0) + 6
            }
            draws.append(Draw(segs: Self.rectSegs([lx - tw / 2 - 3, ly - 3, lx + tw / 2 + 3, ly + sz + 1], 2), stroke: c, fill: "#ffffff", w: 0.6))
            texts.append(Txt(x: lx - tw / 2, y: ly, size: sz, text: words, color: c, bold: true))
        case .reply:
            break
        }
        if kind == .reply { return Look(draws: [], texts: [], pic: nil, bbox: [0, 0, 0, 0]) }
        let extra = pic?.rect ?? ((kind == .stamp || kind == .callout) ? rect : nil)
        let b = Self.boundsOf(draws, texts, extra)
        return Look(draws: draws, texts: texts, pic: pic, bbox: [b[0] - 1, b[1] - 1, b[2] + 1, b[3] + 1])
    }

    // MARK: moving, sizing, hitting

    /// moved by dx dy page points
    public func moved(_ dx: Double, _ dy: Double) -> PdfMark {
        func shift(_ a: [Double]?) -> [Double]? { a.map { v in v.enumerated().map { $0.offset % 2 == 1 ? $0.element + dy : $0.element + dx } } }
        var m = self
        m.rect = shift(rect); m.pts = shift(pts); m.quads = shift(quads)
        m.mod = Self.now()
        return m
    }
    /// what a mark sits in, for sizing: its rect, or round its points
    public var frame: [Double] {
        if let r = rect { return r }
        let p = pts ?? quads ?? []
        var x1 = Double.infinity, y1 = Double.infinity, x2 = -Double.infinity, y2 = -Double.infinity
        var i = 0
        while i + 1 < p.count { x1 = min(x1, p[i]); x2 = max(x2, p[i]); y1 = min(y1, p[i + 1]); y2 = max(y2, p[i + 1]); i += 2 }
        return x1.isFinite ? [x1, y1, x2, y2] : [0, 0, 0, 0]
    }
    /// sized from frame `a` to frame `b` (a corner dragged)
    public func resized(from a: [Double], to b: [Double]) -> PdfMark {
        var m = self
        m.mod = Self.now()
        let sx = (b[2] - b[0]) / max(1e-6, a[2] - a[0]), sy = (b[3] - b[1]) / max(1e-6, a[3] - a[1])
        if kind == .stamp && img == nil {
            // a word stamp keeps its shape: the height follows the width
            let h = (b[2] - b[0]) * ((a[3] - a[1]) / max(1e-6, a[2] - a[0]))
            m.rect = [b[0], b[3] - h, b[2], b[3]]
            return m
        }
        if kind == .callout { m.rect = b; return m }
        if rect != nil { m.rect = b }
        if let p = pts {
            var out: [Double] = []
            for (i, v) in p.enumerated() { out.append(i % 2 == 1 ? b[1] + (v - a[1]) * sy : b[0] + (v - a[0]) * sx) }
            m.pts = out
        }
        return m
    }
    static func segDist(_ px: Double, _ py: Double, _ ax: Double, _ ay: Double, _ bx: Double, _ by: Double) -> Double {
        let dx = bx - ax, dy = by - ay, l = dx * dx + dy * dy
        let t = l > 0 ? max(0, min(1, ((px - ax) * dx + (py - ay) * dy) / l)) : 0
        return hypot(px - (ax + t * dx), py - (ay + t * dy))
    }
    /// does the eraser at x y (radius r, page points) touch this drawing's line
    public func touches(_ x: Double, _ y: Double, _ r: Double) -> Bool {
        let p = pts ?? []
        if p.count == 2 { return hypot(x - p[0], y - p[1]) <= r + width / 2 }
        var i = 2
        while i + 1 < p.count {
            if Self.segDist(x, y, p[i - 2], p[i - 1], p[i], p[i + 1]) <= r + width / 2 { return true }
            i += 2
        }
        return false
    }
    /// is the point on this mark (a press picks it): on a line kind's line, inside a box kind's frame, on a text mark's words
    public func hit(_ x: Double, _ y: Double, slop: Double) -> Bool {
        switch kind {
        case .line, .arrow, .polyline, .ink, .distance, .perimeter: return touches(x, y, slop)
        case .polygon, .area:
            return Self.inside(x, y, pts ?? []) || touches(x, y, slop) || (pts.map { p in Self.segDist(x, y, p[0], p[1], p[p.count - 2], p[p.count - 1]) <= slop } ?? false)
        case .underline, .strike, .squiggly, .replace:
            for q in Self.quadsOf(quads ?? []) {
                let xs = [q[0], q[2], q[4], q[6]], ys = [q[1], q[3], q[5], q[7]]
                if x >= (xs.min() ?? 0) - slop && x <= (xs.max() ?? 0) + slop && y >= (ys.min() ?? 0) - slop && y <= (ys.max() ?? 0) + slop { return true }
            }
            return false
        default:
            let b = look.bbox
            return x >= b[0] - slop && x <= b[2] + slop && y >= b[1] - slop && y <= b[3] + slop
        }
    }
    public static func inside(_ x: Double, _ y: Double, _ poly: [Double]) -> Bool {
        guard poly.count >= 6 else { return false }
        var hit = false
        var i = 0, j = poly.count - 2
        while i + 1 < poly.count {
            let xi = poly[i], yi = poly[i + 1], xj = poly[j], yj = poly[j + 1]
            let den = (yj - yi) == 0 ? 1e-9 : (yj - yi)
            if (yi > y) != (yj > y) && x < ((xj - xi) * (y - yi)) / den + xi { hit.toggle() }
            j = i; i += 2
        }
        return hit
    }
    /// a pen line made calmer: points closer than `min` dropped, then a light smoothing that keeps its ends
    public static func smooth(_ p: [Double], _ press: [Double], min gap: Double = 0.6) -> (pts: [Double], press: [Double]) {
        var P: [Double] = [], Q: [Double] = []
        var i = 0
        while i + 1 < p.count {
            let n = P.count
            if n > 0 && hypot(p[i] - P[n - 2], p[i + 1] - P[n - 1]) < gap && i + 2 < p.count { i += 2; continue }
            P.append(p[i]); P.append(p[i + 1]); Q.append(i / 2 < press.count ? press[i / 2] : 0.5)
            i += 2
        }
        if P.count < 6 { return (P, Q) }
        var S = P
        var k = 2
        while k + 3 < P.count {
            S[k] = (P[k - 2] + 2 * P[k] + P[k + 2]) / 4
            S[k + 1] = (P[k - 1] + 2 * P[k + 1] + P[k + 3]) / 4
            k += 2
        }
        return (S, Q)
    }

    // MARK: a colour

    /// "#rrggbb" (or "#rgb") as 0...1 parts
    public static func rgb(_ hex: String) -> (Double, Double, Double) {
        var h = hex.trimmingCharacters(in: .whitespaces)
        if h.hasPrefix("#") { h.removeFirst() }
        if h.count == 3 { h = h.map { "\($0)\($0)" }.joined() }
        let n = Int(h.prefix(6), radix: 16) ?? 0
        return (Double((n >> 16) & 255) / 255, Double((n >> 8) & 255) / 255, Double(n & 255) / 255)
    }
}

/// Picked pages for Print or save, Extract and the like: "1-3, 6" (from 1, as he types them) as page indexes from 0, in order,
/// each once; odd or even only; all pages when the words are empty. Words that name no page give nothing.
public enum PdfPageRange {
    public enum Only: String, CaseIterable, Sendable { case all, odd, even }
    public static func pages(_ words: String, count: Int, only: Only = .all) -> [Int] {
        var out: [Int] = []
        var seen = Set<Int>()
        let w = words.trimmingCharacters(in: .whitespaces)
        func add(_ i: Int) { if i >= 0 && i < count && !seen.contains(i) { seen.insert(i); out.append(i) } }
        if w.isEmpty {
            for i in 0..<max(0, count) { add(i) }
        } else {
            for part in w.split(whereSeparator: { $0 == "," || $0 == ";" }) {
                let t = part.trimmingCharacters(in: .whitespaces)
                if t.isEmpty { continue }
                let ends = t.split(whereSeparator: { $0 == "-" || $0 == "–" }).map { $0.trimmingCharacters(in: .whitespaces) }
                if t.hasSuffix("-"), let a = Int(t.dropLast().trimmingCharacters(in: .whitespaces)), a >= 1 {
                    if a <= count { for i in a...count { add(i - 1) } }
                } else if ends.count == 2, let a = Int(ends[0]), let b = Int(ends[1]) {
                    if a <= b { for i in a...b { add(i - 1) } } else { for i in stride(from: a, through: b, by: -1) { add(i - 1) } }
                } else if ends.count == 1, let a = Int(ends[0]) {
                    add(a - 1)
                }
            }
        }
        switch only {
        case .all: return out
        case .odd: return out.filter { $0 % 2 == 0 }
        case .even: return out.filter { $0 % 2 == 1 }
        }
    }
    /// indexes from 0 as he would type them: [0, 1, 2, 5] -> "1-3, 6"
    public static func words(_ pages: [Int]) -> String {
        let s = Array(Set(pages)).sorted()
        var parts: [String] = []
        var i = 0
        while i < s.count {
            var j = i
            while j + 1 < s.count && s[j + 1] == s[j] + 1 { j += 1 }
            parts.append(j > i ? "\(s[i] + 1)-\(s[j] + 1)" : "\(s[i] + 1)")
            i = j + 1
        }
        return parts.joined(separator: ", ")
    }
}

/// A free file name in a folder: "Lab report.pdf" -> "Lab report (2).pdf" when taken (case doesn't matter), as the laptop names copies.
public enum PdfNames {
    public static func free(_ want: String, taken: Set<String>) -> String {
        let lower = Set(taken.map { $0.lowercased() })
        if !lower.contains(want.lowercased()) { return want }
        let ext = (want as NSString).pathExtension, stem = (want as NSString).deletingPathExtension
        var n = 2
        while true {
            let name = ext.isEmpty ? "\(stem) (\(n))" : "\(stem) (\(n)).\(ext)"
            if !lower.contains(name.lowercased()) { return name }
            n += 1
        }
    }
    /// a name a file can have on every device (Windows too): no \ / : * ? " < > |, no dot or space at the end
    public static func clean(_ s: String) -> String {
        var t = String(s.filter { !"\\/:*?\"<>|".contains($0) }).trimmingCharacters(in: .whitespaces)
        while t.hasSuffix(".") || t.hasSuffix(" ") { t.removeLast() }
        return t.isEmpty ? "PDF" : t
    }
}
