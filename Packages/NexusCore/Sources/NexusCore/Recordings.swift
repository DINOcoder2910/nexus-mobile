import Foundation
import NexusRust

/// Recordings: an in-person meeting, a class, a call or a screen, recorded on one device, turned into words on that device, then read
/// by Claude, who prepares a title, a subject, a summary, tasks and dates. Nothing is filed until the user accepts it (review first,
/// Nov 21). The format is the same on every device (nexus docs/data-format.md "Recordings"):
///
///     recordings/<YYYY-MM-DD HHMM> <Kind>/   one recording, named once when it starts and never renamed
///       recording.json    {"format": "nexus-recordings/1", "id", "kind", "title", "started", "duration", "device", "state",
///                          "problem"?, "audio": "audio.m4a", "video"?: "video.mov", "language"?, "subject"?,
///                          "pictures": [{"file": "pictures/0012.jpg", "at": 12.3}]}
///       audio.m4a         AAC mono (about 14 MB an hour); a filmed class also has video.mov (kept out of the GitHub backup)
///       snips/            what he snipped off a screen while it recorded, from any device (RecordingSnips.swift); never written here
///       pictures/         photos snapped while recording, and the important moments of a video, each pinned to its time
///       transcript.json   {"format": "nexus-transcript/1", "language", "engine", "segments": [{"start", "end", "text", "speaker"?}]}
///       transcript.md     the same words to read, a paragraph per stretch with its time
///       proposal.json     what Claude prepared (Recordings.Proposal), waiting for review
///       summary.md        written when the user accepts: the summary, the class notes, the people, a link to the transcript
///       filed.json        what accepting added (task ids), so it can be undone
///
/// `state` in recording.json is only the recorder's part (recording, transcribing, failed, done); whether it waits for Claude, for
/// review or is filed comes from which files exist (`Recordings.status`), so two devices never write the same file at once.
public enum Recordings {
    public static let dir = "recordings"
    public static let format = "nexus-recordings/1"
    public static let transcriptFormat = "nexus-transcript/1"
    public static let metaFile = "recording.json"
    public static let audioFile = "audio.m4a"
    public static let videoFile = "video.mov"
    public static let transcriptFile = "transcript.json"
    public static let transcriptText = "transcript.md"
    public static let proposalFile = "proposal.json"
    public static let summaryFile = "summary.md"
    public static let filedFile = "filed.json"
    public static let picturesDir = "pictures"
    /// recordings/.gitignore: videos sync to every device through the hub, but stay out of the data folder's GitHub backup.
    public static let gitignorePath = "recordings/.gitignore"
    public static let gitignore = "# Nexus: class videos sync to every device but are too big for the GitHub backup.\n*.mov\n*.mp4\n*.m4v\n"
    /// A class's teaching notes in its subject's folder, which every accepted class adds to (the tutor reads it).
    public static let teachingFile = "teaching.md"
    /// What was found and typed while recording (the laptop's `meetingSave`): `{"format": "nexus-live/1", "lines", "notes": [{at,
    /// text, task?}], "cards", "todos", ...}`, and the notes again as markdown (notes.md), each with its moment.
    public static let liveFile = "live.json"
    public static let notesFile = "notes.md"

    /// A note typed while recording, at its moment; `task` when it is something to do (Claude makes it a task).
    public struct Note: Equatable, Identifiable, Sendable {
        public var id: String { "\(at)-\(text)" }
        public var at: Double
        public var text: String
        public var task: Bool
        public init(at: Double, text: String, task: Bool = false) { self.at = at; self.text = text; self.task = task }
        public var json: JSONValue {
            var o: [(String, JSONValue)] = [("at", .number(Recordings.r1(at))), ("text", .string(text))]
            if task { o.append(("task", .bool(true))) }
            return .object(o)
        }
    }

    /// The typed notes of a `live.json`.
    public static func notes(live v: JSONValue?) -> [Note] {
        (v?["notes"]?.array ?? []).compactMap { n in
            guard let t = n["text"]?.string, !t.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
            return Note(at: n["at"]?.number ?? 0, text: t, task: n["task"]?.bool == true)
        }
    }

    /// notes.md: "# Notes typed during the class", a line each with its moment, `[task]` before the ones to do.
    public static func notesMarkdown(_ notes: [Note], kind: Kind) -> String {
        var s = "# Notes typed during the \(kind == .lesson ? "class" : "meeting")\n\n"
        for n in notes where !n.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            s += "- [\(clock(n.at))] " + (n.task ? "[task] " : "") + n.text.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "\n", with: " ") + "\n"
        }
        return s
    }

    /// The notes of a notes.md as `notesMarkdown` writes it (a recording the app was ended in has them nowhere else).
    public static func notes(markdown: String) -> [Note] {
        markdown.split(whereSeparator: \.isNewline).compactMap { line in
            guard line.hasPrefix("- ["), let end = line.firstIndex(of: "]") else { return nil }
            let clock = line[line.index(line.startIndex, offsetBy: 3)..<end].split(separator: ":", omittingEmptySubsequences: false)
            let parts = clock.compactMap { Double($0) }
            guard (2...3).contains(parts.count), parts.count == clock.count else { return nil }
            var text = line[line.index(after: end)...].trimmingCharacters(in: .whitespaces)
            let task = text.hasPrefix("[task] ")
            if task { text = String(text.dropFirst(7)) }
            return text.isEmpty ? nil : Note(at: parts.reduce(0) { $0 * 60 + $1 }, text: text, task: task)
        }
    }

    /// What Claude reads beside the transcript (as the laptop's meeting.rs `for_claude`): the notes typed, the lines put into English
    /// live, the tasks ticked as they were said, and the words typed on a board while it recorded.
    public static func forClaude(live v: JSONValue?, boardWords: [(board: String, at: Double, text: String)] = []) -> String? {
        var s = ""
        let notes = Recordings.notes(live: v)
        let plain = notes.filter { !$0.task }, tasks = notes.filter(\.task)
        if !plain.isEmpty {
            s += "Notes the user typed during the recording (their own words: what they wanted to remember, ask or do; use them for the summary and tasks):\n"
            for n in plain.prefix(80) { s += "- [\(clock(n.at))] \(n.text.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "\n", with: " "))\n" }
        }
        let todos = (v?["todos"]?.array ?? []).filter { $0["kept"]?.bool == true }
        if !tasks.isEmpty || !todos.isEmpty {
            if !s.isEmpty { s += "\n" }
            s += "Tasks the user wrote down or ticked as they were said (include each as a task, unless it is clearly someone else's):\n"
            for n in tasks.prefix(30) { s += "- \(n.text.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "\n", with: " "))\n" }
            for t in todos.prefix(30) {
                let text: String = t["text"]?.string ?? ""
                let who: String = t["who"]?.string ?? ""
                let due: String = t["due"]?.string ?? ""
                s += "- \(text)\(who.isEmpty ? "" : " (who: \(who))")\(due.isEmpty ? "" : " (when: \(due))")\n"
            }
        }
        let en = (v?["lines"]?.array ?? []).filter { ($0["en"]?.string ?? "").trimmingCharacters(in: .whitespaces).isEmpty == false }
        if !en.isEmpty {
            if !s.isEmpty { s += "\n" }
            s += "Lines said in another language (Hindi, Hinglish…), put into English live (times are close, not exact):\n"
            for l in en.prefix(120) {
                let at: Double = l["at"]?.number ?? 0
                let who: String = l["who"]?.string ?? "?"
                let text: String = l["text"]?.string ?? ""
                let english: String = l["en"]?.string ?? ""
                s += "- [\(clock(at))] \(who): \(text) = \(english)\n"
            }
        }
        if !boardWords.isEmpty {
            if !s.isEmpty { s += "\n" }
            s += "Words the user typed on their board while it recorded (their own class notes):\n"
            for w in boardWords.prefix(120) { s += "- [\(clock(w.at))] \(w.board): \(w.text.replacingOccurrences(of: "\n", with: " "))\n" }
        }
        return s.isEmpty ? nil : s
    }

    public enum Kind: String, CaseIterable, Sendable {
        case meeting, call, screen
        /// A lesson at school ("class" in the file).
        case lesson = "class"
        /// The word in a folder name and a heading.
        public var word: String {
            switch self {
            case .meeting: return "Meeting"
            case .lesson: return "Class"
            case .call: return "Call"
            case .screen: return "Screen"
            }
        }
        public var icon: String {
            switch self {
            case .meeting: return "person.2.wave.2"
            case .lesson: return "graduationcap"
            case .call: return "video"
            case .screen: return "rectangle.on.rectangle"
            }
        }
    }

    /// Where a recording is: the recorder's states, then what the files say.
    public enum Status: String, Sendable {
        case recording, transcribing, failed, preparing, review, filed
        public var label: String {
            switch self {
            case .recording: return "Recording"
            case .transcribing: return "Turning into words"
            case .failed: return "Needs a look"
            case .preparing: return "Claude is reading it"
            case .review: return "Ready to review"
            case .filed: return "Filed"
            }
        }
    }

    // MARK: recording.json

    public struct Picture: Equatable, Sendable {
        public var file: String
        public var at: Double
        public var note: String?
        public init(file: String, at: Double, note: String? = nil) { self.file = file; self.at = at; self.note = note }
    }

    /// A moment marked while recording: by a live button (`by` "you") or found by what was said ("auto"). `kind`: important, lost
    /// ("Lost me": explain this part later), exam (an exam tip) or homework.
    public struct Pin: Equatable, Sendable {
        public var at: Double
        public var kind: String
        public var by: String
        public var said: String?
        public var picture: String?
        public init(at: Double, kind: String, by: String = "you", said: String? = nil, picture: String? = nil) {
            self.at = at; self.kind = kind; self.by = by; self.said = said; self.picture = picture
        }
        init?(json p: JSONValue) {
            guard let at = p["at"]?.number else { return nil }
            self.at = at
            kind = p["kind"]?.string.flatMap { Recordings.pinKinds.contains($0) ? $0 : nil } ?? "important"
            by = p["by"]?.string ?? "you"
            said = p["said"]?.string
            picture = p["picture"]?.string
        }
        public var json: JSONValue {
            var e: [(String, JSONValue)] = [("at", .number(Recordings.r1(at))), ("kind", .string(kind)), ("by", .string(by))]
            if let s = said { e.append(("said", .string(s))) }
            if let p = picture { e.append(("picture", .string(p))) }
            return .object(e)
        }
    }

    /// The kinds of pin, in the order the live buttons show them.
    public static let pinKinds = ["important", "lost", "exam", "homework"]

    /// A pin's kind as the buttons and the summary say it.
    public static func pinLabel(_ kind: String) -> String {
        if let v = core("pinLabel", [("kind", .string(kind))])?.string { return v }
        switch kind {
        case "lost": return "Lost me"
        case "exam": return "Exam tip"
        case "homework": return "Homework"
        default: return "Important"
        }
    }

    public static func pinIcon(_ kind: String) -> String {
        switch kind {
        case "lost": return "questionmark.circle"
        case "exam": return "graduationcap"
        case "homework": return "checklist"
        default: return "star"
        }
    }

    /// The phrases that make an auto pin, by kind, in the order they are tried (the Rust core's PIN_PHRASES, the same lists).
    public static let pinPhrases: [(kind: String, phrases: [String])] = [
        ("exam", ["comes up every year", "comes up in the exam", "comes up in exams", "comes up on the test", "comes up a lot", "in the exam", "on the exam",
                  "in the test", "on the test", "in paper 1", "in paper 2", "in paper 3", "mark scheme", "markscheme", "examiner", "past paper", "lose marks",
                  "lose a mark", "get the mark", "for the marks"]),
        ("homework", ["homework", "for next lesson", "for next class", "for next time", "due on", "due next", "due tomorrow", "hand it in", "hand in",
                      "submit it", "finish it at home", "finish this at home"]),
        ("important", ["this is important", "really important", "very important", "super important", "remember this", "remember that",
                       "write this down", "write that down", "don't forget", "do not forget", "make sure you", "key point", "the key thing", "the key idea",
                       "pay attention", "common mistake", "people always get", "students always", "always get this wrong", "be careful"]),
    ]

    /// Which kind of auto pin some words make, if any.
    public static func pinKind(of text: String) -> String? {
        let words = text.lowercased().replacingOccurrences(of: "’", with: "'").split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        return pinPhrases.first { $0.phrases.contains { words.contains($0) } }?.kind
    }

    /// At most 140 characters, cut at a word with "…".
    public static func pinSaid(_ text: String) -> String {
        if let v = core("pinSaid", [("text", .string(text))])?.string { return v }
        let t = text.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        if t.count <= 140 { return t }
        var cut = String(t.prefix(139))
        if let sp = cut.lastIndex(of: " "), cut.distance(from: cut.startIndex, to: sp) > 60 { cut = String(cut[..<sp]) }
        while let l = cut.last, [",", ";", ":", " "].contains(l) { cut.removeLast() }
        return cut + "…"
    }

    /// The pins found by what was said (nexus docs/data-format.md "Recordings"): new ones only, in time order.
    public static func autoPins(_ segments: [Segment], existing: [Pin]) -> [Pin] {
        var have = existing.map { (at: $0.at, kind: $0.kind) }
        var out: [Pin] = []
        for s in segments {
            guard let kind = pinKind(of: s.text) else { continue }
            if have.contains(where: { $0.kind == kind && abs($0.at - s.start) <= 30 }) { continue }
            have.append((s.start, kind))
            out.append(Pin(at: r1(s.start), kind: kind, by: "auto", said: pinSaid(s.text)))
        }
        return out
    }

    /// Listening along to a class (the phone, every minute or so, with Haiku): which of the last lines are moments to pin. The phrase
    /// rule (`autoPins`) catches the plain ones at once; this catches the ones said another way.
    public static let liveSystem = """
    You listen along to a class a student is recording. You get the last lines heard, each "[mm:ss] words", from speech recognition \
    (it mishears some words). Pick the moments the student would want marked: the teacher says something comes up in the exam or a \
    test, or how marks are given ("exam"); sets homework, a hand-in or a deadline ("homework"); or stresses something as important: \
    a key rule, a method to always use, a common mistake ("important"). Most stretches have none: only pick a clear one.
    Answer with ONE JSON object and nothing else: {"pins": [{"at": "mm:ss" of its line, "kind": "exam" | "homework" | "important", \
    "said": the words that make it a moment, at most 25}]}, and {"pins": []} when there are none.
    """

    /// Haiku's answer while listening, as auto pins (an unknown kind, no time or no words left out).
    public static func parseLivePins(_ text: String) -> [Pin] {
        guard let a = text.firstIndex(of: "{"), let b = text.lastIndex(of: "}"), a < b, let v = try? JSONValue.parse(String(text[a...b])) else { return [] }
        return (v["pins"]?.array ?? []).compactMap { e in
            guard let k = e["kind"]?.string, ["exam", "homework", "important"].contains(k), let at = e["at"].flatMap(seconds),
                  let w = e["said"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines), !w.isEmpty else { return nil }
            return Pin(at: r1(at), kind: k, by: "auto", said: pinSaid(w))
        }
    }

    public struct Meta: Equatable {
        public var id: String
        public var kind: Kind
        public var title: String
        public var started: String
        public var duration: Double
        public var device: String
        /// recording | transcribing | failed | done
        public var state: String
        public var problem: String?
        public var audio: String
        public var video: String?
        public var language: String?
        public var subject: String?
        public var pictures: [Picture]
        /// Moments marked while recording (live buttons, and found by what was said), in time order.
        public var pins: [Pin] = []
        /// The boards written on while it recorded (from the data folder); the first is the one whose Record started it, if any.
        public var boards: [String] = []
        /// The file as read: fields this app doesn't know are kept when it is written again.
        public var raw: JSONValue?

        public init(id: String, kind: Kind, started: Date, device: String) {
            self.id = id; self.kind = kind; title = kind.word; self.started = Recordings.iso(started); duration = 0
            self.device = device; state = "recording"; audio = Recordings.audioFile; pictures = []
        }

        public init?(json v: JSONValue) {
            guard v["format"]?.string == Recordings.format, let id = v["id"]?.string, !id.isEmpty else { return nil }
            self.id = id
            kind = Kind(rawValue: v["kind"]?.string ?? "") ?? .meeting
            title = v["title"]?.string ?? kind.word
            started = v["started"]?.string ?? ""
            duration = v["duration"]?.number ?? 0
            device = v["device"]?.string ?? ""
            state = v["state"]?.string ?? "done"
            problem = v["problem"]?.string
            audio = v["audio"]?.string ?? Recordings.audioFile
            video = v["video"]?.string
            language = v["language"]?.string
            subject = v["subject"]?.string.flatMap { $0.isEmpty ? nil : $0 }
            pictures = (v["pictures"]?.array ?? []).compactMap { p in
                guard let f = p["file"]?.string else { return nil }
                return Picture(file: f, at: p["at"]?.number ?? 0, note: p["note"]?.string)
            }
            pins = (v["pins"]?.array ?? []).compactMap(Pin.init(json:)).sorted { $0.at < $1.at }
            boards = (v["boards"]?.array ?? []).compactMap { $0.string }
            raw = v
        }

        public var json: JSONValue {
            var o: JSONValue = raw ?? .object([])
            o = o.setting("format", .string(Recordings.format)).setting("id", .string(id)).setting("kind", .string(kind.rawValue))
                .setting("title", .string(title)).setting("started", .string(started)).setting("duration", .number(Recordings.r1(duration)))
                .setting("device", .string(device)).setting("state", .string(state)).setting("problem", problem.map { .string($0) })
                .setting("audio", .string(audio)).setting("video", video.map { .string($0) }).setting("language", language.map { .string($0) })
                .setting("subject", subject.map { .string($0) })
            let pics: [JSONValue] = pictures.map { p in
                var e: [(String, JSONValue)] = [("file", .string(p.file)), ("at", .number(Recordings.r1(p.at)))]
                if let n = p.note { e.append(("note", .string(n))) }
                return .object(e)
            }
            return o.setting("pictures", .array(pics)).setting("pins", pins.isEmpty ? nil : .array(pins.map(\.json)))
                .setting("boards", boards.isEmpty ? nil : .array(boards.map { .string($0) }))
        }

        public var startedDate: Date? { Recordings.date(started) }
    }

    // MARK: folders and names

    /// A sound file shared into Nexus (the Phone app's call recording from Notes › Share Audio, a voice memo): what it is called,
    /// whether it is a call and who with, from its file name. "Call with Maya.m4a" is a call with Maya; a phone number is a call
    /// with that number; "Phone call…", "Call recording…" a call with nobody known; anything else keeps its own name as a meeting.
    public static func shared(fileName: String) -> (kind: Kind, title: String, with: String?) {
        var name = (fileName as NSString).deletingPathExtension.replacingOccurrences(of: "_", with: " ")
        name = name.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        let low = name.lowercased()
        for lead in ["phone call with ", "facetime call with ", "call with "] where low.hasPrefix(lead) {
            let who = String(name.dropFirst(lead.count)).trimmingCharacters(in: .whitespaces)
            if !who.isEmpty { return (.call, "Call with \(who)", who) }
        }
        let digits = name.filter(\.isNumber)
        if digits.count >= 6, name.allSatisfy({ $0.isNumber || " +-()".contains($0) }) { return (.call, "Call with \(name)", name) }
        if low.isEmpty || low.contains("call") { return (.call, "Phone call", nil) }
        if ["audio", "recording", "new recording", "untitled"].contains(low) { return (.meeting, Kind.meeting.word, nil) }
        return (.meeting, name, nil)
    }

    /// "2026-11-21 1430 Meeting", with " 2", " 3" while `taken` says the name is used.
    public static func folderName(started: Date, kind: Kind, taken: (String) -> Bool = { _ in false }, zone: TimeZone = .current) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = zone; f.dateFormat = "yyyy-MM-dd HHmm"
        let base = f.string(from: started) + " " + kind.word
        if !taken(base) { return base }
        var n = 2
        while taken(base + " \(n)") { n += 1 }
        return base + " \(n)"
    }

    /// A new id: 8 base-36 characters.
    public static func newId() -> String {
        let chars = Array("0123456789abcdefghijklmnopqrstuvwxyz")
        return String((0..<8).map { _ in chars[Int.random(in: 0..<chars.count)] })
    }

    /// A picture's file for a moment: "pictures/0754.jpg" (seconds in), "pictures/0754-2.jpg" when that second is taken.
    public static func pictureFile(at: Double, taken: Set<String>, ext: String = "jpg") -> String {
        let s = String(format: "%04d", Int(max(0, at)))
        var name = "\(picturesDir)/\(s).\(ext)"
        var n = 2
        while taken.contains(name) { name = "\(picturesDir)/\(s)-\(n).\(ext)"; n += 1 }
        return name
    }

    /// The state from the recorder's part and the files present.
    public static func status(_ m: Meta, transcript: Bool, proposal: Bool, filed: Bool) -> Status {
        switch m.state {
        case "recording": return .recording
        case "transcribing": return .transcribing
        case "failed": return .failed
        default: break
        }
        if filed { return .filed }
        if proposal { return .review }
        return transcript ? .preparing : .failed
    }

    /// One recording found in the data folder.
    public struct Entry: Equatable, Identifiable {
        /// "recordings/2026-11-21 1430 Meeting"
        public var path: String
        public var meta: Meta
        public var status: Status
        public var id: String { path }
    }

    /// Each recording's facts, kept while its file stays the same (the sidebar's number lists them all at each read of the folder).
    private static let metas = KeptFiles<Meta?>()

    /// Every recording under `root/recordings`, newest first.
    public static func list(_ root: URL, fm: FileManager = .default) -> [Entry] {
        let base = root.appendingPathComponent(dir)
        guard let names = try? fm.contentsOfDirectory(atPath: base.path) else { return [] }
        var out: [Entry] = []
        for name in names where !name.hasPrefix(".") {
            let folder = base.appendingPathComponent(name)
            let file = folder.appendingPathComponent(metaFile).path
            // (its snips are files beside it, so they are looked at each time)
            guard let data = fm.contents(atPath: file),
                  let m = metas.get(file, data, make: { text in (try? JSONValue.parse(text)).flatMap { Meta(json: $0) } })?.withSnips(in: folder) else { continue }
            let has = { (f: String) in fm.fileExists(atPath: folder.appendingPathComponent(f).path) }
            out.append(Entry(path: dir + "/" + name, meta: m,
                             status: status(m, transcript: has(transcriptFile), proposal: has(proposalFile), filed: has(filedFile))))
        }
        return out.sorted { ($0.meta.started, $0.path) > ($1.meta.started, $1.path) }
    }

    // MARK: the transcript

    public struct Segment: Equatable, Sendable {
        public var start: Double
        public var end: Double
        public var text: String
        public var speaker: String?
        /// The device that heard it, on a meeting joined from several devices when the one that plays missed it (nexus core joined.rs).
        public var from: String?
        public init(start: Double, end: Double, text: String, speaker: String? = nil, from: String? = nil) {
            self.start = start; self.end = end; self.text = text; self.speaker = speaker; self.from = from
        }
    }

    public struct Transcript: Equatable, Sendable {
        public var language: String
        public var engine: String
        public var segments: [Segment]
        public init(language: String, engine: String, segments: [Segment]) { self.language = language; self.engine = engine; self.segments = segments }

        public init?(json v: JSONValue) {
            guard v["format"]?.string == Recordings.transcriptFormat else { return nil }
            language = v["language"]?.string ?? ""
            engine = v["engine"]?.string ?? ""
            segments = (v["segments"]?.array ?? []).compactMap { s in
                guard let t = s["text"]?.string else { return nil }
                return Segment(start: s["start"]?.number ?? 0, end: s["end"]?.number ?? 0, text: t, speaker: s["speaker"]?.string, from: s["from"]?.string)
            }
        }

        public var json: JSONValue {
            .object([("format", .string(Recordings.transcriptFormat)), ("language", .string(language)), ("engine", .string(engine)),
                     ("segments", .array(segments.map { s in
                        var e: [(String, JSONValue)] = [("start", .number(Recordings.r1(s.start))), ("end", .number(Recordings.r1(s.end))), ("text", .string(s.text))]
                        if let sp = s.speaker { e.append(("speaker", .string(sp))) }
                        if let f = s.from { e.append(("from", .string(f))) }
                        return .object(e)
                     }))])
        }

        public var words: Int { segments.reduce(0) { $0 + $1.text.split(whereSeparator: { $0.isWhitespace }).count } }

        /// Paragraphs: segments joined until a pause of `gap` seconds, a change of speaker, or about `maxWords` words.
        public func paragraphs(gap: Double = 2.5, maxWords: Int = 90) -> [Segment] {
            var out: [Segment] = []
            for s in segments {
                let t = s.text.trimmingCharacters(in: .whitespacesAndNewlines)
                if t.isEmpty { continue }
                if var last = out.last, s.start - last.end < gap, last.speaker == s.speaker, last.from == s.from,
                   last.text.split(separator: " ").count < maxWords {
                    last.text += " " + t
                    last.end = max(last.end, s.end)
                    out[out.count - 1] = last
                } else {
                    out.append(Segment(start: s.start, end: s.end, text: t, speaker: s.speaker, from: s.from))
                }
            }
            return out
        }

        /// transcript.md: a heading, then each paragraph with its time ("**12:04** words").
        public func markdown(title: String, names: [String: String] = [:]) -> String {
            var lines = ["# \(title): transcript", ""]
            for p in paragraphs() {
                let who = p.speaker.map { names[$0] ?? $0 }.map { " \($0):" } ?? ""
                lines.append("**\(Recordings.clock(p.start))**\(who) \(p.text)")
                lines.append("")
            }
            return lines.joined(separator: "\n")
        }

        /// What Claude reads: a line per paragraph, "[12:04] S1: words".
        public var forClaude: String {
            paragraphs().map { p in "[\(Recordings.clock(p.start))]" + (p.speaker.map { " \($0):" } ?? "") + " " + p.text }.joined(separator: "\n")
        }
    }

    // MARK: what Claude prepares

    public struct ProposedTask: Equatable, Sendable {
        public var title: String
        public var due: String?
        /// Seconds into the recording where it was said.
        public var at: Double?
        public var note: String?
        /// The user may untick it before accepting.
        public var take: Bool
        public init(title: String, due: String? = nil, at: Double? = nil, note: String? = nil, take: Bool = true) {
            self.title = title; self.due = due; self.at = at; self.note = note; self.take = take
        }
    }

    /// What someone else promised to do for the user (the laptop core's `waiting`, Dec 7: {title, who, due?, at?, take?}). Offered
    /// unticked; a ticked one is filed as a task waiting on them.
    public struct ProposedWaiting: Equatable, Sendable {
        /// What they will do ("Send the counselor letter").
        public var title: String
        /// Who promised it ("Ms Rivera").
        public var who: String
        /// YYYY-MM-DD, when they said by when.
        public var due: String?
        /// Seconds into the recording where it was said.
        public var at: Double?
        public var take: Bool
        public init(title: String, who: String, due: String? = nil, at: Double? = nil, take: Bool = false) {
            self.title = title; self.who = who; self.due = due; self.at = at; self.take = take
        }
    }

    public struct ProposedDate: Equatable, Sendable {
        public var what: String
        /// YYYY-MM-DD
        public var date: String
        /// HH:MM, nil for all day
        public var time: String?
        public var at: Double?
        public var take: Bool
        public init(what: String, date: String, time: String? = nil, at: Double? = nil, take: Bool = true) {
            self.what = what; self.date = date; self.time = time; self.at = at; self.take = take
        }
    }

    /// A class's notes: what was taught and how.
    public struct ClassNotes: Equatable, Sendable {
        /// The Study unit it fits ("R3.2"), when Claude can tell.
        public var unit: String?
        /// Markdown: what was taught, in order.
        public var taught: String
        /// Worked examples and questions used, one each.
        public var examples: [String]
        /// Markdown: how the teacher explains it (methods, words they use, what they stress, mistakes they warn about).
        public var teaching: String
        /// Flashcards for revising it (as the laptop's, Dec 2): ticked ones go into the subject's "From classes" deck on Accept.
        public var cards: [Card] = []
        public init(unit: String? = nil, taught: String, examples: [String] = [], teaching: String, cards: [Card] = []) {
            self.unit = unit; self.taught = taught; self.examples = examples; self.teaching = teaching; self.cards = cards
        }
    }

    /// A flashcard Claude made from a class; `take` false when unticked on the review.
    public struct Card: Equatable, Sendable, Identifiable {
        public var id: String { front }
        public var front: String
        public var back: String
        public var take: Bool
        public init(front: String, back: String, take: Bool = true) { self.front = front; self.back = back; self.take = take }
    }

    /// What Claude says about a pinned moment: what was happening then (for "lost", a short explanation of that part).
    public struct Moment: Equatable, Sendable {
        public var at: Double
        public var kind: String
        public var what: String
        public init(at: Double, kind: String, what: String) { self.at = at; self.kind = kind; self.what = what }
    }

    public struct Proposal: Equatable, Sendable {
        public var title: String
        /// A workstream id, nil for the Inbox.
        public var subject: String?
        public var people: [String]
        /// Speaker labels in the transcript ("S1") -> who they are ("you", "Ms K").
        public var speakers: [String: String]
        /// Markdown.
        public var summary: String
        public var decisions: [String]
        public var tasks: [ProposedTask]
        /// What others promised ("Waiting on others"), unticked unless ticked.
        public var waiting: [ProposedWaiting] = []
        public var dates: [ProposedDate]
        public var classNotes: ClassNotes?
        /// One for each pin, in the order Claude gave them.
        public var moments: [Moment] = []
        public var model: String?
        public var made: String?
        /// Take the subject's teaching note too (a class only).
        public var takeTeaching: Bool
        /// Accept puts a class on a page in its subject's notebook (unticked: not).
        public var takeBoard = true

        public init(title: String, subject: String? = nil, people: [String] = [], speakers: [String: String] = [:], summary: String,
                    decisions: [String] = [], tasks: [ProposedTask] = [], dates: [ProposedDate] = [], classNotes: ClassNotes? = nil,
                    model: String? = nil, made: String? = nil, takeTeaching: Bool = true, waiting: [ProposedWaiting] = []) {
            self.title = title; self.subject = subject; self.people = people; self.speakers = speakers; self.summary = summary
            self.decisions = decisions; self.tasks = tasks; self.dates = dates; self.classNotes = classNotes
            self.model = model; self.made = made; self.takeTeaching = takeTeaching
            self.waiting = waiting
        }

        /// Reads what Claude answered (or proposal.json). `subjects`: the workstream ids it may pick from; anything else becomes the Inbox.
        public init?(json v: JSONValue, subjects: Set<String>? = nil) {
            guard let t = v["title"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty else { return nil }
            title = String(t.prefix(80))
            let s = v["subject"]?.string?.trimmingCharacters(in: .whitespaces)
            subject = s.flatMap { $0.isEmpty || $0 == "inbox" ? nil : $0 }.flatMap { subjects == nil || subjects!.contains($0) ? $0 : nil }
            people = (v["people"]?.array ?? []).compactMap { $0.string }.filter { !$0.isEmpty }
            var sp: [String: String] = [:]
            for (k, n) in v["speakers"]?.object ?? [] { if let n = n.string, !n.isEmpty { sp[k] = n } }
            speakers = sp
            summary = v["summary"]?.string ?? ""
            decisions = (v["decisions"]?.array ?? []).compactMap { $0.string }.filter { !$0.isEmpty }
            tasks = (v["tasks"]?.array ?? []).compactMap { e in
                guard let t = e["title"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty else { return nil }
                return ProposedTask(title: t, due: Recordings.day(e["due"]?.string), at: e["at"].flatMap(Recordings.seconds), note: e["note"]?.string,
                                    take: e["take"]?.bool ?? true)
            }
            waiting = Recordings.waiting(v["waiting"]?.array ?? [])
            dates = (v["dates"]?.array ?? []).compactMap { e in
                guard let w = e["what"]?.string, !w.isEmpty, let d = Recordings.day(e["date"]?.string) else { return nil }
                let tm = e["time"]?.string.flatMap { $0.range(of: #"^\d{1,2}:\d{2}$"#, options: .regularExpression) != nil ? $0 : nil }
                return ProposedDate(what: w, date: d, time: tm, at: e["at"].flatMap(Recordings.seconds), take: e["take"]?.bool ?? true)
            }
            if let c = v["class"], case .object = c, let taught = c["taught"]?.string, !taught.isEmpty {
                var cards: [Card] = []
                for e in c["cards"]?.array ?? [] {
                    let f: String = (e["front"]?.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    let b: String = (e["back"]?.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    if !f.isEmpty && !b.isEmpty { cards.append(Card(front: f, back: b, take: e["take"]?.bool != false)) }
                }
                classNotes = ClassNotes(unit: c["unit"]?.string.flatMap { $0.isEmpty ? nil : $0 }, taught: taught,
                                        examples: (c["examples"]?.array ?? []).compactMap { $0.string }, teaching: c["teaching"]?.string ?? "", cards: cards)
            } else {
                classNotes = nil
            }
            moments = (v["moments"]?.array ?? []).compactMap { e in
                guard let w = e["what"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines), !w.isEmpty,
                      let at = e["at"].flatMap(Recordings.seconds) else { return nil }
                let k = e["kind"]?.string ?? ""
                return Moment(at: at, kind: Recordings.pinKinds.contains(k) ? k : "important", what: w)
            }
            model = v["model"]?.string
            made = v["made"]?.string
            takeTeaching = v["takeTeaching"]?.bool ?? true
            takeBoard = v["takeBoard"]?.bool ?? true
        }

        public var json: JSONValue {
            var o: [(String, JSONValue)] = [("title", .string(title)), ("subject", subject.map { .string($0) } ?? .null),
                                            ("people", .array(people.map { .string($0) })),
                                            ("speakers", .object(speakers.sorted { $0.key < $1.key }.map { ($0.key, .string($0.value)) })),
                                            ("summary", .string(summary)), ("decisions", .array(decisions.map { .string($0) }))]
            o.append(("tasks", .array(tasks.map { t in
                var e: [(String, JSONValue)] = [("title", .string(t.title))]
                if let d = t.due { e.append(("due", .string(d))) }
                if let a = t.at { e.append(("at", .number(Recordings.r1(a)))) }
                if let n = t.note { e.append(("note", .string(n))) }
                if !t.take { e.append(("take", .bool(false))) }
                return .object(e)
            })))
            if !waiting.isEmpty {
                var list: [JSONValue] = []
                for w in waiting {
                    var e: [(String, JSONValue)] = [("title", .string(w.title)), ("who", .string(w.who))]
                    if let d = w.due { e.append(("due", .string(d))) }
                    if let a = w.at { e.append(("at", .number(Recordings.r1(a)))) }
                    if w.take { e.append(("take", .bool(true))) }
                    list.append(.object(e))
                }
                o.append(("waiting", .array(list)))
            }
            o.append(("dates", .array(dates.map { d in
                var e: [(String, JSONValue)] = [("what", .string(d.what)), ("date", .string(d.date))]
                if let t = d.time { e.append(("time", .string(t))) }
                if let a = d.at { e.append(("at", .number(Recordings.r1(a)))) }
                if !d.take { e.append(("take", .bool(false))) }
                return .object(e)
            })))
            if let c = classNotes {
                var e: [(String, JSONValue)] = []
                if let u = c.unit { e.append(("unit", .string(u))) }
                e += [("taught", .string(c.taught)), ("examples", .array(c.examples.map { .string($0) })), ("teaching", .string(c.teaching))]
                if !c.cards.isEmpty {
                    var cs: [JSONValue] = []
                    for k in c.cards {
                        var x: [(String, JSONValue)] = [("front", .string(k.front)), ("back", .string(k.back))]
                        if !k.take { x.append(("take", .bool(false))) }
                        cs.append(.object(x))
                    }
                    e.append(("cards", .array(cs)))
                }
                o.append(("class", .object(e)))
                if !takeTeaching { o.append(("takeTeaching", .bool(false))) }
                if !takeBoard { o.append(("takeBoard", .bool(false))) }
            }
            if !moments.isEmpty {
                o.append(("moments", .array(moments.map { .object([("at", .number(Recordings.r1($0.at))), ("kind", .string($0.kind)), ("what", .string($0.what))]) })))
            }
            if let m = model { o.append(("model", .string(m))) }
            if let m = made { o.append(("made", .string(m))) }
            return .object(o)
        }
    }

    // MARK: asking Claude

    /// A subject Claude may file under.
    public struct Subject: Equatable, Sendable {
        public var id: String
        public var name: String
        public var kind: String?
        public init(id: String, name: String, kind: String? = nil) { self.id = id; self.name = name; self.kind = kind }
    }

    public static let system = """
    You read a recording the user made in Nexus, their personal planner and notes app, and prepare it to be filed. The user reviews \
    what you prepare before anything is saved, so be useful and specific, and leave out what you are unsure of rather than guess.

    The recording is one of: an in-person meeting, a class (a lesson at school), a video call, or a screen recording. You get a \
    transcript made by speech recognition on the user's device: lines of "[mm:ss] words", sometimes with a speaker label ("S1:"). \
    The recognition makes mistakes: read past misheard words, and correct names and subject terms from context. Speakers are often \
    not marked; tell them apart from what is said where you can. "You" is the user, who made the recording.

    Answer with ONE JSON object and nothing else, with these keys:
    - "title": a short title, at most 8 words ("Meeting with Ms K about the EE", "Redox: half-equations").
    - "subject": the id of the subject (from the list you are given) this belongs to, or null when none fits (it then goes to the Inbox).
    - "people": the people who took part or were talked about, by name or role.
    - "speakers": an object from each speaker label in the transcript to who it is ("S1": "Ms K"); {} when there are none.
    - "summary": markdown, a few short paragraphs or bullets: what it was about and what was said that matters later.
    - "decisions": what was decided or agreed, one short line each.
    - "tasks": the user's own action items only (not other people's), each {"title", "due"?: "YYYY-MM-DD", "at": "mm:ss" where it was \
    said, "note"?: one line of context}. Titles start with a verb. A date said as "Friday" or "next week" is worked out from the \
    recording's date. No tasks for a class unless homework or a test was set.
    - "waiting": what other people promised to do for the user, each {"title": what they will do, starting with a verb ("Send the \
    counselor letter to Northwestern"), "who": who promised it, by name as said ("Ms Rivera"), "due"?: "YYYY-MM-DD" when they said \
    by when, "at": "mm:ss" where it was said}. Only clear promises to the user; [] when there are none.
    - "dates": events and deadlines mentioned (a test, a meeting, a hand-in), each {"what", "date": "YYYY-MM-DD", "time"?: "HH:MM", "at": "mm:ss"}.
    - "class": only for a class, else null: {"unit"?: the Study unit or topic code if you can tell, "taught": markdown of what was \
    taught in order, "examples": the worked examples and questions used (one string each, with the numbers), "teaching": markdown \
    on HOW the teacher teaches it: their method and steps, the words and shortcuts they use, what they stress or say comes up in \
    tests, common mistakes they warn about. A tutor will read "teaching" to explain things the way this class does. "cards": 4 to 12 \
    flashcards for revising what was taught, each {"front": a question or prompt, "back": the answer in a line or two}: definitions, \
    key facts, steps of a method, the teacher's exam tips; only what the class actually covered.}
    - "moments": one for each pinned moment you are given, in order, each {"at": "mm:ss", "kind": its kind, "what": one or two \
    sentences on what was being said or shown then and why it matters}. For "lost" (the user got lost there), say what that part was \
    and explain it briefly and clearly. A "homework" moment is usually a task too. [] when no moments are given.
    Pictures, when given, are photos or screenshots the user took at those moments (the board, slides): use what they show.
    """

    /// The user's message: what kind it is, when, the subjects, the calendar event at that time, then the transcript.
    public static func prompt(meta: Meta, transcript: Transcript, subjects: [Subject], event: String?, today: String, pictures: [Picture] = [], extra: String? = nil) -> String {
        var lines: [String] = []
        let when = meta.startedDate.map { localStamp($0) } ?? meta.started
        lines.append("Recording: a \(meta.kind == .screen ? "screen recording" : meta.kind == .call ? "video call" : meta.kind == .lesson ? "class" : "in-person meeting"), started \(when), \(clock(meta.duration)) long.")
        lines.append("Today is \(today).")
        if let e = event, !e.isEmpty { lines.append("The calendar had this at that time: \(e).") }
        if !subjects.isEmpty {
            lines.append("")
            lines.append("Subjects (id: name):")
            for s in subjects { lines.append("- \(s.id): \(s.name)" + (s.kind.map { " (\($0))" } ?? "")) }
        }
        if !pictures.isEmpty {
            lines.append("")
            lines.append("Pictures, in order: " + pictures.map { clock($0.at) }.joined(separator: ", ") + ".")
        }
        if !meta.pins.isEmpty {
            lines.append("")
            lines.append("Pinned moments (kind: important, lost, exam or homework; by the user's button, or found by what was said):")
            for p in meta.pins {
                lines.append("- [\(clock(p.at))] \(p.kind) (\(p.by == "auto" ? "found" : "pinned by the user"))" + (p.said.map { ": \"\($0)\"" } ?? ""))
            }
        }
        if let x = extra, !x.isEmpty {
            lines.append("")
            lines.append(x.trimmingCharacters(in: .newlines))
        }
        lines.append("")
        lines.append("Transcript:")
        lines.append(transcript.forClaude.isEmpty ? "(nothing was heard)" : transcript.forClaude)
        return lines.joined(separator: "\n")
    }

    /// The JSON object in Claude's answer (bare, or in a ``` fence, with words around it).
    public static func parseReply(_ text: String, subjects: Set<String>?) -> Proposal? {
        // the laptop's reading of the answer (recordings.rs parse_reply), when this build's library has it
        var args: [(String, JSONValue)] = [("text", .string(text))]
        if let subjects { args.append(("subjects", .array(subjects.sorted().map { .string($0) }))) }
        if hasCore {
            guard let v = core("parseReply", args) else { return nil }
            return Proposal(json: v, subjects: subjects)
        }
        var t = text
        if let f = t.range(of: "```") {
            var rest = t[f.upperBound...]
            if let nl = rest.firstIndex(of: "\n") { rest = rest[rest.index(after: nl)...] }
            if let end = rest.range(of: "```") { t = String(rest[..<end.lowerBound]) }
        }
        guard let a = t.firstIndex(of: "{"), let b = t.lastIndex(of: "}"), a < b, let v = try? JSONValue.parse(String(t[a...b])) else { return nil }
        return Proposal(json: v, subjects: subjects)
    }

    // MARK: accepting

    /// summary.md, written when the user accepts.
    public static func summaryMarkdown(meta: Meta, proposal p: Proposal, subjectName: String?, zone: TimeZone = .current) -> String {
        var l = ["# \(p.title)", ""]
        let when = meta.startedDate.map { localStamp($0, zone: zone) } ?? meta.started
        var facts = ["\(meta.kind.word), \(when), \(clock(meta.duration))"]
        if let s = subjectName { facts.append(s) }
        l.append(facts.joined(separator: " · "))
        if !p.people.isEmpty { l += ["", "With: " + p.people.joined(separator: ", ")] }
        l += ["", "## Summary", "", p.summary.trimmingCharacters(in: .whitespacesAndNewlines)]
        if !p.decisions.isEmpty { l += ["", "## Decided", ""] + p.decisions.map { "- \($0)" } }
        let tasks = p.tasks.filter(\.take)
        if !tasks.isEmpty {
            l += ["", "## To do", ""] + tasks.map { t in "- [ ] \(t.title)" + (t.due.map { " (by \($0))" } ?? "") + (t.at.map { " · \(clock($0))" } ?? "") }
        }
        if !p.waiting.isEmpty {
            // every promise heard, ticked or not, as the laptop core's summary_markdown ("Waiting on others" since round 5)
            l += ["", "## Waiting on others", ""]
            for w in p.waiting {
                let due: String = w.due.map { " (by \($0))" } ?? ""
                let at: String = w.at.map { " · \(clock($0))" } ?? ""
                l.append("- \(w.who): \(w.title)\(due)\(at)")
            }
        }
        if !p.dates.isEmpty {
            l += ["", "## Dates", ""] + p.dates.map { d in "- \(d.date)" + (d.time.map { " \($0)" } ?? "") + ": \(d.what)" }
        }
        if let c = p.classNotes {
            l += ["", "## What was taught" + (c.unit.map { " (\($0))" } ?? ""), "", c.taught.trimmingCharacters(in: .whitespacesAndNewlines)]
            if !c.examples.isEmpty { l += ["", "## Examples", ""] + c.examples.map { "- \($0)" } }
            if !c.teaching.isEmpty { l += ["", "## How it was taught", "", c.teaching.trimmingCharacters(in: .whitespacesAndNewlines)] }
        }
        if !p.moments.isEmpty {
            l += ["", "## Moments", ""] + p.moments.map { "- \(clock($0.at)) · \(pinLabel($0.kind)): \($0.what.trimmingCharacters(in: .whitespacesAndNewlines))" }
        }
        if !meta.pictures.isEmpty {
            l += ["", "## Pictures", ""] + meta.pictures.map { "- \(clock($0.at)): ![](\($0.file))" }
        }
        l += ["", "[The full transcript](\(transcriptText))", ""]
        return l.joined(separator: "\n")
    }

    /// The task's note: where it came from.
    public static func taskNote(_ t: ProposedTask, title: String, path: String) -> String {
        var task: [(String, JSONValue)] = [("title", .string(t.title))]
        if let at = t.at { task.append(("at", .number(at))) }
        if let note = t.note { task.append(("note", .string(note))) }
        if let v = core("taskNote", [("task", .object(task)), ("title", .string(title)), ("path", .string(path))])?.string { return v }
        var n = "From the recording “\(title)”" + (t.at.map { " at \(clock($0))" } ?? "") + " (\(path))."
        if let x = t.note, !x.isEmpty { n = x + "\n" + n }
        return n
    }

    /// The subject's teaching.md with this class added at the top (newest first), under its heading.
    /// `moments`: the proposal's; the "lost" ones are listed, so the tutor knows where the user got lost.
    public static func addTeaching(_ existing: String?, subjectName: String, date: String, title: String, path: String, notes c: ClassNotes,
                                   moments: [Moment] = []) -> String {
        var notes: [(String, JSONValue)] = [("taught", .string(c.taught)), ("teaching", .string(c.teaching)), ("examples", .array(c.examples.map { .string($0) }))]
        if let unit = c.unit { notes.append(("unit", .string(unit))) }
        var said: [JSONValue] = []
        for m in moments { said.append(.object([("at", .number(m.at)), ("kind", .string(m.kind)), ("what", .string(m.what))])) }
        var args: [(String, JSONValue)] = [("subjectName", .string(subjectName)), ("date", .string(date)), ("title", .string(title)), ("path", .string(path)),
                                           ("class", .object(notes)), ("moments", .array(said))]
        if let existing { args.append(("existing", .string(existing))) }
        if let v = core("addTeaching", args)?.string { return v }
        let head = "# How \(subjectName) is taught\n\nWhat each recorded class showed about how it is taught, newest first. The tutor reads this to explain things the way your class does.\n"
        var body = (existing ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if body.isEmpty { body = head.trimmingCharacters(in: .whitespacesAndNewlines) }
        var entry = ["## \(date): \(title)" + (c.unit.map { " (\($0))" } ?? ""), ""]
        entry.append(c.teaching.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "(nothing noted)" : c.teaching.trimmingCharacters(in: .whitespacesAndNewlines))
        if !c.examples.isEmpty { entry += ["", "Examples used:"] + c.examples.map { "- \($0)" } }
        let lost = moments.filter { $0.kind == "lost" }
        if !lost.isEmpty { entry += ["", "Where I got lost:"] + lost.map { "- \(clock($0.at)): \($0.what.trimmingCharacters(in: .whitespacesAndNewlines))" } }
        entry += ["", "[The class](\(path)/\(summaryFile))"]
        // the entry goes after the head (the part before the first "## ")
        if let r = body.range(of: "\n## ") {
            var above = String(body[..<r.lowerBound])
            while above.last?.isWhitespace == true { above.removeLast() }
            let below = String(body[r.lowerBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
            return above + "\n\n" + entry.joined(separator: "\n") + "\n\n" + below + "\n"
        }
        return body + "\n\n" + entry.joined(separator: "\n") + "\n"
    }

    /// filed.json: what accepting added.
    public struct Filed: Equatable, Sendable {
        public var accepted: String
        public var device: String
        public var subject: String?
        /// The task ids added, and the file each went into.
        public var tasks: [(id: String, file: String)]
        /// The teaching.md written to, and its text before (for Undo).
        public var teaching: String?
        public var teachingBefore: String?
        /// A class's page in its subject's notebook (as the laptop's `board`), and how many flashcards went into `deck`.
        public var board: String?
        public var cards: Int = 0
        public var deck: String?

        public init(accepted: String, device: String, subject: String?, tasks: [(id: String, file: String)] = [], teaching: String? = nil, teachingBefore: String? = nil) {
            self.accepted = accepted; self.device = device; self.subject = subject; self.tasks = tasks
            self.teaching = teaching; self.teachingBefore = teachingBefore
        }

        public static func == (a: Filed, b: Filed) -> Bool {
            a.accepted == b.accepted && a.device == b.device && a.subject == b.subject && a.teaching == b.teaching
                && a.teachingBefore == b.teachingBefore && a.tasks.map(\.id) == b.tasks.map(\.id) && a.tasks.map(\.file) == b.tasks.map(\.file)
                && a.board == b.board && a.cards == b.cards && a.deck == b.deck
        }

        public init?(json v: JSONValue) {
            guard let a = v["accepted"]?.string else { return nil }
            accepted = a; device = v["device"]?.string ?? ""; subject = v["subject"]?.string
            tasks = (v["tasks"]?.array ?? []).compactMap { t in
                guard let id = t["id"]?.string, let f = t["file"]?.string else { return nil }
                return (id: id, file: f)
            }
            teaching = v["teaching"]?.string
            teachingBefore = v["teachingBefore"]?.string
            board = v["board"]?.string
            cards = Int(v["cards"]?.number ?? 0)
            deck = v["deck"]?.string
        }

        public var json: JSONValue {
            var o: [(String, JSONValue)] = [("accepted", .string(accepted)), ("device", .string(device)), ("subject", subject.map { .string($0) } ?? .null),
                                            ("tasks", .array(tasks.map { .object([("id", .string($0.id)), ("file", .string($0.file))]) }))]
            if let t = teaching { o.append(("teaching", .string(t))) }
            if let b = teachingBefore { o.append(("teachingBefore", .string(b))) }
            if let b = board { o.append(("board", .string(b))) }
            if cards > 0 { o.append(("cards", .number(Double(cards)))); if let d = deck { o.append(("deck", .string(d))) } }
            return .object(o)
        }
    }

    // MARK: the shared core

    /// One of the recording format's rules as the laptop runs it (the Rust core's recordings.rs, by name through `recordingsCall`):
    /// nil when the answer is null, as from a library without that rule (the Swift below is then used).
    static func core(_ name: String, _ args: [(String, JSONValue)]) -> JSONValue? {
        guard let v = RustCore.json(recordingsCall(name: name, args: JSONValue.object(args).text)) else { return nil }
        if case .null = v { return nil }
        return v
    }

    /// Whether this build's library answers the recording rules (it knows the clock).
    static let hasCore: Bool = core("clock", [("seconds", .number(75))])?.string == "1:15"

    /// A moment for the core's day and stamp rules: seconds since 1970 and the zone's minutes from UTC then.
    static func moment(_ d: Date, _ zone: TimeZone) -> [(String, JSONValue)] {
        let unix = d.timeIntervalSince1970.rounded(.down)
        let offset = Double(zone.secondsFromGMT(for: d) / 60)
        return [("unix", .number(unix)), ("offset", .number(offset))]
    }

    // MARK: helpers

    static func r1(_ x: Double) -> Double { (x * 10).rounded() / 10 }

    /// 75 -> "1:15", 3725 -> "1:02:05".
    public static func clock(_ seconds: Double) -> String {
        if seconds.isFinite, let v = core("clock", [("seconds", .number(seconds))])?.string { return v }
        let s = Int(max(0, seconds.rounded(.down)))
        let h = s / 3600, m = (s % 3600) / 60, sec = s % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, sec) : String(format: "%d:%02d", m, sec)
    }

    /// a recording's length as said (the laptop's `lengthOf`): 36 -> "36 s", 2940 -> "49 min", 3900 -> "1 h 5 min".
    public static func length(_ seconds: Double) -> String {
        let s = Int(max(0, seconds.rounded(.down)))
        let h = s / 3600, m = (s % 3600) / 60, sec = s % 60
        if h > 0 { return m > 0 ? "\(h) h \(m) min" : "\(h) h" }
        if m > 0 { return "\(m + (sec >= 30 ? 1 : 0)) min" }
        return "\(sec) s"
    }

    /// "12:04", "1:02:05", or a number -> seconds.
    static func seconds(_ v: JSONValue) -> Double? {
        if let n = v.number { return n >= 0 ? n : nil }
        guard let s = v.string else { return nil }
        let parts = s.split(separator: ":").map { Double($0) }
        guard !parts.isEmpty, parts.allSatisfy({ $0 != nil }) else { return nil }
        return parts.reduce(0) { $0 * 60 + $1! }
    }

    /// "YYYY-MM-DD" or nil.
    static func day(_ s: String?) -> String? {
        guard let s, s.range(of: #"^\d{4}-\d{2}-\d{2}$"#, options: .regularExpression) != nil else { return nil }
        return s
    }

    // MARK: what others promised ("Waiting on others", the laptop core's `waiting`, Dec 7)

    /// The proposal's `waiting`, as the laptop core's `proposal` keeps it: a title and who are needed (not "you", "me" or "I"); who's
    /// spaces folded; a due only as a day; `take` only when true (offered unticked).
    public static func waiting(_ list: [JSONValue]) -> [ProposedWaiting] {
        var out: [ProposedWaiting] = []
        for e in list {
            guard let t = e["title"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty else { continue }
            let raw: String = e["who"]?.string ?? ""
            let who: String = raw.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
            if who.isEmpty { continue }
            let low: String = who.lowercased()
            if low == "you" || low == "me" || low == "i" { continue }
            var at: Double? = nil
            if let a = e["at"] { at = seconds(a) }
            let take: Bool = e["take"]?.bool == true
            out.append(ProposedWaiting(title: t, who: who, due: day(e["due"]?.string), at: at, take: take))
        }
        return out
    }

    /// One typed on the review ("Ms K: send the outline fri", the laptop's addWait): who before the colon (1 to 40 characters), the
    /// rest read as the capture box reads it (`dueOf` gives its day, when it says one); ticked. nil without "who:" or words after it.
    public static func typedWaiting(_ text: String, dueOf: (String) -> (title: String, due: String?)) -> ProposedWaiting? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let colon = t.firstIndex(of: ":") else { return nil }
        let who = t[..<colon].trimmingCharacters(in: .whitespaces)
        let rest = t[t.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        guard !who.isEmpty, who.count <= 40, !rest.isEmpty else { return nil }
        let read = dueOf(rest)
        let title: String = read.title.isEmpty ? rest : read.title
        return ProposedWaiting(title: title, who: who, due: day(read.due), take: true)
    }

    /// "waiting on Mr Hale, Ms Ito": the ticked ones' people, each once, as the laptop's Accept says it; nil when none is ticked.
    public static func waitingWords(_ list: [ProposedWaiting]) -> String? {
        var names: [String] = []
        for w in list where w.take && !names.contains(w.who) { names.append(w.who) }
        if names.isEmpty { return nil }
        return "waiting on " + names.joined(separator: ", ")
    }

    /// The characters a recording link keeps as they are (the laptop's `recording_url`).
    static let linkSafe: Set<UInt8> = Set("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_./".utf8)

    /// A link back to a recording, at a moment when given (the laptop's `recording_url`): `nexus://recording/<path>?at=<seconds>`.
    public static func link(path: String, at: Double?) -> String {
        var enc = ""
        for b in path.utf8 {
            if linkSafe.contains(b) { enc.append(Character(UnicodeScalar(b))) } else { enc += String(format: "%%%02X", UInt32(b)) }
        }
        guard let a = at else { return "nexus://recording/\(enc)" }
        let x: Double = r1(a)
        let n: String = x == x.rounded() ? String(Int(x)) : String(x)
        return "nexus://recording/\(enc)?at=\(n)"
    }

    /// The label of that link on a task's From: "The recording at 2:00", or "The recording".
    public static func linkLabel(at: Double?) -> String {
        guard let a = at else { return "The recording" }
        return "The recording at \(clock(a))"
    }

    /// "2026-11-21T09:00:00.000Z", as JavaScript's toISOString.
    public static func iso(_ d: Date) -> String {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        f.timeZone = TimeZone(identifier: "UTC")
        return f.string(from: d)
    }

    /// One meeting recorded on two devices (the phone's voice memo beside the laptop's call): they ran together for a minute or
    /// more, or the shorter one mostly inside the other. The laptop's rule (nexus core joined.rs `same_time`), which Recordings
    /// offers to join by (`recordingJoin`).
    public static func sameTime(_ a: Meta, _ b: Meta) -> Bool {
        guard let sa = date(a.started), let sb = date(b.started) else { return false }
        let ea = sa.addingTimeInterval(a.duration), eb = sb.addingTimeInterval(b.duration)
        let overlap = min(ea, eb).timeIntervalSince(max(sa, sb))
        let shorter = min(a.duration, b.duration)
        return overlap >= 60 || (shorter > 0 && overlap >= shorter * 0.8)
    }

    /// The other recordings made at the same time as `path` (not ones still recording).
    public static func sameTime(as path: String, in entries: [Entry]) -> [Entry] {
        guard let me = entries.first(where: { $0.path == path }) else { return [] }
        return entries.filter { $0.path != path && $0.status != .recording && sameTime(me.meta, $0.meta) }
    }

    static func date(_ iso: String) -> Date? {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = f.date(from: iso) { return d }
        f.formatOptions = [.withInternetDateTime]
        return f.date(from: iso)
    }

    /// "Sat 21 Nov 2026, 14:30" in the device's time zone (fixed English names: the Rust core writes the same).
    public static func localStamp(_ d: Date, zone: TimeZone = .current) -> String {
        if let v = core("localStamp", moment(d, zone))?.string { return v }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = zone; f.dateFormat = "EEE d MMM yyyy, HH:mm"
        return f.string(from: d)
    }

    /// YYYY-MM-DD in the device's time zone.
    public static func localDay(_ d: Date, zone: TimeZone = .current) -> String {
        if let v = core("localDay", moment(d, zone))?.string { return v }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = zone; f.dateFormat = "yyyy-MM-dd"
        return f.string(from: d)
    }
}
