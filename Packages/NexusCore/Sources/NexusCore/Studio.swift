import Foundation

/// Studio's films on the iPad and iPhone (the laptop's docs/studio.md, "On the iPad and iPhone"). A film he keeps on his devices is a
/// small copy in `Studio/<id>/` of the data folder: `film.json` (what it is), `film-<rev>.mp4`, `under-<rev>.m4a` (the sound that runs
/// on under a cut) and `notes/<device>.jsonl` (what was said and cut on each device; a device only adds lines to its own file).
/// Every place in a film is a whole frame. Taking something out never makes the film again: those frames are left out while playing,
/// and the laptop cuts them out of the project when it is next open there.
public enum Studio {
    public static let folder = "Studio"

    /// "Studio/f1a2/notes/ipad.jsonl": this device's own file.
    public static func notesPath(film id: String, device: String) -> String {
        "\(folder)/\(id)/notes/\(BoardHistory.deviceSlug(device)).jsonl"
    }

    /// A film's id or rev as a part of a path: letters, digits, - and _ only, so a file can't point outside its folder.
    static func isPlain(_ s: String) -> Bool {
        guard !s.isEmpty, s.utf8.count <= 80 else { return false }
        for u in s.utf8 {
            let letter: Bool = (u >= 97 && u <= 122) || (u >= 65 && u <= 90)
            let digit: Bool = u >= 48 && u <= 57
            if !letter && !digit && u != 45 && u != 95 { return false }
        }
        return true
    }

    /// Whether a changed path (from sync, or another window) is part of a film; with `id`, of that film.
    public static func touches(_ paths: [String], film id: String? = nil) -> Bool {
        let head: String = id.map { "\(folder)/\($0)/" } ?? "\(folder)/"
        return paths.contains { $0.hasPrefix(head) }
    }

    /// "0:42", "12:05", "1:02:03".
    public static func length(_ frames: Int, fps: Double) -> String {
        let s: Int = Int((Double(max(0, frames)) / max(1, fps)).rounded())
        return clock(s)
    }

    /// A place in the film, to the tenth: "0:42.3".
    public static func moment(_ frame: Int, fps: Double) -> String {
        let tenths: Int = Int((Double(max(0, frame)) * 10 / max(1, fps)).rounded(.down))
        return "\(clock(tenths / 10)).\(tenths % 10)"
    }

    /// How long a part is, in words: "0.4 s", "12.0 s", "1:05".
    public static func span(_ frames: Int, fps: Double) -> String {
        let secs: Double = Double(max(0, frames)) / max(1, fps)
        if secs >= 60 { return length(frames, fps: fps) }
        let tenths: Int = Int((secs * 10).rounded())
        return "\(tenths / 10).\(tenths % 10) s"
    }

    private static func clock(_ s: Int) -> String {
        let h: Int = s / 3600, m: Int = (s / 60) % 60, r: Int = s % 60
        let rr: String = r < 10 ? "0\(r)" : "\(r)"
        if h == 0 { return "\(m):\(rr)" }
        let mm: String = m < 10 ? "0\(m)" : "\(m)"
        return "\(h):\(mm):\(rr)"
    }
}

/// Frames `a` up to `b`, `b` not included.
public struct StudioRange: Equatable, Hashable, Sendable {
    public var a: Int
    public var b: Int
    public init(_ a: Int, _ b: Int) { self.a = a; self.b = b }
    public var count: Int { max(0, b - a) }

    /// In order, joined where they touch, inside 0 to `limit`.
    public static func joined(_ list: [StudioRange], limit: Int) -> [StudioRange] {
        var clean: [StudioRange] = []
        for r in list {
            let x = StudioRange(max(0, r.a), min(limit, r.b))
            if x.b > x.a { clean.append(x) }
        }
        clean.sort { $0.a != $1.a ? $0.a < $1.a : $0.b < $1.b }
        var out: [StudioRange] = []
        for r in clean {
            if let last = out.last, r.a <= last.b {
                out[out.count - 1].b = max(last.b, r.b)
            } else {
                out.append(r)
            }
        }
        return out
    }

    /// `list` (in order, not touching) without the frames of `take`.
    public static func without(_ list: [StudioRange], _ take: [StudioRange]) -> [StudioRange] {
        var out: [StudioRange] = list
        for t in take where t.b > t.a {
            var next: [StudioRange] = []
            for r in out {
                if t.b <= r.a || t.a >= r.b { next.append(r); continue }
                if r.a < t.a { next.append(StudioRange(r.a, t.a)) }
                if t.b < r.b { next.append(StudioRange(t.b, r.b)) }
            }
            out = next
        }
        return out
    }

    /// How many frames of `list` are inside `part`.
    static func shared(_ list: [StudioRange], _ part: StudioRange) -> Int {
        var n = 0
        for r in list { n += max(0, min(r.b, part.b) - max(r.a, part.a)) }
        return n
    }
}

/// `film.json`.
public struct StudioFilm: Equatable, Sendable, Identifiable {
    public struct Clip: Equatable, Sendable, Identifiable {
        public var id: String
        public var kind: String
        public var track: String
        /// on the one track the film is cut by
        public var main: Bool
        public var start: Int
        public var dur: Int
        public var name: String
        public var text: String
        /// carries on under a cut, only shorter (music)
        public var runs: Bool
        public var end: Int { start + dur }
        /// makes no sound of its own (a title over the music says nothing about where the music starts)
        var silent: Bool { Self.quiet.contains(kind) }
        private static let quiet: Set<String> = ["text", "image", "scene", "solid", "adjust", "caption", "shape"]

        public init(id: String, kind: String = "video", track: String = "v1", main: Bool = false, start: Int, dur: Int, name: String = "", text: String = "", runs: Bool = false) {
            self.id = id; self.kind = kind; self.track = track; self.main = main; self.start = start; self.dur = dur
            self.name = name; self.text = text; self.runs = runs
        }
    }

    public struct Marker: Equatable, Sendable {
        public var frame: Int
        public var name: String
        public init(frame: Int, name: String) { self.frame = frame; self.name = name }
    }

    /// A stretch of an earlier version that is still in this one: `len` frames of the clip `id`, from `off` on, are at `at` now.
    public struct Stretch: Equatable, Sendable {
        public var id: String
        public var off: Int
        public var len: Int
        public var at: Int
        public init(id: String, off: Int, len: Int, at: Int) { self.id = id; self.off = off; self.len = len; self.at = at }
    }

    public var id: String
    public var project: String
    public var name: String
    /// the computer that sent it
    public var device: String
    public var rev: String
    /// when it was sent (ISO)
    public var at: String
    public var width: Int
    public var height: Int
    public var fps: Double
    public var frames: Int
    public var clips: [Clip]
    public var markers: [Marker]
    /// where the parts of earlier versions went, by their rev, as the laptop worked it out
    public var was: [String: [Stretch]] = [:]
    /// its languages (StudioTongues.swift): what it is heard in itself, each one there is, whether the first voices are faint under a
    /// dubbed one, and whether the laptop has the voice that dubs
    public var speaks: String = StudioTongues.first
    public var tongues: [StudioTongue] = []
    public var faint = false
    public var voice = false

    public init(id: String, project: String = "", name: String, device: String = "", rev: String, at: String = "", width: Int, height: Int,
                fps: Double, frames: Int, clips: [Clip], markers: [Marker] = []) {
        self.id = id; self.project = project; self.name = name; self.device = device; self.rev = rev; self.at = at
        self.width = width; self.height = height; self.fps = fps; self.frames = frames; self.clips = clips; self.markers = markers
    }

    /// nil when it isn't a film this can play (half written, or without a length).
    public static func parse(_ text: String) -> StudioFilm? {
        guard let v = try? JSONValue.parse(text) else { return nil }
        guard let id = v["id"]?.string, let rev = v["rev"]?.string, Studio.isPlain(id), Studio.isPlain(rev) else { return nil }
        guard let fps = v["fps"]?.number, fps >= 1, fps <= 1000 else { return nil }
        let frames: Int = whole(v["frames"])
        let w: Int = whole(v["w"]), h: Int = whole(v["h"])
        guard frames > 0, w > 0, h > 0 else { return nil }
        var clips: [Clip] = []
        for c in v["clips"]?.array ?? [] {
            guard let cid = c["id"]?.string else { continue }
            let dur: Int = whole(c["dur"])
            if dur <= 0 { continue }
            clips.append(Clip(id: cid, kind: c["kind"]?.string ?? "", track: c["track"]?.string ?? "", main: c["main"]?.bool == true, start: whole(c["start"]),
                              dur: dur, name: c["name"]?.string ?? "", text: c["text"]?.string ?? "", runs: c["runs"]?.bool == true))
        }
        var markers: [Marker] = []
        for m in v["markers"]?.array ?? [] { markers.append(Marker(frame: whole(m["t"]), name: m["name"]?.string ?? "")) }
        let name: String = v["name"]?.string ?? ""
        var film = StudioFilm(id: id, project: v["project"]?.string ?? "", name: name.isEmpty ? "Film" : name, device: v["device"]?.string ?? "", rev: rev,
                          at: v["at"]?.string ?? "", width: w, height: h, fps: fps, frames: frames, clips: clips, markers: markers)
        for (old, list) in v["was"]?.object ?? [] {
            var parts: [Stretch] = []
            for s in list.array ?? [] {
                guard let p = s.array, p.count == 4, let cid = p[0].string else { continue }
                parts.append(Stretch(id: cid, off: whole(p[1]), len: whole(p[2]), at: whole(p[3])))
            }
            film.was[old] = parts
        }
        film.tongues = StudioTongue.list(v["tongues"])
        if let speaks = v["speaks"]?.string, Studio.isPlain(speaks) { film.speaks = speaks }
        film.faint = v["faint"]?.bool == true
        film.voice = v["voice"]?.bool == true
        return film
    }

    static func whole(_ v: JSONValue?) -> Int {
        guard let n = v?.number, n.isFinite, abs(n) < 1e9 else { return 0 }
        return Int(n.rounded())
    }

    public var picturePath: String { "\(Studio.folder)/\(id)/film-\(rev).mp4" }
    public var underPath: String { "\(Studio.folder)/\(id)/under-\(rev).m4a" }

    /// The clips the film is cut by, in order.
    public var mainClips: [Clip] {
        clips.filter { $0.main }.sorted { $0.start < $1.start }
    }

    /// The main clip at a frame, and how far into it.
    public func mainClip(at frame: Int) -> (clip: Clip, off: Int)? {
        for c in mainClips where frame >= c.start && frame < c.end { return (c, frame - c.start) }
        return nil
    }

    /// Where something said about another version of the film (or this one) is now: at its frame in this version; else as far into its
    /// main clip as it was; else, the clip gone or not known, the nearest frame there is.
    public func place(rev other: String, frame: Int, clip: String?, off: Int?) -> Int {
        let last: Int = max(0, frames - 1)
        if other == rev { return min(max(0, frame), last) }
        if let clip, let off, let s = was[other]?.first(where: { $0.id == clip && off >= $0.off && off < $0.off + $0.len }) {
            return min(max(0, s.at + off - s.off), last)
        }
        if let clip, let off, let c = mainClips.first(where: { $0.id == clip }) {
            return min(max(0, c.start + min(max(0, off), c.dur - 1)), last)
        }
        return min(max(0, frame), last)
    }

    /// A number of frames as a time of whole ticks (AVFoundation's CMTime), exact for 24, 25, 30 and for 29.97 and its kin.
    public func ticks(_ frames: Int) -> (value: Int64, scale: Int32) {
        let near: Double = fps.rounded()
        if abs(fps - near) < 0.0005 { return (Int64(frames), Int32(near)) }
        let ntsc: Double = (fps * 1.001).rounded()
        if abs(fps * 1.001 - ntsc) < 0.005 { return (Int64(frames) * 1001, Int32(ntsc) * 1000) }
        return (Int64(frames) * 1000, Int32((fps * 1000).rounded()))
    }

    /// The frame showing at a time in seconds (a hair late counts as the frame it is meant to be).
    public func frame(atSeconds s: Double) -> Int {
        guard s.isFinite, s > 0 else { return 0 }
        return Int((s * exactFps + 0.02).rounded(.down))
    }

    public func seconds(_ frame: Int) -> Double { Double(frame) / exactFps }

    private var exactFps: Double {
        let t = ticks(1)
        return Double(t.scale) / Double(t.value)
    }
}

/// The film with its cuts out: where each frame of the film sent went, and back.
public struct StudioTime: Equatable, Sendable {
    /// What is left of the film sent, in order.
    public let kept: [StudioRange]
    /// Where each of `kept` starts now.
    public let starts: [Int]
    /// How long the film is now.
    public let total: Int

    public init(frames: Int, cuts: [StudioRange]) {
        let out: [StudioRange] = StudioRange.joined(cuts, limit: frames)
        let left: [StudioRange] = StudioRange.without([StudioRange(0, frames)], out).filter { $0.count > 0 }
        var at: [Int] = []
        var n = 0
        for r in left { at.append(n); n += r.count }
        kept = left
        starts = at
        total = n
    }

    /// A frame of the film sent, in the film now. One that was cut out is where the film goes on after it.
    public func now(_ sent: Int) -> Int {
        for (i, r) in kept.enumerated() {
            if sent < r.a { return starts[i] }
            if sent < r.b { return starts[i] + sent - r.a }
        }
        return total
    }

    /// A frame of the film now, in the film sent (past the end: its last frame).
    public func sent(_ now: Int) -> Int {
        for (i, r) in kept.enumerated() where now < starts[i] + r.count { return r.a + max(0, now - starts[i]) }
        return max(0, (kept.last?.b ?? 1) - 1)
    }

    public func isOut(_ sent: Int) -> Bool {
        !kept.contains { sent >= $0.a && sent < $0.b }
    }
}

/// A stretch of the sound that runs on: `count` frames from `from` in `under-<rev>.m4a`, heard from `at` in the film now.
public struct StudioSound: Equatable, Sendable {
    public var from: Int
    public var at: Int
    public var count: Int
    /// it ends before it did in the film sent (its end is let down softly)
    public var short: Bool
    public init(from: Int, at: Int, count: Int, short: Bool) { self.from = from; self.at = at; self.count = count; self.short = short }

    /// What to play of the running sound once `cuts` are out, as the laptop cuts it (ops.ts `takeOut`): a clip that runs on moves to
    /// where its start lands and is shortened by what came out under it; what was cut off its very front is skipped. Clips that sound
    /// together are one in the file, so they move together, by the first of them.
    public static func under(_ film: StudioFilm, cuts: [StudioRange]) -> [StudioSound] {
        let out: [StudioRange] = StudioRange.joined(cuts, limit: film.frames)
        if out.isEmpty { return [StudioSound(from: 0, at: 0, count: film.frames, short: false)] }
        let runs: [StudioFilm.Clip] = film.clips.filter { $0.runs }
        let heard: [StudioFilm.Clip] = runs.filter { !$0.silent }
        var parts: [StudioRange] = []
        let clips: [StudioFilm.Clip] = (heard.isEmpty ? runs : heard).sorted { $0.start < $1.start }
        for c in clips {
            let r = StudioRange(max(0, c.start), min(film.frames, c.end))
            if r.count == 0 { continue }
            if let last = parts.last, r.a < last.b {
                parts[parts.count - 1].b = max(last.b, r.b)
            } else {
                parts.append(r)
            }
        }
        let time = StudioTime(frames: film.frames, cuts: out)
        var list: [StudioSound] = []
        for p in parts {
            let gone: Int = StudioRange.shared(out, p)
            let n: Int = p.count - gone
            if n <= 0 { continue }
            var lost = 0
            for c in out where c.a <= p.a && c.b > p.a { lost = c.b - p.a }
            list.append(StudioSound(from: p.a + lost, at: time.now(p.a), count: n, short: gone > lost))
        }
        return list
    }
}

/// A piece of the film between two places it is cut or split: what he picks, trims and takes out.
public struct StudioPiece: Equatable, Sendable, Identifiable {
    public var id: String
    /// the main clip it is of (nil: a stretch without one)
    public var clip: StudioFilm.Clip?
    /// as far as it can go: its own clip as it was sent, up to the pieces beside it
    public var lo: Int
    public var hi: Int
    /// what is left of it, in the film sent
    public var from: Int
    public var to: Int
    public var count: Int { to - from }
    /// taken out whole
    public var out: Bool { to <= from }
    public var name: String {
        guard let clip else { return "Empty" }
        if !clip.name.isEmpty { return clip.name }
        if !clip.text.isEmpty { return clip.text }
        return clip.kind == "scene" ? "Scene" : "Clip"
    }
}

/// The film being cut on this device: what is out, where it is split, and Undo and Redo.
public struct StudioEdit: Equatable, Sendable {
    struct Cut: Equatable, Sendable {
        var ranges: [StudioRange]
        var splits: [Int]
    }

    public let film: StudioFilm
    private var cut: Cut
    /// what the laptop has already cut out of the project: it stays out
    public private(set) var locked: [StudioRange]
    private var undos: [Cut] = []
    private var redos: [Cut] = []

    public init(film: StudioFilm, notes: StudioNotes = StudioNotes()) {
        self.film = film
        locked = StudioRange.joined(notes.took[film.rev] ?? [], limit: film.frames)
        let saved = notes.cuts[film.rev]
        cut = Cut(ranges: StudioRange.joined((saved?.ranges ?? []) + locked, limit: film.frames), splits: Self.tidy(saved?.splits ?? [], film))
    }

    public var ranges: [StudioRange] { cut.ranges }
    public var splits: [Int] { cut.splits }
    public var canUndo: Bool { !undos.isEmpty }
    public var canRedo: Bool { !redos.isEmpty }
    public var time: StudioTime { StudioTime(frames: film.frames, cuts: cut.ranges) }
    /// How many frames shorter the film is than the one sent.
    public var shorter: Int { film.frames - time.total }
    /// What the laptop has still to cut.
    public var waiting: [StudioRange] { StudioRange.without(cut.ranges, locked) }
    /// A piece is never trimmed to less than this (a tenth of a second).
    public var shortest: Int { max(1, Int((film.fps / 10).rounded())) }

    private static func tidy(_ list: [Int], _ film: StudioFilm) -> [Int] {
        Array(Set(list.filter { $0 > 0 && $0 < film.frames })).sorted()
    }

    /// Every piece, the ones taken out too, in order.
    public var pieces: [StudioPiece] {
        var marks: Set<Int> = [0, film.frames]
        let main: [StudioFilm.Clip] = film.mainClips
        for c in main {
            if c.start > 0 && c.start < film.frames { marks.insert(c.start) }
            if c.end > 0 && c.end < film.frames { marks.insert(c.end) }
        }
        for s in cut.splits { marks.insert(s) }
        let at: [Int] = marks.sorted()
        var out: [StudioPiece] = []
        for i in 0..<(at.count - 1) {
            let whole = StudioRange(at[i], at[i + 1])
            let clip: StudioFilm.Clip? = main.last { whole.a >= $0.start && whole.a < $0.end }
            let id = "\(clip?.id ?? "gap")@\(whole.a)"
            let left: [StudioRange] = StudioRange.without([whole], cut.ranges)
            if left.isEmpty {
                out.append(StudioPiece(id: id, clip: clip, lo: whole.a, hi: whole.b, from: whole.a, to: whole.a))
                continue
            }
            for (k, r) in left.enumerated() {
                let lo: Int = k == 0 ? whole.a : left[k - 1].b
                let hi: Int = k == left.count - 1 ? whole.b : left[k + 1].a
                out.append(StudioPiece(id: k == 0 ? id : "\(id).\(k)", clip: clip, lo: lo, hi: hi, from: r.a, to: r.b))
            }
        }
        return out
    }

    public func piece(_ id: String) -> StudioPiece? { pieces.first { $0.id == id } }

    /// The piece showing at a frame of the film sent.
    public func piece(at sent: Int) -> StudioPiece? { pieces.first { sent >= $0.from && sent < $0.to } }

    // MARK: cutting

    private mutating func put(_ ranges: [StudioRange], splits: [Int]? = nil) -> Bool {
        let next = Cut(ranges: StudioRange.joined(ranges + locked, limit: film.frames), splits: Self.tidy(splits ?? cut.splits, film))
        if next == cut { return false }
        // (something is always left to watch)
        if StudioTime(frames: film.frames, cuts: next.ranges).total == 0 { return false }
        undos.append(cut)
        if undos.count > 200 { undos.removeFirst() }
        redos = []
        cut = next
        return true
    }

    /// Where a piece's ends may go: as it was sent, not into what the laptop took or the piece beside it, and never nothing.
    public func limits(_ p: StudioPiece) -> (from: ClosedRange<Int>, to: ClosedRange<Int>) {
        var lo: Int = p.lo, hi: Int = p.hi
        for r in locked {
            if r.b <= p.from { lo = max(lo, r.b) }
            if r.a >= p.to { hi = min(hi, r.a) }
        }
        let least: Int = min(shortest, max(1, p.count))
        return (min(lo, p.from)...max(p.from, p.to - least), min(p.to, p.from + least)...max(p.to, hi))
    }

    /// Moves a piece's start or end (a frame of the film sent), as far as it goes. False when nothing changed.
    public mutating func trim(_ id: String, from: Int? = nil, to: Int? = nil) -> Bool {
        guard let p = piece(id), !p.out else { return false }
        let can = limits(p)
        var a: Int = p.from, b: Int = p.to
        if let from { a = min(max(from, can.from.lowerBound), can.from.upperBound) }
        if let to { b = min(max(to, can.to.lowerBound), can.to.upperBound) }
        var next: [StudioRange] = StudioRange.without(cut.ranges, [StudioRange(p.lo, p.hi)])
        next.append(StudioRange(p.lo, a))
        next.append(StudioRange(b, p.hi))
        return put(next)
    }

    public func canRemove(_ id: String) -> Bool {
        guard let p = piece(id), !p.out else { return false }
        return time.total > p.count
    }

    public mutating func remove(_ id: String) -> Bool {
        guard canRemove(id), let p = piece(id) else { return false }
        return put(cut.ranges + [StudioRange(p.from, p.to)])
    }

    /// Whether some of a piece can come back.
    public func canPutBack(_ id: String) -> Bool {
        guard let p = piece(id) else { return false }
        return StudioRange.shared(waiting, StudioRange(p.lo, p.hi)) > 0
    }

    /// A piece as it was sent, up to the pieces beside it (what the laptop took stays out).
    public mutating func putBack(_ id: String) -> Bool {
        guard let p = piece(id) else { return false }
        return put(StudioRange.without(cut.ranges, [StudioRange(p.lo, p.hi)]))
    }

    /// Whether a piece can be made two at a frame of the film sent.
    public func canSplit(at sent: Int) -> Bool {
        guard let p = piece(at: sent) else { return false }
        return sent - p.from >= shortest && p.to - sent >= shortest
    }

    public mutating func split(at sent: Int) -> Bool {
        guard canSplit(at: sent) else { return false }
        return put(cut.ranges, splits: cut.splits + [sent])
    }

    public mutating func undo() -> Bool {
        guard let last = undos.popLast() else { return false }
        redos.append(cut)
        go(to: last)
        return true
    }

    public mutating func redo() -> Bool {
        guard let last = redos.popLast() else { return false }
        undos.append(cut)
        go(to: last)
        return true
    }

    /// (what the laptop took since stays out)
    private mutating func go(to c: Cut) {
        cut = Cut(ranges: StudioRange.joined(c.ranges + locked, limit: film.frames), splits: c.splits)
    }

    /// Another device cut this film, or the laptop took the cuts: as they have it now. True when that changed something.
    public mutating func follow(_ notes: StudioNotes) -> Bool {
        let fresh = StudioEdit(film: film, notes: notes)
        if fresh.cut == cut && fresh.locked == locked { return false }
        if fresh.cut != cut { undos = []; redos = [] }
        cut = fresh.cut
        locked = fresh.locked
        return true
    }
}

/// Something said about a moment of a film.
public struct StudioNote: Equatable, Sendable, Identifiable {
    public var id: String
    public var rev: String
    public var frame: Int
    public var clip: String?
    public var off: Int?
    public var text: String
    public var by: String
    public var device: String
    public var at: String
    public var done = false
    public var edited = false
    /// "room": a friend's, said where the film is shared and written here by the laptop, which also takes what he answers back to them
    public var from: String?
    /// what it points at in the picture, when it points
    public var spot: StudioSpot?
    /// the answers, oldest first
    public var answers: [StudioNote] = []

    public init(id: String, rev: String, frame: Int, clip: String?, off: Int?, text: String, by: String, device: String, at: String) {
        self.id = id; self.rev = rev; self.frame = frame; self.clip = clip; self.off = off
        self.text = text; self.by = by; self.device = device; self.at = at
    }

    public var date: Date? { DropFolder.date(at) }
    /// A friend said it, so its words aren't his to change.
    public var friend: Bool { from == "room" }
}

/// A place in a film's picture, 0 to 1 from its top left, whatever size it is shown at.
public struct StudioSpot: Equatable, Sendable {
    public let x: Double
    public let y: Double

    /// nil when it isn't in the picture. Kept to a ten-thousandth, finer than any screen.
    public init?(x: Double, y: Double) {
        guard x.isFinite, y.isFinite, x >= 0, x <= 1, y >= 0, y <= 1 else { return nil }
        self.x = (x * 10_000).rounded() / 10_000
        self.y = (y * 10_000).rounded() / 10_000
    }

    /// Of a comment's line: both numbers, or no spot.
    init?(_ line: JSONValue) {
        guard let x = line["x"]?.number, let y = line["y"]?.number else { return nil }
        self.init(x: x, y: y)
    }

    var fields: [(String, JSONValue)] { [("x", .number(x)), ("y", .number(y))] }

    /// Where the picture is in a view of this size: as large as fits, in the middle, with black beside or over and under it.
    static func picture(_ film: StudioFilm, _ width: Double, _ height: Double) -> (x: Double, y: Double, w: Double, h: Double)? {
        guard film.width > 0, film.height > 0, width > 0, height > 0 else { return nil }
        let by: Double = min(width / Double(film.width), height / Double(film.height))
        let w: Double = Double(film.width) * by
        let h: Double = Double(film.height) * by
        return ((width - w) / 2, (height - h) / 2, w, h)
    }

    /// The spot under a press on a view of this size; nil on the black round the picture.
    public static func pressed(_ x: Double, _ y: Double, film: StudioFilm, width: Double, height: Double) -> StudioSpot? {
        guard let p = picture(film, width, height) else { return nil }
        return StudioSpot(x: (x - p.x) / p.w, y: (y - p.y) / p.h)
    }

    /// Where it is in a view of this size.
    public func place(film: StudioFilm, width: Double, height: Double) -> (x: Double, y: Double)? {
        guard let p = StudioSpot.picture(film, width, height) else { return nil }
        return (p.x + x * p.w, p.y + y * p.h)
    }
}

/// Every device's lines about a film, taken together.
public struct StudioNotes: Equatable, Sendable {
    public struct Cuts: Equatable, Sendable {
        public var ranges: [StudioRange]
        public var splits: [Int]
    }

    /// comments, oldest first, with their answers
    public private(set) var notes: [StudioNote] = []
    /// the newest cuts of each version of the film
    public private(set) var cuts: [String: Cuts] = [:]
    /// what the laptop has cut out of the project, by version
    public private(set) var took: [String: [StudioRange]] = [:]

    /// what he asked about its languages, oldest first, and whether he was told of the voice that has to be fetched (StudioTongues.swift)
    public private(set) var asks: [StudioTongueAsk] = []
    public private(set) var told = false

    public var open: Int { notes.filter { !$0.done }.count }

    public init() {}

    /// `files`: the text of each device's file, in any order.
    public init(files: [String]) {
        var lines: [(at: String, id: String, v: JSONValue)] = []
        for f in files {
            for l in f.split(whereSeparator: { $0 == "\n" || $0 == "\r\n" }) {
                // (a line cut short by a crash is skipped, like a kind this doesn't know)
                guard let v = try? JSONValue.parse(String(l)), let id = v["id"]?.string, v["t"]?.string != nil else { continue }
                lines.append((v["at"]?.string ?? "", id, v))
            }
        }
        lines.sort { $0.at != $1.at ? $0.at < $1.at : $0.id < $1.id }

        var said: [String: StudioNote] = [:]
        var order: [String] = []
        var answers: [String: String] = [:]
        var gone: Set<String> = []
        // what was said first, then what was done about it: two devices' clocks can put an answer before its comment
        for l in lines {
            let v = l.v
            switch v["t"]?.string ?? "" {
            case "note":
                guard said[l.id] == nil, let text = v["text"]?.string else { continue }
                let off: Int? = v["off"]?.number == nil ? nil : StudioFilm.whole(v["off"])
                said[l.id] = StudioNote(id: l.id, rev: v["rev"]?.string ?? "", frame: StudioFilm.whole(v["f"]), clip: v["clip"]?.string, off: off,
                                        text: text, by: v["by"]?.string ?? "", device: v["device"]?.string ?? "", at: l.at)
                said[l.id]?.from = v["from"]?.string
                said[l.id]?.spot = StudioSpot(v)
                order.append(l.id)
                if let to = v["to"]?.string, to != l.id { answers[l.id] = to }
            case "gone":
                if let of = v["of"]?.string { gone.insert(of) }
            case "cuts":
                guard let rev = v["rev"]?.string else { continue }
                var splits: [Int] = []
                for s in v["splits"]?.array ?? [] { splits.append(StudioFilm.whole(s)) }
                cuts[rev] = Cuts(ranges: Self.ranges(v["ranges"]), splits: splits)
            case "took":
                guard let rev = v["rev"]?.string else { continue }
                took[rev] = StudioRange.joined((took[rev] ?? []) + Self.ranges(v["ranges"]), limit: Int.max)
            default: continue
            }
        }
        for l in lines {
            guard let of = l.v["of"]?.string else { continue }
            switch l.v["t"]?.string ?? "" {
            case "edit":
                guard let text = l.v["text"]?.string else { continue }
                said[of]?.text = text
                said[of]?.edited = true
            case "done": said[of]?.done = l.v["on"]?.bool ?? true
            default: continue
            }
        }
        (asks, told) = Self.asks(lines, gone: gone)
        // an answer to an answer is one more answer under the comment both are about
        var under: [String: [StudioNote]] = [:]
        var top: [String] = []
        for id in order {
            var at: String = id
            var seen: Set<String> = [id]
            var lost: Bool = gone.contains(id)
            while let up = answers[at], said[up] != nil, seen.insert(up).inserted {
                at = up
                if gone.contains(at) { lost = true }
            }
            if let up = answers[at], gone.contains(up) { lost = true }
            guard !lost, let n = said[id] else { continue }
            if at == id { top.append(id) } else { under[at, default: []].append(n) }
        }
        for id in top {
            guard var n = said[id] else { continue }
            n.answers = under[id] ?? []
            notes.append(n)
        }
    }

    private static func ranges(_ v: JSONValue?) -> [StudioRange] {
        var out: [StudioRange] = []
        for r in v?.array ?? [] {
            guard let p = r.array, p.count == 2 else { continue }
            out.append(StudioRange(StudioFilm.whole(p[0]), StudioFilm.whole(p[1])))
        }
        return StudioRange.joined(out, limit: Int.max)
    }
}

/// The lines this device adds to its own notes file. Each is one line of JSON with its end.
public enum StudioLine {
    /// Ten letters and digits, new each time.
    public static func newId() -> String {
        let abc: [Character] = Array("abcdefghijklmnopqrstuvwxyz0123456789")
        var s = ""
        for _ in 0..<10 { s.append(abc[Int.random(in: 0..<abc.count)]) }
        return s
    }

    /// A comment at a frame of the film sent, held to the main clip there. `to`: an answer to that one. `spot`: what it points at.
    public static func note(_ text: String, at frame: Int, film: StudioFilm, spot: StudioSpot? = nil, to: String? = nil, by: String, device: String, now: Date = Date(), id: String = newId()) -> String {
        var o: [(String, JSONValue)] = [("rev", .string(film.rev)), ("f", .number(Double(frame)))]
        if let m = film.mainClip(at: frame) {
            o.append(("clip", .string(m.clip.id)))
            o.append(("off", .number(Double(m.off))))
        }
        if let spot { o += spot.fields }
        o.append(("text", .string(text)))
        o.append(("by", .string(by)))
        if let to { o.append(("to", .string(to))) }
        return line("note", o, device, now, id)
    }

    /// A comment said again as it was (Undo of a delete), under a new id.
    public static func again(_ n: StudioNote, to: String? = nil, device: String, now: Date = Date(), id: String = newId()) -> String {
        var o: [(String, JSONValue)] = [("rev", .string(n.rev)), ("f", .number(Double(n.frame)))]
        if let clip = n.clip { o.append(("clip", .string(clip))) }
        if let off = n.off { o.append(("off", .number(Double(off)))) }
        if let spot = n.spot { o += spot.fields }
        o.append(("text", .string(n.text)))
        o.append(("by", .string(n.by)))
        if let from = n.from { o.append(("from", .string(from))) }
        if let to { o.append(("to", .string(to))) }
        return line("note", o, device, now, id)
    }

    public static func edit(_ id: String, text: String, device: String, now: Date = Date()) -> String {
        line("edit", [("of", .string(id)), ("text", .string(text))], device, now, newId())
    }

    public static func done(_ id: String, _ on: Bool, device: String, now: Date = Date()) -> String {
        line("done", [("of", .string(id)), ("on", .bool(on))], device, now, newId())
    }

    public static func gone(_ id: String, device: String, now: Date = Date()) -> String {
        line("gone", [("of", .string(id))], device, now, newId())
    }

    /// Everything that is out of this version of the film, whole.
    public static func cuts(_ e: StudioEdit, device: String, now: Date = Date()) -> String {
        var ranges: [JSONValue] = []
        for r in e.ranges { ranges.append(.array([.number(Double(r.a)), .number(Double(r.b))])) }
        var o: [(String, JSONValue)] = [("rev", .string(e.film.rev)), ("ranges", .array(ranges))]
        if !e.splits.isEmpty { o.append(("splits", .array(e.splits.map { JSONValue.number(Double($0)) }))) }
        return line("cuts", o, device, now, newId())
    }

    static func line(_ t: String, _ more: [(String, JSONValue)], _ device: String, _ now: Date, _ id: String) -> String {
        let head: [(String, JSONValue)] = [("id", .string(id)), ("t", .string(t)), ("at", .string(DropFolder.stamp(now))), ("device", .string(device))]
        return JSONValue.object(head + more).text + "\n"
    }
}

/// A film in `Studio/` as it is on this device.
public struct StudioEntry: Equatable, Sendable, Identifiable {
    public var film: StudioFilm
    /// its picture, nil while it is still on its way
    public var picture: URL?
    public var under: URL?
    /// the sound of its other languages, by language, as far as it is here
    public var tongueFiles: [String: StudioFiles] = [:]
    public var notes: StudioNotes
    public var id: String { film.id }
    public var edit: StudioEdit { StudioEdit(film: film, notes: notes) }
}

public enum StudioShelf {
    /// Every film in the data folder, the newest sent first.
    public static func films(_ root: URL) -> [StudioEntry] {
        let dir = root.appendingPathComponent(Studio.folder, isDirectory: true)
        let names: [String] = (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []
        var out: [StudioEntry] = []
        for n in names.sorted() { if let e = film(n, root) { out.append(e) } }
        return out.sorted { $0.film.at > $1.film.at }
    }

    public static func film(_ id: String, _ root: URL) -> StudioEntry? {
        guard Studio.isPlain(id) else { return nil }
        let dir = root.appendingPathComponent(Studio.folder, isDirectory: true).appendingPathComponent(id, isDirectory: true)
        guard let d = try? Data(contentsOf: dir.appendingPathComponent("film.json")), let film = StudioFilm.parse(String(decoding: d, as: UTF8.self)), film.id == id else { return nil }
        let fm = FileManager.default
        func there(_ rel: String) -> URL? {
            let u = root.appendingPathComponent(rel)
            return fm.fileExists(atPath: u.path) ? u : nil
        }
        var others: [String: StudioFiles] = [:]
        for t in film.tongues where t.lang != film.speaks {
            others[t.lang] = StudioFiles(cut: t.cut ? there(film.cutPath(t.lang)) : nil, under: t.under ? there(film.underPath(t.lang)) : nil)
        }
        return StudioEntry(film: film, picture: there(film.picturePath), under: there(film.underPath), tongueFiles: others, notes: notes(id, root))
    }

    /// Whether a notes file ends in the middle of a line (the app was stopped while it wrote): the next line starts on one of its own.
    public static func endsOpen(_ file: URL) -> Bool {
        guard let h = try? FileHandle(forReadingFrom: file) else { return false }
        defer { try? h.close() }
        guard let end = try? h.seekToEnd(), end > 0, (try? h.seek(toOffset: end - 1)) != nil, let d = try? h.read(upToCount: 1) else { return false }
        return d.first != 10
    }

    public static func notes(_ id: String, _ root: URL) -> StudioNotes {
        let dir = root.appendingPathComponent("\(Studio.folder)/\(id)/notes", isDirectory: true)
        let names: [String] = (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []
        var files: [String] = []
        for n in names.sorted() where n.hasSuffix(".jsonl") {
            if let d = try? Data(contentsOf: dir.appendingPathComponent(n)) { files.append(String(decoding: d, as: UTF8.self)) }
        }
        return StudioNotes(files: files)
    }
}
