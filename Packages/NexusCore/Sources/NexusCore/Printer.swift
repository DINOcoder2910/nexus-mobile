import Foundation

/// The 3D printer on the iPad and iPhone (Dec 13 2026, Roadmap i8djte2d): the laptop's last report (`printer/now.json`, nexus
/// desktop/backend/src/printer.rs `now_view`), the print archive the laptop files from the printer's microSD card
/// (`printer/archive/<day> <name>/print.json`, printercard.rs), the camera's own protocol (the P1S sends JPEG pictures one after
/// another over TLS on port 6000 after an 80-byte login with the access code), and the pictures inside a Motion JPEG timelapse.
/// Nexus only reads the printer: nothing here starts, pauses or stops a print.
public enum Printer {
    public struct Spool: Equatable { public var slot: String; public var type: String; public var color: String; public var remain: Int?; public var active: Bool }
    /// a message the printer itself shows (its HMS code, as Bambu's wiki names it)
    public struct Hms: Equatable { public var code: String; public var level: Int; public var words: String; public var link: String }

    /// what watching for problems spotted in this print (only when he turned it on; the laptop spots, every device shows)
    public struct Problem: Equatable { public var title: String; public var words: String; public var when: String }

    public struct Now: Equatable {
        public var at: String
        public var state: String
        public var words: String
        public var job: String
        public var percent: Int?
        public var left: Int?
        public var eta: String?
        public var layer: Int?
        public var layers: Int?
        public var nozzle: Double?
        public var nozzleTarget: Double?
        public var bed: Double?
        public var bedTarget: Double?
        public var error: String?
        public var filament: [Spool]
        public var hms: [Hms]
        /// watching for problems is on (`printer/settings.json`)
        public var spot: Bool
        public var problems: [Problem]
        /// printing, getting ready or paused
        public var busy: Bool { ["RUNNING", "PREPARE", "PAUSE", "SLICING"].contains(state) }
    }

    public static func now(_ text: String) -> Now? {
        guard let v = try? JSONValue.parse(text), v["state"] != nil else { return nil }
        let n = { (k: String) in v[k]?.number }
        let i = { (k: String) in v[k]?.number.map { Int($0) } }
        let fil = (v["filament"]?.array ?? []).map { f in
            Spool(slot: f["slot"]?.string ?? "", type: f["type"]?.string ?? "", color: f["color"]?.string ?? "", remain: f["remain"]?.number.map { Int($0) }, active: f["active"]?.bool == true)
        }
        let hms = (v["hms"]?.array ?? []).map { h in
            Hms(code: h["code"]?.string ?? "", level: Int(h["level"]?.number ?? 4), words: h["words"]?.string ?? "", link: h["link"]?.string ?? "")
        }
        let problems = (v["problems"]?.array ?? []).map { p in
            Problem(title: p["title"]?.string ?? "", words: p["words"]?.string ?? "", when: p["when"]?.string ?? "")
        }
        return Now(at: v["at"]?.string ?? "", state: v["state"]?.string ?? "", words: v["words"]?.string ?? "", job: v["job"]?.string ?? "",
                   percent: i("percent"), left: i("left"), eta: v["eta"]?["time"]?.string, layer: i("layer"), layers: i("layers"),
                   nozzle: n("nozzle"), nozzleTarget: n("nozzleTarget"), bed: n("bed"), bedTarget: n("bedTarget"), error: v["error"]?.string,
                   filament: fil, hms: hms, spot: v["spot"]?.bool == true, problems: problems)
    }

    public struct ArchiveFile: Equatable { public var file: String; public var kind: String; public var size: Int }
    public struct ArchivePrint: Equatable { public var start: String; public var end: String?; public var result: String?; public var min: Int?; public var timelapse: String }
    public struct Archived: Identifiable, Equatable {
        /// its folder in the data folder, `printer/archive/<day> <name>`
        public var id: String
        public var name: String
        public var day: String
        public var picture: String?
        public var project: String?
        public var projectName: String?
        public var files: [ArchiveFile]
        public var prints: [ArchivePrint]
        public var timelapses: [String] { files.filter { $0.kind == "timelapse" }.map(\.file) }
        public var size: Int { files.reduce(0) { $0 + $1.size } }
        /// the last time it printed (or the day it was brought in), for newest first
        public var last: String { prints.map { $0.end ?? $0.start }.max() ?? day }
    }

    public static func archived(folder: String, _ text: String) -> Archived? {
        guard let v = try? JSONValue.parse(text), let name = v["name"]?.string else { return nil }
        let files = (v["files"]?.array ?? []).map { ArchiveFile(file: $0["file"]?.string ?? "", kind: $0["kind"]?.string ?? "", size: Int($0["size"]?.number ?? 0)) }
        let prints = (v["prints"]?.array ?? []).map { p in
            ArchivePrint(start: p["start"]?.string ?? "", end: p["end"]?.string, result: p["result"]?.string, min: p["min"]?.number.map { Int($0) }, timelapse: p["timelapse"]?.string ?? "")
        }
        let pn = v["projectName"]?.string
        return Archived(id: folder, name: name, day: v["day"]?.string ?? "", picture: v["picture"]?.string, project: v["project"]?.string,
                        projectName: (pn?.isEmpty ?? true) ? nil : pn, files: files, prints: prints)
    }

    /// every archived print under the data folder, newest first
    public static func archive(root: URL) -> [Archived] {
        let dir = root.appendingPathComponent("printer/archive", isDirectory: true)
        let names = (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []
        let out = names.compactMap { n -> Archived? in
            guard let d = try? Data(contentsOf: dir.appendingPathComponent(n).appendingPathComponent("print.json")) else { return nil }
            return archived(folder: "printer/archive/\(n)", String(decoding: d, as: UTF8.self))
        }
        return out.sorted { ($0.last, $0.id) > ($1.last, $1.id) }
    }

    // MARK: the camera

    /// the camera's login: four little-endian words (0x40, 0x3000, 0, 0), then "bblp" and the access code, each in 32 bytes
    /// watching for problems: on when `printer/settings.json` says {"spot": true} (one switch for every device)
    public static func spotOn(_ text: String?) -> Bool {
        guard let text, let v = try? JSONValue.parse(text) else { return false }
        return v["spot"]?.bool == true
    }
    public static func spotSettings(_ on: Bool) -> String { on ? "{\"spot\": true}" : "{\"spot\": false}" }

    public static func cameraLogin(code: String) -> Data {
        var d = Data()
        for w: UInt32 in [0x40, 0x3000, 0, 0] { withUnsafeBytes(of: w.littleEndian) { d.append(contentsOf: $0) } }
        for t in ["bblp", code] {
            var f = [UInt8](repeating: 0, count: 32)
            let b = Array(t.utf8.prefix(32))
            f.replaceSubrange(0..<b.count, with: b)
            d.append(contentsOf: f)
        }
        return d
    }

    /// What comes in from the camera, put together into pictures: each a 16-byte head (its first little-endian word the size)
    /// and the JPEG. `add` returns the pictures complete so far; `failed` once something that isn't a picture came.
    public struct CameraReader {
        private var buf = Data()
        public private(set) var failed = false
        public init() {}
        public mutating func add(_ d: Data) -> [Data] {
            buf.append(d)
            var out: [Data] = []
            while buf.count >= 16 {
                let b = [UInt8](buf.prefix(4))
                let size = Int(b[0]) | Int(b[1]) << 8 | Int(b[2]) << 16 | Int(b[3]) << 24
                if size == 0 || size > 8 << 20 { failed = true; buf.removeAll(); return out }
                guard buf.count >= 16 + size else { break }
                let jpg = Data(buf[buf.startIndex + 16 ..< buf.startIndex + 16 + size])
                buf = Data(buf.dropFirst(16 + size))
                guard jpg.count > 2, jpg[jpg.startIndex] == 0xFF, jpg[jpg.startIndex + 1] == 0xD8 else { failed = true; buf.removeAll(); return out }
                out.append(jpg)
            }
            return out
        }
    }

    // MARK: timelapses

    /// The pictures of a Motion JPEG timelapse (the P1S films AVI): each `00dc` chunk of its `movi` list; for anything else, the
    /// pictures between JPEG start and end marks. Ranges into `d`.
    public static func mjpegFrames(_ d: Data) -> [Range<Int>] {
        let b = [UInt8](d)
        var out: [Range<Int>] = []
        func tag(_ i: Int) -> String { i + 4 <= b.count ? String(decoding: b[i..<i + 4], as: UTF8.self) : "" }
        func u32(_ i: Int) -> Int { i + 4 <= b.count ? Int(b[i]) | Int(b[i + 1]) << 8 | Int(b[i + 2]) << 16 | Int(b[i + 3]) << 24 : 0 }
        if tag(0) == "RIFF" && tag(8) == "AVI " {
            var i = 12
            var movi = -1
            while i + 12 <= b.count {
                let n = u32(i + 4)
                if tag(i) == "LIST" && tag(i + 8) == "movi" { movi = i + 12; break }
                i += 8 + n + (n & 1)
            }
            i = movi
            while movi > 0 && i + 8 <= b.count {
                let id = tag(i)
                let n = u32(i + 4)
                if id == "LIST" { i += 12; continue }
                if id == "idx1" { break }
                let bytes = Array(id.utf8)
                if bytes.count == 4, bytes[2] == UInt8(ascii: "d"), bytes[3] == UInt8(ascii: "c") || bytes[3] == UInt8(ascii: "b"), n > 4, i + 8 + n <= b.count, b[i + 8] == 0xFF, b[i + 9] == 0xD8 {
                    out.append(i + 8 ..< i + 8 + n)
                }
                i += 8 + n + (n & 1)
            }
            if !out.isEmpty { return out }
        }
        var i = 0
        while i + 3 < b.count {
            if b[i] == 0xFF, b[i + 1] == 0xD8, b[i + 2] == 0xFF {
                var j = i + 2
                while j + 1 < b.count && !(b[j] == 0xFF && b[j + 1] == 0xD9) { j += 1 }
                if j + 1 >= b.count { break }
                out.append(i ..< j + 2)
                i = j + 2
            } else { i += 1 }
        }
        return out
    }
}

// MARK: the print queue

/// The one print queue (Dec 28 2026; `printer/queue.yaml`, the laptop's desktop/src/printer/PrintQueue.tsx and queueorder.ts): what the
/// shared backend's `printer` answers of it, and the plain rules of its order. Nexus never starts a print.
extension Printer {
    public struct Queued: Identifiable, Equatable, Sendable {
        public var id: String
        public var name: String
        /// the project it is for: its id, and its name
        public var project: String
        public var projectName: String
        public var part: String
        public var material: String
        public var note: String
        public var link: String
        /// the day he ticked it, and when a print of its name finished
        public var done: String
        public var printed: String
        /// its filament isn't in the printer now
        public var needsLoad: Bool

        public var over: Bool { !done.isEmpty || !printed.isEmpty }
        /// the day it was printed
        public var overDay: String { String((done.isEmpty ? printed : done).prefix(10)) }

        /// what it is for, its part, its filament (unless the row says to load it) and the note
        public var line: String {
            var out: [String] = []
            if !projectName.isEmpty { out.append("for " + projectName) }
            if !part.isEmpty && part != name { out.append(part) }
            if !material.isEmpty && !(needsLoad && !over) { out.append(material) }
            if !note.isEmpty { out.append(WrittenWords.plain(note)) }
            return out.joined(separator: ", ")
        }
    }

    public struct Queue: Equatable, Sendable {
        public struct Project: Identifiable, Equatable, Sendable { public var id: String; public var name: String }
        /// every print on the list, in its order, the printed ones too
        public var items: [Queued]
        /// his projects, for "for which project"
        public var projects: [Project]

        public var ids: [String] { items.map(\.id) }
        public var done: [Queued] { items.filter(\.over) }
        /// what still waits, without the one that is printing now
        public func waiting(without running: String?) -> [Queued] { items.filter { !$0.over && $0.id != running } }
        /// the one the printer is printing now
        public func running(_ now: Now?) -> Queued? {
            guard let now, now.busy else { return nil }
            return items.first { !$0.over && Printer.sameJob(now.job, name: $0.name, part: $0.part) }
        }
        /// the same list with one print at another place, shown at once while the file is written
        public func moved(_ id: String, to: Int) -> Queue {
            guard let i = items.firstIndex(where: { $0.id == id }) else { return self }
            var out = self
            let x = out.items.remove(at: i)
            out.items.insert(x, at: min(max(0, to), out.items.count))
            return out
        }
    }

    /// the `printer` command's answer
    public static func queue(_ v: JSONValue) -> Queue {
        func str(_ x: JSONValue, _ k: String) -> String { x[k]?.string ?? "" }
        let projects = (v["projects"]?.array ?? []).compactMap { (p: JSONValue) -> Queue.Project? in
            p["id"]?.string.map { Queue.Project(id: $0, name: str(p, "name")) }
        }
        let items = (v["queue"]?.array ?? []).compactMap { (x: JSONValue) -> Queued? in
            guard let id = x["id"]?.string, !id.isEmpty else { return nil }
            let project = str(x, "project")
            // (the project may have another name since)
            let kept = str(x, "projectName").isEmpty ? project : str(x, "projectName")
            let name = projects.first { $0.id == project }?.name ?? kept
            return Queued(id: id, name: str(x, "name"), project: project, projectName: name, part: str(x, "part"), material: str(x, "material"), note: str(x, "note"),
                          link: str(x, "link"), done: str(x, "done"), printed: str(x, "printed"), needsLoad: x["needsLoad"]?.bool == true)
        }
        return Queue(items: items, projects: projects)
    }

    /// The one row that moved between two orders of the same ids, and where it went (`printerQueueMove`).
    public static func movedTo(_ was: [String], _ now: [String]) -> (id: String, to: Int)? {
        guard was.count == now.count, let i = was.indices.first(where: { was[$0] != now[$0] }) else { return nil }
        // the row now standing here came up from below, unless the one that stood here went down
        let id = i + 1 < now.count && now[i + 1] == was[i] ? now[i] : was[i]
        guard let to = now.firstIndex(of: id) else { return nil }
        return (id, to)
    }

    /// The row a dragged one is dropped at: it takes a neighbour's place once it is over half of it. `heights`: every row's, in order.
    public static func dropRow(from: Int, by: Double, heights: [Double]) -> Int {
        guard heights.indices.contains(from) else { return from }
        var at = from, left = abs(by)
        let step = by < 0 ? -1 : 1
        while heights.indices.contains(at + step), left > heights[at + step] / 2 {
            at += step
            left -= heights[at]
        }
        return at
    }

    /// The printer's job is this print: by its name or its part, whatever plate and file ending Bambu Studio adds.
    public static func sameJob(_ job: String, name: String, part: String = "") -> Bool {
        let j = bare(job)
        return !j.isEmpty && (j == bare(name) || (!part.isEmpty && j == bare(part)))
    }

    private static func bare(_ s: String) -> String {
        var t = s.lowercased()
        for (find, put) in [("\\.(gcode|3mf|stl)", ""), ("[\\s_-]*plate[\\s_-]*[0-9]+", ""), ("[\\s_-]+", " ")] {
            t = t.replacingOccurrences(of: find, with: put, options: .regularExpression)
        }
        return t.trimmingCharacters(in: .whitespaces)
    }

    /// the job's name without its file ending
    public static func jobName(_ job: String) -> String {
        let t = job.replacingOccurrences(of: "(\\.gcode)?\\.3mf$", with: "", options: [.regularExpression, .caseInsensitive])
        return t.isEmpty ? "A print" : t
    }

    /// "41m left, done at 10:43"
    public static func nowLine(_ n: Now) -> String {
        var out: [String] = []
        if n.state == "PAUSE" { out.append("paused") }
        if let l = n.left { out.append((l >= 60 ? "\(l / 60)h \(l % 60)m" : l > 0 ? "\(l)m" : "under a minute") + " left") }
        if let e = n.eta { out.append("done at " + e) }
        return out.isEmpty ? n.words : out.joined(separator: ", ")
    }

    /// what is wrong at the printer, in a line; "" when nothing is. `spot`: watching for problems is on
    public static func trouble(_ n: Now?, spot: Bool) -> String {
        guard let n else { return "" }
        if !(n.error ?? "").isEmpty || !n.hms.isEmpty { return "The printer reports a problem" }
        return spot ? n.problems.first?.title ?? "" : ""
    }
}
