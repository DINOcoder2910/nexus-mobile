import Foundation

/// Spanish › Writing › With my tutor: a writing session with his own tutor in three phases, one file in
/// study/spanish/sessions/<day> <time> <the prompt's first words>.yaml, the same file the laptop writes (nexus spanishsession.rs).
/// 1 Write: nothing is checked while he writes, until Done (the piece is then kept as written). 2 Your tutor: her corrections and
/// tips noted beside the piece, typed or said, each on words of the piece or on the whole; Claude stays quiet. 3 Claude: once she
/// has gone, Mark it marks the piece as written with her notes given to Claude; the marked piece gets her notes too, and its path and
/// total are written back here.
public enum SpanishSession {
    public static let dir = Spanish.dir + "/sessions"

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
    /// the file's name (no folder, no .yaml) for a session started now ("2026-12-05T18:30:00.000") on a prompt
    public static func stem(started: String, title: String) -> String { SpanishRules.text("sessionStem", ["now": .string(started), "title": .string(title), "prompt": .string("")]) }

    public static func parse(_ text: String, stem: String) -> Session? {
        let v = SpanishRules.ask("sessionRead", ["text": .string(text), "stem": .string(stem)])
        guard v.object != nil else { return nil }
        return Session(stem: stem, prompt: v.said("prompt"), started: v.said("started"), text: v.said("text"), done: v.said("done"),
                       notes: v.rows("notes").map { Note(at: $0.said("at"), text: $0.said("text"), on: $0.said("on"), spoken: $0["spoken"]?.bool == true) },
                       tutorDone: v.said("tutorDone"), piece: v.said("piece"), total: v.int("total"))
    }

    public static func serialize(_ x: Session) -> String { SpanishRules.text("sessionText", ["session": x.json]) }

    /// her notes as Claude is given them after the piece
    public static func notesForClaude(_ x: Session) -> String { SpanishRules.text("sessionForClaude", ["session": x.json]) }

    /// the same notes at the end of the marked piece's file
    public static func notesForPiece(_ x: Session) -> String { SpanishRules.text("sessionForPiece", ["session": x.json]) }
}

extension SpanishSession.Session {
    var json: JSONValue {
        .object([("prompt", .string(prompt)), ("started", .string(started)), ("text", .string(text)), ("done", .string(done)), ("tutorDone", .string(tutorDone)), ("piece", .string(piece)),
                 ("notes", .array(notes.map { .object([("at", .string($0.at)), ("text", .string($0.text)), ("on", .string($0.on)), ("spoken", .bool($0.spoken))]) })),
                 ("total", total.map { .int($0) } ?? .null)])
    }
}
