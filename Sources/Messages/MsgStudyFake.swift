import Foundation
import NexusCore

/// Study groups with made-up people on the pretend relay, for the pictures of Study with friends (UITests/StudyFriendsTests), with
/// `-NexusTestMessages`: `-NexusTestFriendsFour` (four people), `-NexusTestFriendsEight`, and `-NexusTestFriendsSession` (four, with
/// a session Kyra started). A second group, Robotics, stands beside it in the bar. Without one of them there is only Kyra.
@MainActor
enum MsgStudyFake {
    struct Friend {
        var id: String, name: String
        /// minutes today, this week, this month
        var day: Double, week: Double, month: Double
        /// days in a row, today the last
        var row = 0
        /// what they are on, and for how many minutes
        var on: (String, Double)?
    }
    struct Message { var from: String; var body: JSONValue; var eph = false }
    struct Group { var friends: [Friend]; var messages: [Message] }

    private static func asked(_ word: String) -> Bool { ProcessInfo.processInfo.arguments.contains("-NexusTestFriends" + word) }

    static var friends: [Friend] {
        guard asked("Four") || asked("Eight") || asked("Session") else { return [] }
        let some = [
            Friend(id: "kyra", name: "Kyra", day: 155, week: 915, month: 3100, row: 6, on: ("Integration worksheet", 18)),
            Friend(id: "dev", name: "Dev", day: 70, week: 545, month: 1900, on: ("Integration worksheet", 18)),
            Friend(id: "noor", name: "Noor", day: 185, week: 1040, month: 3600, row: 9),
        ]
        guard asked("Eight") else { return some }
        return some + [
            Friend(id: "sam", name: "Sam", day: 20, week: 320, month: 1100),
            Friend(id: "ishaan", name: "Ishaan", day: 116, week: 480, month: 1500, on: ("Organic mechanisms", 41)),
            Friend(id: "leah", name: "Leah", day: 0, week: 0, month: 200),
            Friend(id: "zoya", name: "Zoya", day: 110, week: 600, month: 2000, row: 3),
        ]
    }

    static var groups: [Group] {
        let all = friends
        guard !all.isEmpty else { return [] }
        var evening = group("Evening group", all)
        if asked("Session") {
            let until: Double = Date().timeIntervalSince1970 * 1000 + 31 * 60_000
            evening.messages.append(Message(from: "kyra", body: .object([("t", .string("session")), ("title", .string("Integration, together")), ("mins", .number(50)), ("until", .number(until))])))
        }
        evening.messages.append(Message(from: "kyra", body: .object([("t", .string("text")), ("text", .string("Question 7 has a typo, the limit should be 2"))])))
        evening.messages.append(Message(from: "dev", body: .object([("t", .string("text")), ("text", .string("did you use parts or substitution for 9?"))])))
        return [evening, group("Robotics", Array(all.prefix(2)))]
    }

    private static func group(_ title: String, _ friends: [Friend]) -> Group {
        var out: [Message] = [
            Message(from: "kyra", body: .object([("t", .string("meta")), ("title", .string(title))])),
            Message(from: "kyra", body: .object([("t", .string("studycfg")), ("on", .bool(true)), ("goal", .number(180))])),
        ]
        let today = Days.today(), now: Double = Date().timeIntervalSince1970 * 1000
        for f in friends where f.month > 0 {
            for back in stride(from: max(0, f.row - 1), to: 0, by: -1) { out.append(tally(f, Days.add(today, -back), 120)) }
            out.append(tally(f, today, f.day))
            if let on = f.on {
                let live = StudyFold.Live(what: on.0, since: now - on.1 * 60_000, at: now)
                out.append(Message(from: f.id, body: StudyFold.liveBody(live), eph: true))
            }
        }
        return Group(friends: friends, messages: out)
    }

    private static func tally(_ f: Friend, _ day: String, _ mins: Double) -> Message {
        var t = StudyFold.Tally()
        t.day = day; t.week = StudyFold.monday(day); t.month = String(day.prefix(7))
        t.ms = mins * 60_000; t.wms = f.week * 60_000; t.mms = f.month * 60_000
        return Message(from: f.id, body: StudyFold.tallyBody(t))
    }
}
