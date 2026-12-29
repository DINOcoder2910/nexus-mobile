import Foundation

/// Make smaller: a picture, a film or a PDF made into a smaller file beside it ("name (smaller).ext"), for WhatsApp, email and the
/// portals that take only so much. The original is never written to. What is decided without a screen or Apple's encoders is here, with
/// the laptop's numbers and words (nexus desktop/src/smaller, desktop/backend/src/smaller.rs); the work is in Sources/Smaller.
public enum Smaller {
    public enum Kind: Equatable, Sendable { case picture, film, pdf }

    static let films: Set<String> = ["mp4", "mov", "m4v"]
    static let pictures: Set<String> = ["png", "jpg", "jpeg", "jfif", "heic", "heif", "bmp", "webp"]
    static let pictureTypes: Set<String> = ["public.png", "public.jpeg", "public.heic", "public.heif", "com.microsoft.bmp", "org.webmproject.webp"]

    /// What a file is by its name, or (a shared picture or PDF whose name has no ending) its type; nil for one that can't be made smaller.
    /// A film goes by its ending alone: the share sheet calls a film a sound, and a sound isn't one.
    public static func kind(name: String, type: String? = nil) -> Kind? {
        let ext = (name as NSString).pathExtension.lowercased()
        if films.contains(ext) { return .film }
        if pictures.contains(ext) { return .picture }
        if ext == "pdf" { return .pdf }
        guard ext.isEmpty, let t = type?.lowercased() else { return nil }
        if t == "com.adobe.pdf" { return .pdf }
        return pictureTypes.contains(t) ? .picture : nil
    }

    // MARK: the choices

    /// a size offered, in megabytes (a million bytes, the stricter kind), and what takes it
    public struct Size: Equatable, Sendable, Identifiable {
        public let mb: Double
        public let takes: String?
        public var id: Double { mb }
        public var label: String { "Under \(Smaller.plain(mb)) MB" + (takes.map { " (\($0))" } ?? "") }
    }
    public static let sizes: [Size] = [Size(mb: 5, takes: nil), Size(mb: 10, takes: nil), Size(mb: 16, takes: "WhatsApp"), Size(mb: 25, takes: "email")]

    /// the megabytes typed ("0.6", "0,6"), nil when that is no size
    public static func typed(_ s: String) -> Double? {
        let t = s.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
        guard let n = Double(t), n.isFinite, n > 0, n < 1e6 else { return nil }
        return n
    }
    public static func bytes(_ mb: Double) -> Int { Int((mb * 1e6).rounded()) }
    static func plain(_ mb: Double) -> String { mb == mb.rounded() ? String(Int(mb)) : String(mb) }

    // MARK: what came of it

    public enum Why: String, Equatable, Sendable { case same, under, cant, hdr }

    public struct Out: Equatable, Sendable {
        /// the new file's name; nil when none was made (`why`)
        public var made: String?
        public var before: Int
        /// the new file's bytes; for `cant` the smallest it could be
        public var after: Int
        public var why: Why?
        /// nothing lost at all
        public var exact = false
        /// with fewer pixels, or pictures a second
        public var w: Int?
        public var h: Int?
        public var fps: Int?
        /// a PDF's pictures made lighter
        public var pictures: Int?
        public init(made: String?, before: Int, after: Int, why: Why? = nil) { self.made = made; self.before = before; self.after = after; self.why = why }
        public static func none(_ why: Why, before: Int, after: Int? = nil) -> Out { Out(made: nil, before: before, after: after ?? before, why: why) }
        public var percentOff: Int { before > 0 ? Int(((1 - Double(after) / Double(before)) * 100).rounded()) : 0 }
    }

    /// less than a twentieth off is not worth a second file
    public static func worth(before: Int, after: Int) -> Bool { after * 100 < before * 95 }

    /// a size against the limit given, in the same megabytes
    public static func mb(_ n: Int) -> String {
        if n < 999_500 { return "\(max(1, Int((Double(n) / 1000).rounded()))) KB" }
        let m = Double(n) / 1e6
        if m >= 99.95 { return "\(Int(m.rounded())) MB" }
        let s = String(format: "%.1f", m)
        return (s.hasSuffix(".0") ? String(s.dropLast(2)) : s) + " MB"
    }

    public static func left(_ seconds: Double) -> String { seconds < 60 ? "less than a minute left" : "about \(Int((seconds / 60).rounded())) min left" }

    /// how it compares, honestly: nothing lost, or looks the same, or what it gave up
    public static func howGood(_ kind: Kind, mb: Double?, _ o: Out) -> String {
        if kind == .pdf {
            guard let n = o.pictures, n > 0 else { return "Packed tighter: nothing in it was lost." }
            return mb == nil ? "Its words and pages are untouched, and its pictures look the same." : "Its words and pages are untouched; its pictures are lighter."
        }
        if o.exact { return "Every pixel is the same." }
        var less: [String] = []
        if let w = o.w, let h = o.h { less.append("\(w) × \(h)") }
        if let f = o.fps { less.append("\(f) pictures a second") }
        if !less.isEmpty { return "The best that fits: \(less.joined(separator: ", "))." }
        return mb == nil ? "It looks the same, at the same size on screen." : "The best quality that fits, with all its pixels."
    }

    public static func whyNot(mb: Double?, _ o: Out) -> String {
        let most = plain(mb ?? 0)
        switch o.why {
        case .under: return "It is already under \(most) MB (\(Self.mb(o.before)))."
        case .cant: return "It can’t be under \(most) MB and still be usable. The smallest it could be is about \(Self.mb(o.after))."
        case .hdr: return "It is in HDR, and a smaller copy would lose that, so it was left as it is. Under a size makes an ordinary copy."
        default: return "Already as small as it gets without losing quality."
        }
    }

    // MARK: its name

    /// "name (smaller).ext", or "(smaller 2)" and so on: the first one that isn't taken
    public static func beside(_ name: String, ext: String, taken: (String) -> Bool) -> String? {
        var stem = (name as NSString).deletingPathExtension
        if stem.hasSuffix(" (smaller)") { stem = String(stem.dropLast(10)) }
        for n in 1..<1000 {
            let s = n == 1 ? "\(stem) (smaller).\(ext)" : "\(stem) (smaller \(n)).\(ext)"
            if !taken(s) { return s }
        }
        return nil
    }
    /// the file's own spelling of its ending kept ("IMG_1.JPG", "scan.jpeg") when the new file is the same kind
    public static func ending(_ name: String, _ ext: String) -> String {
        let own = (name as NSString).pathExtension, o = own.lowercased()
        if o == ext || (ext == "jpg" && ["jpeg", "jfif"].contains(o)) || (ext == "heic" && o == "heif") { return own }
        return ext
    }

    // MARK: finding the quality

    /// the lowest JPEG quality (as its table tells it) Keep the quality goes to, however alike the numbers say the two are
    public static let floor = 82
    public static let top = 95
    /// a photo saved at this or less has given up what no eye sees already: once more, and each time after, it would show
    public static let done = 90
    /// a HEIC doesn't tell its quality: at this many bits a pixel or less it is taken as saved small already
    public static let heicDone = 1.0
    /// fewer pixels than this on the longer side is no use to anyone reading or looking at it
    public static let leastSide = 800

    /// The lowest quality from `low` to `top` whose picture `make` says is the same, and that picture; nil when even the best isn't.
    public static func lightest(low: Int, top: Int = Smaller.top, make: (Int) throws -> (data: Data, same: Bool)) rethrows -> (quality: Int, data: Data)? {
        var lo = low, hi = top
        var best: (quality: Int, data: Data)?
        while lo <= hi {
            let q = (lo + hi) / 2
            let r = try make(q)
            if r.same { best = (q, r.data); hi = q - 1 } else { lo = q + 1 }
        }
        return best
    }

    public enum Fit: Equatable { case made(Data, side: Int?), cant(Int) }

    /// The best picture no bigger than `most`: all its pixels while that leaves it a good quality, then fewer. `make(side, quality)`
    /// writes it with that longer side (nil: as it is).
    public static func fit(long: Int, most: Int, make: (Int?, Int) throws -> Data) rethrows -> Fit {
        var k = 1.0
        while true {
            let last = Double(long) * k <= Double(leastSide)
            let s = last ? min(long, leastSide) : Int(Double(long) * k)
            let side: Int? = s < long ? s : nil
            let low = last ? 55 : 78
            let least = try make(side, low)
            if least.count <= most {
                var lo = low + 1, hi = top, best = least
                while lo <= hi {
                    let q = (lo + hi) / 2
                    let b = try make(side, q)
                    if b.count <= most { best = b; lo = q + 1 } else { hi = q - 1 }
                }
                return .made(best, side: side)
            }
            if last { return .cant(least.count) }
            // (a picture's bytes go nearly with its pixels: straight to about the size that fits)
            k *= min(0.85, max(0.3, (Double(most) / Double(max(1, least.count))).squareRoot() * 1.05))
        }
    }

    /// The same for a picture with see-through parts, which stays a PNG: only fewer pixels make it smaller.
    public static func fitClear(long: Int, most: Int, make: (Int) throws -> Data) rethrows -> Fit {
        var k = 0.85
        while true {
            let last = Double(long) * k <= Double(leastSide)
            let s = last ? min(long, leastSide) : Int(Double(long) * k)
            let b = try make(s)
            if b.count <= most { return .made(b, side: s) }
            if last { return .cant(b.count) }
            k *= 0.8
        }
    }

    // MARK: a film

    static func even(_ n: Double) -> Int { max(2, Int((n / 2 + 0.5).rounded(.down)) * 2) }

    /// megabits a second that look clean at a size and rate
    public static func goodRate(_ w: Int, _ h: Int, _ fps: Int) -> Double {
        let clean = max(2, Double(w * h * fps) * 0.11 / 1e6 + (fps > 40 ? 2 : 4))
        return (clean * 2 + 0.5).rounded(.down) / 2
    }
    /// megabits a second for the pictures that make a film of `mb` megabytes, its wrapping taken off
    public static func rateFor(_ mb: Double, _ seconds: Double) -> Double { mb * 8 * 0.96 / max(0.1, seconds) - 0.01 }
    /// the least a picture of this size and rate can have and still be worth watching, in megabits a second
    static func least(_ w: Double, _ h: Double, _ fps: Int) -> Double { w * h * Double(fps) * 0.045 / 1e6 }

    public struct Film: Equatable, Sendable {
        public var w: Int, h: Int, fps: Int, seconds: Double, bytes: Int
        /// its sound's megabits a second (0 without one)
        public var sound: Double
        public var hdr: Bool
        public init(w: Int, h: Int, fps: Int, seconds: Double, bytes: Int, sound: Double, hdr: Bool) {
            self.w = w; self.h = h; self.fps = fps; self.seconds = seconds; self.bytes = bytes; self.sound = sound; self.hdr = hdr
        }
    }
    public struct Shape: Equatable, Sendable {
        public var w: Int, h: Int, fps: Int, mbps: Double
        public init(w: Int, h: Int, fps: Int, mbps: Double) { self.w = w; self.h = h; self.fps = fps; self.mbps = mbps }
    }

    /// What a film becomes to be under `mb` megabytes: all its pixels while they get enough, then 30 pictures a second, then fewer
    /// pixels (never a shorter side under 360); nil when even that doesn't fit.
    public static func shapeFor(_ mb: Double, w: Int, h: Int, fps: Int, seconds: Double, sound: Double) -> Shape? {
        let room = rateFor(mb, seconds) - sound, short = min(w, h)
        let sides = [short] + [1440, 1080, 720, 540, 480, 360].filter { $0 < short }
        for s in sides {
            for f in fps > 40 ? [fps, 30] : [fps] {
                let k = Double(s) / Double(short), ww = even(Double(w) * k), hh = even(Double(h) * k)
                // (the last step may look rougher: better a small film than none)
                if room >= least(Double(ww), Double(hh), f) * (s == sides.last && f <= 40 ? 0.6 : 1) {
                    return Shape(w: ww, h: hh, fps: f, mbps: min(room, goodRate(ww, hh, f)))
                }
            }
        }
        return nil
    }

    public enum FilmPlan: Equatable, Sendable {
        case none(Why, after: Int)
        /// `heavy`: its sound takes much of the room, so it is made smaller too
        case make(Shape, heavy: Bool)
    }
    /// the megabits a second a heavy sound is made
    public static let soundRate = 0.13

    public static func plan(_ f: Film, mb: Double?) -> FilmPlan {
        guard let mb else {
            // (an HDR film would come out in ordinary colours: not the same)
            if f.hdr { return .none(.hdr, after: f.bytes) }
            let rate = goodRate(f.w, f.h, f.fps), has = Double(f.bytes) * 8 / 1e6 / max(0.1, f.seconds) - f.sound
            if rate >= has * 0.95 { return .none(.same, after: f.bytes) }
            return .make(Shape(w: even(Double(f.w)), h: even(Double(f.h)), fps: f.fps, mbps: rate), heavy: false)
        }
        if f.bytes <= bytes(mb) { return .none(.under, after: f.bytes) }
        // (its sound stays as it is while that takes little of the room: under a seventh of the picture's)
        let whole = shapeFor(mb, w: f.w, h: f.h, fps: f.fps, seconds: f.seconds, sound: f.sound)
        let heavy = f.sound > 0.14 && (whole.map { f.sound > $0.mbps / 7 } ?? true)
        let sound = heavy ? soundRate : f.sound
        if let s = heavy ? shapeFor(mb, w: f.w, h: f.h, fps: f.fps, seconds: f.seconds, sound: sound) : whole { return .make(s, heavy: heavy) }
        let k = min(1, 360 / Double(min(f.w, f.h)))
        let bits = (least(Double(f.w) * k, Double(f.h) * k, min(f.fps, 30)) * 0.6 + sound + 0.01) * f.seconds * 1e6
        return .none(.cant, after: Int((bits / 8 / 0.96).rounded(.up)))
    }

    /// An encoder keeps to a rate only roughly: over the size, again with less; still over after two, with fewer pixels too.
    public static func again(_ s: Shape, size: Int, most: Int, turn: Int) -> Shape {
        var n = s
        n.mbps *= Double(most) / Double(max(1, size)) * 0.93
        let k = max(0.75, 360 / Double(min(s.w, s.h)))
        if turn > 1, k < 1 { n.w = even(Double(s.w) * k); n.h = even(Double(s.h) * k) }
        return n
    }
    public static let turns = 5

    /// Which pictures of a film stay when it is made fewer a second: the first at or after each beat.
    public struct Beat {
        let step: Double
        var next: Double?
        public init(fps: Int) { step = 1 / Double(max(1, fps)) }
        public mutating func keeps(_ at: Double) -> Bool {
            guard let n = next else { next = at + step; return true }
            // (half a millisecond's grace: a film's times are rounded)
            if at + 0.0005 < n { return false }
            // (after a gap the beat starts again there)
            next = at - n > step ? at + step : n + step
            return true
        }
    }
}

// MARK: - does it look the same

extension Smaller {
    /// A picture's light and (for a colour one) its two colours, each a plane of its own; the colours at half the size, as eyes see
    /// them, or whole for a picture saved with all its colour detail (writing words on colour), so losing that shows in the measure.
    /// Filled a strip of rows at a time, so a 48 MP photo is never held twice.
    public struct Planes {
        public let w: Int, h: Int, grey: Bool, whole: Bool
        public private(set) var y: [UInt8] = []
        public private(set) var cb: [UInt8] = []
        public private(set) var cr: [UInt8] = []
        var cw: Int { whole ? w : w / 2 }
        var ch: Int { whole ? h : h / 2 }

        public init(w: Int, h: Int, grey: Bool, whole: Bool = false) {
            self.w = w; self.h = h; self.grey = grey; self.whole = whole
            y.reserveCapacity(w * h)
            if !grey { cb.reserveCapacity(cw * ch); cr.reserveCapacity(cw * ch) }
        }

        /// rows of four bytes a pixel (red, green, blue, unused), or one for a grey picture; an even number of rows but for the last strip
        public mutating func add(_ p: UnsafeBufferPointer<UInt8>, rows: Int, stride: Int) {
            for r in 0..<rows {
                let o = r * stride
                if grey { for x in 0..<w { y.append(p[o + x]) }; continue }
                for x in 0..<w {
                    let i = o + x * 4
                    let v: Int = 77 * Int(p[i]) + 150 * Int(p[i + 1]) + 29 * Int(p[i + 2])
                    y.append(UInt8(v >> 8))
                }
            }
            if grey { return }
            if whole {
                for r in 0..<rows { for x in 0..<w {
                    let i = r * stride + x * 4
                    colour(Int(p[i]) * 4, Int(p[i + 1]) * 4, Int(p[i + 2]) * 4)
                } }
                return
            }
            for r in 0..<rows / 2 {
                for x in 0..<w / 2 {
                    let a = r * 2 * stride + x * 8, b = a + stride
                    let s0: Int = Int(p[a]) + Int(p[a + 4]) + Int(p[b]) + Int(p[b + 4])
                    let s1: Int = Int(p[a + 1]) + Int(p[a + 5]) + Int(p[b + 1]) + Int(p[b + 5])
                    let s2: Int = Int(p[a + 2]) + Int(p[a + 6]) + Int(p[b + 2]) + Int(p[b + 6])
                    colour(s0, s1, s2)
                }
            }
        }
        /// (each four pixels' sum)
        private mutating func colour(_ r: Int, _ g: Int, _ b: Int) {
            let u: Int = (-43 * r - 85 * g + 128 * b) / 1024 + 128
            let v: Int = (128 * r - 107 * g - 21 * b) / 1024 + 128
            cb.append(UInt8(min(255, max(0, u))))
            cr.append(UInt8(min(255, max(0, v))))
        }

        /// The bar for "looks the same": the whole and its worst parts, in light and in colour. The laptop's, set on photos of the Kodak
        /// set saved as a camera does (Dec 24 2026).
        public func same(as b: Planes) -> Bool {
            guard w == b.w, h == b.h, grey == b.grey, whole == b.whole, y.count == b.y.count, cb.count == b.cb.count else { return false }
            let l = Smaller.alike(w, h, y, b.y)
            guard l.mean >= 0.975, l.worst >= 0.90 else { return false }
            if grey { return true }
            for (p, q) in [(cb, b.cb), (cr, b.cr)] {
                let c = Smaller.alike(cw, ch, p, q)
                if c.mean < 0.97 || c.worst < 0.85 { return false }
            }
            return true
        }
    }

    /// How alike two planes are (SSIM over 8 × 8 windows that straddle JPEG's own blocks): the mean, and the worst hundredth's best.
    public static func alike(_ w: Int, _ h: Int, _ a: [UInt8], _ b: [UInt8]) -> (mean: Double, worst: Double) {
        guard w >= 8, h >= 8, a.count >= w * h, b.count >= w * h else { return a == b ? (1, 1) : (0, 0) }
        let step = w * h > 3_000_000 ? 12 : 4
        var all: [Float] = []
        all.reserveCapacity((w / step + 1) * (h / step + 1))
        a.withUnsafeBufferPointer { a in b.withUnsafeBufferPointer { b in
            for y in stride(from: 0, through: h - 8, by: step) {
                for x in stride(from: 0, through: w - 8, by: step) {
                    var sa = 0, sb = 0, aa = 0, bb = 0, ab = 0
                    for r in y..<y + 8 {
                        let o = r * w + x
                        for k in o..<o + 8 {
                            let m = Int(a[k]), n = Int(b[k])
                            sa &+= m; sb &+= n; aa &+= m &* m; bb &+= n &* n; ab &+= m &* n
                        }
                    }
                    // (off by under 2.5 of 255 on average: only the grain differs, which no eye sees, though SSIM marks a flat sky down for it)
                    if aa + bb - 2 * ab <= 6 * 64 { all.append(1); continue }
                    let ma = Double(sa) / 64, mb = Double(sb) / 64
                    let va = Double(aa) / 64 - ma * ma, vb = Double(bb) / 64 - mb * mb, c = Double(ab) / 64 - ma * mb
                    let up: Double = (2 * ma * mb + 6.5025) * (2 * c + 58.5225)
                    let down: Double = (ma * ma + mb * mb + 6.5025) * (va + vb + 58.5225)
                    all.append(Float(up / down))
                }
            }
        } }
        let mean = all.reduce(0.0) { $0 + Double($1) } / Double(all.count)
        all.sort()
        return (mean, Double(all[all.count / 100]))
    }

    /// What a JPEG says before its picture: how many colours it has, the detail they were saved with, and the quality it was saved at,
    /// as near as its table tells.
    public struct JpegHead: Equatable, Sendable {
        public var parts = 3
        /// its colours have as many points as its light (4:4:4)
        public var whole = true
        public var quality = 100
        public init?(_ d: Data) {
            let b = [UInt8](d.prefix(4_000_000))
            var i = 2
            guard b.count > 4, b[0] == 0xFF, b[1] == 0xD8 else { return nil }
            while i + 4 <= b.count, b[i] == 0xFF {
                let m = b[i + 1]
                if m == 0xFF { i += 1; continue }
                let n = Int(b[i + 2]) << 8 | Int(b[i + 3]), at = i + 4, end = i + 2 + n
                guard n >= 2, end <= b.count else { return nil }
                switch m {
                case 0xDB where end - at >= 65 && b[at] == 0:
                    // the table its light was rounded with, against the standard's (3685 in all at quality 50)
                    let k = b[at + 1..<at + 65].reduce(0) { $0 + Int($1) } * 100 / 3685
                    quality = k < 100 ? 100 - (k + 1) / 2 : 5000 / max(1, k)
                case 0xC0...0xC3:
                    guard end - at >= 6 else { return nil }
                    parts = Int(b[at + 5])
                    if parts == 3, end - at >= 8 { whole = b[at + 7] == 0x11 }
                case 0xDA: return
                default: break
                }
                i = end
            }
            return nil
        }
    }

    /// the words a photo's second, brighter layer for HDR screens is known by, near the top of the file or anywhere in it
    public static func hasGainMap(_ d: Data) -> Bool {
        ["hdrgm:", "HDRGainMap", "hdrgainmap"].contains { d.range(of: Data($0.utf8)) != nil }
    }
}
