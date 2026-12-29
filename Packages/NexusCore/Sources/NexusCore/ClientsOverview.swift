import Foundation

/// What a client's overview says (the page its name opens), in the laptop's order and words (nexus `desktop/src/clients/Overview.tsx`).
extension Client {
    /// The ones who need him first (unread words, a draft, or an install that failed), then the latest to talk, then the ones switched off.
    public var inOrder: [ClientPerson] {
        var all: [(person: ClientPerson, group: Int, at: Double, place: Int)] = []
        for (i, p) in people.enumerated() {
            let needs: Bool = p.needsHim || p.failedInstalls > 0
            let group: Int = p.off ? 2 : needs ? 0 : 1
            let at: Double = p.last?.date?.timeIntervalSince1970 ?? 0
            all.append((person: p, group: group, at: at, place: i))
        }
        all.sort { a, b in
            if a.group != b.group { return a.group < b.group }
            if a.at != b.at { return a.at > b.at }
            return a.place < b.place
        }
        return all.map { $0.person }
    }

    /// Where its requests stand: "1 to look at, 1 Claude couldn't do, 6 in all".
    public var requestWords: String {
        let r = requests
        if r.open == 0 { return "Nothing open" }
        if r.ready == 0 && r.stuck == 0 { return "\(r.open) open, nothing for you to do" }
        var parts: [String] = []
        if r.ready > 0 { parts.append("\(r.ready) to look at") }
        if r.stuck > 0 { parts.append("\(r.stuck) Claude couldn't do") }
        if r.open > 1 { parts.append("\(r.open) in all") }
        return parts.joined(separator: ", ")
    }

    /// The newest update on offer for each system, and how many of the people with one have it.
    public var offers: [ClientOffer] {
        let each: [(ClientOS, ClientNewest?)] = [(.macos, newestMac), (.windows, newestWindows)]
        return each.compactMap { os, newest in newest.map { ClientOffer(os: os, newest: $0, words: reach(os, $0.version)) } }
    }

    /// (counted by person: two of them may share a name, and one may have two computers)
    private func reach(_ os: ClientOS, _ version: String) -> String {
        let on = people.filter { p in !p.off && p.computers.contains { $0.os == os } }
        let has = on.filter { p in p.computers.contains { $0.os == os && Clients.compareVersions($0.version, version) >= 0 } }.count
        guard let first = on.first else { return "Nobody on \(os.word) yet" }
        if has >= on.count { return on.count == 1 ? "\(first.name) has it" : "All \(on.count) have it" }
        return has == 0 ? "Nobody has it yet" : "\(has) of \(on.count) have it"
    }
}

/// An update on offer for one system, and who has it in words.
public struct ClientOffer: Equatable, Sendable, Identifiable {
    public var id: String { os.rawValue }
    public var os: ClientOS
    public var version: String
    public var at: String
    public var words: String
    public var date: Date? { Clients.date(at) }

    init(os: ClientOS, newest: ClientNewest, words: String) {
        self.os = os
        self.version = newest.version
        self.at = newest.at
        self.words = words
    }
}

extension ClientPerson {
    /// Their last words on one line, whose they are when his: "You: …", "Feedback: …".
    public var lastWords: String {
        if off { return "Switched off" }
        guard let last else { return "No messages yet" }
        if let t = last.tryout { return ClientDraft.line(last.from == .me ? t.sent : t.said + (last.text.isEmpty ? "" : ": " + last.text)) }
        let text = ClientDraft.line(last.text)
        if last.from == .me { return "You: \(text)" }
        return last.kind == .feedback ? "Feedback: \(text)" : text
    }
}
