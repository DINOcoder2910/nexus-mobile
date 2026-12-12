import Foundation

/// What runs on the G14, in the laptop's words (nexus renderer/src/projectstatus.js `machineItems`, the "What runs on the G14" part
/// of Project status): the `machine` block of the hub's `GET /v2/status` (nexus hub/src/machine.rs) as rows. Memory, CPU, disk and
/// uptime, the ship queue (the run now, what waits, the Community release, the website), the programs by what they do for Nexus,
/// and the Nexus scheduled tasks. A row that warns is something to look at; nothing here changes the G14.
public enum G14Status {
    public enum Tone: String, Equatable { case ok, busy, warn, bad, quiet }
    public struct Row: Equatable, Identifiable {
        public var text: String
        public var sub: String
        public var tone: Tone
        public var id: String { text }
        public init(text: String, sub: String, tone: Tone) { self.text = text; self.sub = sub; self.tone = tone }
    }

    public static func date(_ s: String?) -> Date? {
        guard let s, !s.isEmpty else { return nil }
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = f.date(from: s) { return d }
        // PowerShell's "o" format has seven decimals: keep three
        if let dot = s.firstIndex(of: ".") {
            let after = s[s.index(after: dot)...]
            let digits = after.prefix(while: { $0.isNumber })
            let rest = after.dropFirst(digits.count)
            if let d = f.date(from: String(s[..<dot]) + "." + String(digits.prefix(3)) + String(rest)) { return d }
        }
        return ISO8601DateFormatter().date(from: s)
    }

    /// how long, short: "under a minute", "4 min", "2 h 5 min", "3 d" (projectstatus.js `dur`)
    public static func dur(_ seconds: Double) -> String {
        guard seconds >= 0 else { return "" }
        let ms = seconds * 1000, min = 60e3, hour = 60 * min, day = 24 * hour
        if ms < min { return "under a minute" }
        if ms < hour { return "\(Int(ms / min)) min" }
        if ms < day { let h = Int(ms / hour), m = Int(ms.truncatingRemainder(dividingBy: hour) / min); return m > 0 && h < 10 ? "\(h) h \(m) min" : "\(h) h" }
        return "\(Int(ms / day)) d"
    }
    static func ago(_ iso: String?, _ now: Date) -> String {
        guard let d = date(iso) else { return "" }
        let s = now.timeIntervalSince(d)
        return s < 60 ? "just now" : "\(dur(s)) ago"
    }
    static func short(_ s: String?, _ n: Int) -> String {
        let t = (s ?? "").split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        return t.count > n ? String(t.prefix(n - 1)) + "…" : t
    }
    static func size(_ mb: Double) -> String { mb >= 1000 ? String(format: "%.1f GB", mb / 1024) : "\(Int(mb.rounded())) MB" }
    static func num(_ v: JSONValue?) -> Double? { v?.number }
    static func fmt(_ x: Double) -> String { x == x.rounded() ? String(Int(x)) : String(format: "%.1f", x) }
    static func join(_ parts: [String]) -> String { parts.filter { !$0.isEmpty }.joined(separator: " · ") }

    /// "free memory 2.1 GB, 16 cpus: about 1 lanes" (or "…, lanes set to 3") -> "Last run started with 2.1 GB free", "1 test lane · …"
    static func startRow(_ line: String, _ when: String) -> Row {
        let pattern = "free memory ([0-9.]+) GB, [0-9]+ cpus(?:: about ([0-9]+) lanes|, lanes set to ([0-9]+))?"
        guard let re = try? NSRegularExpression(pattern: pattern),
              let m = re.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
              let gbRange = Range(m.range(at: 1), in: line) else {
            return Row(text: "Last run started with", sub: join([short(line, 70), when]), tone: .quiet)
        }
        let gbText = String(line[gbRange])
        var lanes = 0
        for i in [2, 3] { if let r = Range(m.range(at: i), in: line), let n = Int(line[r]) { lanes = n } }
        let plural = lanes == 1 ? "" : "s"
        let lanesText = lanes > 0 ? "\(lanes) test lane\(plural)" : ""
        let freeGB: Double = Double(gbText) ?? 0
        return Row(text: "Last run started with \(gbText) GB free", sub: join([lanesText, when]), tone: freeGB < 3 ? .warn : .quiet)
    }

    /// The ship queue on the G14, one row a branch not yet on main (hub machine.rs `queue.branches`, projectstatus.js `queueItems`):
    /// what it is, where it stands, how long it has waited. None when the hub doesn't list them.
    public static func queueRows(_ m: JSONValue?, now: Date = Date()) -> [Row]? {
        guard let q = m?["queue"], let branches = q["branches"]?.array else { return nil }
        var out: [Row] = []
        for b in branches {
            var waited = ""
            if let since = date(b["since"]?.string) { waited = dur(now.timeIntervalSince(since)) }
            let name: String = b["name"]?.string ?? ""
            let title = short(b["title"]?.string ?? name, 80)
            switch b["state"]?.string ?? "" {
            case "running":
                var since = ""
                if let st = date(q["now"]?["started"]?.string) { since = "for \(dur(now.timeIntervalSince(st)))" }
                out.append(Row(text: title, sub: join(["Testing now", since]), tone: .busy))
            case "duo":
                out.append(Row(text: title, sub: join(["Being tested on the Duo", waited.isEmpty ? "" : "queued \(waited) ago"]), tone: .busy))
            case "failed":
                out.append(Row(text: title, sub: join(["Didn’t ship: back with its thread to fix", short(b["why"]?.string, 90)]), tone: .bad))
            case "requeued":
                out.append(Row(text: title, sub: join(["Back in line after a fix", waited.isEmpty ? "" : "waiting \(waited)"]), tone: .quiet))
            default:
                let first = b["first"]?.bool == true
                out.append(Row(text: title, sub: join([first ? "Urgent: goes first" : "Waiting its turn", waited.isEmpty ? "" : "waiting \(waited)"]), tone: first ? .busy : .quiet))
            }
        }
        return out
    }

    /// the hub's `machine` block -> rows (none for a hub too old to have one)
    public static func rows(_ m: JSONValue?, now: Date = Date()) -> [Row] {
        guard let m, m.object != nil else { return [] }
        var out: [Row] = []
        let q = m["queue"].flatMap { $0.object != nil ? $0 : nil }
        if m["unavailable"]?.bool == true && q == nil { return [Row(text: "Can’t see inside the G14", sub: "the hub could not read its programs (PowerShell)", tone: .quiet)] }
        let disks = m["disks"]?.array ?? []
        if let total = num(m["memory"]?["totalGB"]), total > 0 {
            let free = num(m["memory"]?["freeGB"]) ?? 0
            let tenths: Double = ((total - free) * 10).rounded()
            let used: Double = tenths / 10
            var diskParts: [String] = []
            for d in disks {
                let dFree: Double = num(d["freeGB"]) ?? 0
                let name: String = d["drive"]?.string ?? ""
                diskParts.append("\(name) \(Int(dFree.rounded())) GB free")
            }
            let disk = diskParts.joined(separator: ", ")
            var cpu = ""
            if let load = num(m["cpu"]?["loadPct"]) { cpu = "CPU \(fmt(load)) %" }
            var up = ""
            if let boot = date(m["bootAt"]?.string) { up = "up \(dur(now.timeIntervalSince(boot)))" }
            out.append(Row(text: "Memory: \(fmt(used)) of \(fmt(total)) GB in use, \(fmt(free)) GB free", sub: join([cpu, up, disk]),
                           tone: free < 1.5 ? .bad : free < 3 ? .warn : .ok))
            for d in disks {
                let f: Double = num(d["freeGB"]) ?? 0
                let sizeGB: Double = num(d["sizeGB"]) ?? 0
                let name: String = d["drive"]?.string ?? ""
                if f < 20 { out.append(Row(text: "Disk \(name) nearly full", sub: "\(fmt(f)) GB free of \(Int(sizeGB.rounded())) GB", tone: f < 8 ? .bad : .warn)) }
            }
        }
        if let q {
            let wait: Int = q["waiting"]?.array?.count ?? 0
            let waits = wait > 0 ? "\(wait) waiting" : "nothing waiting"
            var lastWord = ""
            if let last = q["last"]?.array?.first {
                let word = last["ok"]?.bool == true ? "shipped" : "failed"
                lastWord = "last: \(short(last["name"]?.string, 30)) \(word) \(ago(last["at"]?.string, now))"
            }
            if q["running"]?.bool != true { out.append(Row(text: "Ship queue is not running", sub: join([waits, lastWord]), tone: wait > 0 ? .bad : .warn)) }
            else if q["paused"]?.bool == true { out.append(Row(text: "Ship queue paused", sub: join([waits, lastWord]), tone: .warn)) }
            else if let n = q["now"], n.object != nil {
                var since = ""
                if let st = date(n["started"]?.string) { since = "for \(dur(now.timeIntervalSince(st)))" }
                out.append(Row(text: "Shipping: \(short(n["title"]?.string, 70))", sub: join([since, waits, short(q["lastLine"]?["line"]?.string, 70)]), tone: .busy))
            } else { out.append(Row(text: "Ship queue: idle", sub: join([waits, lastWord]), tone: .ok)) }
            if let line = q["memoryAtStart"]?["line"]?.string {
                out.append(startRow(line, ago(q["memoryAtStart"]?["at"]?.string, now)))
            }
            if let r = q["release"], r["on"]?.bool == true {
                var lastV = "none yet"
                if let v = r["lastVersion"]?.string { lastV = "\(v) \(ago(r["lastAt"]?.string, now))" }
                var pend = ""
                if let p = r["pendingSince"]?.string { pend = "next one waiting since \(ago(p, now))" }
                out.append(Row(text: "Community release", sub: join([lastV, pend]), tone: .quiet))
            }
            if let site = q["site"], site["on"]?.bool == true {
                var lastS = "not deployed yet"
                if let at = site["lastAt"]?.string {
                    var mins = ""
                    if let m = num(site["lastMins"]) { mins = " (\(fmt(m)) min)" }
                    lastS = "last \(ago(at, now))\(mins)"
                }
                let pending = site["pendingSince"]?.string != nil ? "one waiting" : ""
                out.append(Row(text: "Website deploy", sub: join([lastS, pending]), tone: .quiet))
            }
        }
        let roles = m["roles"]?.array ?? []
        for r in roles {
            let key: String = r["key"]?.string ?? ""
            let label: String = r["label"]?.string ?? key
            let countD: Double = num(r["count"]) ?? 0
            let count = Int(countD)
            if key == "queue" && q != nil { continue }
            if count == 0 { if r["expected"]?.bool == true { out.append(Row(text: "\(label) is not running", sub: "not seen among the G14’s programs", tone: .warn)) }; continue }
            if key == "windows" { continue }
            var up = ""
            if key != "tests", let since = date(r["since"]?.string) { up = "up \(dur(now.timeIntervalSince(since)))" }
            let plural = count == 1 ? "" : "s"
            let mem: Double = num(r["memMB"]) ?? 0
            out.append(Row(text: label, sub: join(["\(count) program\(plural)", size(mem), up]), tone: key == "tests" ? .busy : .ok))
        }
        let win = roles.first { $0["key"]?.string == "windows" }
        let other = m["other"]
        let otherCount: Double = num(other?["count"]) ?? 0
        if otherCount > 0 || win != nil {
            var parts: [String] = []
            if let w = win { let wm: Double = num(w["memMB"]) ?? 0; parts.append("Windows \(size(wm))") }
            for o in (other?["top"]?.array ?? []).prefix(5) {
                let om: Double = num(o["memMB"]) ?? 0
                parts.append("\(short(o["name"]?.string, 24)) \(size(om))")
            }
            out.append(Row(text: "Everything else", sub: join(parts), tone: .quiet))
        }
        for k in m["tasks"]?.array ?? [] {
            let res = num(k["lastResult"])
            let failed = res != nil && res != 0 && res != 267009 && res != 267011
            var ran = "not run yet"
            if let l = k["lastRun"]?.string, date(l) != nil { ran = "ran \(ago(l, now))\(failed ? " (failed)" : "")" }
            var next = ""
            if let n = date(k["nextRun"]?.string) { next = "next in \(dur(n.timeIntervalSince(now)))" }
            out.append(Row(text: "Scheduled: \(short(k["name"]?.string, 50))", sub: join([k["state"]?.string == "Disabled" ? "turned off" : "", ran, next]), tone: failed ? .warn : .quiet))
        }
        return out
    }
}
