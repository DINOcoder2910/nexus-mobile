import Foundation

/// The laptop's From Canvas page (nexus `desktop/backend/src/canvasfeed.rs`, `canvasTasks`), read for the iPad and iPhone: Canvas's
/// assignments as tasks, kept by one computer that has the calendar link. This device has no link, so a course says how many tasks
/// it has but never what is to come, and a course picked here gets its tasks when that computer next checks. The words are the
/// laptop's (CanvasFeed.tsx).
public struct CanvasPage: Equatable, Sendable {
    public struct Subject: Equatable, Sendable, Identifiable { public let id, name: String }
    public struct Course: Equatable, Sendable, Identifiable {
        public let id, code: String
        public let subject, subjectName, proposed: String?
        public let leave, waiting: Bool
        public let tasks: Int
        public var name: String { code.isEmpty ? "No course named" : code }
        /// what the picker shows before he picks: its subject, "" left out, the one its code names, nil not picked
        public var pick: String? { leave ? "" : subject ?? (waiting ? proposed : nil) }
    }
    /// an assignment that waits for him: moved on Canvas, gone from it, or thrown away here
    public struct Item: Equatable, Sendable, Identifiable {
        public let id: String
        public let task: String?
        public let title: String
        public let subject, due: String?
        public let time: String
        /// Canvas's day now (only on a moved one)
        public let nowDue: String?
        public let nowTime, state: String
    }

    public let on: Bool
    public let by: String
    public let problem: String?
    public let subjects: [Subject]
    public let courses: [Course]
    public let toDecide: Int
    public let changed, gone, deleted: [Item]
    /// the change just made, for its Undo
    public let didId, didWords: String?

    public init(_ v: JSONValue) {
        on = v["on"]?.bool ?? false
        by = v["by"]?.string ?? ""
        problem = v["problem"]?.string
        subjects = (v["subjects"]?.array ?? []).compactMap { s in
            guard let id = s["id"]?.string else { return nil }
            return Subject(id: id, name: s["name"]?.string ?? id)
        }
        courses = (v["courses"]?.array ?? []).compactMap { c in
            guard let id = c["id"]?.string else { return nil }
            return Course(id: id, code: c["code"]?.string ?? "", subject: c["subject"]?.string, subjectName: c["subjectName"]?.string,
                          proposed: c["proposed"]?.string, leave: c["leave"]?.bool ?? false, waiting: c["waiting"]?.bool ?? false,
                          tasks: Int(c["tasks"]?.number ?? 0))
        }
        toDecide = Int(v["toDecide"]?.number ?? 0)
        changed = CanvasPage.items(v["changed"])
        gone = CanvasPage.items(v["gone"])
        deleted = CanvasPage.items(v["deleted"])
        didId = v["did"]?["id"]?.string
        didWords = v["did"]?["words"]?.string
    }

    private static func items(_ v: JSONValue?) -> [Item] {
        (v?.array ?? []).compactMap { x in
            guard let id = x["id"]?.string else { return nil }
            return Item(id: id, task: x["task"]?.string, title: x["title"]?.string ?? "", subject: x["subject"]?.string, due: x["due"]?.string,
                        time: x["time"]?.string ?? "", nowDue: x["now"]?["due"]?.string, nowTime: x["now"]?["time"]?.string ?? "",
                        state: x["state"]?.string ?? "")
        }
    }

    public var waiting: [Course] { courses.filter { $0.waiting } }
    public var settled: [Course] { courses.filter { !$0.waiting } }
    /// moved on Canvas and his to pick
    public var open: [Item] { changed.filter { $0.state.isEmpty } }
    /// moved on Canvas, but done, in Someday or parked here
    public var aside: [Item] { changed.filter { !$0.state.isEmpty } }

    public static func many(_ n: Int, _ one: String) -> String { "\(n) \(one)\(n == 1 ? "" : "s")" }
    /// "Fri 8 Jan 17:00"
    public static func when(_ day: String, _ time: String) -> String { Days.pageName(day) + (time.isEmpty ? "" : " " + time) }

    public var total: String { CanvasPage.many(courses.reduce(0) { $0 + $1.tasks }, "task") + " from Canvas." }
    public var picks: String? { toDecide > 0 ? CanvasPage.many(toDecide, "thing") + " for you to pick." : nil }

    /// the line under From Canvas in Courses
    public var line: String {
        if problem != nil { return "What Nexus knows of your Canvas tasks can't be read" }
        if !on { return "Assignments as tasks. The Canvas link is added on your laptop" }
        return picks ?? total
    }

    /// what Canvas says beside what the task has
    public static func said(_ x: Item) -> (mine: String, canvas: String) {
        let canvas = "Canvas now says " + when(x.nowDue ?? "", x.nowTime)
        switch x.state {
        case "": break
        case "done": return ("Done.", canvas)
        case "someday": return ("In Someday.", canvas)
        default: return ("Its subject is parked.", canvas)
        }
        guard let due = x.due, !due.isEmpty, due != x.nowDue else { return ("", canvas) }
        return ("Yours is \(Days.pageName(due)).", canvas)
    }
}
