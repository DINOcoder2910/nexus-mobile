import Foundation

// What sync is moving, for the sync view (the Nexus repo's docs/sync.md "What's moving"): each file going to the hub or coming
// from another device through it, its size, how far along it is, the speed, the time left, today's totals and the last transfers.
// The sync client tells it each step; the view reads `snapshot(at:)`. The laptop's renderer/src/sync/transfers.js is the same
// tracker and the same words: nexus dev/shared/sync-transfers (copied to Tests/NexusCoreTests/Fixtures/shared) holds the answers
// both must give.
//
// Light on purpose: no timer of its own. A step is a few dictionary operations; the speed comes from samples taken at those steps
// (and when the view looks), and a moving file's bytes are read from its URLSession task only when the view asks.

/// One file on its way, or one that arrived (or didn't).
public struct SyncTransfer: Codable, Equatable, Sendable, Identifiable {
    public var path: String
    public var name: String
    /// "in" (from another device, through the hub) or "out" (to the hub)
    public var dir: String
    /// "file", or "delete" (a deletion going out, or one coming in)
    public var kind: String
    /// Who it comes from (the device that changed it on the hub); "" going out.
    public var peer: String
    public var size: Int64
    public var done: Int64
    /// "waiting", "moving", "done" or "failed"
    public var state: String
    /// ms since 1970
    public var started: Double?
    public var ended: Double?
    public var note: String?

    public var id: String { "\(dir)|\(path)|\(Int64(ended ?? 0))" }
    public var isIn: Bool { dir == "in" }
    public var folder: String {
        guard let i = path.lastIndex(of: "/") else { return "" }
        return String(path[..<i])
    }

    public init(path: String, dir: String, kind: String = "file", peer: String = "", size: Int64 = 0) {
        self.path = path
        self.name = String(path.split(separator: "/").last ?? Substring(path))
        self.dir = dir
        self.kind = kind
        self.peer = peer
        self.size = max(0, size)
        self.done = 0
        self.state = "waiting"
        self.started = nil
        self.ended = nil
        self.note = nil
    }
}

/// Files and bytes one way.
public struct SyncSide: Codable, Equatable, Sendable {
    public var files: Int
    public var bytes: Int64
    public init(files: Int = 0, bytes: Int64 = 0) {
        self.files = files
        self.bytes = bytes
    }
}

/// In and out (stored as {in, out}, as the laptop keeps it).
public struct SyncSides: Codable, Equatable, Sendable {
    public var incoming: SyncSide
    public var outgoing: SyncSide
    enum CodingKeys: String, CodingKey {
        case incoming = "in"
        case outgoing = "out"
    }
    public init(incoming: SyncSide = SyncSide(), outgoing: SyncSide = SyncSide()) {
        self.incoming = incoming
        self.outgoing = outgoing
    }
    public func side(_ dir: String) -> SyncSide { dir == "in" ? incoming : outgoing }
}

/// What the sync view shows at one moment.
public struct SyncTransfersSnapshot: Equatable, Sendable {
    public var moving: [SyncTransfer] = []
    /// The first 30 waiting, in order.
    public var waiting: [SyncTransfer] = []
    public var waitingCount = 0
    /// What is still to move (a moving file counts what it has left).
    public var left = SyncSide()
    public var leftWays = SyncSides()
    /// Bytes a second each way over the last 8 s; nil while it can't be told (or nothing moves that way).
    public var speedIn: Int64?
    public var speedOut: Int64?
    /// Seconds left; nil while it can't be told.
    public var eta: Int?
    /// The last 30, newest first.
    public var recent: [SyncTransfer] = []
    public var day = ""
    public var today = SyncSides()

    public init() {}
    public var isMoving: Bool { left.files > 0 }
    public func speed(_ dir: String) -> Int64? { dir == "in" ? speedIn : speedOut }
}

/// The tracker. A class with a lock: the sync client (an actor) writes it, the view reads it on the main actor.
public final class SyncTransfers: @unchecked Sendable {
    public static let windowMs: Double = 8000
    static let keep = 100
    static let showRecent = 30
    static let showWaiting = 30

    private struct Saved: Codable {
        var v: Int
        var day: String
        var today: SyncSides
        var recent: [SyncTransfer]
        var lastSpeed: LastSpeed
    }
    private struct LastSpeed: Codable {
        var incoming: Int64?
        var outgoing: Int64?
        enum CodingKeys: String, CodingKey {
            case incoming = "in"
            case outgoing = "out"
        }
    }
    private struct Sample {
        var at: Double
        var moved: Int64
    }

    private let lock = NSLock()
    /// keys in plan order (may hold keys already gone: skipped and compacted when read)
    private var order: [String] = []
    private var queue: [String: SyncTransfer] = [:]
    private var recent: [SyncTransfer] = []
    private var day = ""
    private var today = SyncSides()
    private var lastSpeedIn: Int64?
    private var lastSpeedOut: Int64?
    private var movedIn: Int64 = 0
    private var movedOut: Int64 = 0
    private var samplesIn: [Sample] = []
    private var samplesOut: [Sample] = []
    /// How many bytes the moving file's task has sent or received (the transport sets it when the task starts).
    private var live: (@Sendable () -> Int64)?

    public init() {}

    /// From what `saved()` gave (nil or unreadable: a fresh start).
    public convenience init(saved data: Data?) {
        self.init()
        guard let data, let s = try? JSONDecoder().decode(Saved.self, from: data) else { return }
        recent = Array(s.recent.prefix(Self.keep))
        day = s.day
        today = s.today
        lastSpeedIn = s.lastSpeed.incoming
        lastSpeedOut = s.lastSpeed.outgoing
    }

    /// What is kept between runs: the last transfers, today's totals, the last speeds.
    public func saved() -> Data? {
        lock.lock()
        defer { lock.unlock() }
        let s = Saved(v: 1, day: day, today: today, recent: recent, lastSpeed: LastSpeed(incoming: lastSpeedIn, outgoing: lastSpeedOut))
        return try? JSONEncoder().encode(s)
    }

    public static func now() -> Double { Date().timeIntervalSince1970 * 1000 }

    // MARK: words (the same as the laptop's)

    /// "0 B", "900 B", "1.5 KB", "12 MB", "1.2 GB": 1024 steps, one decimal under 10
    public static func sizeWords(_ bytes: Int64) -> String {
        let n = max(0, bytes)
        if n < 1024 { return "\(n) B" }
        let units = ["KB", "MB", "GB", "TB"]
        var v = Double(n) / 1024
        var i = 0
        while v >= 1024 && i < units.count - 1 {
            v /= 1024
            i += 1
        }
        if v < 10 {
            let r = (v * 10).rounded() / 10
            if r >= 10 { return "10 \(units[i])" }
            let whole = r == r.rounded()
            let text = whole ? String(Int(r)) : String(format: "%.1f", r)
            return "\(text) \(units[i])"
        }
        let r = Int(v.rounded())
        if r >= 1024 && i < units.count - 1 { return "1 \(units[i + 1])" }
        return "\(r) \(units[i])"
    }

    /// "2 MB/s", or "" while there is no speed yet
    public static func speedWords(_ bps: Int64?) -> String {
        guard let bps else { return "" }
        return sizeWords(bps) + "/s"
    }

    /// The time left in words, or "" while it can't be told.
    public static func etaWords(_ seconds: Int?) -> String {
        guard let sec = seconds else { return "" }
        if sec < 10 { return "a few seconds left" }
        if sec < 60 { return "under a minute left" }
        let m = Int((Double(sec) / 60).rounded(.up))
        if m < 60 { return "about \(m) min left" }
        let h = m / 60
        let r = m % 60
        return r > 0 ? "about \(h) h \(r) min left" : "about \(h) h left"
    }

    // MARK: steps

    private func key(_ dir: String, _ path: String) -> String { dir + "|" + path }

    private func speedNow(_ dir: String) -> Int64? {
        let s = dir == "in" ? samplesIn : samplesOut
        guard s.count >= 2, let a = s.first, let b = s.last else { return nil }
        let span = b.at - a.at
        if span < 1000 || b.moved <= a.moved { return nil } // too short to tell, or nothing moved (waiting, not slow)
        let bytes = Double(b.moved - a.moved)
        return Int64((bytes * 1000 / span).rounded(.down))
    }

    private func sample(_ dir: String, _ at: Double) {
        var s = dir == "in" ? samplesIn : samplesOut
        s.append(Sample(at: at, moved: dir == "in" ? movedIn : movedOut))
        // keep the window, and the one sample just before it as its start
        while s.count > 2 && s[1].at <= at - Self.windowMs { s.removeFirst() }
        if dir == "in" { samplesIn = s } else { samplesOut = s }
        if let v = speedNow(dir) {
            if dir == "in" { lastSpeedIn = v } else { lastSpeedOut = v }
        }
    }

    private func addMoved(_ dir: String, _ n: Int64) {
        if dir == "in" { movedIn += n } else { movedOut += n }
    }

    /// A new day (the store's today): today's totals start again.
    public func setDay(_ d: String) {
        lock.lock()
        defer { lock.unlock() }
        if !d.isEmpty && d != day {
            day = d
            today = SyncSides()
        }
    }

    /// Files about to go (dir "out", to the hub) or come (dir "in", from `peer`).
    public func plan(_ dir: String, _ files: [SyncTransfer], at: Double) {
        lock.lock()
        defer { lock.unlock() }
        planLocked(dir, files, at)
    }

    private func planLocked(_ dir: String, _ files: [SyncTransfer], _ at: Double) {
        // nothing was queued this way: the speed starts again (a quiet hour isn't a slow transfer)
        if !queue.values.contains(where: { $0.dir == dir }) {
            if dir == "in" { samplesIn = [] } else { samplesOut = [] }
        }
        for f in files {
            let k = key(dir, f.path)
            if queue[k] != nil { continue }
            var t = f
            t.dir = dir
            t.done = 0
            t.state = "waiting"
            queue[k] = t
            order.append(k)
        }
        if !files.isEmpty { sample(dir, at) }
    }

    public func begin(_ dir: String, _ path: String, at: Double, size: Int64? = nil) {
        lock.lock()
        defer { lock.unlock() }
        let k = key(dir, path)
        if queue[k] == nil { planLocked(dir, [SyncTransfer(path: path, dir: dir, size: size ?? 0)], at) }
        guard var t = queue[k] else { return }
        if let size { t.size = max(0, size) }
        t.state = "moving"
        t.started = at
        t.done = 0
        queue[k] = t
        live = nil
        sample(dir, at)
    }

    /// `n` more bytes of a moving file went or came.
    public func bytes(_ dir: String, _ path: String, _ n: Int64, at: Double) {
        lock.lock()
        defer { lock.unlock() }
        bytesLocked(dir, path, n, at)
    }

    private func bytesLocked(_ dir: String, _ path: String, _ n: Int64, _ at: Double) {
        let k = key(dir, path)
        guard var t = queue[k], t.state == "moving" else { return }
        let add = max(0, min(n, t.size - t.done))
        t.done += add
        queue[k] = t
        addMoved(dir, add)
        sample(dir, at)
    }

    /// The moving file's task: how many bytes it has moved so far, read when the view looks.
    public func watch(_ reader: @escaping @Sendable () -> Int64) {
        lock.lock()
        defer { lock.unlock() }
        live = reader
    }

    /// The file arrived (ok) or didn't (note says why); either way it goes to the recent list.
    public func finish(_ dir: String, _ path: String, at: Double, ok: Bool = true, note: String = "") {
        lock.lock()
        defer { lock.unlock() }
        finishLocked(dir, path, at, ok, note)
    }

    private func finishLocked(_ dir: String, _ path: String, _ at: Double, _ ok: Bool, _ note: String) {
        let k = key(dir, path)
        guard var t = queue[k] else { return }
        queue[k] = nil
        live = nil
        if ok {
            addMoved(dir, t.size - t.done)
            t.done = t.size
            if dir == "in" {
                today.incoming.files += 1
                today.incoming.bytes += t.size
            } else {
                today.outgoing.files += 1
                today.outgoing.bytes += t.size
            }
        }
        t.state = ok ? "done" : "failed"
        t.ended = at
        if t.started == nil { t.started = at }
        if !note.isEmpty { t.note = note }
        recent.insert(t, at: 0)
        if recent.count > Self.keep { recent.removeLast(recent.count - Self.keep) }
        sample(dir, at)
    }

    /// Planned, but there was nothing to move after all (already the same here): gone without a trace.
    public func drop(_ dir: String, _ path: String) {
        lock.lock()
        defer { lock.unlock() }
        queue[key(dir, path)] = nil
    }

    /// The cycle ended: what is still planned won't move now.
    public func endCycle() {
        lock.lock()
        defer { lock.unlock() }
        for (k, t) in queue where t.state == "waiting" { queue[k] = nil }
        compact()
    }

    /// The cycle broke off (offline, an error): what was moving is listed as not arrived, with why; the rest waits for next time.
    public func stop(at: Double, note: String = "") {
        lock.lock()
        defer { lock.unlock() }
        let movingNow = order.compactMap { queue[$0] }.filter { $0.state == "moving" }
        for t in movingNow { finishLocked(t.dir, t.path, at, false, note) }
        queue = [:]
        order = []
        live = nil
    }

    public var busy: Bool {
        lock.lock()
        defer { lock.unlock() }
        return !queue.isEmpty
    }

    private func compact() {
        var seen = Set<String>()
        var kept: [String] = []
        for k in order where queue[k] != nil && !seen.contains(k) {
            seen.insert(k)
            kept.append(k)
        }
        order = kept
    }

    public func snapshot(at: Double) -> SyncTransfersSnapshot {
        lock.lock()
        defer { lock.unlock() }
        // the moving file's bytes so far, from its task (only now, when someone looks)
        if let live, let m = queue.values.first(where: { $0.state == "moving" }) {
            let n = live()
            if n > m.done { bytesLocked(m.dir, m.path, n - m.done, at) }
        }
        compact()
        var out = SyncTransfersSnapshot()
        var waiting: [SyncTransfer] = []
        for k in order {
            guard let t = queue[k] else { continue }
            if t.state == "moving" { out.moving.append(t) } else { waiting.append(t) }
            let b = t.size - t.done
            out.left.files += 1
            out.left.bytes += b
            if t.dir == "in" {
                out.leftWays.incoming.files += 1
                out.leftWays.incoming.bytes += b
            } else {
                out.leftWays.outgoing.files += 1
                out.leftWays.outgoing.bytes += b
            }
        }
        out.waiting = Array(waiting.prefix(Self.showWaiting))
        out.waitingCount = waiting.count
        if out.leftWays.incoming.files > 0 {
            sample("in", at)
            out.speedIn = speedNow("in")
        }
        if out.leftWays.outgoing.files > 0 {
            sample("out", at)
            out.speedOut = speedNow("out")
        }
        if out.left.files > 0 {
            var eta: Double? = 0
            for dir in ["in", "out"] {
                let leftBytes = out.leftWays.side(dir).bytes
                if leftBytes == 0 { continue }
                let other = dir == "in" ? "out" : "in"
                // the link now, either way, before an older measure
                let v = out.speed(dir) ?? out.speed(other) ?? lastSpeed(dir) ?? lastSpeed(other)
                guard let v, v > 0, let e = eta else {
                    eta = nil
                    break
                }
                eta = e + Double(leftBytes) / Double(v)
            }
            if let e = eta { out.eta = Int(e.rounded(.up)) }
        }
        out.recent = Array(recent.prefix(Self.showRecent))
        out.day = day
        out.today = today
        return out
    }

    private func lastSpeed(_ dir: String) -> Int64? { dir == "in" ? lastSpeedIn : lastSpeedOut }
}
