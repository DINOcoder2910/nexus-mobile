import Foundation

/// A decision step's word to the counsellor, written on the iPad: what the laptop's "Draft it in my voice" asks My writing voice
/// to write for a `tell` or `midyear` step (nexus desktop/backend/src/appdecide.rs `counsellor_ask`), handed to Claude here
/// ready to send. Nexus never sends it: the draft's first line says who it is for ("To: Mr Lopez <address>", from the
/// counsellor's People page), and he sends it himself. Also which next steps get which button (`Draft it`, `The facts`).
public enum AppsDraft {
    /// The counsellor, as their People page has them: the name, and "Name <address>" when an address is on the page.
    public struct Counsellor: Equatable {
        public var name: String
        public var to: String
        public init(name: String, to: String) { self.name = name; self.to = to }
    }

    /// A step that is a word to the counsellor (Draft it).
    public static func drafts(step: String?) -> Bool { step == "tell" || step == "midyear" }

    /// The letter of continued interest, his to write from the facts Since you applied gathers (The facts, Since you applied):
    /// only while the school is deferred or waitlisted.
    public static func letter(step: String?, result: String?) -> Bool {
        step == "loci" && AppsSince.shows(result: result)
    }

    /// The counsellor from People pages: the first whose `role` says counsellor; `to` gains the first address on its `people:`.
    public static func counsellor(_ pages: [(name: String, role: String, people: [String])]) -> Counsellor? {
        for p in pages where p.role.lowercased().contains("counsel") {
            var addr: String? = nil
            for x in p.people where x.contains("@") && !x.hasPrefix("@") {
                addr = x
                break
            }
            if let a = addr { return Counsellor(name: p.name, to: "\(p.name) <\(a)>") }
            return Counsellor(name: p.name, to: p.name)
        }
        return nil
    }

    /// What Claude is asked to write for a `tell` or `midyear` step (the laptop's counsellor_ask, word for word), nil for any
    /// other step. `school`: its short name; `result` and `round` from its `decision:`; `title`: the step's own title.
    public static func ask(step: String, title: String, school: String, result: String, round: String, counsellor: Counsellor?) -> String? {
        guard drafts(step: step) else { return nil }
        let rname: String
        switch round.lowercased() {
        case "ed": rname = " Early Decision"
        case "ed2": rname = " Early Decision II"
        case "ea": rname = " Early Action"
        case "rd": rname = " regular decision"
        default: rname = ""
        }
        let what: String
        switch result {
        case "admitted": what = "I was admitted"
        case "deferred": what = "I was deferred to regular decision"
        case "waitlisted": what = "I was put on the waitlist"
        case "denied": what = "I wasn't admitted"
        case "withdrawn": what = "I withdrew my application"
        default: what = ""
        }
        let recs: Bool = title.contains("recommenders")
        let who: String
        let to: String
        if let c = counsellor {
            who = recs ? "my counsellor \(c.name) and my recommenders" : "my college counsellor, \(c.name),"
            to = recs ? "\(c.to), my recommenders" : c.to
        } else {
            who = recs ? "my counsellor and my recommenders" : "my college counsellor"
            to = recs ? "my counsellor and recommenders" : "my counsellor"
        }
        let body: String
        if step == "midyear" {
            let tail: String = what.isEmpty ? "" : " (\(school)\(rname): \(what))"
            body = "Ask \(who) to send \(school) my midyear grades when they are in\(tail)."
        } else if what.isEmpty {
            body = "Tell \(who) about my \(school)\(rname) result."
        } else {
            let next: String = result == "admitted" ? "" : " and say what I'm doing next"
            body = "Tell \(who) my \(school)\(rname) result: \(what). Thank them for their help\(next)."
        }
        let send: String = to.contains("@") ? "I'll send it myself" : "I'll fill in the address and send it myself"
        return "An email: \(body) Start with a first line \"To: \(to)\" (who it is for); \(send)."
    }
}
