import Foundation

/// Find in Clients, in the laptop's rules (nexus `desktop/backend/src/clients/find.rs`, `desktop/src/clients/List.tsx`): apps and people
/// from the first letter, messages in every chat from two. It only reads: nothing is marked as read.

/// A message that holds the words he looks for.
public struct ClientHit: Equatable, Sendable, Identifiable {
    public var client: String
    public var person: String
    /// its id in the talk's file (ClientTalkItem)
    public var message: String
    public var from: ClientTalkItem.From
    public var at: String
    /// the words around the first place, on one line
    public var text: String
    public var id: String { "\(client)/\(person)/\(message)" }
    public var date: Date? { Clients.date(at) }
}

/// An app the list still shows while he looks for something: with everyone where its own name matches, else the people who do.
public struct ClientSeen: Equatable, Sendable, Identifiable {
    public var client: Client
    public var people: [ClientPerson]
    public var id: String { client.id }
}

extension Clients {
    static let mostHits = 40
    static let aroundHit = 32

    /// What he typed, as both rules compare it: one space between words, without capitals.
    public static func findWords(_ q: String) -> String { ClientDraft.line(q).lowercased() }

    /// The apps and people that match, by an app's name, a person's, or the last thing said with them.
    public static func narrowed(_ all: [Client], to q: String) -> [ClientSeen] {
        let w = findWords(q)
        func has(_ s: String) -> Bool { w.isEmpty || s.lowercased().contains(w) }
        return all.compactMap { c in
            if has(c.name) || has(c.appName) { return ClientSeen(client: c, people: c.people) }
            let people = c.people.filter { has($0.name) || has($0.lastWords) }
            return people.isEmpty ? nil : ClientSeen(client: c, people: people)
        }
    }

    /// The messages in every person's chat that hold these words, the newest first, 40 at most; none for under two letters. It reads every
    /// talk, so it runs off the main thread; a cancelled task's answer is not whole.
    public static func find(_ q: String, in data: URL) -> [ClientHit] {
        let want = low(ClientDraft.line(q).unicodeScalars)
        guard want.count >= 2 else { return [] }
        let names = ((try? FileManager.default.contentsOfDirectory(atPath: data.appendingPathComponent(folder).path)) ?? []).filter(isName).sorted()
        var hits: [(hit: ClientHit, ms: Double)] = []
        for name in names {
            guard let f = Folder(data: data, client: name) else { continue }
            for p in f.people {
                if Task.isCancelled { return [] }
                for x in f.talk(p.id) {
                    guard let text = around(str(x, "text"), want) else { continue }
                    let at = str(x, "at")
                    hits.append((ClientHit(client: name, person: p.id, message: str(x, "id"), from: str(x, "from") == "me" ? .me : .them, at: at, text: text), ms(at)))
                }
            }
        }
        let order = hits.enumerated().sorted { a, b in a.element.ms == b.element.ms ? a.offset < b.offset : a.element.ms > b.element.ms }
        return order.prefix(mostHits).map(\.element.hit)
    }

    /// The words around the first place `text` holds `want`, from the start of a word; nil without it.
    private static func around(_ text: String, _ want: [Unicode.Scalar]) -> String? {
        let line = Array(ClientDraft.line(text).unicodeScalars)
        let small = low(line)
        guard let at = small.firstRange(of: want)?.lowerBound else { return nil }
        var from = max(0, at - aroundHit)
        if from > 0 { while from < at, line[from - 1] != " " { from += 1 } }
        let to = min(at + want.count + aroundHit * 3, line.count)
        var words = String.UnicodeScalarView()
        words.append(contentsOf: line[from..<to])
        return (from > 0 ? "…" : "") + String(words).trimmingCharacters(in: .whitespaces) + (to < line.count ? "…" : "")
    }

    /// Letter by letter, so a place in it is the same place in the words.
    private static func low(_ s: some Sequence<Unicode.Scalar>) -> [Unicode.Scalar] {
        s.map { c in
            if c.isASCII { return ("A"..."Z").contains(c) ? Unicode.Scalar(UInt8(c.value) + 32) : c }
            return c.properties.lowercaseMapping.unicodeScalars.first ?? c
        }
    }
}
