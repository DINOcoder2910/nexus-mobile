import Foundation

/// A PDF with layers written without losing them. PDFKit writes a file by drawing every page anew: the list of layers goes, nothing says
/// any more which part of a page is on which layer, and what was on a hidden layer is gone for good (looked at on a Mac and in the iOS
/// simulator, Dec 24). So such a PDF is put together here: its pages, with everything they are drawn from, as they stand in the PDF they
/// came from, and only what PDFKit is good for (the marks, the form and its answers, new pages) out of the file PDFKit made.
public enum PdfWhole {
    /// one page of the PDF to write: the page (from 0) of one of the PDFs given, or nil for one PDFKit has to draw
    public struct Page: Equatable, Sendable {
        public var from: (file: Int, page: Int)?
        /// how far it is turned
        public var turn: Int
        public init(from: (file: Int, page: Int)?, turn: Int) { self.from = from; self.turn = turn }
        public static func == (a: Page, b: Page) -> Bool { a.from?.file == b.from?.file && a.from?.page == b.from?.page && a.turn == b.turn }
    }

    /// `saved` is what PDFKit wrote of the PDF, page for page as in `pages`; `files` are the PDFs its pages came from.
    /// `own`: which of them this PDF is, so its bookmarks' places, page numbers and attached files stay too. `clean`: without the
    /// details other apps leave in the pages (Remove hidden information). nil when it can't be done without losing something.
    public static func write(_ saved: [UInt8], pages: [Page], files: [[UInt8]], own: Int? = nil, clean: Bool = false) -> [UInt8]? {
        guard let s = PdfRawFile(whole: saved) else { return nil }
        var all: [PdfRawFile] = []
        for b in files {
            guard let f = PdfRawFile(whole: b) else { return nil }
            all.append(f)
        }
        var w = PdfWholeWriter(all + [s], clean: clean)
        return w.write(pages, own: own)
    }
}

private struct PdfWholeWriter {
    private struct Key: Hashable { var file: Int, num: Int }
    private let files: [PdfRawFile]
    private let clean: Bool
    /// PDFKit's own file, the last one
    private let made: Int
    private var tree: [[(num: Int, gen: Int, dict: PdfDict)]] = []
    /// the new number of everything taken over, and what is still to be written
    private var new: [Key: Int] = [:]
    private var todo: [Key] = []
    /// where a page of one of the files is now; 0 for one that isn't in this PDF
    private var pageAt: [Key: Int] = [:]
    /// the layer of an annotation of the PDF's own
    private var layerOf: [Key: PdfObj] = [:]
    private var next = 3
    private var out = Array("%PDF-1.7\n%".utf8) + [0xE2, 0xE3, 0xCF, 0xD3, 0x0A]
    private var at: [Int: Int] = [:]

    init(_ files: [PdfRawFile], clean: Bool) {
        self.files = files
        self.clean = clean
        made = files.count - 1
    }

    mutating func write(_ pages: [PdfWhole.Page], own: Int?) -> [UInt8]? {
        tree = files.map { PdfAnnots.pages($0) }
        guard !pages.isEmpty, tree[made].count == pages.count, own.map({ $0 < made }) ?? true,
              pages.allSatisfy({ p in p.from.map { $0.file < made && tree[$0.file].indices.contains($0.page) } ?? true }) else { return nil }
        for (f, list) in tree.enumerated() { for p in list { pageAt[Key(file: f, num: p.num)] = 0 } }
        let nums = pages.indices.map { _ in take() }
        for (k, p) in pages.enumerated() {
            pageAt[Key(file: made, num: tree[made][k].num)] = nums[k]
            guard let from = p.from else { continue }
            let key = Key(file: from.file, num: tree[from.file][from.page].num)
            if pageAt[key] == 0 { pageAt[key] = nums[k] }
        }
        for (k, p) in pages.enumerated() { put(nums[k], .dict(page(k, p))) }
        put(2, .dict(PdfDict([("Type", .name("Pages")), ("Kids", .array(nums.map { .ref($0, 0) })), ("Count", .num(Double(nums.count)))])))
        guard let root = catalog(pages, own: own) else { return nil }
        put(1, .dict(root))
        let info = files[made].trailer["Info"].map { copy($0, made) }
        var k = 0
        while k < todo.count {
            guard put(todo[k]) else { return nil }
            k += 1
        }
        return finished(info)
    }

    // MARK: pages and the catalog

    /// a value a page may have from the pages' tree above it
    private func inherited(_ f: PdfRawFile, _ d: PdfDict, _ key: String) -> PdfObj? {
        var now: PdfDict? = d
        for _ in 0..<40 {
            guard let c = now else { return nil }
            if let v = c[key], v != .null { return v }
            now = f.resolve(c["Parent"])?.dict
        }
        return nil
    }

    private mutating func page(_ k: Int, _ p: PdfWhole.Page) -> PdfDict {
        let file = p.from?.file ?? made, f = files[file], old = p.from.map { tree[$0.file][$0.page].dict } ?? tree[made][k].dict
        var d = PdfDict([("Type", .name("Page")), ("Parent", .ref(2, 0))])
        for key in ["MediaBox", "CropBox", "Resources"] { if let v = inherited(f, old, key) { d[key] = copy(v, file) } }
        let skip: Set<String> = ["Type", "Parent", "MediaBox", "CropBox", "Resources", "Rotate", "Annots", "B"]
        for e in old.entries where !skip.contains(e.key) && !(clean && ["Thumb", "AA", "AF", "Metadata", "PieceInfo", "LastModified"].contains(e.key)) { d[e.key] = copy(e.value, file) }
        let turn = ((p.turn % 360) + 360) % 360
        if turn != 0 { d["Rotate"] = .num(Double(turn)) }
        let s = files[made], notes = s.resolve(tree[made][k].dict["Annots"])?.array ?? []
        if p.from != nil { layers(notes, of: old, file) }
        if !notes.isEmpty { d["Annots"] = .array(notes.map { copy($0, made) }) }
        return d
    }

    /// PDFKit gives an annotation of the PDF's own a copy of its layer, which isn't the one in the list: found again by its kind and place
    private mutating func layers(_ notes: [PdfObj], of page: PdfDict, _ file: Int) {
        let f = files[file], s = files[made]
        for a in f.resolve(page["Annots"])?.array ?? [] {
            guard let d = f.resolve(a)?.dict, let oc = d["OC"], let box = PdfAnnots.rect(f, d["Rect"]) else { continue }
            for n in notes {
                guard let r = n.ref, let m = s.object(r.0)?.dict, layerOf[Key(file: made, num: r.0)] == nil,
                      m["Subtype"] == d["Subtype"], let b = PdfAnnots.rect(s, m["Rect"]), zip(b, box).allSatisfy({ abs($0 - $1) <= 1 }) else { continue }
                layerOf[Key(file: made, num: r.0)] = copy(oc, file)
                break
            }
        }
    }

    private mutating func catalog(_ pages: [PdfWhole.Page], own: Int?) -> PdfDict? {
        guard let theirs = files[made].resolve(files[made].trailer["Root"])?.dict else { return nil }
        var d = PdfDict([("Type", .name("Catalog")), ("Pages", .ref(2, 0))])
        if let own {
            guard let mine = files[own].resolve(files[own].trailer["Root"])?.dict else { return nil }
            // (what is said of the pages for a screen reader has the words of a page that was taken out in it)
            let whole = tree[own].allSatisfy { pageAt[Key(file: own, num: $0.num)] != 0 }
            let skip = Set(["Type", "Pages", "AcroForm", "OCProperties", "Perms", "Threads"] + (whole ? [] : ["StructTreeRoot", "MarkInfo"]))
            for e in mine.entries where !skip.contains(e.key) { d[e.key] = copy(e.value, own) }
        } else {
            for e in theirs.entries where !["Type", "Pages", "AcroForm", "OCProperties"].contains(e.key) { d[e.key] = copy(e.value, made) }
        }
        if let form = theirs["AcroForm"] { d["AcroForm"] = copy(form, made) }
        var used = Set(pages.compactMap { $0.from?.file })
        if let own { used.insert(own) }
        let lists = used.sorted().compactMap { f -> (Int, PdfDict)? in
            guard let root = files[f].resolve(files[f].trailer["Root"])?.dict, let o = files[f].resolve(root["OCProperties"])?.dict else { return nil }
            return (f, o)
        }
        if lists.count == 1 { d["OCProperties"] = copy(.dict(lists[0].1), lists[0].0) } else if !lists.isEmpty { d["OCProperties"] = joined(lists) }
        return d
    }

    /// the layers of several PDFs as one list, each hidden or shown as its own PDF had it
    private mutating func joined(_ lists: [(Int, PdfDict)]) -> PdfObj {
        var groups: [PdfObj] = [], off: [PdfObj] = [], locked: [PdfObj] = [], radio: [PdfObj] = [], order: [PdfObj] = []
        for (file, o) in lists {
            let f = files[file], D = f.resolve(o["D"])?.dict ?? PdfDict()
            func list(_ d: PdfDict, _ k: String) -> [PdfObj] { f.resolve(d[k])?.array ?? [] }
            let every = list(o, "OCGs"), on = list(D, "ON"), hid = list(D, "OFF"), none = f.resolve(D["BaseState"])?.name == "OFF"
            groups += every.map { copy($0, file) }
            off += every.filter { hid.contains($0) || (none && !on.contains($0)) }.map { copy($0, file) }
            locked += list(D, "Locked").map { copy($0, file) }
            radio += list(D, "RBGroups").map { copy($0, file) }
            order += list(D, "Order").map { copy($0, file) }
        }
        let D = PdfDict([("BaseState", .name("ON")), ("OFF", .array(off)), ("Locked", .array(locked)), ("RBGroups", .array(radio)), ("Order", .array(order))])
        return .dict(PdfDict([("OCGs", .array(groups)), ("D", .dict(D))]))
    }

    // MARK: taking objects over

    private mutating func take() -> Int {
        next += 1
        return next - 1
    }

    private mutating func copy(_ o: PdfObj, _ file: Int) -> PdfObj {
        switch o {
        case .ref(let n, _):
            let key = Key(file: file, num: n)
            if let p = pageAt[key] { return p == 0 ? .null : .ref(p, 0) }
            if let k = new[key] { return .ref(k, 0) }
            guard let v = files[file].object(n) else { return .null }
            if v.dict?["Type"]?.name == "Pages" { return .ref(2, 0) }
            let k = take()
            new[key] = k
            todo.append(key)
            return .ref(k, 0)
        case .array(let a): return .array(a.map { copy($0, file) })
        case .dict(let d): return .dict(copy(d, file))
        default: return o
        }
    }
    private mutating func copy(_ d: PdfDict, _ file: Int) -> PdfDict {
        var e = PdfDict()
        for x in d.entries where !(clean && ["Metadata", "PieceInfo", "LastModified"].contains(x.key)) {
            e.entries.append(PdfDict.Entry(key: x.key, value: copy(x.value, file)))
        }
        return e
    }

    /// one object taken over, its stream's bytes as they stand
    private mutating func put(_ key: Key) -> Bool {
        let f = files[key.file]
        guard let n = new[key], let o = f.object(key.num) else { return false }
        guard case .dict(let d) = o else { put(n, copy(o, key.file)); return true }
        guard f.packed[key.num] == nil, let body = f.body(key.num) else {
            var bare = d
            let oc = layerOf[key]
            if oc != nil { bare["OC"] = nil }
            var e = copy(bare, key.file)
            if let oc { e["OC"] = oc }
            put(n, .dict(e))
            return true
        }
        var e = d
        e["Length"] = .num(Double(body.count))
        put(n, .dict(copy(e, key.file)), stream: f.bytes[body])
        return true
    }
    private mutating func put(_ n: Int, _ o: PdfObj, stream: ArraySlice<UInt8>? = nil) {
        at[n] = out.count
        out += Array("\(n) 0 obj\n\(o.write())\n".utf8)
        if let stream {
            out += Array("stream\n".utf8)
            out += stream
            out += Array("\nendstream\n".utf8)
        }
        out += Array("endobj\n".utf8)
    }

    private mutating func finished(_ info: PdfObj?) -> [UInt8] {
        let xref = out.count
        var s = "xref\n0 \(next)\n0000000000 65535 f\r\n"
        for n in 1..<next { s += String(format: "%010d 00000 n\r\n", at[n] ?? 0) }
        var t = PdfDict([("Size", .num(Double(next))), ("Root", .ref(1, 0))])
        if let info { t["Info"] = info }
        if let id = files[made].resolve(files[made].trailer["ID"]) { t["ID"] = id }
        s += "trailer\n\(t.write())\nstartxref\n\(xref)\n%%EOF\n"
        out += Array(s.utf8)
        return out
    }
}

extension PdfRawFile {
    /// All of a PDF's objects: those packed into object streams too, and none that only look like one inside another's stream (a PDF
    /// attached to a PDF). nil for one with a password, or packed in a way that isn't known here.
    public init?(whole bytes: [UInt8]) {
        self.init(bytes)
        guard trailer["Encrypt"] == nil else { return nil }
        var real: [Int: (gen: Int, at: Int)] = [:], end = 0
        for h in Self.heads(bytes) where h.at > end {
            real[h.num] = (h.gen, h.at)
            if let b = body(at: h.at) { end = b.upperBound }
        }
        offsets = real
        // unpacked in the order they stand, so the last of a number wins here too
        for (num, o) in real.sorted(by: { $0.value.at < $1.value.at }) {
            var p = PdfParser(bytes, at: o.at)
            guard let d = p.value()?.dict, d["Type"]?.name == "ObjStm" else { continue }
            guard let b = body(num), let n = resolve(d["N"])?.number, let first = resolve(d["First"])?.number,
                  let data = Self.plain(Array(bytes[b]), d["Filter"], d["DecodeParms"]) else { return nil }
            packs.append(data)
            var q = PdfParser(data)
            for _ in 0..<max(0, Int(n)) {
                guard let id = q.value()?.number, let off = q.value()?.number else { return nil }
                let at = Int(first) + Int(off)
                guard at <= data.count else { return nil }
                if let plain = real[Int(id)], plain.at > o.at { continue }
                packed[Int(id)] = (packs.count - 1, at)
            }
        }
        // (a PDF made for reading over the web has its first page's trailer at the front, and the last one may not name the catalog)
        if resolve(trailer["Root"])?.dict == nil {
            guard let root = Set(offsets.keys).union(packed.keys).sorted().last(where: { object($0)?.dict?["Type"]?.name == "Catalog" }) else { return nil }
            trailer["Root"] = .ref(root, 0)
        }
    }

    /// where an object's stream stands in the file; nil when it has none
    func body(_ num: Int) -> Range<Int>? { offsets[num].flatMap { body(at: $0.at) } }

    private func body(at: Int) -> Range<Int>? {
        var p = PdfParser(bytes, at: at)
        p.skip()
        guard p.i + 1 < bytes.count, bytes[p.i] == 0x3C, bytes[p.i + 1] == 0x3C, let d = p.value()?.dict else { return nil }
        p.skip()
        guard says("stream", p.i) else { return nil }
        var start = p.i + 6
        if start < bytes.count, bytes[start] == 0x0D { start += 1 }
        if start < bytes.count, bytes[start] == 0x0A { start += 1 }
        if let n = resolve(d["Length"])?.number, n >= 0, start + Int(n) <= bytes.count {
            var e = start + Int(n)
            while e < bytes.count, PdfParser.isWhite(bytes[e]) { e += 1 }
            if says("endstream", e) { return start..<start + Int(n) }
        }
        var e = start
        while e < bytes.count, !(bytes[e] == 0x65 && says("endstream", e)) { e += 1 }
        guard e < bytes.count else { return nil }
        if e > start, bytes[e - 1] == 0x0A { e -= 1 }
        if e > start, bytes[e - 1] == 0x0D { e -= 1 }
        return start..<e
    }
    private func says(_ word: String, _ at: Int) -> Bool { at < bytes.count && bytes[at...].starts(with: word.utf8) }

    /// a stream's bytes unpacked; nil when it is packed in another way than Flate
    private static func plain(_ b: [UInt8], _ filter: PdfObj?, _ parms: PdfObj?) -> [UInt8]? {
        let names = filter?.name.map { [$0] } ?? filter?.array?.compactMap(\.name) ?? []
        if names.isEmpty { return b }
        let how = parms?.dict ?? parms?.array?.first?.dict
        guard names == ["FlateDecode"] || names == ["Fl"], (how?["Predictor"]?.number ?? 1) <= 1 else { return nil }
        return PdfInflate.bytes(b)
    }
}

/// Flate (zlib) unpacked, for the object streams above: Foundation has it on the iPad only, and this is tested on Linux too.
enum PdfInflate {
    private struct Tree {
        var counts = [Int](repeating: 0, count: 16), symbols: [Int] = []
        init(_ lengths: ArraySlice<Int>) {
            for l in lengths { counts[l] += 1 }
            counts[0] = 0
            var at = [Int](repeating: 0, count: 17)
            for l in 1..<16 { at[l + 1] = at[l] + counts[l] }
            symbols = [Int](repeating: 0, count: at[16])
            for (s, l) in lengths.enumerated() where l > 0 { symbols[at[l]] = s; at[l] += 1 }
        }
    }
    private static let lengthBase = [3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 15, 17, 19, 23, 27, 31, 35, 43, 51, 59, 67, 83, 99, 115, 131, 163, 195, 227, 258]
    private static let lengthMore = [0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2, 3, 3, 3, 3, 4, 4, 4, 4, 5, 5, 5, 5, 0]
    private static let backBase = [1, 2, 3, 4, 5, 7, 9, 13, 17, 25, 33, 49, 65, 97, 129, 193, 257, 385, 513, 769, 1025, 1537, 2049, 3073, 4097, 6145, 8193, 12289, 16385, 24577]
    private static let backMore = [0, 0, 0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6, 7, 7, 8, 8, 9, 9, 10, 10, 11, 11, 12, 12, 13, 13]

    static func bytes(_ b: [UInt8]) -> [UInt8]? {
        guard b.count > 2, b[0] & 0x0F == 8, (Int(b[0]) << 8 | Int(b[1])) % 31 == 0, b[1] & 0x20 == 0 else { return nil }
        var i = 2, hold = 0, held = 0, out: [UInt8] = []
        out.reserveCapacity(b.count * 4)
        func bits(_ n: Int) -> Int? {
            while held < n {
                guard i < b.count else { return nil }
                hold |= Int(b[i]) << held
                held += 8
                i += 1
            }
            defer { hold >>= n; held -= n }
            return hold & ((1 << n) - 1)
        }
        func symbol(_ t: Tree) -> Int? {
            var code = 0, first = 0, index = 0
            for l in 1..<16 {
                guard let bit = bits(1) else { return nil }
                code |= bit
                let n = t.counts[l]
                if code - n < first { return t.symbols[index + code - first] }
                index += n
                first = (first + n) << 1
                code <<= 1
            }
            return nil
        }
        while true {
            guard let last = bits(1), let kind = bits(2) else { return nil }
            if kind == 0 {
                hold = 0
                held = 0
                guard i + 4 <= b.count else { return nil }
                let n = Int(b[i]) | Int(b[i + 1]) << 8
                i += 4
                guard i + n <= b.count else { return nil }
                out += b[i..<i + n]
                i += n
            } else {
                var letters: Tree, backs: Tree
                if kind == 1 {
                    letters = Tree(((0..<288).map { $0 < 144 ? 8 : $0 < 256 ? 9 : $0 < 280 ? 7 : 8 })[...])
                    backs = Tree([Int](repeating: 5, count: 30)[...])
                } else if kind == 2 {
                    guard let a = bits(5), let c = bits(5), let e = bits(4) else { return nil }
                    var lengths = [Int](repeating: 0, count: 19)
                    for k in [16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15].prefix(e + 4) {
                        guard let l = bits(3) else { return nil }
                        lengths[k] = l
                    }
                    let small = Tree(lengths[...])
                    var all: [Int] = []
                    while all.count < a + 257 + c + 1 {
                        guard let s = symbol(small) else { return nil }
                        if s < 16 { all.append(s); continue }
                        guard let more = bits(s == 16 ? 2 : s == 17 ? 3 : 7), s != 16 || !all.isEmpty else { return nil }
                        all += [Int](repeating: s == 16 ? all[all.count - 1] : 0, count: more + (s == 18 ? 11 : 3))
                    }
                    guard all.count == a + 257 + c + 1 else { return nil }
                    letters = Tree(all[..<(a + 257)])
                    backs = Tree(all[(a + 257)...])
                } else { return nil }
                while true {
                    guard let s = symbol(letters) else { return nil }
                    if s < 256 { out.append(UInt8(s)); continue }
                    if s == 256 { break }
                    guard s < 286, let more = bits(lengthMore[s - 257]), let d = symbol(backs), d < 30, let far = bits(backMore[d]) else { return nil }
                    let n = lengthBase[s - 257] + more, back = backBase[d] + far
                    guard back <= out.count else { return nil }
                    for _ in 0..<n { out.append(out[out.count - back]) }
                }
            }
            if last == 1 { return out }
        }
    }
}
