import XCTest
@testable import NexusCore

/// Make smaller's decisions, with the laptop's numbers (nexus desktop/backend/src/smaller_test.rs, dev/unit-studio-export.mjs), and the
/// PNG and PDF packers on small made files.
final class SmallerTests: XCTestCase {
    func testWhatCanBeMadeSmaller() {
        XCTAssertEqual(Smaller.kind(name: "IMG_1.HEIC"), .picture)
        XCTAssertEqual(Smaller.kind(name: "scan.jpeg"), .picture)
        XCTAssertEqual(Smaller.kind(name: "lab.PDF"), .pdf)
        // the share sheet calls a film a sound: its ending says which it is
        XCTAssertEqual(Smaller.kind(name: "clip.MOV", type: "com.apple.quicktime-movie"), .film)
        XCTAssertNil(Smaller.kind(name: "memo.m4a", type: "public.mpeg-4-audio"))
        XCTAssertNil(Smaller.kind(name: "memo", type: "public.mpeg-4"))
        XCTAssertEqual(Smaller.kind(name: "Shared 1", type: "public.jpeg"), .picture)
        XCTAssertNil(Smaller.kind(name: "dance.gif"))
        XCTAssertNil(Smaller.kind(name: "essay.docx"))
    }

    func testTheChoices() {
        XCTAssertEqual(Smaller.sizes.map(\.label), ["Under 5 MB", "Under 10 MB", "Under 16 MB (WhatsApp)", "Under 25 MB (email)"])
        XCTAssertEqual(Smaller.typed("0,6"), 0.6)
        XCTAssertEqual(Smaller.typed(" 12 "), 12)
        for bad in ["", "0", "-3", "a lot", "inf", "nan"] { XCTAssertNil(Smaller.typed(bad), bad) }
        XCTAssertEqual(Smaller.bytes(0.6), 600_000)
    }

    func testItsNameBesideTheOriginal() {
        var there: Set<String> = []
        func next(_ n: String, _ ext: String) -> String? { let s = Smaller.beside(n, ext: Smaller.ending(n, ext)) { there.contains($0) }; if let s { there.insert(s) }; return s }
        XCTAssertEqual(next("trip.JPG", "jpg"), "trip (smaller).JPG")
        XCTAssertEqual(next("trip.JPG", "jpg"), "trip (smaller 2).JPG")
        XCTAssertEqual(next("trip (smaller).JPG", "jpg"), "trip (smaller 3).JPG")
        XCTAssertEqual(next("big.png", "jpg"), "big (smaller).jpg")
        XCTAssertEqual(next("clip.mov", "mp4"), "clip (smaller).mp4")
        XCTAssertEqual(next("v1.2 notes.pdf", "pdf"), "v1.2 notes (smaller).pdf")
    }

    func testTheWords() {
        XCTAssertEqual(Smaller.mb(200_000), "200 KB")
        XCTAssertEqual(Smaller.mb(999_600), "1 MB")
        XCTAssertEqual(Smaller.mb(4_260_000), "4.3 MB")
        XCTAssertEqual(Smaller.mb(120_400_000), "120 MB")
        XCTAssertEqual(Smaller.whyNot(mb: 5, .none(.under, before: 2_100_000)), "It is already under 5 MB (2.1 MB).")
        XCTAssertEqual(Smaller.whyNot(mb: 0.5, .none(.cant, before: 9, after: 812_000)), "It can’t be under 0.5 MB and still be usable. The smallest it could be is about 812 KB.")
        XCTAssertEqual(Smaller.whyNot(mb: nil, .none(.same, before: 9)), "Already as small as it gets without losing quality.")
        XCTAssertTrue(Smaller.whyNot(mb: nil, .none(.hdr, before: 9)).hasPrefix("It is in HDR"))
        var o = Smaller.Out(made: "a", before: 1000, after: 400)
        XCTAssertEqual(o.percentOff, 60)
        XCTAssertEqual(Smaller.howGood(.picture, mb: nil, o), "It looks the same, at the same size on screen.")
        XCTAssertEqual(Smaller.howGood(.film, mb: 16, o), "The best quality that fits, with all its pixels.")
        XCTAssertEqual(Smaller.howGood(.pdf, mb: nil, o), "Packed tighter: nothing in it was lost.")
        o.w = 1280; o.h = 720; o.fps = 30
        XCTAssertEqual(Smaller.howGood(.film, mb: 16, o), "The best that fits: 1280 × 720, 30 pictures a second.")
        o.exact = true
        XCTAssertEqual(Smaller.howGood(.picture, mb: nil, o), "Every pixel is the same.")
        o.pictures = 2
        XCTAssertEqual(Smaller.howGood(.pdf, mb: 5, o), "Its words and pages are untouched; its pictures are lighter.")
        XCTAssertTrue(Smaller.worth(before: 1000, after: 949))
        XCTAssertFalse(Smaller.worth(before: 1000, after: 950))
    }

    // MARK: films

    func testRates() {
        XCTAssertEqual(Smaller.goodRate(1920, 1080, 30), 11)
        XCTAssertEqual(Smaller.goodRate(1280, 720, 30), 7)
        XCTAssertEqual(Smaller.rateFor(16, 60), 2.038, accuracy: 0.001)
    }

    func testAFilmsShape() {
        // a minute of phone film for WhatsApp: fewer pixels, its shape kept
        let a = Smaller.shapeFor(16, w: 1920, h: 1080, fps: 30, seconds: 60, sound: 0.13)
        XCTAssertEqual(a.map { [$0.w, $0.h, $0.fps] }, [1280, 720, 30])
        // 60 a second goes to 30 before its pixels go
        let b = Smaller.shapeFor(25, w: 1920, h: 1080, fps: 60, seconds: 50, sound: 0.13)
        XCTAssertEqual(b.map { [$0.w, $0.h, $0.fps] }, [1920, 1080, 30])
        // upright stays upright, both sides even
        let c = Smaller.shapeFor(5, w: 1080, h: 1920, fps: 30, seconds: 60, sound: 0.1)
        XCTAssertEqual(c.map { [$0.w, $0.h] }, [360, 640])
        // short enough: everything kept, never more than looks clean
        XCTAssertEqual(Smaller.shapeFor(25, w: 1920, h: 1080, fps: 30, seconds: 5, sound: 0.1), .init(w: 1920, h: 1080, fps: 30, mbps: 11))
        XCTAssertNil(Smaller.shapeFor(5, w: 1920, h: 1080, fps: 30, seconds: 3600, sound: 0.1))
    }

    func testAFilmsPlan() {
        func film(_ bytes: Int, _ s: Double, sound: Double = 0.1, hdr: Bool = false) -> Smaller.Film { .init(w: 1920, h: 1080, fps: 30, seconds: s, bytes: bytes, sound: sound, hdr: hdr) }
        XCTAssertEqual(Smaller.plan(film(60_000_000, 10), mb: nil), .make(.init(w: 1920, h: 1080, fps: 30, mbps: 11), heavy: false))
        XCTAssertEqual(Smaller.plan(film(9_000_000, 10), mb: nil), .none(.same, after: 9_000_000))
        XCTAssertEqual(Smaller.plan(film(60_000_000, 10, hdr: true), mb: nil), .none(.hdr, after: 60_000_000))
        XCTAssertEqual(Smaller.plan(film(9_000_000, 10), mb: 10), .none(.under, after: 9_000_000))
        // HDR under a size is an ordinary copy
        guard case .make(let s, false) = Smaller.plan(film(60_000_000, 10, hdr: true), mb: 16) else { return XCTFail("no copy") }
        XCTAssertEqual(s.w, 1920)
        // a sound that takes much of the room is made smaller too
        guard case .make(_, true) = Smaller.plan(film(60_000_000, 60, sound: 1.5), mb: 16) else { return XCTFail("its sound stayed") }
        guard case .none(.cant, let least) = Smaller.plan(film(900_000_000, 3600), mb: 5) else { return XCTFail("it can't fit") }
        XCTAssertGreaterThan(least, 5_000_000)
    }

    func testOverTheSizeAgainWithLess() {
        let s = Smaller.Shape(w: 1280, h: 720, fps: 30, mbps: 2)
        let one = Smaller.again(s, size: 20, most: 16, turn: 1)
        XCTAssertEqual(one.mbps, 1.488, accuracy: 0.0001)
        XCTAssertEqual(one.w, 1280)
        let two = Smaller.again(one, size: 17, most: 16, turn: 2)
        XCTAssertEqual([two.w, two.h], [960, 540])
        XCTAssertEqual(Smaller.again(.init(w: 640, h: 360, fps: 30, mbps: 1), size: 17, most: 16, turn: 2).h, 360)
    }

    func testSixtyBecomesThirty() {
        var b = Smaller.Beat(fps: 30)
        XCTAssertEqual((0..<120).filter { b.keeps(Double($0) / 60) }.count, 60)
        // a film with a gap in it goes on after it
        var g = Smaller.Beat(fps: 30)
        XCTAssertEqual([0, 0.0167, 0.0333, 5, 5.0167, 5.0333].filter { g.keeps($0) }, [0, 0.0333, 5, 5.0333])
    }

    // MARK: the search

    func testTheLowestQualityThatLooksTheSame() {
        var tried = 0
        let r = Smaller.lightest(low: 60) { q in tried += 1; return (Data(count: q), q >= 84) }
        XCTAssertEqual(r?.quality, 84)
        XCTAssertLessThanOrEqual(tried, 6)
        XCTAssertNil(Smaller.lightest(low: 60) { _ in (Data(), false) })
    }

    func testTheBestThatFits() {
        // bytes go with the pixels and the quality
        func make(_ long: Int) -> (Int?, Int) -> Data { { side, q in let s = Double(side ?? long); return Data(count: Int(s * s * 0.7 * Double(q) / 400)) } }
        guard case .made(let a, nil) = Smaller.fit(long: 2000, most: 700_000, make: make(2000)) else { return XCTFail("all its pixels while they fit well") }
        XCTAssertLessThanOrEqual(a.count, 700_000)
        guard case .made(let b, let side?) = Smaller.fit(long: 2000, most: 200_000, make: make(2000)) else { return XCTFail("fewer pixels") }
        XCTAssertLessThanOrEqual(b.count, 200_000)
        XCTAssertGreaterThanOrEqual(side, 800)
        guard case .cant(let least) = Smaller.fit(long: 2000, most: 5_000, make: make(2000)) else { return XCTFail("it can't") }
        XCTAssertGreaterThan(least, 5_000)
    }

    // MARK: the measure

    /// something like a photo: soft light, edges, a little grain; four bytes a pixel
    static func photo(_ w: Int, _ h: Int) -> [UInt8] {
        var r: UInt32 = 7
        var out: [UInt8] = []
        out.reserveCapacity(w * h * 4)
        for y in 0..<h { for x in 0..<w {
            r = r &* 1_664_525 &+ 1_013_904_223
            let grain = Double((r >> 24) % 9) - 4
            let u = Double(x) / Double(w), v = Double(y) / Double(h)
            let hill = v > 0.6 + 0.1 * sin(u * 9) ? 0.45 : 1.0
            let wave = 25 * sin(u * 40) * cos(v * 31)
            for a in [0.5 + u * 0.5, 0.9 - v * 0.4, 1 - u * 0.3] { out.append(UInt8(min(255, max(0, a * hill * 200 + wave + grain)))) }
            out.append(255)
        } }
        return out
    }
    static func planes(_ p: [UInt8], _ w: Int, _ h: Int, whole: Bool = false) -> Smaller.Planes {
        var out = Smaller.Planes(w: w, h: h, grey: false, whole: whole)
        // (in strips, as the app fills it)
        for y in stride(from: 0, to: h, by: 64) {
            let rows = min(64, h - y)
            p[(y * w * 4)..<((y + rows) * w * 4)].withUnsafeBufferPointer { out.add($0, rows: rows, stride: w * 4) }
        }
        return out
    }

    func testLooksTheSame() {
        let w = 301, h = 203, p = Self.photo(w, h), a = Self.planes(p, w, h)
        XCTAssertEqual(a.y.count, w * h)
        XCTAssertEqual(a.cb.count, 150 * 101)
        XCTAssertTrue(a.same(as: a))
        // a grain no eye sees
        XCTAssertTrue(a.same(as: Self.planes(p.enumerated().map { $0 % 3 == 0 ? $1 &+ ($1 < 255 ? 1 : 0) : $1 }, w, h)))
        // blocks of eight run together
        var blocks = p
        for y in 0..<h { for x in 0..<w { for c in 0..<3 { blocks[(y * w + x) * 4 + c] = p[((y / 8 * 8) * w + x / 8 * 8) * 4 + c] } } }
        XCTAssertFalse(a.same(as: Self.planes(blocks, w, h)))
        // colours run together, its light kept: seen in a picture that had them whole
        XCTAssertFalse(a.same(as: Self.planes(p, w, h, whole: true)))
    }

    func testWhatAJpegSaysOfItself() {
        // the standard's light table at quality 50, 4:2:0
        let t: [UInt8] = [16, 11, 10, 16, 24, 40, 51, 61, 12, 12, 14, 19, 26, 58, 60, 55, 14, 13, 16, 24, 40, 57, 69, 56, 14, 17, 22, 29, 51, 87, 80, 62,
                          18, 22, 37, 56, 68, 109, 103, 77, 24, 35, 55, 64, 81, 104, 113, 92, 49, 64, 78, 87, 103, 121, 120, 101, 72, 92, 95, 98, 112, 100, 103, 99]
        func jpeg(_ t: [UInt8], _ fine: UInt8) -> Data { Data([0xFF, 0xD8, 0xFF, 0xDB, 0, 67, 0] + t + [0xFF, 0xC0, 0, 17, 8, 0, 9, 0, 9, 3, 1, fine, 0, 2, 0x11, 1, 3, 0x11, 1, 0xFF, 0xDA, 0, 2, 0]) }
        let h = Smaller.JpegHead(jpeg(t, 0x22))
        XCTAssertEqual(h?.quality, 50)
        XCTAssertEqual(h?.whole, false)
        XCTAssertEqual(Smaller.JpegHead(jpeg(t.map { ($0 + 2) / 5 }, 0x11))?.quality, 90)
        XCTAssertEqual(Smaller.JpegHead(jpeg(t, 0x11))?.whole, true)
        XCTAssertNil(Smaller.JpegHead(Data("not one".utf8)))
        XCTAssertTrue(Smaller.hasGainMap(Data("…xmlns:hdrgm:Version…".utf8)))
    }

    // MARK: a PNG

    static func png(_ p: [UInt8], _ w: Int, _ h: Int, colour: UInt8 = 6, extra: [(String, [UInt8])] = []) throws -> Data {
        let px = colour == 6 ? 4 : 3
        var out = SmallerPng.sign
        SmallerPng.chunk("IHDR", [0, 0, UInt8(w >> 8), UInt8(w & 255), 0, 0, UInt8(h >> 8), UInt8(h & 255), 8, colour, 0, 0, 0], &out)
        for (t, d) in extra { SmallerPng.chunk(t, d, &out) }
        let raw = SmallerPng.filtered(p, row: w * px, px: px, rows: h, pick: false)
        SmallerPng.chunk("IDAT", try XCTUnwrap(Flate.pack(raw)), &out)
        SmallerPng.chunk("IEND", [], &out)
        return Data(out)
    }
    /// a PNG's pixels as four bytes each, whatever it was packed as
    static func pixels(_ d: Data) throws -> [UInt8] {
        let b = [UInt8](d)
        var i = 8, idat: [UInt8] = [], list: [UInt8] = [], clear: [UInt8] = [], hd: [UInt8] = []
        while i < b.count {
            let n = Int(b[i]) << 24 | Int(b[i + 1]) << 16 | Int(b[i + 2]) << 8 | Int(b[i + 3]), body = Array(b[i + 8..<i + 8 + n])
            switch String(decoding: b[i + 4..<i + 8], as: UTF8.self) {
            case "IHDR": hd = body
            case "PLTE": list = body
            case "tRNS": clear = body
            case "IDAT": idat += body
            default: break
            }
            i += 12 + n
        }
        let w = Int(hd[2]) << 8 | Int(hd[3]), h = Int(hd[6]) << 8 | Int(hd[7]), depth = Int(hd[8]), parts = [2: 3, 3: 1, 6: 4][hd[9]] ?? 1
        let row = (w * parts * depth + 7) / 8
        let raw = try XCTUnwrap(Flate.unpack(idat[...], most: 1 << 26)), p = try XCTUnwrap(Flate.unfilter(raw, row: row, px: max(1, parts * depth / 8), rows: h))
        var out: [UInt8] = []
        for y in 0..<h { for x in 0..<w {
            if parts == 1 {
                let n = Int(p[y * row + x * depth / 8]) >> (8 - depth - x * depth % 8) & (1 << depth - 1)
                out += list[n * 3..<n * 3 + 3]
                out.append(n < clear.count ? clear[n] : 255)
            } else {
                out += p[y * row + x * parts..<y * row + x * parts + 3]
                out.append(parts == 4 ? p[y * row + x * 4 + 3] : 255)
            }
        } }
        return out
    }

    func testAPngComesBackPixelForPixel() throws {
        // a few flat colours, some see-through; many colours, see-through; a photo, solid
        let w = 200, h = 120
        var flat: [UInt8] = [], many: [UInt8] = []
        for y in 0..<h { for x in 0..<w {
            flat += [UInt8(x / 50 * 50), UInt8(y / 40 * 40), 90, x < 40 ? 0 : 255]
            many += [UInt8(x), UInt8(y), UInt8((x + y) % 256), UInt8(255 - x / 4)]
        } }
        for (name, p) in [("flat", flat), ("many", many), ("photo", Self.photo(w, h))] {
            let was = try Self.png(p, w, h, extra: [("eXIf", [77, 77, 0, 42]), ("sBIT", [8, 8, 8, 8])])
            let out = try XCTUnwrap(SmallerPng.pack(was), name)
            XCTAssertLessThan(out.count, was.count, name)
            XCTAssertEqual(try Self.pixels(out), p, name)
            XCTAssertNotNil(out.range(of: Data("eXIf".utf8)), "its details stay: \(name)")
        }
        // done again there is nothing left to take
        let once = try XCTUnwrap(SmallerPng.pack(Self.png(many, w, h)))
        let twice = try SmallerPng.pack(once)
        XCTAssertFalse(twice.map { Smaller.worth(before: once.count, after: $0.count) } ?? false)
    }

    func testAPngThatMovesIsLeft() throws {
        let p = Self.photo(40, 30)
        XCTAssertThrowsError(try SmallerPng.pack(Self.png(p, 40, 30, extra: [("acTL", [0, 0, 0, 2, 0, 0, 0, 0])])))
        XCTAssertNil(try SmallerPng.pack(Data("not a picture at all, only some words that go on for a while longer".utf8)))
    }

    // MARK: a PDF

    /// a page with words, a form box with a script, and a picture (raw pixels); `packed`: its catalog in a stream of objects, as newer writers do
    static func pdf(packed: Bool) throws -> Data {
        let w = 160, h = 110, photo = photo(w, h)
        var rgb: [UInt8] = []
        for i in 0..<w * h { rgb += photo[i * 4..<i * 4 + 3] }
        var out = Array("%PDF-1.5\n%\u{E9}\n".utf8), at: [Int: Int] = [:]
        func obj(_ n: Int, _ head: String, _ body: [UInt8]? = nil) {
            at[n] = out.count
            out += Array("\(n) 0 obj\n\(head)\n".utf8)
            if let body { out += Array("stream\n".utf8); out += body; out += Array("\nendstream\n".utf8) }
            out += Array("endobj\n".utf8)
        }
        let cat = "<</Type/Catalog/Pages 2 0 R/AcroForm<</Fields[7 0 R]/CO[7 0 R]>>>>", pages = "<</Type/Pages/Kids[3 0 R]/Count 1>>"
        obj(3, "<</Type/Page/Parent 2 0 R/MediaBox[0 0 595 842]/Contents 4 0 R/Annots[7 0 R]/Resources<</XObject<</P 5 0 R>>/Font<</F 8 0 R>>>>>>")
        let words = Array((String(repeating: "% plain words\n", count: 60) + "BT /F 18 Tf 50 700 Td (Lab report) Tj ET q 500 0 0 340 40 300 cm /P Do Q").utf8)
        obj(4, "<</Length \(words.count)>>", words)
        obj(5, "<</Type/XObject/Subtype/Image/Width \(w)/Height \(h)/ColorSpace/DeviceRGB/BitsPerComponent 8/Length 6 0 R>>", rgb)
        obj(6, "\(rgb.count)")
        obj(7, "<</Type/Annot/Subtype/Widget/FT/Tx/T(Total)/Rect[50.12345 50 200 80]/AA<</C<</S/JavaScript/JS(AFSimple_Calculate\\(\"SUM\"\\);)>>>>>>")
        obj(8, "<</Type/Font/Subtype/Type1/BaseFont/Helvetica>>")
        // what an earlier save left behind
        obj(9, "(\(String(repeating: "old ", count: 100)))")
        if !packed {
            obj(1, cat); obj(2, pages)
            let start = out.count
            var s = "xref\n0 9\n0000000000 65535 f \n"
            for n in 1...8 { s += String(format: "%010d", at[n] ?? 0) + " 00000 n \n" }
            out += Array("\(s)trailer\n<</Size 9/Root 1 0 R>>\nstartxref\n\(start)\n%%EOF\n".utf8)
            return Data(out)
        }
        let nums = "1 0 2 \(cat.count + 1) "
        obj(10, "<</Type/ObjStm/N 2/First \(nums.count)/Length \(nums.count + cat.count + 1 + pages.count)>>", Array((nums + cat + " " + pages).utf8))
        let start = out.count
        var t: [UInt8] = [0, 0, 0, 0, 0]
        func three(_ v: Int) -> [UInt8] { [UInt8(v >> 16), UInt8(v >> 8 & 255), UInt8(v & 255)] }
        for n in 1...11 {
            if n < 3 { t += [2] + three(10) + [UInt8(n - 1)] } else if n == 9 { t += [0, 0, 0, 0, 0] } else { t += [1] + three(n == 11 ? start : at[n] ?? 0) + [0] }
        }
        obj(11, "<</Type/XRef/Size 12/W[1 3 1]/Root 1 0 R/Length \(t.count)>>", t)
        out += Array("startxref\n\(start)\n%%EOF\n".utf8)
        return Data(out)
    }

    func testAPdfKeepsEverythingButItsPicturesWeight() throws {
        for packed in [false, true] {
            let was = try Self.pdf(packed: packed)
            var asked: [SmallerPdf.Level?] = []
            let made = try SmallerPdf.smaller(was, most: nil) { p, level in
                asked.append(level)
                XCTAssertEqual([p.w, p.h, p.parts, p.bytes.count], [160, 110, 3, 160 * 110 * 3])
                return .init(jpeg: Data([0xFF, 0xD8] + [UInt8](repeating: 7, count: 900)), w: 160, h: 110)
            }
            guard case .new(let d, 1) = made else { return XCTFail("nothing made (\(packed)): \(made)") }
            XCTAssertEqual(asked, [nil])
            for s in ["/AA<</C<</S/JavaScript/JS(AFSimple_Calculate\\(\"SUM\"\\);)", "/Rect[50.12345 50 200 80]", "/CO[7 0 R]", "/BaseFont/Helvetica"] {
                XCTAssertNotNil(d.range(of: Data(s.utf8)), "\(s) stays as it was written (\(packed))")
            }
            XCTAssertNil(d.range(of: Data("old old".utf8)), "what nothing points to is gone")
            // it reads back: the same objects, at their new places, the page's words packed
            let f = try SmallerPdf.File([UInt8](d))
            XCTAssertEqual(f.value(.ref(1, 0))?.dict?["Type"]?.name, "Catalog")
            XCTAssertEqual(f.value(.ref(2, 0))?.dict?["Count"]?.number, 1)
            XCTAssertEqual(f.value(.ref(5, 0))?.dict?["Filter"]?.name, "DCTDecode")
            XCTAssertEqual(f.value(.ref(5, 0))?.dict?["Length"]?.number, 902)
            XCTAssertEqual(f.value(.ref(4, 0))?.dict?["Filter"]?.name, "FlateDecode")
            // and again there is nothing left
            XCTAssertEqual(try SmallerPdf.smaller(d, most: nil) { _, _ in nil }, .none(.same, after: d.count))
        }
    }

    func testAPdfUnderASize() throws {
        let was = try Self.pdf(packed: false)
        let lighter: (SmallerPdf.Picture, SmallerPdf.Level?) -> SmallerPdf.Lighter? = { _, l in .init(jpeg: Data(count: (l?.side ?? 4000) * 5), w: 80, h: 55) }
        guard case .new(let d, 1) = try SmallerPdf.smaller(was, most: 10_000, lighter: lighter) else { return XCTFail("it fits") }
        XCTAssertLessThanOrEqual(d.count, 10_000)
        XCTAssertGreaterThan(d.count, 8_000, "the first step that fits, not the least")
        guard case .none(.cant, let least) = try SmallerPdf.smaller(was, most: 1_000, lighter: lighter) else { return XCTFail("it can't") }
        XCTAssertTrue(least > 1_000 && least < 10_000)
    }

    func testAPdfThatIsLeftAlone() throws {
        let was = try Self.pdf(packed: false)
        func with(_ a: String, _ b: String) -> Data { var d = was; d.replaceSubrange(d.range(of: Data(a.utf8), options: .backwards)!, with: Data(b.utf8)); return d }
        func problem(_ d: Data) -> SmallerPdf.Problem? { do { _ = try SmallerPdf.smaller(d, most: nil) { _, _ in nil }; return nil } catch { return error as? SmallerPdf.Problem } }
        XCTAssertEqual(problem(with("/Size 9", "/Encrypt 8 0 R/Size 9")), .locked)
        XCTAssertEqual(problem(with("/Size 9", "/ByteRange[0 1 2 3]/Size 9")), .signed)
        XCTAssertEqual(problem(with("startxref\n", "startxref\n7")), .odd)
        XCTAssertEqual(problem(Data("%PDF-1.4 and then nothing that a reader could make sense of".utf8)), .odd)
    }
}
