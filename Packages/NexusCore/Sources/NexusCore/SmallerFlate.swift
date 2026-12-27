import Foundation
#if canImport(zlib)
import zlib
#endif

/// Deflate packed as hard as zlib can (Apple's Compression framework has one middling level), in the zlib wrapping PNG and PDF use.
public enum Flate {
    public static func pack(_ b: [UInt8]) -> [UInt8]? {
        #if canImport(zlib)
        var s = z_stream()
        guard deflateInit2_(&s, 9, Z_DEFLATED, 15, 9, Z_DEFAULT_STRATEGY, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size)) == Z_OK else { return nil }
        defer { deflateEnd(&s) }
        var out: [UInt8] = []
        var room = [UInt8](repeating: 0, count: 1 << 18)
        let cap = room.count
        let ok: Bool = b.withUnsafeBufferPointer { src in
            s.next_in = UnsafeMutablePointer(mutating: src.baseAddress)
            s.avail_in = uInt(src.count)
            while true {
                let r: Int32 = room.withUnsafeMutableBufferPointer { to in
                    s.next_out = to.baseAddress
                    s.avail_out = uInt(cap)
                    return deflate(&s, Z_FINISH)
                }
                out.append(contentsOf: room[0..<cap - Int(s.avail_out)])
                if r == Z_STREAM_END { return true }
                if r != Z_OK { return false }
            }
        }
        return ok ? out : nil
        #else
        return nil
        #endif
    }

    /// unpacked, or nil when it is broken or comes to more than `most` bytes
    public static func unpack(_ b: ArraySlice<UInt8>, most: Int) -> [UInt8]? {
        #if canImport(zlib)
        var s = z_stream()
        guard inflateInit_(&s, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size)) == Z_OK else { return nil }
        defer { inflateEnd(&s) }
        var out: [UInt8] = []
        var room = [UInt8](repeating: 0, count: 1 << 18)
        let cap = room.count
        let ok: Bool = b.withUnsafeBufferPointer { src in
            s.next_in = UnsafeMutablePointer(mutating: src.baseAddress)
            s.avail_in = uInt(src.count)
            while true {
                let r: Int32 = room.withUnsafeMutableBufferPointer { to in
                    s.next_out = to.baseAddress
                    s.avail_out = uInt(cap)
                    return inflate(&s, Z_NO_FLUSH)
                }
                out.append(contentsOf: room[0..<cap - Int(s.avail_out)])
                if out.count > most { return false }
                if r == Z_STREAM_END { return true }
                if r != Z_OK || (s.avail_in == 0 && s.avail_out > 0) { return false }
            }
        }
        return ok ? out : nil
        #else
        return nil
        #endif
    }

    /// PNG's row filters taken off (a PNG's picture, a PDF's packed tables): `row` bytes a row, `px` bytes a pixel
    static func unfilter(_ raw: [UInt8], row: Int, px: Int, rows: Int) -> [UInt8]? {
        guard row > 0, px > 0, raw.count >= rows * (row + 1) else { return nil }
        var out = [UInt8](repeating: 0, count: rows * row)
        let ok: Bool = raw.withUnsafeBufferPointer { s in out.withUnsafeMutableBufferPointer { d in
            for y in 0..<rows {
                let f = s[y * (row + 1)], from = y * (row + 1) + 1, to = y * row, up = to - row
                guard f <= 4 else { return false }
                for x in 0..<row {
                    let a = x >= px ? d[to + x - px] : 0, b = y > 0 ? d[up + x] : 0
                    let add: UInt8
                    switch f {
                    case 0: add = 0
                    case 1: add = a
                    case 2: add = b
                    case 3: add = UInt8((Int(a) + Int(b)) / 2)
                    default: add = paeth(a, b, x >= px && y > 0 ? d[up + x - px] : 0)
                    }
                    d[to + x] = s[from + x] &+ add
                }
            }
            return true
        } }
        return ok ? out : nil
    }

    @inline(__always) static func paeth(_ a: UInt8, _ b: UInt8, _ c: UInt8) -> UInt8 {
        let p = Int(a) + Int(b) - Int(c)
        let pa = abs(p - Int(a)), pb = abs(p - Int(b)), pc = abs(p - Int(c))
        return pa <= pb && pa <= pc ? a : pb <= pc ? b : c
    }
}

/// A PNG packed again with every pixel exact: a see-through layer that is solid everywhere goes, a picture of 256 colours or fewer is
/// written as a list of them, each row is filtered the way that packs best, and all of it is packed as hard as it goes. Its colour
/// profile, details and dates stay.
public enum SmallerPng {
    public enum Problem: Error { case moves }

    /// a PNG that moves (an animation) has this before its picture
    public static func moves(_ d: Data) -> Bool { d.prefix(4096).range(of: Data("acTL".utf8)) != nil }

    /// the smaller file, or nil when it is none (or is built in a way this leaves alone: interlaced, over 60 million pixels)
    public static func pack(_ data: Data, said: (Double) throws -> Void = { _ in }) throws -> Data? {
        if moves(data) { throw Problem.moves }
        let b = [UInt8](data)
        guard b.count > 57, Array(b[0..<8]) == sign else { return nil }
        var i = 8
        var chunks: [(type: String, body: Range<Int>)] = []
        while i + 12 <= b.count {
            let n = Int(b[i]) << 24 | Int(b[i + 1]) << 16 | Int(b[i + 2]) << 8 | Int(b[i + 3])
            guard i + 12 + n <= b.count else { return nil }
            let t = String(decoding: b[i + 4..<i + 8], as: UTF8.self)
            chunks.append((t, i + 8..<i + 8 + n))
            i += 12 + n
            if t == "IEND" { break }
        }
        guard chunks.first?.type == "IHDR", chunks.last?.type == "IEND", let hd = chunks.first?.body, hd.count == 13 else { return nil }
        let at = hd.lowerBound
        func four(_ k: Int) -> Int { Int(b[k]) << 24 | Int(b[k + 1]) << 16 | Int(b[k + 2]) << 8 | Int(b[k + 3]) }
        let w = four(at), h = four(at + 4)
        var depth = Int(b[at + 8]), colour = Int(b[at + 9])
        guard w > 0, h > 0, w * h <= 60_000_000, b[at + 12] == 0, let parts = [0: 1, 2: 3, 3: 1, 4: 2, 6: 4][colour] else { return nil }
        var row = (w * parts * depth + 7) / 8, px = max(1, parts * depth / 8)
        var idat: [UInt8] = []
        for c in chunks where c.type == "IDAT" { idat += b[c.body] }
        guard let raw = Flate.unpack(idat[...], most: h * (row + 1) + 64), var pix = Flate.unfilter(raw, row: row, px: px, rows: h) else { return nil }
        idat = []
        try said(0.3)

        let has = Set(chunks.map(\.type))
        var extra: [(String, [UInt8])] = [], drop: Set<String> = ["IDAT", "IHDR", "IEND"]
        if depth == 8, colour == 2 || colour == 6, !has.contains("tRNS") {
            if !has.contains("bKGD"), !has.contains("hIST"), let p = palette(pix, w: w, h: h, px: px) {
                (pix, depth, row) = (p.pix, p.depth, p.row)
                colour = 3; px = 1
                extra.append(("PLTE", p.colours))
                if !p.clear.isEmpty { extra.append(("tRNS", p.clear)) }
                drop.formUnion(["PLTE", "sBIT", "sPLT"])
            } else if colour == 6, solid(pix) {
                pix = withoutClear(pix)
                colour = 2; px = 3; row = w * 3
                drop.insert("sBIT")
            }
        }
        try said(0.4)

        // (a list of colours packs best unfiltered; a photo or a screen filtered; a small enough picture is tried both ways)
        var best: [UInt8]?
        let ways: [Bool] = colour == 3 ? [false] : w * h > 6_000_000 ? [true] : [true, false]
        for (n, way) in ways.enumerated() {
            let f = filtered(pix, row: row, px: px, rows: h, pick: way)
            if let p = Flate.pack(f), p.count < best?.count ?? .max { best = p }
            try said(0.4 + 0.55 * Double(n + 1) / Double(ways.count))
        }
        guard let best else { return nil }
        var out = sign
        var head = Array(b[hd])
        head[8] = UInt8(depth); head[9] = UInt8(colour)
        chunk("IHDR", head, &out)
        var placed = false
        for c in chunks {
            if c.type == "IDAT", !placed {
                for (t, d) in extra { chunk(t, d, &out) }
                chunk("IDAT", best, &out)
                placed = true
            }
            if !drop.contains(c.type) { chunk(c.type, Array(b[c.body]), &out) }
        }
        chunk("IEND", [], &out)
        return out.count < b.count ? Data(out) : nil
    }

    static let sign: [UInt8] = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]

    static let table: [UInt32] = (0..<256).map { n in (0..<8).reduce(UInt32(n)) { c, _ in c & 1 == 1 ? 0xEDB8_8320 ^ (c >> 1) : c >> 1 } }
    static func crc(_ parts: [[UInt8]]) -> UInt32 {
        var c: UInt32 = 0xFFFF_FFFF
        for p in parts { for x in p { c = table[Int((c ^ UInt32(x)) & 0xFF)] ^ (c >> 8) } }
        return c ^ 0xFFFF_FFFF
    }
    static func chunk(_ type: String, _ d: [UInt8], _ out: inout [UInt8]) {
        func put(_ v: UInt32) { out += [UInt8(v >> 24), UInt8(v >> 16 & 255), UInt8(v >> 8 & 255), UInt8(v & 255)] }
        let t = Array(type.utf8)
        put(UInt32(d.count)); out += t; out += d; put(crc([t, d]))
    }

    static func solid(_ p: [UInt8]) -> Bool {
        p.withUnsafeBufferPointer { p in
            var i = 3
            while i < p.count { if p[i] != 255 { return false }; i += 4 }
            return true
        }
    }
    static func withoutClear(_ p: [UInt8]) -> [UInt8] {
        var out = [UInt8](repeating: 0, count: p.count / 4 * 3)
        var k = 0, i = 0
        while i + 3 < p.count { out[k] = p[i]; out[k + 1] = p[i + 1]; out[k + 2] = p[i + 2]; k += 3; i += 4 }
        return out
    }

    /// the picture as numbers into a list of its colours, when it has no more than 256
    static func palette(_ p: [UInt8], w: Int, h: Int, px: Int) -> (pix: [UInt8], depth: Int, row: Int, colours: [UInt8], clear: [UInt8])? {
        var seen: [UInt32: Int] = [:]
        var list: [UInt32] = []
        func colour(_ i: Int) -> UInt32 {
            let rgb = UInt32(p[i]) << 24 | UInt32(p[i + 1]) << 16 | UInt32(p[i + 2]) << 8
            return rgb | (px == 4 ? UInt32(p[i + 3]) : 255)
        }
        var last: UInt32?
        for i in stride(from: 0, to: w * h * px, by: px) {
            let c = colour(i)
            if c == last { continue }
            last = c
            if seen[c] == nil {
                if list.count == 256 { return nil }
                seen[c] = 0
                list.append(c)
            }
        }
        // (the see-through ones first, so the list of how see-through stays short)
        list.sort { ($0 & 255, $0) < ($1 & 255, $1) }
        for (n, c) in list.enumerated() { seen[c] = n }
        let depth = list.count <= 2 ? 1 : list.count <= 4 ? 2 : list.count <= 16 ? 4 : 8
        let row = (w * depth + 7) / 8
        var out = [UInt8](repeating: 0, count: row * h)
        var was: UInt32?, n = 0
        for y in 0..<h {
            for x in 0..<w {
                let c = colour((y * w + x) * px)
                if c != was { was = c; n = seen[c] ?? 0 }
                let bit = x * depth
                out[y * row + bit / 8] |= UInt8(n << (8 - depth - bit % 8))
            }
        }
        var colours: [UInt8] = []
        for c in list { colours += [UInt8(c >> 24), UInt8(c >> 16 & 255), UInt8(c >> 8 & 255)] }
        return (out, depth, row, colours, list.filter { $0 & 255 < 255 }.map { UInt8($0 & 255) })
    }

    /// each row with the filter that leaves the smallest numbers (`pick`), or none
    static func filtered(_ p: [UInt8], row: Int, px: Int, rows: Int, pick: Bool) -> [UInt8] {
        var out = [UInt8](repeating: 0, count: rows * (row + 1))
        var tries = [UInt8](repeating: 0, count: row * 5)
        p.withUnsafeBufferPointer { p in out.withUnsafeMutableBufferPointer { o in tries.withUnsafeMutableBufferPointer { t in
            for y in 0..<rows {
                let at = y * row, to = y * (row + 1)
                var way = 0
                if pick {
                    var sums = (0, 0, 0, 0, 0)
                    for x in 0..<row {
                        let v = p[at + x]
                        let a = x >= px ? p[at + x - px] : 0, b = y > 0 ? p[at - row + x] : 0, c = x >= px && y > 0 ? p[at - row + x - px] : 0
                        let r1 = v &- a, r2 = v &- b, r3 = v &- UInt8((Int(a) + Int(b)) / 2), r4 = v &- Flate.paeth(a, b, c)
                        t[x] = v; t[row + x] = r1; t[2 * row + x] = r2; t[3 * row + x] = r3; t[4 * row + x] = r4
                        sums.0 &+= Int(Int8(bitPattern: v).magnitude); sums.1 &+= Int(Int8(bitPattern: r1).magnitude)
                        sums.2 &+= Int(Int8(bitPattern: r2).magnitude); sums.3 &+= Int(Int8(bitPattern: r3).magnitude)
                        sums.4 &+= Int(Int8(bitPattern: r4).magnitude)
                    }
                    var least = sums.0
                    if sums.1 < least { least = sums.1; way = 1 }
                    if sums.2 < least { least = sums.2; way = 2 }
                    if sums.3 < least { least = sums.3; way = 3 }
                    if sums.4 < least { way = 4 }
                    for x in 0..<row { o[to + 1 + x] = t[way * row + x] }
                } else {
                    for x in 0..<row { o[to + 1 + x] = p[at + x] }
                }
                o[to] = UInt8(way)
            }
        } } }
        return out
    }
}
