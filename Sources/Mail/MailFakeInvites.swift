import Foundation
import NexusCore

/// `-NexusTestMailInvite`: two invitations in the pretend mailbox (MailFake; every name here is invented), one on its own and one that
/// repeats, a task planned over the first, and the G14's three answers about them. The lone one is found only after `calInviteFind`.
@MainActor
final class MailFakeInvites {
    static let on = ProcessInfo.processInfo.arguments.contains("-NexusTestMailInvite")
    static let clash = "Physics past paper, timed"
    static var day: String { Days.add(Days.iso(Date()), 3) }

    private var asked = false
    private var answers: [String: String] = [:]

    static func threads(_ now: Double) -> [MailFake.Thread] {
        func one(_ id: String, _ from: String, _ addr: String, _ subject: String, _ text: String, _ back: Double) -> MailFake.Thread {
            MailFake.Thread(id: id, subject: subject, labels: ["INBOX"], msgs: [
                MailFake.Msg(id: "m" + id, from: from, addr: addr, mine: false, to: "me@example.com", cc: "", text: text, at: now - back * 60_000, draft: false, att: false)])
        }
        return [
            one("inv1", "Nadia Brook", "nadia@harbour.example", "Invitation: Shortlist interview", "Hello,\n\nWe would like to talk through your project. Please let us know if you can make it.\n\nNadia", 8),
            one("inv2", "Oskar Lind", "oskar@harbour.example", "Invitation: Weekly check-in", "Hi,\n\nA short check-in each week until the end of term.\n\nOskar", 12),
        ]
    }

    static func invite(in thread: String) -> JSONValue? {
        guard on else { return nil }
        switch thread {
        case "inv1": return .object([("title", .string("Shortlist interview")), ("day", .string(day)), ("time", .string("16:00")), ("end", .string("17:00")),
                                     ("place", .string("Harbour House, Room 4")), ("cancelled", .bool(false)), ("uid", .string("inv1@harbour.example")), ("rid", .null),
                                     ("stamp", .string("2026-12-01T09:00:00Z"))])
        case "inv2": return .object([("title", .string("Weekly check-in")), ("day", .string(day)), ("time", .string("06:10")), ("end", .string("06:20")),
                                     ("place", .string("")), ("cancelled", .bool(false)), ("uid", .string("inv2@harbour.example")), ("rid", .null),
                                     ("stamp", .string("2026-12-01T09:00:00Z"))])
        default: return nil
        }
    }

    func answer(_ cmd: String, _ a: JSONValue) throws -> JSONValue {
        let uid = a["uid"]?.string ?? ""
        switch cmd {
        case "calInviteFind":
            asked = true
            return .object([("found", .bool(uid.hasPrefix("inv")))])
        case "calRsvp":
            guard let id = a["id"]?.string, let status = a["status"]?.string, id.hasPrefix("g|me|") else { throw MailError(words: "That event is gone.") }
            answers[id] = status
            return .object([("id", .string(id))])
        default:
            let again = uid.hasPrefix("inv2")
            let known = again || asked
            let id = again ? "g|me|inv2" : "g|me|inv1"
            let when: JSONValue = .object([("day", a["day"] ?? .null), ("time", a["time"] ?? .null), ("end", a["end"] ?? .null)])
            let event: JSONValue = .object([("id", .string(id)), ("title", a["title"] ?? .null), ("day", a["day"] ?? .null),
                                            ("myStatus", .string(answers[id] ?? "needsAction")), ("recurring", .bool(again)),
                                            ("seriesId", again ? .string("s2") : .null)])
            return .object([("event", known ? event : .null), ("answer", .bool(known)), ("when", when), ("was", .null), ("clash", .null),
                            ("clear", .bool(true)), ("lookup", .bool(!known))])
        }
    }
}
