import Foundation

// What stands beside a person's chat, in the laptop's rules (desktop/src/clients/Computers.tsx and AskedFor.tsx), and how much room the
// chat gives the drafts under it.

/// One of their computers, as its row says it.
public struct ClientComputerLine: Equatable, Sendable, Identifiable {
    public var id: String
    public var os: ClientOS?
    /// "Mac"; "Windows 2" where they have more of the same kind
    public var name: String
    /// "macOS 15.3, 12 min ago"
    public var seen: String
    /// Its version against the newest for it, or what its update is doing: "Couldn't install version 1.3. The disk is full."
    public var state: String
    /// "Opens in 1.4 seconds, no errors."
    public var runs: String
    /// `state` is a real problem, an install that failed: the only thing that is amber
    public var warn: Bool
    /// the versions `state` names, to show what is in them
    public var versions: [String] = []
}

extension ClientPersonPage {
    /// Their computers in the file's order, a sentence each.
    public func computerLines(now: Date = Date(), calendar: Calendar = .current) -> [ClientComputerLine] {
        computers.map { c in
            let same = computers.filter { $0.os == c.os }
            let word = c.os?.word ?? "Computer"
            let at = same.firstIndex { $0.id == c.id } ?? 0
            let seen = c.seenDate.map { Clients.seenWords($0, now: now, calendar: calendar) } ?? "not seen yet"
            let up = c.updateWords
            let state = [up.text, up.why ?? ""].filter { !$0.isEmpty }.map(Self.ended).joined(separator: " ")
            return ClientComputerLine(id: c.id, os: c.os, name: same.count > 1 ? "\(word) \(at + 1)" : word,
                                      seen: c.osVersion.isEmpty ? seen : "\(c.osVersion), \(seen)", state: state, runs: Self.runs(c), warn: up.tone == .warn, versions: c.versionsNamed)
        }
    }

    private static func ended(_ s: String) -> String { s.last.map { ".!?".contains($0) } == true ? s : s + "." }

    private static func runs(_ c: ClientComputer) -> String {
        let n = c.errors ?? 0
        let errors: String = n == 0 ? "no errors" : n == 1 ? "1 error" : "\(n) errors"
        guard let ms = c.startMs, ms > 0 else { return (n == 0 ? "No errors" : errors) + "." }
        return "Opens in \(String(format: "%.1f", Double(ms) / 1000)) seconds, \(errors)."
    }
}

extension ClientRequests {
    /// The newest things someone asked for, by when they asked.
    public func asked(by person: String, most: Int = 5) -> [ClientRequest] {
        let theirs = all.filter { r in r.people.contains { $0.id == person } }
        let order = theirs.sorted { a, b in
            let (x, y) = (Clients.date(a.at) ?? .distantPast, Clients.date(b.at) ?? .distantPast)
            return x == y ? a.id > b.id : x > y
        }
        return Array(order.prefix(most))
    }
}

extension ClientRequest {
    /// Where it stands at the end of a short row: the version it went out in, once it did.
    public var stands: String {
        if state == .sent, let versionName, !versionName.isEmpty { return "In \(versionName)" }
        return state.word
    }
}

/// How a chat's page is laid out.
public enum ClientChatRoom {
    /// How tall the drafts over the reply box may be before they scroll, from the height of the talk, the drafts and the box together.
    /// The one he changes may have it all; nil: no room for them, while he writes a reply of his own over a keyboard.
    public static func drafts(column: Double, editing: Bool, replying: Bool) -> Double? {
        if editing { return max(176, column) }
        if replying, column < 420 { return nil }
        return max(176, min(column * 0.55, max(352, column * 0.46)))
    }

    /// How many of the latest rows must show for `id` to be among them, with a few before it. nil: it isn't there.
    public static func rows(toReach id: String, in ids: [String], showing: Int) -> Int? {
        guard let i = ids.firstIndex(of: id) else { return nil }
        return max(showing, min(ids.count, ids.count - i + 10))
    }
}
