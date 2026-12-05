import Foundation

/// Spanish › Writing › With my tutor: a writing session with his own tutor in three phases, one file in
/// study/spanish/sessions/<day> <time> <the prompt's first words>.yaml, the same file the laptop writes (nexus spanishsession.rs).
/// 1 Write: nothing is checked while he writes, until Done (the piece is then kept as written). 2 Your tutor: her corrections and
/// tips noted beside the piece, typed or said, each on words of the piece or on the whole; Claude stays quiet. 3 Claude: once she
/// has gone, Mark it marks the piece as written with her notes given to Claude; the marked piece gets her notes too, and its path and
/// total are written back here.
public enum SpanishSession {
    public static let dir = Spanish.dir + "/sessions"
    static let head = "# Tutor session (Spanish writing): 1 the piece as you wrote it, 2 your tutor's corrections and tips, 3 Claude's marking\n# (piece: the marked file). Written by Nexus.\n"

    public struct Note: Equatable, Sendable {
        public var at: String
        public var text: String
        /// the words of the piece it is about ("" = a tip on the whole piece)
        public var on: String
        public var spoken: Bool
        public init(at: String, text: String, on: String = "", spoken: Bool = false) { self.at = at; self.text = text; self.on = on; self.spoken = spoken }
    }

    public struct Session: Equatable, Sendable {
        public var stem: String
        public var prompt: String
        public var started: String
        public var text: String
        /// Done pressed: phase 1 is over
        public var done: String
        public var notes: [Note]
        /// she has gone: phase 3
        public var tutorDone: String
        public var piece: String
        public var total: Int?
        public init(stem: String, prompt: String, started: String, text: String = "", done: String = "", notes: [Note] = [], tutorDone: String = "", piece: String = "", total: Int? = nil) {
            self.stem = stem; self.prompt = prompt; self.started = started; self.text = text; self.done = done; self.notes = notes
            self.tutorDone = tutorDone; self.piece = piece; self.total = total
        }
        /// 1 writing, 2 with the tutor, 3 Claude
        public var phase: Int { done.isEmpty ? 1 : (tutorDone.isEmpty ? 2 : 3) }
        public var path: String { SpanishSession.dir + "/" + stem + ".yaml" }
    }

    /// the file's name (no folder, no .yaml) for a session started now ("2026-12-05T18:30:00.000") on a prompt
    public static func stem(started: String, title: String) -> String {
        let words = title.split(whereSeparator: { $0.isWhitespace }).prefix(6).joined(separator: " ")
        let chars = Array(started)
        guard chars.count >= 16 else { return SpanishMemory.slug(String(words)) }
        let day = String(chars[0..<10])
        let hm = String(chars[11..<13]) + String(chars[14..<16])
        return day + " " + hm + " " + SpanishMemory.slug(String(words))
    }

    public static func parse(_ text: String, stem: String) -> Session? {
        guard let v = try? YValue.parse(text), v.map != nil else { return nil }
        func s(_ k: String) -> String { (v[k].map { $0.isNull ? "" : $0.str } ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }
        var notes: [Note] = []
        for n in v["notes"]?.list ?? [] {
            let t = (n["text"]?.str ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if t.isEmpty { continue }
            let spoken: Bool
            if case .bool(let b)? = n["spoken"] { spoken = b } else { spoken = false }
            notes.append(Note(at: (n["at"]?.str ?? "").trimmingCharacters(in: .whitespaces), text: t, on: (n["on"]?.str ?? "").trimmingCharacters(in: .whitespacesAndNewlines), spoken: spoken))
        }
        var total: Int? = nil
        if let t = v["total"]?.number { total = Int(t.rounded()) }
        let body = v["text"]?.isNull == false ? (v["text"]?.str ?? "") : ""
        return Session(stem: stem, prompt: s("prompt"), started: s("started"), text: body, done: s("done"), notes: notes,
                       tutorDone: s("tutorDone"), piece: s("piece"), total: total)
    }

    public static func serialize(_ x: Session) -> String {
        var m: [YValue.YPair] = [.init("prompt", .string(x.prompt)), .init("started", .string(x.started)), .init("text", .string(x.text))]
        if !x.done.isEmpty { m.append(.init("done", .string(x.done))) }
        if !x.tutorDone.isEmpty { m.append(.init("tutorDone", .string(x.tutorDone))) }
        if !x.piece.isEmpty { m.append(.init("piece", .string(x.piece))) }
        if !x.notes.isEmpty {
            var items: [YValue] = []
            for n in x.notes {
                var o: [YValue.YPair] = [.init("at", .string(n.at)), .init("text", .string(n.text))]
                if !n.on.isEmpty { o.append(.init("on", .string(n.on))) }
                if n.spoken { o.append(.init("spoken", .bool(true))) }
                items.append(.map(o))
            }
            m.append(.init("notes", .list(items)))
        }
        if let t = x.total { m.append(.init("total", .int(t))) }
        return head + YValue.map(m).yaml
    }

    /// her notes as Claude is given them after the piece (the laptop's notes_for_claude, word for word)
    public static func notesForClaude(_ x: Session) -> String {
        if x.notes.isEmpty { return "" }
        var lines: [String] = []
        for n in x.notes { lines.append(n.on.isEmpty ? "- " + n.text : "- On \"" + n.on + "\": " + n.text) }
        return "## The student's own (human) tutor went through this piece with them first. Her corrections and tips, as the student noted them:\n"
            + lines.joined(separator: "\n")
            + "\nMark the piece independently by the criteria and list every language mistake, hers included. In \"overall\", say briefly where you agree with her and, kindly, where you would add to or differ from her advice.\n"
    }

    /// the same notes at the end of the marked piece's file
    public static func notesForPiece(_ x: Session) -> String {
        var lines: [String] = []
        for n in x.notes { lines.append(n.on.isEmpty ? "- " + n.text : "- \"" + n.on + "\": " + n.text) }
        return "\n### Your tutor's notes\n\n" + (lines.isEmpty ? "- (none noted)" : lines.joined(separator: "\n")) + "\n"
    }
}
