import Foundation

/// A View map or Flow map suggestion's status, live from Roadmap (Dec 11 2026; the laptop's desktop/src/screens/mapstatus.ts).
/// Once he OKs a suggestion it is an ask, and Roadmap is where an ask's status is kept current, so a suggestion names its Roadmap
/// row(s) in `roadmap` (an id or a ref, several split by spaces or commas) and shows that row's status; the status written in the
/// map's file is only the fallback while there is no such row.
public enum MapStatus {
    /// one Roadmap row in a map's words: shipped (or ticked done) is done, parked is declined, building or built is doing,
    /// anything else (asked, waiting, later) is approved
    public static func row(_ x: Idea) -> String {
        let s: String? = Roadmap.status(x)
        if x.done != nil || s == "shipped" { return "done" }
        if s == "parked" { return "declined" }
        if s == "building" || s == "built" { return "doing" }
        return "approved"
    }

    /// the status a suggestion shows: its rows' (done only when every one is done), else `written`
    public static func live(written: String, roadmap: String?, ideas: [Idea]?) -> String {
        guard let roadmap = roadmap, let ideas = ideas else { return written }
        var keys: [String] = []
        for k in roadmap.split(whereSeparator: { $0 == " " || $0 == "," || $0 == "\n" }) { keys.append(String(k)) }
        if keys.isEmpty { return written }
        var each: [String] = []
        for x in ideas {
            let ref: String? = Roadmap.get(x, "ref")
            if keys.contains(x.id) || (ref != nil && keys.contains(ref ?? "")) { each.append(row(x)) }
        }
        if each.isEmpty { return written }
        if each.allSatisfy({ $0 == "done" }) { return "done" }
        if each.allSatisfy({ $0 == "declined" }) { return "declined" }
        if each.contains(where: { $0 == "doing" || $0 == "done" }) { return "doing" }
        return "approved"
    }
}
