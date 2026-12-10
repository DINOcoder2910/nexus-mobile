import Foundation

/// Status at the top of Roadmap (Dec 10 2026, the laptop's renderer/src/askstatus.js): what the user gets when he asks Claude "status",
/// worked out from Roadmap's own rows. The threads keep each ask's status and next step current, and the ship queue on the G14
/// writes where a branch is ("In the ship queue: run 3 of 9, lands about …", "Shipping now: …", "Ship failed …", "Laptop half
/// landed …"), so reading the rows is enough. Pure; the shared cases (nexus dev/shared/status) hold both apps to the same answers.
public enum AskStatus {
    public struct Row: Equatable, Sendable, Identifiable {
        public var id: String; public var text: String; public var sub: String; public var tone: String
    }
    public struct Section: Equatable, Sendable, Identifiable {
        public var key: String; public var title: String; public var items: [Row]
        public var id: String { key }
    }
    public struct Reply: Equatable, Sendable {
        public var line: String; public var tone: String; public var sections: [Section]
        public func count(_ key: String) -> Int { sections.first { $0.key == key }?.items.count ?? 0 }
    }

    static func short(_ s: String?, _ n: Int = 110) -> String {
        let t = (s ?? "").split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        return t.count > n ? String(t.prefix(n - 1)) + "…" : t
    }
    static func match(_ pattern: String, _ s: String) -> [String]? {
        guard let re = try? NSRegularExpression(pattern: pattern), let m = re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) else { return nil }
        return (0..<m.numberOfRanges).map { i in Range(m.range(at: i), in: s).map { String(s[$0]) } ?? "" }
    }
    static let queued = "^In the ship queue: run (\\d+) of (\\d+), lands about (.+?)(?: if its tests pass|$)"
    static let now = "^Shipping now: started (.+?), lands about (.+?)(?: if its tests pass|$)"

    /// the rows read as a status reply: the line, its tone, and each section with something in it, in a status reply's order
    public static func view(_ items: [Idea], today: String) -> Reply {
        var shipping: [(Row, String)] = [], queue: [(Row, Int, String)] = []
        var failed: [Row] = [], landed: [Row] = [], built: [Row] = [], building: [Row] = [], needs: [Row] = [], nobody: [Row] = []
        for x in items {
            if x.sameAs != nil { continue }
            let st = Roadmap.get(x, "status")
            let title = short(x.shownTitle, 80)
            if st == "shipped" || (st != nil && x.done != nil) {
                if x.done == today {
                    let b = Roadmap.get(x, "branch").map { $0.replacingOccurrences(of: "claude/project-thread-", with: "", options: .anchored) }
                    landed.append(Row(id: x.id, text: title, sub: b.map { "on main · \($0)" } ?? "on main", tone: "ok"))
                }
                continue
            }
            guard Roadmap.isAsk(x) else { continue }
            let next = Roadmap.get(x, "next") ?? "", waits = Roadmap.get(x, "waits") ?? ""
            if let m = match(now, next) {
                shipping.append((Row(id: x.id, text: title, sub: "started \(m[1]), lands about \(m[2])", tone: "busy"), m[2]))
            } else if let m = match(queued, next) {
                queue.append((Row(id: x.id, text: title, sub: "run \(m[1]) of \(m[2]) · lands about \(m[3])", tone: "busy"), Int(m[1]) ?? 0, m[3]))
            } else if waits.hasPrefix("Ship failed") || next.hasPrefix("Ship failed") {
                failed.append(Row(id: x.id, text: title, sub: short(waits.hasPrefix("Ship failed") ? waits : next), tone: "bad"))
            } else if next.hasPrefix("Laptop half landed") {
                built.append(Row(id: x.id, text: title, sub: short(next), tone: "quiet"))
            } else {
                let or = { (a: String, b: String?) -> String in a.isEmpty ? (b ?? "") : a }
                switch Roadmap.standing(x, today: today) {
                case "waiting": needs.append(Row(id: x.id, text: title, sub: short(or(waits, or(next, "Waits on you"))), tone: "warn"))
                case "built": built.append(Row(id: x.id, text: title, sub: short(or(next, "Built, not in the ship queue yet")), tone: "quiet"))
                case "building": building.append(Row(id: x.id, text: title, sub: short(or(next, Roadmap.get(x, "owner"))), tone: "busy"))
                case "asked": nobody.append(Row(id: x.id, text: title, sub: short(or(next, "Nobody on it yet")), tone: "quiet"))
                default: break
                }
            }
        }
        queue.sort { $0.1 < $1.1 }
        let firstEta = shipping.first?.1 ?? queue.first?.2
        var bits: [String] = []
        if !shipping.isEmpty { bits.append("\(shipping.count) shipping now") }
        if !queue.isEmpty { bits.append("\(queue.count) in the ship queue") }
        if let e = firstEta { bits.append("next lands about \(e)") }
        if !failed.isEmpty { bits.append("\(failed.count) failed \(failed.count == 1 ? "ship" : "ships") being fixed") }
        if !landed.isEmpty { bits.append("\(landed.count) landed today") }
        if !building.isEmpty { bits.append("\(building.count) still building") }
        if !needs.isEmpty { bits.append("\(needs.count) need\(needs.count == 1 ? "s" : "") you") }
        let sections = [
            Section(key: "shipping", title: "Shipping now", items: shipping.map(\.0)),
            Section(key: "queued", title: "In the ship queue", items: queue.map(\.0)),
            Section(key: "failed", title: "Ship failed, being fixed", items: failed),
            Section(key: "landed", title: "Landed today", items: landed),
            Section(key: "built", title: "Built, not queued yet", items: built),
            Section(key: "building", title: "Still building", items: building),
            Section(key: "nobody", title: "Nobody on it", items: nobody),
            Section(key: "needs", title: "Waiting on you", items: needs),
        ].filter { !$0.items.isEmpty }
        let tone = !failed.isEmpty ? "bad" : !needs.isEmpty ? "warn" : !(shipping.isEmpty && queue.isEmpty && building.isEmpty) ? "busy" : "ok"
        return Reply(line: bits.joined(separator: " · "), tone: tone, sections: sections)
    }
}
