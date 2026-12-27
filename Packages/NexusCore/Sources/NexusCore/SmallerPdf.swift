import Foundation

/// A PDF packed again on its own bytes: its pictures handed out to be made lighter, plain pages packed, versions a save left behind
/// dropped, and everything else (words, fonts, links, form boxes and their scripts, bookmarks, tags) copied as it stands. PDFKit's own
/// "save for screens" isn't used for this: a form it saves loses its boxes' scripts and calculation order (docs/ci-lessons.md, Dec 21).
public enum SmallerPdf {
    public enum Problem: Error, Equatable {
        case signed, locked
        /// built in a way this reader can't be sure of: left as it is
        case odd
    }
    /// a picture in it: a JPEG as it stands, or its pixels (`parts` bytes each, no padding)
    public struct Picture { public let bytes: Data; public let isJpeg: Bool; public let w: Int; public let h: Int; public let parts: Int }
    public struct Lighter {
        public let jpeg: Data, w: Int, h: Int
        public init(jpeg: Data, w: Int, h: Int) { self.jpeg = jpeg; self.w = w; self.h = h }
    }
    /// at most so many pixels on a picture's longest side, at such a quality; nil: all its pixels, looking the same
    public struct Level: Equatable, Sendable { public let side: Int; public let quality: Int }
    public static let levels = [Level(side: 2400, quality: 75), Level(side: 1600, quality: 60), Level(side: 1200, quality: 50), Level(side: 900, quality: 40)]

    public enum Made: Equatable { case new(Data, pictures: Int), none(Smaller.Why, after: Int) }

    /// Its quality kept, or the best of a few steps that is under `most` bytes. `lighter` makes one picture lighter (nil: leave it).
    public static func smaller(_ data: Data, most: Int?, said: (Double) throws -> Void = { _ in }, lighter: (Picture, Level?) throws -> Lighter?) throws -> Made {
        let tries: [Level?] = most == nil ? [nil] : [nil] + levels
        let file = try File([UInt8](data))
        var least = data.count
        for (n, level) in tries.enumerated() {
            let r = try file.packed(said: { try said((Double(n) + $0) / Double(tries.count)) }, lighter: { try lighter($0, level) })
            guard let r else { continue }
            guard let most else { return Smaller.worth(before: data.count, after: r.data.count) ? .new(r.data, pictures: r.pictures) : .none(.same, after: data.count) }
            if r.data.count <= most { return .new(r.data, pictures: r.pictures) }
            least = min(least, r.data.count)
        }
        return most == nil ? .none(.same, after: data.count) : .none(.cant, after: least)
    }

    // MARK: reading it

    enum Entry { case free, at(Int, gen: Int), packed(stream: Int, index: Int) }
    /// where an object starts and ends, what it says, and its stream's bytes
    struct Obj { var range: Range<Int>; var gen: Int; var value: PdfObj; var body: Range<Int>? }

    final class File {
        let b: [UInt8]
        var entries: [Int: Entry] = [:]
        var trailer = PdfDict()
        private var packs: [Int: [Int: PdfObj]] = [:]

        init(_ bytes: [UInt8]) throws {
            b = bytes
            guard b.count > 32, b.starts(with: Array("%PDF-".utf8)) else { throw Problem.odd }
            if find("/ByteRange", from: 0) != nil { throw Problem.signed }
            guard let sx = PdfRawFile.lastIndex(of: Array("startxref".utf8), in: b) else { throw Problem.odd }
            var p = PdfParser(b, at: sx + 9)
            guard let first = p.value()?.number else { throw Problem.odd }
            var todo = [Int(first)], seen: Set<Int> = [], top = true
            while let at = todo.first {
                todo.removeFirst()
                guard at > 0, at < b.count else { throw Problem.odd }
                if !seen.insert(at).inserted { continue }
                let t = try section(at)
                if top { trailer = t; top = false }
                if t["Encrypt"] != nil { throw Problem.locked }
                if let x = t["XRefStm"]?.number { todo.append(Int(x)) }
                if let x = t["Prev"]?.number { todo.append(Int(x)) }
            }
            guard trailer["Root"]?.ref != nil else { throw Problem.odd }
        }

        func find(_ s: String, from: Int) -> Int? {
            let w = Array(s.utf8), n = b.count - w.count
            return b.withUnsafeBufferPointer { b in
                var i = from
                while i <= n {
                    if b[i] == w[0] {
                        var k = 1
                        while k < w.count, b[i + k] == w[k] { k += 1 }
                        if k == w.count { return i }
                    }
                    i += 1
                }
                return nil
            }
        }
        func isAt(_ s: String, _ i: Int) -> Bool { let w = Array(s.utf8); return i >= 0 && i + w.count <= b.count && b[i..<i + w.count].elementsEqual(w) }
        private func set(_ n: Int, _ e: Entry) { if n > 0, entries[n] == nil { entries[n] = e } }

        /// one table of where the objects are (the newest is read first, and what it says stands); -> its trailer
        private func section(_ at: Int) throws -> PdfDict {
            var p = PdfParser(b, at: at)
            p.skip()
            if isAt("xref", p.i) {
                p.i += 4
                while true {
                    p.skip()
                    if isAt("trailer", p.i) { p.i += 7; break }
                    guard let from = number(&p), let count = number(&p), count < 10_000_000 else { throw Problem.odd }
                    for k in 0..<count {
                        guard let off = number(&p), let gen = number(&p) else { throw Problem.odd }
                        p.skip()
                        guard p.i < b.count, b[p.i] == 0x6E || b[p.i] == 0x66 else { throw Problem.odd }
                        set(from + k, b[p.i] == 0x6E && off > 0 ? .at(off, gen: gen) : .free)
                        p.i += 1
                    }
                }
                guard let d = p.value()?.dict else { throw Problem.odd }
                return d
            }
            // a table kept as a stream
            let o = try object(at: p.i, number: nil)
            guard let d = o.value.dict, d["Type"]?.name == "XRef", let t = unpacked(o),
                  let w = d["W"]?.array?.compactMap({ $0.number.map(Int.init) }), w.count == 3, w.allSatisfy({ (0...8).contains($0) }),
                  let size = d["Size"]?.number.map(Int.init) else { throw Problem.odd }
            let index = d["Index"]?.array?.compactMap { $0.number.map(Int.init) } ?? [0, size]
            let step = w[0] + w[1] + w[2]
            guard step > 0, index.count % 2 == 0 else { throw Problem.odd }
            var i = 0
            func field(_ n: Int) -> Int { var v = 0; for _ in 0..<n { v = v << 8 | Int(t[i]); i += 1 }; return v }
            for k in stride(from: 0, to: index.count, by: 2) {
                for n in 0..<max(0, index[k + 1]) {
                    guard i + step <= t.count else { return d }
                    let type = w[0] == 0 ? 1 : field(w[0]), x = field(w[1]), y = field(w[2])
                    switch type {
                    case 1: set(index[k] + n, x > 0 ? .at(x, gen: y) : .free)
                    case 2: set(index[k] + n, .packed(stream: x, index: y))
                    default: set(index[k] + n, .free)
                    }
                }
            }
            return d
        }
        private func number(_ p: inout PdfParser) -> Int? {
            p.skip()
            var v = 0, any = false
            while p.i < b.count, (0x30...0x39).contains(b[p.i]), v < 1 << 50 { v = v * 10 + Int(b[p.i] - 0x30); p.i += 1; any = true }
            return any ? v : nil
        }

        /// the object written at a place: "12 0 obj … endobj"
        func object(at: Int, number want: Int?) throws -> Obj {
            var p = PdfParser(b, at: at)
            guard let n = number(&p), let gen = number(&p), want == nil || n == want else { throw Problem.odd }
            p.skip()
            guard isAt("obj", p.i) else { throw Problem.odd }
            p.i += 3
            guard let v = p.value() else { throw Problem.odd }
            p.skip()
            var body: Range<Int>?
            if isAt("stream", p.i), let d = v.dict {
                var s = p.i + 6
                if s < b.count, b[s] == 0x0D { s += 1 }
                if s < b.count, b[s] == 0x0A { s += 1 }
                var end: Int?
                if let n = length(d["Length"]), n >= 0, s + n <= b.count {
                    var q = s + n
                    while q < b.count, PdfParser.isWhite(b[q]), q < s + n + 4 { q += 1 }
                    if isAt("endstream", q) { end = s + n; p.i = q + 9 }
                }
                if end == nil {
                    // (its length is wrong, as some writers leave it: to the word that ends it)
                    guard let q = find("endstream", from: s) else { throw Problem.odd }
                    end = q
                    p.i = q + 9
                }
                body = s..<(end ?? s)
                p.skip()
            }
            guard isAt("endobj", p.i) else { throw Problem.odd }
            return Obj(range: at..<p.i + 6, gen: gen, value: v, body: body)
        }
        /// a stream's length, straight or in an object of its own
        private func length(_ v: PdfObj?) -> Int? {
            if let n = v?.number { return Int(n) }
            guard let r = v?.ref, case .at(let at, _)? = entries[r.0] else { return nil }
            var p = PdfParser(b, at: at)
            guard number(&p) == r.0, number(&p) != nil else { return nil }
            p.skip()
            guard isAt("obj", p.i) else { return nil }
            p.i += 3
            return p.value()?.number.map(Int.init)
        }

        /// what a reference stands for
        func value(_ v: PdfObj?, deep: Int = 0) -> PdfObj? {
            guard let v, let r = v.ref else { return v }
            guard deep < 8 else { return nil }
            switch entries[r.0] {
            case .at(let at, _): return value((try? object(at: at, number: r.0))?.value, deep: deep + 1)
            case .packed(let s, _): return value(inside(s)[r.0], deep: deep + 1)
            default: return nil
            }
        }
        /// the objects a stream of objects holds
        private func inside(_ s: Int) -> [Int: PdfObj] {
            if let had = packs[s] { return had }
            var out: [Int: PdfObj] = [:]
            if case .at(let at, _)? = entries[s], let o = try? object(at: at, number: s), let d = o.value.dict,
               let n = d["N"]?.number.map(Int.init), let first = d["First"]?.number.map(Int.init), let t = unpacked(o) {
                var p = PdfParser(t), places: [(Int, Int)] = []
                for _ in 0..<n {
                    guard let a = p.value()?.number, let q = p.value()?.number else { break }
                    places.append((Int(a), Int(q)))
                }
                for (num, off) in places where first + off < t.count {
                    var q = PdfParser(t, at: first + off)
                    out[num] = q.value()
                }
            }
            packs[s] = out
            return out
        }
        func filters(_ d: PdfDict) -> [String]? {
            guard let f = d["Filter"].flatMap({ value($0) }) else { return [] }
            if let n = f.name { return [n] }
            return f.array?.compactMap { value($0)?.name }
        }
        private func parms(_ d: PdfDict) -> PdfDict? {
            let v = value(d["DecodeParms"])
            return v?.dict ?? v?.array?.first.flatMap { value($0)?.dict }
        }
        /// a stream's bytes, when they are plain or deflated (with PNG's rows, as tables are)
        private func unpacked(_ o: Obj) -> [UInt8]? {
            guard let d = o.value.dict, let body = o.body, let f = filters(d) else { return nil }
            if f.isEmpty { return Array(b[body]) }
            guard f == ["FlateDecode"], let t = Flate.unpack(b[body], most: 200_000_000) else { return nil }
            let p = parms(d), way = p?["Predictor"]?.number ?? 1
            if way < 2 { return t }
            guard way >= 10 else { return nil }
            let row = (Int(p?["Columns"]?.number ?? 1) * Int(p?["Colors"]?.number ?? 1) * Int(p?["BitsPerComponent"]?.number ?? 8) + 7) / 8
            guard row > 0 else { return nil }
            return Flate.unfilter(t, row: row, px: max(1, Int(p?["Colors"]?.number ?? 1) * Int(p?["BitsPerComponent"]?.number ?? 8) / 8), rows: t.count / (row + 1))
        }

        /// how many colours a picture's pixels have, for the kinds that are left as they are otherwise
        private func parts(_ v: PdfObj?) -> Int? {
            let c = value(v)
            if let n = c?.name { return ["DeviceRGB": 3, "DeviceGray": 1][n] }
            guard let a = c?.array, let n = value(a.first)?.name else { return nil }
            if n == "CalRGB" { return 3 }
            if n == "CalGray" { return 1 }
            guard n == "ICCBased", a.count > 1, let k = value(a[1])?.dict?["N"]?.number, k == 3 || k == 1 else { return nil }
            return Int(k)
        }
        private func picture(_ o: Obj) -> Picture? {
            guard let d = o.value.dict, let body = o.body, d["Subtype"]?.name == "Image", d["ImageMask"] == nil, d["Decode"] == nil, d["Matte"] == nil,
                  value(d["BitsPerComponent"])?.number == 8, let f = filters(d),
                  let w = value(d["Width"])?.number.map(Int.init), let h = value(d["Height"])?.number.map(Int.init),
                  w > 0, h > 0, w * h >= 64 * 64, w * h <= 100_000_000, let n = parts(d["ColorSpace"]) else { return nil }
            if let m = d["SMask"], value(m)?.dict?["Matte"] != nil { return nil }
            // (a picture that names its see-through colour exactly would lose it as a JPEG)
            if let m = d["Mask"], value(m)?.array != nil { return nil }
            if f == ["DCTDecode"] { return Picture(bytes: Data(b[body]), isJpeg: true, w: w, h: h, parts: n) }
            guard d["DecodeParms"] == nil else { return nil }
            let size = w * h * n
            if f.isEmpty { return body.count >= size ? Picture(bytes: Data(b[body].prefix(size)), isJpeg: false, w: w, h: h, parts: n) : nil }
            guard f == ["FlateDecode"], let t = Flate.unpack(b[body], most: size + 65_536), t.count >= size else { return nil }
            return Picture(bytes: Data(t.prefix(size)), isJpeg: false, w: w, h: h, parts: n)
        }

        // MARK: writing it

        /// written again; nil when that is no smaller
        func packed(said: (Double) throws -> Void, lighter: (Picture) throws -> Lighter?) throws -> (data: Data, pictures: Int)? {
            let live: [(Int, Int)] = entries.compactMap { n, e in if case .at(let at, _) = e { return (n, at) }; return nil }.sorted { $0.1 < $1.1 }
            let headEnd = b.prefix(20).firstIndex { $0 == 0x0A || $0 == 0x0D } ?? 8
            var out = Array(b[0..<headEnd]) + [0x0A, 0x25, 0xE2, 0xE3, 0xCF, 0xD3, 0x0A]
            var places: [Int: (at: Int, gen: Int)] = [:]
            var shrunk = 0
            let plain: Set<String> = ["Length", "Length1", "Length2", "Length3", "N"]
            for (k, (n, at)) in live.enumerated() {
                if k % 8 == 0 { try said(Double(k) / Double(live.count)) }
                let o = try object(at: at, number: n)
                let d = o.value.dict
                // (the old tables, and a note that the file is laid out for reading as it downloads, are no longer true)
                if o.body != nil, d?["Type"]?.name == "XRef" { continue }
                if o.body == nil, d?["Linearized"] != nil { continue }
                places[n] = (out.count, o.gen)
                if let body = o.body, var d {
                    var new: [UInt8]?
                    if let p = picture(o) {
                        if let l = try lighter(p), l.jpeg.count * 10 < body.count * 9 {
                            d["Filter"] = .name("DCTDecode")
                            d["Width"] = .num(Double(l.w)); d["Height"] = .num(Double(l.h)); d["BitsPerComponent"] = .num(8)
                            new = [UInt8](l.jpeg)
                            shrunk += 1
                        }
                    } else if body.count > 200, d.keys.allSatisfy(plain.contains), let p = Flate.pack(Array(b[body])), p.count < body.count {
                        d["Filter"] = .name("FlateDecode")
                        new = p
                    }
                    if let new {
                        d["Length"] = .num(Double(new.count))
                        out += Array("\(n) \(o.gen) obj\n\(d.write())\nstream\n".utf8)
                        out += new
                        out += Array("\nendstream\nendobj\n".utf8)
                        continue
                    }
                }
                out += b[o.range]
                out.append(0x0A)
            }
            table(places, &out)
            try said(1)
            return out.count < b.count ? (Data(out), shrunk) : nil
        }

        /// where everything is now, and the trailer
        private func table(_ places: [Int: (at: Int, gen: Int)], _ out: inout [UInt8]) {
            var tail = PdfDict()
            for k in ["Root", "Info", "ID"] { if let v = trailer[k] { tail[k] = v } }
            let packed: [(Int, Int, Int)] = entries.compactMap { n, e in if case .packed(let s, let i) = e, places[s] != nil { return (n, s, i) }; return nil }
            let start = out.count
            if packed.isEmpty {
                let nums = places.keys.sorted()
                var runs: [[Int]] = [[0]]
                for n in nums { if let l = runs[runs.count - 1].last, l + 1 == n { runs[runs.count - 1].append(n) } else { runs.append([n]) } }
                var s = "xref\n"
                for r in runs {
                    s += "\(r[0]) \(r.count)\n"
                    for n in r {
                        if let p = places[n] { s += Self.pad(p.at, 10) + " " + Self.pad(p.gen, 5) + " n \n" } else { s += "0000000000 65535 f \n" }
                    }
                }
                tail["Size"] = .num(Double((nums.last ?? 0) + 1))
                out += Array("\(s)trailer\n\(tail.write())\nstartxref\n\(start)\n%%EOF\n".utf8)
                return
            }
            let me = max(places.keys.max() ?? 0, packed.map(\.0).max() ?? 0) + 1
            var rows: [(Int, [UInt8])] = [(0, [0, 0, 0, 0, 0, 0xFF, 0xFF])]
            func four(_ v: Int) -> [UInt8] { [UInt8(v >> 24 & 255), UInt8(v >> 16 & 255), UInt8(v >> 8 & 255), UInt8(v & 255)] }
            for (n, p) in places { rows.append((n, [1] + four(p.at) + [UInt8(p.gen >> 8 & 255), UInt8(p.gen & 255)])) }
            for (n, s, i) in packed { rows.append((n, [2] + four(s) + [UInt8(i >> 8 & 255), UInt8(i & 255)])) }
            rows.append((me, [1] + four(start) + [0, 0]))
            rows.sort { $0.0 < $1.0 }
            var index: [PdfObj] = [], bytes: [UInt8] = [], from = 0, count = 0
            for (n, r) in rows {
                if n != from + count { index += [.num(Double(from)), .num(Double(count))]; from = n; count = 0 }
                count += 1
                bytes += r
            }
            index += [.num(Double(from)), .num(Double(count))]
            tail["Type"] = .name("XRef")
            tail["Size"] = .num(Double(me + 1))
            tail["W"] = .array([.num(1), .num(4), .num(2)])
            tail["Index"] = .array(index)
            if let p = Flate.pack(bytes) { bytes = p; tail["Filter"] = .name("FlateDecode") }
            tail["Length"] = .num(Double(bytes.count))
            out += Array("\(me) 0 obj\n\(tail.write())\nstream\n".utf8)
            out += bytes
            out += Array("\nendstream\nendobj\nstartxref\n\(start)\n%%EOF\n".utf8)
        }
        private static func pad(_ n: Int, _ w: Int) -> String { let s = String(n); return String(repeating: "0", count: max(0, w - s.count)) + s }
    }
}
