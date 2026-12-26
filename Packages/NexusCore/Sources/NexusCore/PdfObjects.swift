import Foundation

/// A small reader and writer of PDF objects (dictionaries, arrays, strings, names, numbers, references), for the few things PDFKit
/// can't do itself: reading a form's scripts (the Number, Date and Sum JavaScript Acrobat keeps in a field's /AA), writing them back
/// with the form's calculation order (/CO) as an incremental update after PDFKit has saved the file, and reading FDF form data.
public indirect enum PdfObj: Equatable, Sendable {
    case null
    case bool(Bool)
    case num(Double)
    /// a string's bytes as written (literal or hex), not yet decoded
    case str([UInt8])
    case name(String)
    case array([PdfObj])
    case dict(PdfDict)
    case ref(Int, Int)

    public var dict: PdfDict? { if case .dict(let d) = self { return d }; return nil }
    public var array: [PdfObj]? { if case .array(let a) = self { return a }; return nil }
    public var name: String? { if case .name(let n) = self { return n }; return nil }
    public var number: Double? { if case .num(let n) = self { return n }; return nil }
    public var ref: (Int, Int)? { if case .ref(let a, let b) = self { return (a, b) }; return nil }
    /// a string decoded as PDF text (UTF-16 with its mark, else PDFDocEncoding read as Latin-1)
    public var text: String? { if case .str(let b) = self { return PdfObj.decodeText(b) }; return nil }

    public static func text(_ s: String) -> PdfObj { .str(encodeText(s)) }

    public static func decodeText(_ b: [UInt8]) -> String {
        if b.count >= 2, b[0] == 0xFE, b[1] == 0xFF {
            var units: [UInt16] = []
            var i = 2
            while i + 1 < b.count { units.append(UInt16(b[i]) << 8 | UInt16(b[i + 1])); i += 2 }
            return String(decoding: units, as: UTF16.self)
        }
        if b.count >= 3, b[0] == 0xEF, b[1] == 0xBB, b[2] == 0xBF { return String(decoding: b.dropFirst(3), as: UTF8.self) }
        return String(b.map { Character(Unicode.Scalar($0)) })
    }
    public static func encodeText(_ s: String) -> [UInt8] {
        if s.unicodeScalars.allSatisfy({ $0.value < 0x7F }) { return Array(s.utf8) }
        return [0xFE, 0xFF] + s.utf16.flatMap { [UInt8($0 >> 8), UInt8($0 & 0xFF)] }
    }

    /// A name's bytes as text: as UTF-8 when they are, else each byte over 0x7F as a character of its own that `nameBytes` turns back,
    /// so a name some old program wrote in its own alphabet still fits the page's drawing, which uses the same bytes.
    static func nameText(_ b: [UInt8]) -> String {
        let s = String(decoding: b, as: UTF8.self)
        if Array(s.utf8) == b { return s }
        var out = String.UnicodeScalarView()
        for c in b { out.append(Unicode.Scalar(c < 0x80 ? UInt32(c) : 0x10FF00 + UInt32(c)) ?? "?") }
        return String(out)
    }
    static func nameBytes(_ s: String) -> [UInt8] {
        s.unicodeScalars.flatMap { c -> [UInt8] in c.value >= 0x10FF80 ? [UInt8(c.value - 0x10FF00)] : Array(String(c).utf8) }
    }

    /// the object written out as PDF
    public func write() -> String {
        switch self {
        case .null: return "null"
        case .bool(let b): return b ? "true" : "false"
        case .num(let n):
            if n == n.rounded(), abs(n) < 1e15 { return String(Int64(n)) }
            var s = String(format: "%.10f", n)
            while s.hasSuffix("0") { s.removeLast() }
            if s.hasSuffix(".") { s.removeLast() }
            return s == "-0" ? "0" : s
        case .str(let b):
            if b.allSatisfy({ $0 >= 0x20 && $0 < 0x7F }) {
                var s = "("
                for c in b { if c == 0x28 || c == 0x29 || c == 0x5C { s += "\\" }; s += String(UnicodeScalar(c)) }
                return s + ")"
            }
            return "<" + b.map { String(format: "%02X", $0) }.joined() + ">"
        case .name(let n):
            var s = "/"
            for c in PdfObj.nameBytes(n) {
                if c < 0x21 || c > 0x7E || "#()<>[]{}/%".utf8.contains(c) { s += String(format: "#%02X", c) } else { s += String(UnicodeScalar(c)) }
            }
            return s
        case .array(let a): return "[" + a.map { $0.write() }.joined(separator: " ") + "]"
        case .dict(let d): return d.write()
        case .ref(let n, let g): return "\(n) \(g) R"
        }
    }
}

/// a dictionary that keeps its keys in the order they were read
public struct PdfDict: Equatable, Sendable {
    public struct Entry: Equatable, Sendable { public var key: String; public var value: PdfObj }
    public var entries: [Entry] = []
    public init(_ pairs: [(String, PdfObj)] = []) { entries = pairs.map { Entry(key: $0.0, value: $0.1) } }
    public subscript(_ k: String) -> PdfObj? {
        get { entries.first { $0.key == k }?.value }
        set {
            if let i = entries.firstIndex(where: { $0.key == k }) {
                if let v = newValue { entries[i].value = v } else { entries.remove(at: i) }
            } else if let v = newValue { entries.append(Entry(key: k, value: v)) }
        }
    }
    public var keys: [String] { entries.map(\.key) }
    public func write() -> String { "<<" + entries.map { PdfObj.name($0.key).write() + " " + $0.value.write() }.joined(separator: " ") + ">>" }
}

/// Reads PDF objects from bytes.
public struct PdfParser {
    let b: [UInt8]
    public var i: Int
    public init(_ bytes: [UInt8], at: Int = 0) { b = bytes; i = at }

    static func isWhite(_ c: UInt8) -> Bool { c == 0x20 || c == 0x0A || c == 0x0D || c == 0x09 || c == 0x0C || c == 0x00 }
    static func isDelim(_ c: UInt8) -> Bool { "()<>[]{}/%".utf8.contains(c) }

    public mutating func skip() {
        while i < b.count {
            if Self.isWhite(b[i]) { i += 1 } else if b[i] == 0x25 { while i < b.count, b[i] != 0x0A, b[i] != 0x0D { i += 1 } } else { break }
        }
    }
    /// a bare word (a number, true, obj, R …)
    mutating func word() -> String {
        let s = i
        while i < b.count, !Self.isWhite(b[i]), !Self.isDelim(b[i]) { i += 1 }
        return String(decoding: b[s..<i], as: UTF8.self)
    }
    public mutating func value() -> PdfObj? {
        skip()
        guard i < b.count else { return nil }
        let c = b[i]
        if c == 0x3C, i + 1 < b.count, b[i + 1] == 0x3C {
            i += 2
            var d = PdfDict()
            while true {
                skip()
                if i + 1 < b.count, b[i] == 0x3E, b[i + 1] == 0x3E { i += 2; return .dict(d) }
                guard i < b.count, let k = value() else { return .dict(d) }
                guard case .name(let key) = k else { continue }
                let v = value() ?? .null
                d[key] = v
            }
        }
        if c == 0x3C {
            i += 1
            var hex: [UInt8] = []
            while i < b.count, b[i] != 0x3E { if !Self.isWhite(b[i]) { hex.append(b[i]) }; i += 1 }
            i += 1
            if hex.count % 2 == 1 { hex.append(0x30) }
            var out: [UInt8] = []
            var k = 0
            while k + 1 < hex.count { out.append(UInt8(String(decoding: hex[k...k + 1], as: UTF8.self), radix: 16) ?? 0); k += 2 }
            return .str(out)
        }
        if c == 0x28 { return .str(literal()) }
        if c == 0x5B {
            i += 1
            var a: [PdfObj] = []
            while true {
                skip()
                if i >= b.count { return .array(a) }
                if b[i] == 0x5D { i += 1; return .array(a) }
                guard let v = value() else { return .array(a) }
                a.append(v)
            }
        }
        if c == 0x2F {
            i += 1
            let s = i
            while i < b.count, !Self.isWhite(b[i]), !Self.isDelim(b[i]) { i += 1 }
            var raw = Array(b[s..<i]), out: [UInt8] = []
            var k = 0
            while k < raw.count {
                if raw[k] == 0x23, k + 2 < raw.count, let v = UInt8(String(decoding: raw[k + 1...k + 2], as: UTF8.self), radix: 16) { out.append(v); k += 3 } else { out.append(raw[k]); k += 1 }
            }
            raw = out
            return .name(PdfObj.nameText(raw))
        }
        if c == 0x3E || c == 0x5D || c == 0x29 || c == 0x7B || c == 0x7D { i += 1; return value() }
        let w = word()
        if w.isEmpty { i += 1; return value() }
        if w == "true" || w == "false" { return .bool(w == "true") }
        if w == "null" { return .null }
        guard let n = Double(w) else { return .name(w) }
        // "12 0 R" is a reference
        if let num = Int(w) {
            let save = i
            skip()
            let g = word()
            if let gen = Int(g) {
                skip()
                if i < b.count, b[i] == 0x52, i + 1 >= b.count || Self.isWhite(b[i + 1]) || Self.isDelim(b[i + 1]) { i += 1; return .ref(num, gen) }
            }
            i = save
        }
        return .num(n)
    }
    mutating func literal() -> [UInt8] {
        i += 1
        var depth = 1
        var s: [UInt8] = []
        while i < b.count, depth > 0 {
            let c = b[i]; i += 1
            if c == 0x5C, i < b.count {
                let n = b[i]; i += 1
                switch n {
                case 0x6E: s.append(0x0A)
                case 0x72: s.append(0x0D)
                case 0x74: s.append(0x09)
                case 0x62: s.append(0x08)
                case 0x66: s.append(0x0C)
                case 0x30...0x37:
                    var o = Int(n - 0x30)
                    var k = 1
                    while k < 3, i < b.count, (0x30...0x37).contains(b[i]) { o = o * 8 + Int(b[i] - 0x30); i += 1; k += 1 }
                    s.append(UInt8(o & 0xFF))
                case 0x0D: if i < b.count, b[i] == 0x0A { i += 1 }
                case 0x0A: break
                default: s.append(n)
                }
            } else if c == 0x28 { depth += 1; s.append(c) } else if c == 0x29 { depth -= 1; if depth > 0 { s.append(c) } } else { s.append(c) }
        }
        return s
    }
}

/// A PDF's objects found by looking for "n g obj" (the last one of a number wins, as an incremental update's does); objects packed
/// into object streams are not seen, which is fine for the files PDFKit writes (`init(whole:)` in PdfWhole.swift sees them too).
public struct PdfRawFile {
    public let bytes: [UInt8]
    public internal(set) var offsets: [Int: (gen: Int, at: Int)] = [:]
    public internal(set) var trailer = PdfDict()
    public private(set) var lastXref = 0
    public private(set) var xrefIsStream = false
    /// the objects packed into object streams, when it was read with `init(whole:)`: which unpacked stream, and where in it
    var packed: [Int: (pack: Int, at: Int)] = [:]
    var packs: [[UInt8]] = []

    public init?(_ bytes: [UInt8]) {
        self.bytes = bytes
        guard bytes.count > 8, bytes.starts(with: Array("%PDF".utf8)) else { return nil }
        let n = bytes.count
        for h in Self.heads(bytes) { offsets[h.num] = (h.gen, h.at) }
        // the last cross-reference section and its trailer
        if let sx = Self.lastIndex(of: Array("startxref".utf8), in: bytes) {
            var p = PdfParser(bytes, at: sx + 9)
            if case .num(let at)? = p.value() { lastXref = Int(at) }
        }
        if lastXref > 0, lastXref < n {
            var p = PdfParser(bytes, at: lastXref)
            p.skip()
            if bytes[p.i...].starts(with: Array("xref".utf8)) {
                if let t = Self.lastIndex(of: Array("trailer".utf8), in: bytes) {
                    var q = PdfParser(bytes, at: t + 7)
                    trailer = q.value()?.dict ?? PdfDict()
                }
            } else {
                // an xref stream: "n g obj <<…>> stream"
                _ = p.value(); _ = p.value(); p.skip()
                _ = p.word()
                if let d = p.value()?.dict { trailer = d; xrefIsStream = true }
            }
        }
        if trailer["Root"] == nil, let t = Self.lastIndex(of: Array("trailer".utf8), in: bytes) {
            var q = PdfParser(bytes, at: t + 7)
            trailer = q.value()?.dict ?? PdfDict()
        }
    }

    /// every "n g obj" that starts a line, in the order they stand, and where each one's value starts
    static func heads(_ bytes: [UInt8]) -> [(num: Int, gen: Int, at: Int)] {
        var out: [(num: Int, gen: Int, at: Int)] = []
        var k = 0
        let n = bytes.count
        while k < n - 4 {
            if bytes[k] == 0x6F, bytes[k + 1] == 0x62, bytes[k + 2] == 0x6A, k > 4 {
                // walk back over "g " and "n "
                var j = k - 1
                while j > 0, bytes[j] == 0x20 { j -= 1 }
                let gEnd = j + 1
                while j > 0, (0x30...0x39).contains(bytes[j]) { j -= 1 }
                let gStart = j + 1
                if gStart < gEnd, bytes[j] == 0x20 {
                    while j > 0, bytes[j] == 0x20 { j -= 1 }
                    let nEnd = j + 1
                    while j >= 0, (0x30...0x39).contains(bytes[j]) { if j == 0 { j = -1; break }; j -= 1 }
                    let nStart = j + 1
                    if nStart < nEnd, j < 0 || PdfParser.isWhite(bytes[j]) || bytes[j] == 0x3E,
                       let num = Int(String(decoding: bytes[nStart..<nEnd], as: UTF8.self)), let gen = Int(String(decoding: bytes[gStart..<gEnd], as: UTF8.self)) {
                        out.append((num, gen, k + 3))
                    }
                }
                k += 3
            } else { k += 1 }
        }
        return out
    }

    static func lastIndex(of needle: [UInt8], in hay: [UInt8]) -> Int? {
        guard hay.count >= needle.count else { return nil }
        var k = hay.count - needle.count
        while k >= 0 {
            if hay[k] == needle[0], Array(hay[k..<k + needle.count]) == needle { return k }
            k -= 1
        }
        return nil
    }

    public func object(_ num: Int) -> PdfObj? {
        if let k = packed[num] {
            var p = PdfParser(packs[k.pack], at: k.at)
            return p.value()
        }
        guard let o = offsets[num] else { return nil }
        var p = PdfParser(bytes, at: o.at)
        return p.value()
    }
    /// a value, through its reference when it is one
    public func resolve(_ o: PdfObj?) -> PdfObj? {
        if case .ref(let n, _)? = o { return object(n) }
        return o
    }
    public var maxObject: Int { max(offsets.keys.max() ?? 0, Int(trailer["Size"]?.number ?? 0) - 1) }
}

/// Writing a form's scripts into a PDF PDFKit saved, as Acrobat keeps them, so its sums, number and date formats work in Acrobat too.
public enum PdfFormPatch {
    /// a field's Format (F), Keystroke (K) and Calculate (C) JavaScript
    public struct Script: Equatable, Sendable {
        public var F: String?
        public var K: String?
        public var C: String?
        public init(F: String? = nil, K: String? = nil, C: String? = nil) { self.F = F; self.K = K; self.C = C }
        public var isEmpty: Bool { F == nil && K == nil && C == nil }
    }

    /// one field of the file: its full name, its object and whether it is a radio button with no parent yet
    struct FieldObj { var name: String; var num: Int; var gen: Int; var dict: PdfDict }

    static func fields(_ f: PdfRawFile) -> [FieldObj] {
        var out: [FieldObj] = []
        for (num, o) in f.offsets.sorted(by: { $0.key < $1.key }) {
            guard let d = f.object(num)?.dict else { continue }
            let widget = d["Subtype"]?.name == "Widget"
            guard widget || d["FT"] != nil || d["Kids"] != nil, d["T"] != nil || widget else { continue }
            out.append(FieldObj(name: fullName(f, d), num: num, gen: o.gen, dict: d))
        }
        return out
    }
    static func fullName(_ f: PdfRawFile, _ d: PdfDict) -> String {
        var parts: [String] = []
        var cur: PdfDict? = d
        var guardCount = 0
        while let c = cur, guardCount < 20 {
            if let t = c["T"]?.text { parts.insert(t, at: 0) }
            cur = f.resolve(c["Parent"])?.dict
            guardCount += 1
        }
        return parts.joined(separator: ".")
    }
    static func js(_ f: PdfRawFile, _ aa: PdfObj?, _ key: String) -> String? {
        guard let a = f.resolve(aa)?.dict, let act = f.resolve(a[key])?.dict else { return nil }
        return f.resolve(act["JS"])?.text
    }

    /// the scripts already in a PDF, by field name, and the order its sums are worked out in
    public static func read(_ data: [UInt8]) -> (scripts: [String: Script], order: [String]) {
        guard let f = PdfRawFile(data) else { return ([:], []) }
        var scripts: [String: Script] = [:]
        var byNum: [Int: String] = [:]
        for x in fields(f) where x.dict["T"] != nil {
            byNum[x.num] = x.name
            let s = Script(F: js(f, x.dict["AA"], "F"), K: js(f, x.dict["AA"], "K"), C: js(f, x.dict["AA"], "C"))
            if !s.isEmpty { scripts[x.name] = s }
        }
        var order: [String] = []
        if let root = f.resolve(f.trailer["Root"])?.dict, let af = f.resolve(root["AcroForm"])?.dict, let co = f.resolve(af["CO"])?.array {
            order = co.compactMap { $0.ref.flatMap { byNum[$0.0] } }
        }
        return (scripts, order)
    }

    /**
     The PDF with each named field's scripts set (an empty script takes them off), its sums listed in `order` as the form's calculation
     order, radio buttons that share a name made one group, and every field listed in the form; nil when nothing needed changing.
     */
    public static func apply(_ data: [UInt8], scripts: [String: Script], order: [String]) -> [UInt8]? {
        guard let f = PdfRawFile(data), let rootRef = f.trailer["Root"]?.ref, var root = f.object(rootRef.0)?.dict else { return nil }
        var changed: [Int: (gen: Int, obj: PdfObj)] = [:]
        var next = f.maxObject + 1
        var all = fields(f)

        // radio buttons PDFKit wrote as fields of their own with one name: one parent field with them as its kids
        var radios: [String: [Int]] = [:]
        for (k, x) in all.enumerated() where x.dict["Subtype"]?.name == "Widget" && x.dict["Parent"] == nil && x.dict["FT"]?.name == "Btn" {
            let ff = Int(x.dict["Ff"]?.number ?? 0)
            if ff & (1 << 15) != 0 { radios[x.name, default: []].append(k) }
        }
        var parentOf: [String: Int] = [:]
        for (name, ks) in radios where ks.count > 1 {
            let num = next; next += 1
            parentOf[name] = num
            var p = PdfDict([("FT", .name("Btn")), ("T", .text(name)), ("Ff", all[ks[0]].dict["Ff"] ?? .num(Double(1 << 15 | 1 << 14)))])
            p["Kids"] = .array(ks.map { .ref(all[$0].num, all[$0].gen) })
            if let on = ks.compactMap({ all[$0].dict["AS"]?.name }).first(where: { $0 != "Off" }) { p["V"] = .name(on) }
            changed[num] = (0, .dict(p))
            for k in ks {
                var w = all[k].dict
                for key in ["T", "FT", "Ff", "V", "DV", "TU"] { w[key] = nil }
                w["Parent"] = .ref(num, 0)
                all[k].dict = w
                changed[all[k].num] = (all[k].gen, .dict(w))
            }
        }

        // the scripts, on the field that carries the name (the widget itself for a field with one)
        for (name, s) in scripts {
            guard let k = all.firstIndex(where: { $0.name == name && $0.dict["T"] != nil }) else { continue }
            var d = all[k].dict
            var aa = f.resolve(d["AA"])?.dict ?? PdfDict()
            for (key, v) in [("F", s.F), ("K", s.K), ("C", s.C)] {
                if let v { aa[key] = .dict(PdfDict([("S", .name("JavaScript")), ("JS", .text(v))])) } else { aa[key] = nil }
            }
            let had = d["AA"]
            d["AA"] = aa.entries.isEmpty ? nil : .dict(aa)
            if d["AA"] == had { continue }
            all[k].dict = d
            changed[all[k].num] = (all[k].gen, .dict(d))
        }

        // the form itself: every top field listed, the sums' order, a font for text fields that name none
        var formNum: Int?
        var form: PdfDict
        if let r = root["AcroForm"]?.ref, let d = f.object(r.0)?.dict { formNum = r.0; form = d } else { form = root["AcroForm"]?.dict ?? PdfDict() }
        let before = form
        var listed = (f.resolve(form["Fields"])?.array ?? []).compactMap { $0.ref?.0 }
        let tops = all.filter { $0.dict["Parent"] == nil }.map(\.num) + parentOf.values.sorted()
        let kids = Set(radios.values.filter { $0.count > 1 }.flatMap { $0 }.map { all[$0].num })
        listed = listed.filter { !kids.contains($0) }
        for t in tops where !listed.contains(t) && !kids.contains(t) { listed.append(t) }
        func gen(_ n: Int) -> Int { f.offsets[n]?.gen ?? 0 }
        form["Fields"] = .array(listed.map { .ref($0, gen($0)) })
        let co = order.compactMap { n in all.first(where: { $0.name == n && $0.dict["T"] != nil }).map { PdfObj.ref($0.num, $0.gen) } ?? parentOf[n].map { .ref($0, 0) } }
        form["CO"] = co.isEmpty ? nil : .array(co)
        if form["DA"] == nil { form["DA"] = .text("/Helv 0 Tf 0 g") }
        var dr = f.resolve(form["DR"])?.dict ?? PdfDict()
        var fonts = f.resolve(dr["Font"])?.dict ?? PdfDict()
        if fonts["Helv"] == nil {
            fonts["Helv"] = .dict(PdfDict([("Type", .name("Font")), ("Subtype", .name("Type1")), ("BaseFont", .name("Helvetica")), ("Encoding", .name("WinAnsiEncoding"))]))
            dr["Font"] = .dict(fonts)
            form["DR"] = .dict(dr)
        }
        if form != before || formNum == nil {
            if let n = formNum { changed[n] = (gen(n), .dict(form)) } else {
                let n = next; next += 1
                changed[n] = (0, .dict(form))
                root["AcroForm"] = .ref(n, 0)
                changed[rootRef.0] = (rootRef.1, .dict(root))
            }
        }
        guard !changed.isEmpty else { return nil }
        return update(f, changed, size: max(next, f.maxObject + 1))
    }

    /// the objects appended as an incremental update, with a cross-reference section of the same kind as the file's own
    static func update(_ f: PdfRawFile, _ objs: [Int: (gen: Int, obj: PdfObj)], size: Int) -> [UInt8] {
        var out = f.bytes
        if out.last != 0x0A { out += Array("\n".utf8) }
        var at: [Int: Int] = [:]
        for (n, o) in objs.sorted(by: { $0.key < $1.key }) {
            at[n] = out.count
            out += Array("\(n) \(o.gen) obj\n\(o.obj.write())\nendobj\n".utf8)
        }
        var trailer = PdfDict([("Size", .num(Double(size))), ("Root", f.trailer["Root"] ?? .null), ("Prev", .num(Double(f.lastXref)))])
        if let info = f.trailer["Info"] { trailer["Info"] = info }
        if let id = f.trailer["ID"] { trailer["ID"] = id }
        let nums = at.keys.sorted()
        // runs of numbers one after another
        var runs: [[Int]] = []
        for n in nums { if let l = runs.last?.last, l + 1 == n { runs[runs.count - 1].append(n) } else { runs.append([n]) } }
        let xrefAt = out.count
        if f.xrefIsStream {
            let num = size
            trailer["Size"] = .num(Double(size + 1))
            var rows: [UInt8] = []
            var index: [PdfObj] = []
            for r in runs + [[num]] {
                index += [.num(Double(r[0])), .num(Double(r.count))]
                for n in r {
                    let off = n == num ? xrefAt : at[n]!
                    let g = n == num ? 0 : objs[n]!.gen
                    rows += [1, UInt8(off >> 24 & 0xFF), UInt8(off >> 16 & 0xFF), UInt8(off >> 8 & 0xFF), UInt8(off & 0xFF), UInt8(g >> 8 & 0xFF), UInt8(g & 0xFF)]
                }
            }
            trailer["Type"] = .name("XRef")
            trailer["W"] = .array([.num(1), .num(4), .num(2)])
            trailer["Index"] = .array(index)
            trailer["Length"] = .num(Double(rows.count))
            out += Array("\(num) 0 obj\n\(trailer.write())\nstream\n".utf8) + rows + Array("\nendstream\nendobj\n".utf8)
        } else {
            // the free list's head first, as Acrobat's own updates write it (readers that check the table's start expect it)
            var s = "xref\n0 1\n0000000000 65535 f\r\n"
            for r in runs {
                s += "\(r[0]) \(r.count)\n"
                for n in r { s += String(format: "%010d %05d n\r\n", at[n]!, objs[n]!.gen) }
            }
            s += "trailer\n\(trailer.write())\n"
            out += Array(s.utf8)
        }
        out += Array("startxref\n\(xrefAt)\n%%EOF\n".utf8)
        return out
    }
}

/// Nexus marks' keys (/NM "nexus:<id>" and /NexusMark JSON) read straight from a PDF's bytes and written back after PDFKit saves:
/// PDFKit on iOS doesn't keep an annotation's own keys through a save or an open (CI Dec 21: the laptop's comment came in as a plain
/// note), so each mark is found again by its page and its /Rect.
public enum PdfAnnots {
    public struct Found: Equatable, Sendable {
        public var page: Int
        public var rect: [Double]
        public var nm: String?
        public var json: String?
        public var num: Int
        public var gen: Int
    }
    /// a mark to write: its page (from 0), its box as PDFKit writes /Rect, and its keys
    public struct Mark: Equatable, Sendable {
        public var page: Int, rect: [Double], nm: String, json: String
        public init(page: Int, rect: [Double], nm: String, json: String) { self.page = page; self.rect = rect; self.nm = nm; self.json = json }
    }

    /// the pages' objects in order, through the page tree
    static func pages(_ f: PdfRawFile) -> [(num: Int, gen: Int, dict: PdfDict)] {
        guard let root = f.resolve(f.trailer["Root"])?.dict, let top = root["Pages"]?.ref else { return [] }
        var out: [(Int, Int, PdfDict)] = []
        var seen = Set<Int>()
        func walk(_ num: Int, _ gen: Int, depth: Int) {
            guard depth < 40, !seen.contains(num), let d = f.object(num)?.dict else { return }
            seen.insert(num)
            if let kids = f.resolve(d["Kids"])?.array, d["Type"]?.name != "Page" {
                for k in kids { if let r = k.ref { walk(r.0, r.1, depth: depth + 1) } }
            } else {
                out.append((num, gen, d))
            }
        }
        walk(top.0, top.1, depth: 0)
        return out
    }

    static func rect(_ f: PdfRawFile, _ o: PdfObj?) -> [Double]? {
        guard let a = f.resolve(o)?.array, a.count == 4 else { return nil }
        let n = a.compactMap { f.resolve($0)?.number }
        guard n.count == 4 else { return nil }
        return [min(n[0], n[2]), min(n[1], n[3]), max(n[0], n[2]), max(n[1], n[3])]
    }

    /// every annotation on every page, with its /NM and /NexusMark when it has them
    public static func read(_ data: [UInt8]) -> [Found] {
        guard let f = PdfRawFile(data) else { return [] }
        var out: [Found] = []
        for (i, p) in pages(f).enumerated() {
            for a in f.resolve(p.dict["Annots"])?.array ?? [] {
                guard let r = a.ref, let d = f.object(r.0)?.dict, let box = rect(f, d["Rect"]) else { continue }
                out.append(Found(page: i, rect: box, nm: f.resolve(d["NM"])?.text, json: f.resolve(d["NexusMark"])?.text, num: r.0, gen: r.1))
            }
        }
        return out
    }

    /// the annotation of `list` that is `m` (same page, the same box to within a point), each used once
    public static func match(_ page: Int, _ rect: [Double], in list: [Found], taken: Set<Int>) -> Found? {
        func off(_ f: Found) -> Double {
            var d = 0.0
            for k in 0..<min(4, f.rect.count, rect.count) { d = max(d, abs(f.rect[k] - rect[k])) }
            return d
        }
        let near = list.filter { $0.page == page && !taken.contains($0.num) && off($0) <= 1 }
        return near.min { off($0) < off($1) }
    }

    /// The PDF with each mark's /NM and /NexusMark written onto its annotation (an incremental update); nil when they are all there.
    public static func stamp(_ data: [UInt8], marks: [Mark]) -> [UInt8]? {
        guard !marks.isEmpty, let f = PdfRawFile(data) else { return nil }
        let found = read(data)
        var taken = Set<Int>()
        var changed: [Int: (gen: Int, obj: PdfObj)] = [:]
        for m in marks {
            guard let a = match(m.page, m.rect, in: found, taken: taken), var d = f.object(a.num)?.dict else { continue }
            taken.insert(a.num)
            if a.nm == m.nm && a.json == m.json { continue }
            d["NM"] = .text(m.nm)
            d["NexusMark"] = .text(m.json)
            changed[a.num] = (a.gen, .dict(d))
        }
        guard !changed.isEmpty else { return nil }
        return PdfFormPatch.update(f, changed, size: f.maxObject + 1)
    }
}
