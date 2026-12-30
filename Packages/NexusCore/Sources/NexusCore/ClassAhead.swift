import Foundation

/// What is coming in a class, for its Home (the laptop's SubjectTimeline.tsx with `coming`): the backend's `subjectTimeline`, the week
/// behind him kept apart from what comes.
public struct ClassAhead: Equatable, Sendable {
    public enum Kind: String, Sendable {
        case lesson, due, exam, recording
        public var word: String {
            switch self {
            case .lesson: return "Lesson"
            case .due: return "Due"
            case .exam: return "Exam"
            case .recording: return "Recorded"
            }
        }
    }

    public struct Item: Equatable, Sendable {
        public var day: String
        /// "09:00"
        public var time: String?
        public var kind: Kind
        public var title: String
        /// the task a deadline is
        public var task: String?
        /// the recording it is, or the one made in the lesson
        public var recording: String?
        public init(day: String, time: String? = nil, kind: Kind, title: String, task: String? = nil, recording: String? = nil) {
            self.day = day; self.time = time; self.kind = kind; self.title = title; self.task = task; self.recording = recording
        }
    }

    public var ahead: [Item]
    /// the last week, a recording made today among it
    public var gone: [Item]
    public var isEmpty: Bool { ahead.isEmpty && gone.isEmpty }

    public init(_ items: [Item], today: String) {
        func next(_ x: Item) -> Bool { x.day >= today && x.kind != .recording }
        ahead = items.filter(next)
        gone = items.filter { !next($0) }
    }

    /// the backend's answer: `{today, items: [{day, time?, kind, title, id?, recording?, path?}]}`
    public init?(_ v: JSONValue, today: String) {
        guard let rows = v["items"]?.array else { return nil }
        var items: [Item] = []
        for r in rows {
            guard let day = r["day"]?.string, let kind = Kind(rawValue: r["kind"]?.string ?? ""), let title = r["title"]?.string else { continue }
            items.append(Item(day: day, time: r["time"]?.string, kind: kind, title: title, task: r["id"]?.string,
                              recording: kind == .recording ? r["path"]?.string : r["recording"]?.string))
        }
        self.init(items, today: today)
    }

    /// "Today", "Tomorrow", "Wed", "10 Jan"; behind him "Yesterday", "Mon"
    public static func day(_ iso: String, today: String) -> String {
        guard Days.isIso(iso) else { return iso }
        switch Days.between(today, iso) {
        case 0: return "Today"
        case 1: return "Tomorrow"
        case -1: return "Yesterday"
        case -6...6: return Days.shortDay(iso)
        default: return Days.label(iso).split(separator: " ").dropFirst().joined(separator: " ")
        }
    }
}

/// A class's notes in the order its Home lists them (the laptop's `notesInOrder`): notes.md, the dated ones newest first, the rest by
/// name. Study's own notes (under study/) stay in Study.
public enum ClassNotes {
    public struct Note: Equatable, Sendable, Identifiable {
        public let path: String
        public let title: String
        /// "Class notes", the folder it is in, or nothing
        public let place: String
        /// the day in its name
        public let day: String?
        public var id: String { path }
    }

    public static func list(_ files: [String], folder: String, name: String) -> [Note] {
        let own = folder + "/notes.md"
        var dated: [Note] = [], rest: [Note] = [], first: [Note] = []
        for p in files where p.hasPrefix(folder + "/") && p.lowercased().hasSuffix(".md") {
            let rel = String(p.dropFirst(folder.count + 1))
            if rel.hasPrefix("study/") { continue }
            if p == own { first = [Note(path: p, title: name, place: "Class notes", day: nil)]; continue }
            let file = String((rel as NSString).lastPathComponent.dropLast(3))
            let dir = ((rel as NSString).deletingLastPathComponent as NSString).lastPathComponent
            let head = String(file.prefix(10))
            if Days.isIso(head) {
                let words = file.dropFirst(10).trimmingCharacters(in: .whitespaces)
                dated.append(Note(path: p, title: words.isEmpty ? file : words, place: dir, day: head))
            } else {
                rest.append(Note(path: p, title: file, place: dir, day: nil))
            }
        }
        dated.sort { a, b in a.day == b.day ? a.path < b.path : (a.day ?? "") > (b.day ?? "") }
        rest.sort { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
        return first + dated + rest
    }

    /// A new dated note's file name without ".md", and its first heading (the laptop's newDatedNote): what a file name can't hold is
    /// taken out of the title.
    public static func new(_ title: String, today: String, taken: (String) -> Bool) -> (file: String, heading: String) {
        let bad = Set("\\/:*?\"<>|#^[]")
        let plain = String(title.map { bad.contains($0) || $0.isNewline ? " " : $0 })
        var t = plain.split(separator: " ").joined(separator: " ")
        while let l = t.last, l == "." || l == " " { t.removeLast() }
        let base = t.isEmpty ? today : today + " " + t
        var file = base, n = 2
        while taken(file) { file = "\(base) \(n)"; n += 1 }
        return (file, t.isEmpty ? today : t)
    }
}
