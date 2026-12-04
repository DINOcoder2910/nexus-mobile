import Foundation

/// Class material from Schoology (nexus desktop/backend/src/schoology_hub.rs): the iPad's button asks the hub (POST
/// /v1/schoology/look), the hub asks Nexus on the G14, which reads Schoology, makes the boards and hands them to the hub, so they
/// come here by sync. A look also reads the grades page into the classes' grades files (nexus grades.rs `schoologyGrades`), which
/// sync here too. GET /v1/schoology/status answers what the last look did. This is the words for it and where the button shows.
public enum ClassMaterial {
    /// What the G14 last said, from its status JSON.
    public struct Status: Equatable {
        public var running = false
        public var last: String?
        public var made: [String] = []
        public var failed: [String] = []
        public var error: String?
        public var signedOut = false
        /// The notebook folders it fills ("notebooks/Chemistry HL/Chem HL Notes - G12").
        public var roots: [String] = []
        /// What the look's read of the grades page did, a course at a time.
        public var grades: [GradeRead] = []
        public init() {}
    }

    /// One course of the grades page kept in a class's grades file: its new and changed items (or why it couldn't be read).
    public struct GradeRead: Equatable {
        public var course: String
        public var new: Int
        public var changed: Int
        public var error: String?
        public init(course: String, new: Int = 0, changed: Int = 0, error: String? = nil) {
            self.course = course; self.new = new; self.changed = changed; self.error = error
        }
    }

    public static func status(_ text: String) -> Status? {
        guard let v = try? JSONValue.parse(text), v.object != nil else { return nil }
        var s = Status()
        s.running = v["running"]?.bool ?? false
        s.last = v["last"]?.string
        s.made = (v["made"]?.array ?? []).compactMap(\.string)
        s.failed = (v["failed"]?.array ?? []).compactMap(\.string)
        s.error = v["error"]?.string
        s.signedOut = v["signedOut"]?.bool ?? false
        s.roots = (v["roots"]?.array ?? []).compactMap(\.string)
        s.grades = (v["grades"]?.array ?? []).map {
            GradeRead(course: $0["course"]?.string ?? "", new: Int($0["new"]?.number ?? 0), changed: Int($0["changed"]?.number ?? 0), error: $0["error"]?.string)
        }
        return s
    }

    /// The button shows on a notebook the look fills, and on the notebooks that hold one ("Chemistry HL" holds its notes).
    public static func shows(on path: String, roots: [String]) -> Bool {
        roots.contains { path == $0 || path.hasPrefix($0 + "/") || $0.hasPrefix(path + "/") }
    }

    /// "notebooks/Chem/R3.2/R3.2.8.board" -> "R3.2.8"
    public static func boardName(_ path: String) -> String {
        let last = path.split(separator: "/").last.map(String.init) ?? path
        return last.hasSuffix(".board") ? String(last.dropLast(6)) : last
    }

    /// What the grades read changed ("Grades: 2 new and 1 updated in Chem 12 HL-B."), nil when nothing did.
    public static func gradesWords(_ g: [GradeRead]) -> String? {
        let moved = g.filter { $0.error == nil && $0.new + $0.changed > 0 }
        if moved.isEmpty { return nil }
        let parts = moved.map { r -> String in
            var bits: [String] = []
            if r.new > 0 { bits.append("\(r.new) new") }
            if r.changed > 0 { bits.append("\(r.changed) updated") }
            return "\(bits.joined(separator: " and ")) in \(r.course.isEmpty ? "a class" : r.course)"
        }
        return "Grades: \(parts.joined(separator: "; "))."
    }

    /// One line for after a look (or while it runs).
    public static func words(_ s: Status) -> String {
        if s.running { return "Checking Schoology…" }
        if s.signedOut { return "Schoology signed you out. Sign in again on the G14: Nexus › Settings › Schoology › Sign in." }
        if let e = s.error, !e.isEmpty { return "Couldn't check Schoology: \(e)" }
        let names = s.made.map(boardName)
        var parts: [String] = []
        switch names.count {
        case 0: break
        case 1: parts.append("New board: \(names[0]).")
        case 2, 3: parts.append("New boards: \(names.joined(separator: ", ")).")
        default: parts.append("New boards: \(names.prefix(2).joined(separator: ", ")) and \(names.count - 2) more.")
        }
        if let g = gradesWords(s.grades) { parts.append(g) }
        var line = parts.isEmpty ? "Nothing new on Schoology." : parts.joined(separator: " ")
        if !s.failed.isEmpty { line += s.failed.count == 1 ? " One file didn't come." : " \(s.failed.count) files didn't come." }
        if s.grades.contains(where: { $0.error != nil }) { line += " Grades couldn't be read." }
        return line
    }
}
