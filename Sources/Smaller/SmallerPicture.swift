import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers
import NexusCore

/// A picture made smaller with ImageIO: a PNG pixel for pixel (NexusCore's SmallerPng), a JPEG or HEIC at the lowest quality that still
/// measures as the same picture, or the best that is under a size. The picture is decoded once and kept while its qualities are tried;
/// its light and colours are read off it a strip at a time.
enum SmallerPicture {
    typealias Failure = SmallerWork.Failure

    static func make(_ data: Data, most: Int?, said: SmallerSaid) throws -> SmallerWork.Made {
        guard let src = CGImageSourceCreateWithData(data as CFData, nil), let id = CGImageSourceGetType(src), let type = UTType(id as String) else {
            throw Failure("This picture couldn’t be read.")
        }
        let props = (CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any]) ?? [:]

        if type.conforms(to: .png) || type.conforms(to: .bmp) {
            let png = type.conforms(to: .png) ? data : try png(decoded(src))
            var least: Data? = png.count < data.count ? png : nil
            do {
                if let p = try SmallerPng.pack(png, said: { try said($0 * (most == nil ? 0.95 : 0.5), "Packing it tighter, every pixel kept…", nil) }), p.count < least?.count ?? .max { least = p }
            } catch SmallerPng.Problem.moves { throw Failure("A picture that moves can’t be made smaller here yet.") }
            if let least, most.map({ least.count <= $0 }) ?? Smaller.worth(before: data.count, after: least.count) {
                var out = Smaller.Out(made: nil, before: data.count, after: least.count)
                out.exact = true
                return .new(.init(data: least, ext: "png", out: out))
            }
            guard let most else { return .none(.same, after: data.count) }
            return try under(src, data, props, .jpeg, most, said)
        }
        if type.conforms(to: .jpeg) {
            let head = Smaller.JpegHead(data)
            if let head, head.parts != 1, head.parts != 3 { throw Failure("This photo is in print colours (CMYK), which would change: it was left as it is.") }
            if let most { return try under(src, data, props, .jpeg, most, said) }
            guard let bright = brighter(src, data) else { return .none(.hdr, after: data.count) }
            TestHooks.smallerNote("source \(data.count) B, quality \(head?.quality ?? -1), 4:4:4 \(head?.whole ?? false), layers \(bright.count)")
            if let head, head.quality <= Smaller.done { return .none(.same, after: data.count) }
            return try same(src, data, props, .jpeg, whole: head?.whole ?? false, bright, said)
        }
        if type.conforms(to: .heic) || type.conforms(to: .heif) {
            if let most { return try under(src, data, props, .heic, most, said) }
            guard let bright = brighter(src, data) else { return .none(.hdr, after: data.count) }
            let w = props[kCGImagePropertyPixelWidth] as? Int ?? 0, h = props[kCGImagePropertyPixelHeight] as? Int ?? 0
            if w * h > 0, Double(data.count) * 8 / Double(w * h) <= Smaller.heicDone { return .none(.same, after: data.count) }
            return try same(src, data, props, .heic, whole: false, bright, said)
        }
        if type.conforms(to: .webP) {
            if CGImageSourceGetCount(src) > 1 { throw Failure("A picture that moves can’t be made smaller here yet.") }
            guard let most else { return .none(.same, after: data.count) }
            return try under(src, data, props, .jpeg, most, said)
        }
        throw Failure("This kind of picture can’t be made smaller here yet.")
    }

    // MARK: the two ways

    /// the lowest quality that still measures as the same picture
    private static func same(_ src: CGImageSource, _ data: Data, _ props: [CFString: Any], _ to: UTType, whole: Bool, _ bright: [Layer], _ said: SmallerSaid) throws -> SmallerWork.Made {
        let img = try decoded(src)
        guard let was = planes(img, whole: whole) else { throw Failure("This picture couldn’t be read.") }
        var n = 0
        let r = try Smaller.lightest(low: 60) { q in
            n += 1
            try said(min(0.95, 0.1 + 0.14 * Double(n)), "Finding the smallest that looks the same…", nil)
            return try autoreleasepool { try tried(src, img, was, q, to, props, bright) }
        }
        guard let r, Smaller.worth(before: data.count, after: r.data.count) else { return .none(.same, after: data.count) }
        // (only handed over when the copy really has the layer: an HDR photo never comes out an ordinary one)
        if !bright.isEmpty {
            guard let made = CGImageSourceCreateWithData(r.data as CFData, nil), let kept = brighter(made, r.data), !kept.isEmpty else { return .none(.hdr, after: data.count) }
        }
        return .new(.init(data: r.data, ext: to == .heic ? "heic" : "jpg", out: .init(made: nil, before: data.count, after: r.data.count)))
    }

    /// one quality written, and whether it still is the same picture. ImageIO's numbers aren't the laptop's encoder's, so a JPEG's own
    /// table says whether it went under the lowest quality allowed.
    private static func tried(_ src: CGImageSource?, _ img: CGImage, _ was: Smaller.Planes, _ q: Int, _ to: UTType, _ props: [CFString: Any], _ bright: [Layer] = []) throws -> (data: Data, same: Bool) {
        let d = try encoded(img, Double(q) / 100, to, props, bright)
        TestHooks.smallerNote("q\(q): \(d.count) B, table \(Smaller.JpegHead(d)?.quality ?? -1)")
        if let src, q == 77, !bright.isEmpty { TestHooks.smallerNote(apart(src, img, was, q, to, props, bright)) }
        if try reads(d, was, q, to) { return (d, true) }
        // (a layer handed over by itself can spoil the picture under it, as the UI check showed: then ImageIO copies both from the file.
        // Either copy is only taken when it reads back as the same picture)
        if let src, !bright.isEmpty, let c = copied(src, Double(q) / 100, to), try reads(c, was, q, to) { return (c, true) }
        return (d, false)
    }

    /// whether a copy just written reads back as the same picture
    private static func reads(_ d: Data, _ was: Smaller.Planes, _ q: Int, _ to: UTType) throws -> Bool {
        if to == .jpeg, let h = Smaller.JpegHead(d), h.quality < Smaller.floor { return false }
        guard let s = CGImageSourceCreateWithData(d as CFData, nil), let back = planes(try decoded(s), whole: was.whole) else { return false }
        let alike = was.same(as: back)
        // (the light of eight bands, top to bottom, on each side: which one is wrong, and where)
        func bands(_ y: [UInt8]) -> [Int] { (0..<8).map { i in let part = y[y.count * i / 8..<y.count * (i + 1) / 8]; return part.reduce(0) { $0 + Int($1) } / max(1, part.count) } }
        TestHooks.smallerNote("q\(q) same \(alike), light \(Smaller.alike(was.w, was.h, was.y, back.y)), bands \(bands(was.y))/\(bands(back.y))")
        return alike
    }

    /// For the UI check, when an HDR photo doesn't measure as the same: the copy written with and without the photo's details and its
    /// layer, and what is read back of each (its size, colours, and the light of a 4 x 4 grid), to tell which of them it is.
    private static func apart(_ src: CGImageSource, _ img: CGImage, _ was: Smaller.Planes, _ q: Int, _ to: UTType, _ props: [CFString: Any], _ bright: [Layer]) -> String {
        func grid(_ p: Smaller.Planes) -> [Int] {
            (0..<16).map { (i: Int) -> Int in
                var sum = 0, n = 0
                for y in stride(from: p.h * (i / 4) / 4, to: p.h * (i / 4 + 1) / 4, by: 3) {
                    for x in stride(from: p.w * (i % 4) / 4, to: p.w * (i % 4 + 1) / 4, by: 3) { sum += Int(p.y[y * p.w + x]); n += 1 }
                }
                return sum / max(1, n)
            }
        }
        func kind(_ i: CGImage) -> String { "\(i.width)x\(i.height), \(i.bitsPerPixel) bits, alpha \(i.alphaInfo.rawValue), \(i.colorSpace?.name as String? ?? "?")" }
        var out = "source \(kind(img)), grid \(grid(was))"
        // (and what the layer read from the file is made of, so a fault in handing it over can be told from one in writing it)
        let parts = bright.first.map { (l: Layer) -> String in
            let d = l.info as NSDictionary
            let size = (d[kCGImageAuxiliaryDataInfoData as String] as? Data)?.count ?? -1
            return "\(d.allKeys), \(size) B, \(String(describing: d[kCGImageAuxiliaryDataInfoDataDescription as String]))"
        } ?? "none"
        out += "; layer's parts: \(parts)"
        let plain: [Layer] = bright.map { l in
            var d = (l.info as? [CFString: Any]) ?? [:]
            d[kCGImageAuxiliaryDataInfoMetadata] = nil
            return (l.kind, d as CFDictionary)
        }
        let ways: [(String, () throws -> Data?)] = [
            ("bare", { try encoded(img, Double(q) / 100, to, [:]) }),
            ("details", { try encoded(img, Double(q) / 100, to, props) }),
            ("layer", { try encoded(img, Double(q) / 100, to, [:], bright) }),
            ("layer without its metadata", { try encoded(img, Double(q) / 100, to, [:], plain) }),
            ("layer at quality 1", { try encoded(img, 1, to, [:], bright) }),
            ("copied from the file", { copied(src, Double(q) / 100, to) }),
        ]
        for (name, make) in ways {
            guard let d = try? make(), let s = CGImageSourceCreateWithData(d as CFData, nil),
                  let i = try? decoded(s), let back = planes(i, whole: was.whole), back.w == was.w, back.h == was.h else { out += "; \(name): unread"; continue }
            out += "; \(name): \(d.count) B, \(kind(i)), same \(was.same(as: back)), grid \(grid(back))"
        }
        return out
    }

    /// the best no bigger than `most`; a picture with see-through parts stays a PNG
    private static func under(_ src: CGImageSource, _ data: Data, _ props: [CFString: Any], _ to: UTType, _ most: Int, _ said: SmallerSaid) throws -> SmallerWork.Made {
        var img: CGImage? = try decoded(src)
        let long = max(img?.width ?? 0, img?.height ?? 0), clear = to != .heic && (img.map(seeThrough) ?? false)
        var now = 0, size = (0, 0), n = 0
        // (the whole picture is let go before a smaller one is made; the smaller ones are read from the file, not from it)
        func at(_ side: Int?) throws -> CGImage {
            if (side ?? 0) != now || img == nil {
                img = nil
                img = try side.map { try scaled(src, $0) } ?? decoded(src)
                now = side ?? 0
            }
            guard let i = img else { throw Failure("This picture couldn’t be read.") }
            size = (i.width, i.height)
            return i
        }
        func step(_ side: Int?) throws {
            n += 1
            try said(min(0.95, 0.2 + 0.06 * Double(n)), side != nil ? "Fewer pixels, until it fits…" : "Finding the best that fits…", nil)
        }
        let fit: Smaller.Fit = clear
            ? try Smaller.fitClear(long: long, most: most) { side in
                try step(side)
                return try autoreleasepool { let p = try png(at(side)); return try SmallerPng.pack(p) ?? p }
            }
            : try Smaller.fit(long: long, most: most) { side, q in
                try step(side)
                return try autoreleasepool { try encoded(at(side), Double(q) / 100, to, side == nil ? props : withoutSize(props)) }
            }
        switch fit {
        case .cant(let least): return .none(.cant, after: least)
        case .made(let d, let side):
            var out = Smaller.Out(made: nil, before: data.count, after: d.count)
            if side != nil {
                // (as it is seen: a photo taken upright is kept lying down with a note to turn it)
                let turned = !clear && (props[kCGImagePropertyOrientation] as? Int ?? 1) > 4
                (out.w, out.h) = turned ? (size.1, size.0) : size
            }
            return .new(.init(data: d, ext: clear ? "png" : to == .heic ? "heic" : "jpg", out: out))
        }
    }

    // MARK: a picture inside a PDF

    static func inPdf(_ p: SmallerPdf.Picture, _ level: SmallerPdf.Level?) throws -> SmallerPdf.Lighter? {
        let head = p.isJpeg ? Smaller.JpegHead(p.bytes) : nil
        if p.isJpeg {
            guard let head, head.parts == p.parts else { return nil }
            if level == nil, head.quality <= Smaller.done { return nil }
        }
        // (the PDF says what its numbers mean as colours: they go through as they are, under no profile of their own)
        let space = p.parts == 1 ? CGColorSpaceCreateDeviceGray() : CGColorSpaceCreateDeviceRGB()
        var img: CGImage?
        if p.isJpeg {
            guard let s = CGImageSourceCreateWithData(p.bytes as CFData, nil), let i = try? decoded(s), i.colorSpace?.numberOfComponents == p.parts else { return nil }
            img = i.copy(colorSpace: space)
        } else if let give = CGDataProvider(data: p.bytes as CFData) {
            img = CGImage(width: p.w, height: p.h, bitsPerComponent: 8, bitsPerPixel: 8 * p.parts, bytesPerRow: p.w * p.parts, space: space,
                          bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue), provider: give, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
        }
        guard var img, img.width == p.w, img.height == p.h else { return nil }
        guard let level else {
            guard let was = planes(img, whole: head?.whole ?? true), let r = try Smaller.lightest(low: 60, make: { q in try autoreleasepool { try tried(nil, img, was, q, .jpeg, [:]) } }),
                  Smaller.JpegHead(r.data)?.parts == p.parts else { return nil }
            return .init(jpeg: r.data, w: p.w, h: p.h)
        }
        let long = max(p.w, p.h)
        if long > level.side {
            let k = Double(level.side) / Double(long), w = max(1, Int((Double(p.w) * k).rounded())), h = max(1, Int((Double(p.h) * k).rounded()))
            let info = p.parts == 1 ? CGImageAlphaInfo.none.rawValue : CGImageAlphaInfo.noneSkipLast.rawValue
            guard let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: info) else { return nil }
            c.interpolationQuality = .high
            c.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
            guard let small = c.makeImage() else { return nil }
            img = small
        }
        let d = try encoded(img, Double(level.quality) / 100, .jpeg, [:])
        guard Smaller.JpegHead(d)?.parts == p.parts else { return nil }
        return .init(jpeg: d, w: img.width, h: img.height)
    }

    // MARK: ImageIO

    /// the first picture, its pixels unpacked now and kept while it is
    static func decoded(_ src: CGImageSource) throws -> CGImage {
        guard let i = CGImageSourceCreateImageAtIndex(src, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary) else { throw Failure("This picture couldn’t be read.") }
        return i
    }
    /// the same with its longer side `side`, read small from the file; still lying as it was kept, so its turn stays true
    private static func scaled(_ src: CGImageSource, _ side: Int) throws -> CGImage {
        let o: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: side,
                                  kCGImageSourceCreateThumbnailWithTransform: false, kCGImageSourceShouldCacheImmediately: true]
        guard let i = CGImageSourceCreateThumbnailAtIndex(src, 0, o as CFDictionary) else { throw Failure("This picture couldn’t be read.") }
        return i
    }
    /// with the photo's own details (how it turns, when and where it was taken); its colour profile goes with the picture
    static func encoded(_ img: CGImage, _ quality: Double, _ to: UTType, _ props: [CFString: Any], _ bright: [Layer] = []) throws -> Data {
        let out = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(out, to.identifier as CFString, 1, nil) else { throw Failure("The smaller picture couldn’t be written.") }
        var o = props
        o[kCGImageDestinationLossyCompressionQuality] = quality
        if to == .jpeg {
            var j = (o[kCGImagePropertyJFIFDictionary] as? [CFString: Any]) ?? [:]
            j[kCGImagePropertyJFIFIsProgressive] = true
            o[kCGImagePropertyJFIFDictionary] = j
        }
        CGImageDestinationAddImage(dest, img, o as CFDictionary)
        for l in bright { CGImageDestinationAddAuxiliaryDataInfo(dest, l.kind, l.info) }
        guard CGImageDestinationFinalize(dest) else { throw Failure("The smaller picture couldn’t be written.") }
        return out as Data
    }
    /// the picture and its gain map as ImageIO copies them from the file, at this quality, with the photo's own details
    private static func copied(_ src: CGImageSource, _ quality: Double, _ to: UTType) -> Data? {
        let out = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(out, to.identifier as CFString, 1, nil) else { return nil }
        let o: [CFString: Any] = [kCGImageDestinationLossyCompressionQuality: quality, kCGImageDestinationPreserveGainMap: true]
        CGImageDestinationAddImageFromSource(dest, src, 0, o as CFDictionary)
        return CGImageDestinationFinalize(dest) ? out as Data : nil
    }
    private static func png(_ img: CGImage) throws -> Data {
        let out = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(out, UTType.png.identifier as CFString, 1, nil) else { throw Failure("The smaller picture couldn’t be written.") }
        CGImageDestinationAddImage(dest, img, nil)
        guard CGImageDestinationFinalize(dest) else { throw Failure("The smaller picture couldn’t be written.") }
        return out as Data
    }
    private static func withoutSize(_ props: [CFString: Any]) -> [CFString: Any] {
        var p = props
        if var e = p[kCGImagePropertyExifDictionary] as? [CFString: Any] {
            e[kCGImagePropertyExifPixelXDimension] = nil
            e[kCGImagePropertyExifPixelYDimension] = nil
            p[kCGImagePropertyExifDictionary] = e
        }
        return p
    }

    /// the second layer an iPhone photo has, which brightens it on an HDR screen (its gain map), as the file keeps it
    typealias Layer = (kind: CFString, info: CFDictionary)

    /// that layer, to be written into the copy as it is: empty for an ordinary photo; nil for one whose HDR can't be carried over (kept
    /// in HDR colours, or a layer ImageIO doesn't read)
    private static func brighter(_ src: CGImageSource, _ data: Data) -> [Layer]? {
        // (Apple's own first; a photo with both says the same thing twice)
        var kinds: [CFString] = [kCGImageAuxiliaryDataTypeHDRGainMap]
        if #available(iOS 18.0, *) { kinds.append(kCGImageAuxiliaryDataTypeISOGainMap) }
        for k in kinds {
            if let info = CGImageSourceCopyAuxiliaryDataInfoAtIndex(src, 0, k) { return [(k, info)] }
        }
        if Smaller.hasGainMap(data) { return nil }
        // (asked of the file, not of a decoded picture: its colours are known without its pixels)
        guard let i = CGImageSourceCreateImageAtIndex(src, 0, [kCGImageSourceShouldCache: false] as CFDictionary), let s = i.colorSpace else { return [] }
        return CGColorSpaceUsesITUR_2100TF(s) ? nil : []
    }

    // MARK: its pixels, a strip at a time

    /// rows of the picture in its own colours, top first: `use(rows, how many, bytes a row)`; false when it can't be drawn
    private static func strips(_ img: CGImage, grey: Bool, clear: Bool, _ use: (UnsafeBufferPointer<UInt8>, Int, Int) -> Bool) -> Bool {
        let w = img.width, h = img.height, tall = 512
        var space: CGColorSpace = grey ? CGColorSpaceCreateDeviceGray() : CGColorSpaceCreateDeviceRGB()
        if let own = img.colorSpace, own.model == (grey ? .monochrome : .rgb), own.supportsOutput { space = own }
        let info: UInt32 = grey ? CGImageAlphaInfo.none.rawValue : clear ? CGImageAlphaInfo.premultipliedLast.rawValue : CGImageAlphaInfo.noneSkipLast.rawValue
        guard let c = CGContext(data: nil, width: w, height: min(tall, h), bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: info), let mem = c.data else { return false }
        c.setBlendMode(.copy)
        c.interpolationQuality = .none
        for y in stride(from: 0, to: h, by: tall) {
            let rows = min(tall, h - y)
            // (the whole picture, moved so that row y lands on top, and the rest cut off: a context's first row in memory is its top
            // one, and its zero is at the bottom. Pieces cut out with `cropping` measured as mostly black on one side of a JPEG)
            c.draw(img, in: CGRect(x: 0, y: c.height + y - h, width: w, height: h))
            let p = UnsafeBufferPointer(start: mem.assumingMemoryBound(to: UInt8.self), count: c.bytesPerRow * rows)
            if !use(p, rows, c.bytesPerRow) { return true }
        }
        return true
    }
    private static func planes(_ img: CGImage, whole: Bool) -> Smaller.Planes? {
        let grey = img.colorSpace?.model == .monochrome
        var out = Smaller.Planes(w: img.width, h: img.height, grey: grey, whole: whole)
        let ok = strips(img, grey: grey, clear: false) { p, rows, stride in out.add(p, rows: rows, stride: stride); return true }
        return ok ? out : nil
    }
    private static func seeThrough(_ img: CGImage) -> Bool {
        switch img.alphaInfo {
        case .none, .noneSkipFirst, .noneSkipLast: return false
        default: break
        }
        var found = false
        _ = strips(img, grey: false, clear: true) { p, rows, stride in
            for r in 0..<rows { for x in 0..<img.width where p[r * stride + x * 4 + 3] < 255 { found = true; return false } }
            return true
        }
        return found
    }
}
