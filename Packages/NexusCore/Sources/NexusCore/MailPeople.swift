import Foundation

/// The people in your mail, as the laptop's Mail has them (nexus desktop/src/mail/People.tsx and addr.tsx; backend mailpeople.rs): a
/// To, Cc or Bcc line as chips, someone's card (`mailPerson`) and Mail's People (`mailPeople`).
extension MailBox {
    /// A line cut at its commas (one inside quotes or an address is a name's): each piece as typed, the last what is still being typed.
    static func pieces(_ s: String) -> [String] {
        var out: [String] = []
        var cur = ""
        var quoted = false
        var angled = false
        for ch in s {
            if ch == "\"" { quoted.toggle() } else if ch == "<" { angled = true } else if ch == ">" { angled = false }
            if (ch == "," || ch == ";") && !quoted && !angled {
                out.append(cur)
                cur = ""
            } else {
                cur.append(ch)
            }
        }
        out.append(cur)
        return out
    }

    /// Whether one entry has a whole address in it.
    public static func isAddress(_ s: String) -> Bool {
        address(s).range(of: #"^[^\s@<>"(),;:]+@[^\s@<>"(),;:]+\.[^\s@<>"(),;:.]{2,}$"#, options: .regularExpression) != nil
    }

    /// A line as its chips and the words after them. Everyone before the last comma is a chip; the last one is too, unless it is
    /// still being typed (`typing`), but for one already whole ("Bo <bo@x.com>").
    public static func splitLine(_ line: String, typing: Bool) -> (chips: [String], tail: String) {
        var all = pieces(line)
        let last: String = all.popLast() ?? ""
        var chips: [String] = []
        for p in all {
            let t = p.trimmingCharacters(in: .whitespaces)
            if !t.isEmpty { chips.append(t) }
        }
        let end = last.trimmingCharacters(in: .whitespaces)
        if !end.isEmpty, isAddress(end), !typing || end.hasSuffix(">") {
            chips.append(end)
            return (chips, "")
        }
        return (chips, String(last.drop(while: { $0 == " " })))
    }

    /// Chips and what is typed after them, back as a line.
    public static func joinLine(_ chips: [String], _ tail: String) -> String {
        var out = ""
        for c in chips { out += c + ", " }
        return out + tail
    }

    /// The line without one of its chips.
    public static func without(_ line: String, chip i: Int, typing: Bool) -> String {
        let l = splitLine(line, typing: typing)
        var chips = l.chips
        if chips.indices.contains(i) { chips.remove(at: i) }
        return joinLine(chips, l.tail)
    }

    /// A role as it reads on its own ("counsellor" -> "Counsellor").
    public static func roleWords(_ role: String) -> String { role.prefix(1).uppercased() + role.dropFirst() }

    /// Someone's card: who they are and your latest mail with them.
    public struct PersonInfo: Equatable {
        public var person: Person
        public var recent: [Row]
        /// the search that finds all their mail
        public var q: String
        /// Gmail couldn't be reached, so `recent` is only what is kept
        public var offline: Bool
        public init(person: Person, recent: [Row], q: String, offline: Bool) {
            self.person = person; self.recent = recent; self.q = q; self.offline = offline
        }
    }
    public static func personInfo(_ v: JSONValue) -> PersonInfo? {
        guard let p = v["person"].flatMap(onePerson) else { return nil }
        return PersonInfo(person: p, recent: rows(.object([("items", v["recent"] ?? .array([]))])), q: v["q"]?.string ?? "", offline: v["offline"]?.bool ?? false)
    }

    static func onePerson(_ p: JSONValue) -> Person? {
        guard let a = p["addr"]?.string, !a.isEmpty else { return nil }
        var out = Person(name: p["name"]?.string ?? "", addr: a)
        out.role = p["role"]?.string ?? ""
        out.page = p["page"]?.string ?? ""
        out.at = p["at"]?.number ?? 0
        out.subject = p["subject"]?.string ?? ""
        out.addrs = (p["addrs"]?.array ?? []).compactMap(\.string)
        return out
    }

    /// A page of someone in Nexus: a People page (`ws`, its id) or a Brain page (nil).
    public struct PersonPageRef: Equatable, Identifiable {
        public var id: String { (ws ?? "") + "|" + name }
        public var name: String
        public var ws: String?
        public init(name: String, ws: String?) { self.name = name; self.ws = ws }
    }
    public static func personPages(_ v: JSONValue) -> [PersonPageRef] {
        (v["pages"]?.array ?? []).compactMap { p in p["name"]?.string.map { PersonPageRef(name: $0, ws: p["ws"]?.string) } }
    }

    /// People whose name, address, role or page has every word typed.
    public static func matching(_ people: [Person], _ q: String) -> [Person] {
        let words: [String] = q.lowercased().split(separator: " ").map(String.init)
        if words.isEmpty { return people }
        var out: [Person] = []
        for p in people {
            let all: String = "\(p.name) \(p.addr) \(p.addrs.joined(separator: " ")) \(p.role) \(p.page)".lowercased()
            if words.allSatisfy({ all.contains($0) }) { out.append(p) }
        }
        return out
    }
}
