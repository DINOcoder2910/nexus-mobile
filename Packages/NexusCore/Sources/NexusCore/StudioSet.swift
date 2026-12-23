import Foundation

/// A launch film or an ad set he keeps on his devices (the laptop's docs/studio.md, "Launch films and ads"): one folder `Studio/<id>/` with
/// `set.json` (what it is), its films and pictures at full size, and `notes/<device>.jsonl` (what he picked, wrote and said yes to on each
/// device; a device only adds lines to its own file). A line the laptop hasn't taken is waiting, and shows in place meanwhile.
public struct StudioSet: Equatable, Sendable, Identifiable {
    public enum Kind: String, Sendable { case launch, ads }

    public struct Way: Equatable, Sendable, Identifiable {
        public var id: String
        public var name: String
        public var what: String
        public var words: String
        public var pic: String?
    }

    public struct Beat: Equatable, Sendable, Identifiable {
        public var id: String
        public var name: String
        public var secs: Double
        /// what is seen
        public var what: String
        /// words on screen, and words said
        public var words: String
        public var voice: String
        public var note: String
        public var pic: String?
        /// the way picked
        public var way: String?
        public var ways: [Way]

        public var picked: Way? { ways.first { $0.id == way } }
        /// The picture of the way picked, else the beat's own.
        public var shownPic: String? { picked?.pic ?? pic }
        public var shownWhat: String {
            guard let w = picked, !w.what.isEmpty else { return what }
            return w.what
        }
        public var shownWords: String {
            guard let w = picked, !w.words.isEmpty else { return words }
            return w.words
        }
    }

    public struct Board: Equatable, Sendable {
        public var idea: String
        public var who: String
        public var sound: String
        public var made: Bool
        public var beats: [Beat]
        public var secs: Double {
            var n: Double = 0
            for b in beats { n += b.secs }
            return n
        }
    }

    public struct Claim: Equatable, Sendable {
        public var says: String
        public var from: String
    }

    public enum AdState: String, Sendable { case good, off }
    public enum Field: String, Sendable, CaseIterable { case text, headline, line }

    public struct Ad: Equatable, Sendable, Identifiable {
        public var id: String
        public var name: String
        public var idea: String
        public var why: String
        public var month: String
        /// nil: he hasn't said yet
        public var state: AdState?
        public var text: String
        public var headline: String
        public var line: String
        public var claims: [Claim]
        public var link: String
        /// what the check found
        public var wrong: [String]

        public subscript(_ f: Field) -> String {
            get {
                switch f {
                case .text: return text
                case .headline: return headline
                case .line: return line
                }
            }
            set {
                switch f {
                case .text: text = newValue
                case .headline: headline = newValue
                case .line: line = newValue
                }
            }
        }
    }

    public struct Piece: Equatable, Sendable, Identifiable {
        public var id: String
        public var name: String
        public var film: Bool
        public var file: String
        public var bytes: Int
        public var w: Int
        public var h: Int
        public var secs: Double
        public var ad: String?
        public var size: String?
        /// a film's still
        public var pic: String?
        /// the project has changed since it was made
        public var old: Bool

        /// Width over height; a piece that doesn't say is square.
        public var shape: Double { w > 0 && h > 0 ? Double(w) / Double(h) : 1 }

        /// What its size is for, in a word: the five an ad is laid out in, else its numbers.
        public var sizeName: String {
            let r: Double = shape
            if w <= 0 || h <= 0 { return size ?? name }
            if abs(r - 9.0 / 16.0) < 0.02 { return "Story" }
            if abs(r - 0.8) < 0.02 { return "Feed" }
            if abs(r - 1) < 0.02 { return "Square" }
            if abs(r - 16.0 / 9.0) < 0.02 { return "Wide" }
            if abs(r - 1.91) < 0.03 { return "Link" }
            return "\(w) × \(h)"
        }
    }

    public var id: String
    public var kind: Kind
    public var project: String
    public var name: String
    public var device: String
    public var at: String
    public var link: String
    public var board: Board?
    public var ads: [Ad]
    public var pieces: [Piece]
    /// words.md: the store and post words
    public var words: String

    public var films: [Piece] { pieces.filter { $0.film } }
    public var pictures: [Piece] { pieces.filter { !$0.film } }
    public func pieces(of ad: String) -> [Piece] { pieces.filter { $0.ad == ad } }

    /// nil when it isn't a set this can show (half written, or a kind it doesn't know).
    public static func parse(_ text: String) -> StudioSet? {
        guard let v = try? JSONValue.parse(text), let id = v["id"]?.string, Studio.isPlain(id) else { return nil }
        guard let kind = Kind(rawValue: v["kind"]?.string ?? "") else { return nil }
        var board: Board?
        if let b = v["board"], b.object != nil { board = readBoard(b) }
        var ads: [Ad] = []
        for a in v["ads"]?.array ?? [] { if let x = readAd(a) { ads.append(x) } }
        var pieces: [Piece] = []
        for p in v["pieces"]?.array ?? [] { if let x = readPiece(p) { pieces.append(x) } }
        let name: String = str(v["name"])
        return StudioSet(id: id, kind: kind, project: str(v["project"]), name: name.isEmpty ? (kind == .launch ? "Launch film" : "Ads") : name,
                         device: str(v["device"]), at: str(v["at"]), link: str(v["link"]), board: board, ads: ads, pieces: pieces, words: str(v["words"]))
    }

    private static func str(_ v: JSONValue?) -> String { v?.string ?? "" }

    private static func file(_ v: JSONValue?) -> String? {
        guard let s = v?.string, Studio.isPlainFile(s) else { return nil }
        return s
    }

    private static func secs(_ v: JSONValue?) -> Double {
        guard let n = v?.number, n.isFinite, n > 0, n < 100_000 else { return 0 }
        return n
    }

    private static func readBoard(_ v: JSONValue) -> Board {
        var beats: [Beat] = []
        for b in v["beats"]?.array ?? [] {
            guard let id = b["id"]?.string, !id.isEmpty else { continue }
            var ways: [Way] = []
            for w in b["ways"]?.array ?? [] {
                guard let wid = w["id"]?.string, !wid.isEmpty else { continue }
                ways.append(Way(id: wid, name: str(w["name"]), what: str(w["what"]), words: str(w["words"]), pic: file(w["pic"])))
            }
            beats.append(Beat(id: id, name: str(b["name"]), secs: secs(b["secs"]), what: str(b["what"]), words: str(b["words"]), voice: str(b["voice"]),
                              note: str(b["note"]), pic: file(b["pic"]), way: b["way"]?.string, ways: ways))
        }
        return Board(idea: str(v["idea"]), who: str(v["for"]), sound: str(v["sound"]), made: str(v["state"]) == "made", beats: beats)
    }

    private static func readAd(_ a: JSONValue) -> Ad? {
        guard let id = a["id"]?.string, !id.isEmpty else { return nil }
        var claims: [Claim] = []
        for c in a["claims"]?.array ?? [] {
            let says: String = str(c["says"])
            if !says.isEmpty { claims.append(Claim(says: says, from: str(c["from"]))) }
        }
        var wrong: [String] = []
        for w in a["wrong"]?.array ?? [] { if let s = w.string, !s.isEmpty { wrong.append(s) } }
        let copy: JSONValue? = a["copy"]
        return Ad(id: id, name: str(a["name"]), idea: str(a["idea"]), why: str(a["why"]), month: str(a["month"]), state: AdState(rawValue: str(a["state"])),
                  text: str(copy?["text"]), headline: str(copy?["headline"]), line: str(copy?["line"]), claims: claims, link: str(a["link"]), wrong: wrong)
    }

    private static func readPiece(_ p: JSONValue) -> Piece? {
        guard let id = p["id"]?.string, !id.isEmpty, let f = file(p["file"]) else { return nil }
        let kind: String = str(p["kind"])
        guard kind == "film" || kind == "picture" else { return nil }
        return Piece(id: id, name: str(p["name"]), film: kind == "film", file: f, bytes: StudioFilm.whole(p["bytes"]), w: StudioFilm.whole(p["w"]),
                     h: StudioFilm.whole(p["h"]), secs: secs(p["secs"]), ad: p["ad"]?.string, size: p["size"]?.string, pic: file(p["pic"]), old: p["old"]?.bool == true)
    }
}

extension Studio {
    /// A file named in a set, as the last part of a path: never another folder's, never hidden.
    static func isPlainFile(_ s: String) -> Bool {
        guard !s.isEmpty, s.utf8.count <= 200, !s.hasPrefix("."), !s.contains("..") else { return false }
        for part in s.split(separator: ".", omittingEmptySubsequences: false) where !part.isEmpty {
            for u in part.utf8 {
                let letter: Bool = (u >= 97 && u <= 122) || (u >= 65 && u <= 90)
                let digit: Bool = u >= 48 && u <= 57
                if !letter && !digit && u != 45 && u != 95 { return false }
            }
        }
        return true
    }

    public static func asksPath(device: String) -> String { "\(folder)/asks/\(BoardHistory.deviceSlug(device)).jsonl" }

    /// What he typed for a link as a whole web address ("tide.example" is one too); nil when it is none.
    public static func address(_ typed: String) -> String? {
        let t: String = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, t.rangeOfCharacter(from: .whitespacesAndNewlines) == nil else { return nil }
        let low: String = t.lowercased()
        let whole: String = low.hasPrefix("https://") || low.hasPrefix("http://") ? t : "https://\(t)"
        guard let u = URL(string: whole), let host = u.host, !whole.dropFirst(8).contains("://") else { return nil }
        let parts: [Substring] = host.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count >= 2, !parts.contains(where: { $0.isEmpty }) else { return nil }
        return whole
    }

    /// words.md in its parts, each to copy on its own: a heading and what is under it. Words before the first heading have no title, and
    /// a heading within another says which ("App Store: Title").
    public static func wordParts(_ md: String) -> [(title: String, text: String)] {
        var out: [(title: String, text: String)] = []
        var title = "", above = ""
        var lines: [String] = []
        func end() {
            let t: String = lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            if !t.isEmpty { out.append((title, t)) }
            lines = []
        }
        for l in md.components(separatedBy: .newlines) {
            let hashes: Int = l.prefix(while: { $0 == "#" }).count
            if hashes > 0 && hashes <= 6 && l.dropFirst(hashes).hasPrefix(" ") {
                end()
                let own: String = l.dropFirst(hashes).trimmingCharacters(in: .whitespaces)
                if hashes <= 2 { above = hashes == 2 ? own : "" }
                title = hashes > 2 && !above.isEmpty ? "\(above): \(own)" : own
            } else {
                lines.append(l)
            }
        }
        end()
        return out
    }

    /// "2026-12" as "December 2026"; anything else as it was written.
    public static func monthName(_ m: String) -> String {
        let p: [Substring] = m.split(separator: "-")
        let names: [String] = ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"]
        guard p.count >= 2, p[0].count == 4, let n = Int(p[1]), n >= 1, n <= 12 else { return m }
        return "\(names[n - 1]) \(p[0])"
    }
}

/// Every device's lines about a set, taken together.
public struct StudioSetNotes: Equatable, Sendable {
    public struct Line: Equatable, Sendable, Identifiable {
        public enum What: Equatable, Sendable {
            case say(on: String, text: String)
            case way(beat: String, way: String)
            case make
            case state(ad: String, state: StudioSet.AdState?)
            case copy(ad: String, field: StudioSet.Field, text: String)

            /// Two lines with the same key are about the same thing: the newest counts. Words for Claude are each their own.
            var key: String? {
                switch self {
                case .say: return nil
                case .way(let beat, _): return "way \(beat)"
                case .make: return "make"
                case .state(let ad, _): return "state \(ad)"
                case .copy(let ad, let field, _): return "copy \(field.rawValue) \(ad)"
                }
            }
        }
        public var id: String
        public var at: String
        public var device: String
        public var what: What
        /// when the laptop took it, nil while it waits
        public var took: String?
        /// Claude's answer, on the last of the lines it answers
        public var said: String?
    }

    /// What counts, oldest first: nothing taken back, and of a pick only the newest.
    public private(set) var lines: [Line] = []

    public var waiting: [Line] { lines.filter { $0.took == nil } }

    public init() {}

    public init(files: [String]) {
        var all: [Line] = []
        var gone: Set<String> = []
        var took: [String: String] = [:]
        var answers: [(of: [String], said: String)] = []
        for v in StudioJsonl.read(files) {
            let id: String = v["id"]?.string ?? "", at: String = v["at"]?.string ?? ""
            switch v["t"]?.string ?? "" {
            case "gone":
                if let of = v["of"]?.string { gone.insert(of) }
            case "took":
                let of: [String] = StudioJsonl.ids(v["of"])
                for x in of where took[x] == nil { took[x] = at }
                if let said = v["said"]?.string, !said.isEmpty { answers.append((of, said)) }
            default:
                guard let what = Self.what(v), !all.contains(where: { $0.id == id }) else { continue }
                all.append(Line(id: id, at: at, device: v["device"]?.string ?? "", what: what))
            }
        }
        // (a line the laptop took is done, whatever was taken back after)
        all.removeAll { gone.contains($0.id) && took[$0.id] == nil }
        var newest: [String: String] = [:]
        for l in all { if let k = l.what.key { newest[k] = l.id } }
        for l in all {
            if let k = l.what.key, newest[k] != l.id { continue }
            var x: Line = l
            x.took = took[l.id]
            lines.append(x)
        }
        for a in answers {
            if let i = lines.lastIndex(where: { a.of.contains($0.id) }) { lines[i].said = a.said }
        }
    }

    private static func what(_ v: JSONValue) -> Line.What? {
        switch v["t"]?.string ?? "" {
        case "say":
            guard let on = v["on"]?.string, let text = v["text"]?.string, !text.isEmpty else { return nil }
            return .say(on: on, text: text)
        case "way":
            guard let beat = v["beat"]?.string, let way = v["way"]?.string else { return nil }
            return .way(beat: beat, way: way)
        case "make": return .make
        case "state":
            guard let ad = v["ad"]?.string else { return nil }
            return .state(ad: ad, state: StudioSet.AdState(rawValue: v["state"]?.string ?? ""))
        case "copy":
            guard let ad = v["ad"]?.string, let f = StudioSet.Field(rawValue: v["field"]?.string ?? ""), let text = v["text"]?.string else { return nil }
            return .copy(ad: ad, field: f, text: text)
        default: return nil
        }
    }

    /// His yes to the storyboard, while the laptop hasn't taken it.
    public var make: Line? { waiting.first { $0.what == .make } }

    /// Words for Claude about one thing (`all`, `beat:…`, `ad:…`, `piece:…`), with its answers.
    public func said(on: String) -> [Line] {
        lines.filter { l in
            if case .say(let o, _) = l.what { return o == on }
            return false
        }
    }

    /// Claude's answers to lines that are no words of his (a yes, a pick): the last of them.
    public var answer: Line? {
        lines.last { l in
            if case .say = l.what { return false }
            return l.said != nil
        }
    }

    /// Whether a pick is still on its way to the laptop.
    public func waits(_ what: Line.What) -> Bool {
        guard let k = what.key else { return false }
        return lines.contains { $0.took == nil && $0.what.key == k }
    }

    /// The set with his picks and words in place. One the laptop took counts until a set made after that arrives: it has it in it, or
    /// something newer.
    public func over(_ sent: StudioSet) -> StudioSet {
        var s: StudioSet = sent
        for l in lines {
            if let t = l.took, t <= sent.at { continue }
            switch l.what {
            case .say, .make: continue
            case .way(let beat, let way):
                guard let i = s.board?.beats.firstIndex(where: { $0.id == beat }), s.board?.beats[i].ways.contains(where: { $0.id == way }) == true else { continue }
                s.board?.beats[i].way = way
            case .state(let ad, let state):
                if let i = s.ads.firstIndex(where: { $0.id == ad }) { s.ads[i].state = state }
            case .copy(let ad, let field, let text):
                if let i = s.ads.firstIndex(where: { $0.id == ad }) { s.ads[i][field] = text }
            }
        }
        return s
    }
}

/// A launch film or ads he asked for from a device, by a link.
public struct StudioAsk: Equatable, Sendable, Identifiable {
    public var id: String
    public var kind: StudioSet.Kind
    public var link: String
    public var text: String
    public var device: String
    public var at: String
    /// when the laptop took it, nil while it waits
    public var took: String?
    /// the project it started
    public var project: String?

    /// Every device's asks still worth showing, newest first: waiting, or started and its set not here yet. One he turned down is gone.
    public static func open(files: [String], projects: Set<String>, now: Date = Date()) -> [StudioAsk] {
        var all: [StudioAsk] = []
        var gone: Set<String> = []
        var took: [String: (at: String, project: String?)] = [:]
        for v in StudioJsonl.read(files) {
            let id: String = v["id"]?.string ?? "", at: String = v["at"]?.string ?? ""
            switch v["t"]?.string ?? "" {
            case "ask":
                guard let kind = StudioSet.Kind(rawValue: v["kind"]?.string ?? ""), !all.contains(where: { $0.id == id }) else { continue }
                all.append(StudioAsk(id: id, kind: kind, link: v["link"]?.string ?? "", text: v["text"]?.string ?? "", device: v["device"]?.string ?? "", at: at))
            case "gone":
                if let of = v["of"]?.string { gone.insert(of) }
            case "took":
                let project: String? = v["project"]?.string
                for x in StudioJsonl.ids(v["of"]) { took[x] = (at, project) }
            default: continue
            }
        }
        var out: [StudioAsk] = []
        for a in all {
            guard let t = took[a.id] else {
                if !gone.contains(a.id) { out.append(a) }
                continue
            }
            guard let p = t.project, !projects.contains(p) else { continue }
            // (a project he threw away on the laptop never sends a set: a week is enough to wait)
            if let d = DropFolder.date(t.at), now.timeIntervalSince(d) > 7 * 86400 { continue }
            var x: StudioAsk = a
            x.took = t.at
            x.project = p
            out.append(x)
        }
        return out.reversed()
    }
}

/// Lines of JSON from several devices, in the order they were written.
enum StudioJsonl {
    static func read(_ files: [String]) -> [JSONValue] {
        var lines: [(at: String, id: String, v: JSONValue)] = []
        for f in files {
            for l in f.split(whereSeparator: { $0 == "\n" || $0 == "\r\n" }) {
                guard let v = try? JSONValue.parse(String(l)), let id = v["id"]?.string, !id.isEmpty, v["t"]?.string != nil else { continue }
                lines.append((v["at"]?.string ?? "", id, v))
            }
        }
        lines.sort { $0.at != $1.at ? $0.at < $1.at : $0.id < $1.id }
        return lines.map { $0.v }
    }

    /// `of`: a list of ids, or one alone.
    static func ids(_ v: JSONValue?) -> [String] {
        if let s = v?.string { return [s] }
        var out: [String] = []
        for x in v?.array ?? [] { if let s = x.string { out.append(s) } }
        return out
    }

    static func files(_ dir: URL) -> [String] {
        let names: [String] = (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []
        var out: [String] = []
        for n in names.sorted() where n.hasSuffix(".jsonl") {
            if let d = try? Data(contentsOf: dir.appendingPathComponent(n)) { out.append(String(decoding: d, as: UTF8.self)) }
        }
        return out
    }
}

extension StudioLine {
    /// `on`: `all`, `beat:<id>`, `ad:<id>` or `piece:<id>`.
    public static func say(_ text: String, on: String, device: String, now: Date = Date(), id: String = newId()) -> String {
        line("say", [("on", .string(on)), ("text", .string(text))], device, now, id)
    }

    public static func way(beat: String, way: String, device: String, now: Date = Date(), id: String = newId()) -> String {
        line("way", [("beat", .string(beat)), ("way", .string(way))], device, now, id)
    }

    public static func make(device: String, now: Date = Date(), id: String = newId()) -> String {
        line("make", [], device, now, id)
    }

    public static func state(ad: String, _ state: StudioSet.AdState?, device: String, now: Date = Date(), id: String = newId()) -> String {
        let v: JSONValue = state.map { JSONValue.string($0.rawValue) } ?? .null
        return line("state", [("ad", .string(ad)), ("state", v)], device, now, id)
    }

    public static func copy(ad: String, _ field: StudioSet.Field, _ text: String, device: String, now: Date = Date(), id: String = newId()) -> String {
        line("copy", [("ad", .string(ad)), ("field", .string(field.rawValue)), ("text", .string(text))], device, now, id)
    }

    public static func ask(_ kind: StudioSet.Kind, link: String, text: String, device: String, now: Date = Date(), id: String = newId()) -> String {
        var o: [(String, JSONValue)] = [("kind", .string(kind.rawValue)), ("link", .string(link))]
        if !text.isEmpty { o.append(("text", .string(text))) }
        return line("ask", o, device, now, id)
    }
}

/// A set in `Studio/` as it is on this device.
public struct StudioSetEntry: Equatable, Sendable, Identifiable {
    /// as the laptop sent it
    public var sent: StudioSet
    public var notes: StudioSetNotes
    /// with his picks and words in place
    public var shown: StudioSet
    /// the files in its folder now
    public var there: Set<String>
    public var folder: URL
    public var id: String { sent.id }

    public init(sent: StudioSet, notes: StudioSetNotes, there: Set<String>, folder: URL) {
        self.sent = sent; self.notes = notes; self.there = there; self.folder = folder
        shown = notes.over(sent)
    }

    /// A file it names, nil while that is still on its way.
    public func file(_ name: String?) -> URL? {
        guard let name, there.contains(name) else { return nil }
        return folder.appendingPathComponent(name)
    }

    public var coming: Int { shown.pieces.filter { !there.contains($0.file) }.count }

    /// His yes is wanted: a draft he hasn't said yes to since the laptop last sent it.
    public enum Yes: Equatable, Sendable { case no, wanted, waiting, making }
    public var yes: Yes {
        guard shown.kind == .launch, let b = shown.board, !b.made else { return .no }
        if notes.make != nil { return .waiting }
        if let l = notes.lines.last(where: { $0.what == .make }), let t = l.took, t > sent.at { return .making }
        return b.beats.isEmpty ? .no : .wanted
    }

    /// Ads he hasn't said good or leave out to.
    public var newAds: Int { shown.ads.filter { $0.state == nil }.count }

    /// What its tile says waits, in a few words; nil when nothing does.
    public var waits: String? {
        var parts: [String] = []
        if yes == .wanted { parts.append("Storyboard waiting for your yes") }
        if yes == .making { parts.append("The film is on its way") }
        if shown.kind == .ads && newAds > 0 { parts.append(newAds == 1 ? "1 new ad" : "\(newAds) new ads") }
        if !notes.waiting.isEmpty { parts.append("Waiting for your laptop") }
        if parts.isEmpty && coming > 0 { parts.append("Still on its way from your laptop") }
        return parts.isEmpty ? nil : parts.joined(separator: ". ")
    }

    /// The picture on its tile: a finished film's still or a picture, else the storyboard's first.
    public var cover: String? {
        for p in shown.films { if let s = p.pic, there.contains(s) { return s } }
        for p in shown.pictures where there.contains(p.file) { return p.file }
        for b in shown.board?.beats ?? [] { if let s = b.shownPic, there.contains(s) { return s } }
        return nil
    }
}

extension StudioShelf {
    /// Every launch film and ad set in the data folder, the newest sent first.
    public static func sets(_ root: URL) -> [StudioSetEntry] {
        let dir = root.appendingPathComponent(Studio.folder, isDirectory: true)
        let names: [String] = (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []
        var out: [StudioSetEntry] = []
        for n in names.sorted() { if let e = set(n, root) { out.append(e) } }
        return out.sorted { $0.sent.at > $1.sent.at }
    }

    public static func set(_ id: String, _ root: URL) -> StudioSetEntry? {
        guard Studio.isPlain(id) else { return nil }
        let dir = root.appendingPathComponent("\(Studio.folder)/\(id)", isDirectory: true)
        guard let d = try? Data(contentsOf: dir.appendingPathComponent("set.json")), let s = StudioSet.parse(String(decoding: d, as: UTF8.self)), s.id == id else { return nil }
        let files: [String] = (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []
        return StudioSetEntry(sent: s, notes: StudioSetNotes(files: StudioJsonl.files(dir.appendingPathComponent("notes", isDirectory: true))), there: Set(files), folder: dir)
    }

    public static func asks(_ root: URL, sets: [StudioSetEntry]) -> [StudioAsk] {
        let dir = root.appendingPathComponent("\(Studio.folder)/asks", isDirectory: true)
        return StudioAsk.open(files: StudioJsonl.files(dir), projects: Set(sets.map { $0.sent.project }))
    }
}
