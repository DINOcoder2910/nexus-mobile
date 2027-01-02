import Foundation

/// One answer said on a Study walk, as the backend's `markedSave` keeps it (nexus marked.rs): the only thing a walk writes about a
/// question. `by: rough` is a check made without Claude; those are checked again when there is internet (`Rough`).
public struct StudyWalkRecord: Equatable, Sendable {
    public var ws: String
    public var lesson: String
    /// the check's id, the chain's name, or "test-4"
    public var question: String
    public var title: String
    public var unit: String
    public var by: String
    public var points: [StudyWalk.Point]
    public var answer: String
    public var secs: Int

    init(item: StudyWalk.Item, result r: StudyWalk.Result, said: String, secs: Double, by: String) {
        ws = item.ws
        lesson = item.lessonID
        question = Self.question(item.kind, item.check)
        title = item.topic.isEmpty ? item.lessonTitle : item.topic
        unit = item.unitCode
        self.by = by
        points = r.points
        answer = said
        self.secs = Int(secs.rounded())
    }

    static func question(_ kind: String, _ check: String) -> String { kind == "test" && Int(check) != nil ? "test-" + check : check }

    /// What `markedSave` takes. `at`: local time, "2027-01-02T09:14".
    public func args(at: String) -> [(String, JSONValue)] {
        var out: [(String, JSONValue)] = [("id", .string(ws)), ("at", .string(at)), ("via", .string("voice")), ("by", .string(by)),
                                          ("question", .object([("lesson", .string(lesson)), ("item", .string(question))])), ("title", .string(title))]
        if !unit.isEmpty { out.append(("units", .array([.string(unit)]))) }
        out += Self.marks(points)
        out += [("answer", .string(answer)), ("scheme", .string("lesson")), ("secs", .number(Double(secs)))]
        return out
    }

    private static func marks(_ points: [StudyWalk.Point]) -> [(String, JSONValue)] {
        let rows: [JSONValue] = points.map { .object([("need", .string($0.text)), ("of", .number(1)), ("got", .number($0.got ? 1 : 0))]) }
        return [("got", .number(Double(points.filter(\.got).count))), ("of", .number(Double(points.count))), ("points", .array(rows))]
    }

    /// A rough check kept earlier, to be checked by Claude now: `markedList {by: "rough"}`'s rows that were said aloud on a lesson's question.
    public struct Rough {
        public var ws: String
        public var key: String
        private var lesson: String
        private var item: String
        private var said = ""
        private var row: [(String, JSONValue)]

        /// The list's own array, or the array in its answer. A row that lacks what a check needs is left alone.
        public static func list(_ v: JSONValue) -> [Rough] {
            let rows = v.array ?? v["items"]?.array ?? v["list"]?.array ?? v["marked"]?.array ?? v["records"]?.array ?? []
            return rows.compactMap { r in
                guard r["by"]?.string == "rough", r["via"]?.string == "voice", let key = r["key"]?.string,
                      let ws = r["ws"]?.string ?? r["id"]?.string, let lesson = r["question"]?["lesson"]?.string, let item = r["question"]?["item"]?.string,
                      let row = r.object else { return nil }
                return Rough(ws: ws, key: key, lesson: lesson, item: item, said: r["answer"]?.string ?? "", row: row)
            }
        }

        /// The list leaves his words out; `markedGet` has the whole record.
        public var get: [(String, JSONValue)] { [("id", .string(ws)), ("key", .string(key))] }

        /// With the whole record; nil when it has no words to check.
        public func whole(_ v: JSONValue) -> Rough? {
            guard let said = v["answer"]?.string, !said.isEmpty, let row = v.object else { return nil }
            var r = self
            r.said = said
            r.row = row
            return r
        }

        /// What `walkCheck` takes (the backend finds the kind from the lesson and the item).
        public var check: [(String, JSONValue)] {
            [("ws", .string(ws)), ("lesson", .string(lesson)), ("item", .string(item)), ("said", .string(said))]
        }

        /// The same record marked by Claude, under the same key: its day, title and time stay.
        public func save(_ r: StudyWalk.Result) -> [(String, JSONValue)] {
            let keep = ["at", "via", "question", "title", "units", "answer", "scheme", "secs"]
            return [("id", .string(ws)), ("key", .string(key)), ("by", .string("claude"))] + row.filter { keep.contains($0.0) } + StudyWalkRecord.marks(r.points)
        }
    }
}
