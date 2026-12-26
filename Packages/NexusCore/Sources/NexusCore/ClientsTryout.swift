import Foundation

/// A change that went out for a client's people to try before it goes live (`tryout` on a line of work.jsonl; nexus docs/clients-tryouts.md).
/// Sending one, ending one and putting the change live are the laptop's: here it is only read.
public struct ClientTryout: Equatable, Sendable, Identifiable {
    public enum State: String, Equatable, Sendable { case making, sent, ended, failed, other }
    /// Their answer; `opened` is no answer yet.
    public enum Say: String, Equatable, Sendable { case opened, good, wrong }
    public struct Person: Equatable, Sendable, Identifiable {
        public var id: String
        public var name: String
        public var say: Say?
        /// Their words with Not right ("" when they wrote none).
        public var text: String
        public var at: String
        public var date: Date? { Clients.date(at) }
        /// "Asha opened it", "Asha: looks good", "Asha: not right"
        public var words: String {
            switch say {
            case .opened?: return "\(name) opened it"
            case .good?: return "\(name): looks good"
            case .wrong?: return "\(name): not right"
            case nil: return "\(name) hasn't opened it yet"
            }
        }
    }
    public var id: String
    public var state: State
    /// Why it couldn't go out.
    public var why: String?
    public var title: String
    public var note: String
    /// Who it was sent to, in the laptop's order, then anyone else who said something.
    public var people: [Person]
    /// When he pressed Send while it is made, then when it went out.
    public var at: String
    /// Out for 3 days or more and nobody has opened it: for how many.
    public var untriedDays: Int?
    public var date: Date? { Clients.date(at) }

    /// Nobody has opened it for this many days: said, as the laptop says it.
    public static let quietDays = 3

    /// The ones who opened it or answered.
    public var heard: [Person] { people.filter { $0.say != nil } }
    /// Somebody says it looks good and nobody that it isn't right.
    public var liked: Bool { heard.contains { $0.say == .good } && !heard.contains { $0.say == .wrong } }

    /// Nil for a line with no try-out (the laptop may keep an object there that only says who could have one).
    init?(_ v: JSONValue?, name: (String) -> String, now: Date) {
        guard let v, v.object != nil, let id = Clients.some(v, "id") else { return nil }
        self.id = id
        state = State(rawValue: Clients.str(v, "state")) ?? .other
        why = Clients.some(v, "why")
        title = Clients.str(v, "title")
        note = Clients.str(v, "note")
        at = Clients.str(v, "at")
        let said: [(String, JSONValue)] = v["said"]?.object ?? []
        var who: [String] = []
        for p in (v["for"]?.array ?? []).compactMap(\.string) + said.map(\.0) where Clients.isName(p) && !who.contains(p) { who.append(p) }
        people = who.map { p in
            let s = said.first { $0.0 == p }?.1
            return Person(id: p, name: name(p), say: Say(rawValue: Clients.str(s, "say")), text: Clients.str(s, "text"), at: Clients.str(s, "at"))
        }
        if state == .sent, said.isEmpty, let out = Clients.date(at) {
            let days = Int((now.timeIntervalSince(out) / 86_400).rounded(.down))
            if days >= Self.quietDays { untriedDays = days }
        }
    }
}

extension ClientTalkItem.Tryout {
    /// His side of the talk: "You sent a change to try: Bigger text"
    public var sent: String { "You sent a change to try" + (title.isEmpty ? "" : ": \(title)") }
    /// Theirs.
    public var said: String {
        switch say {
        case .good?: return "Looks good"
        case .wrong?: return "Not right"
        case .opened?: return "Opened it"
        case nil: return "Tried it"
        }
    }
}
