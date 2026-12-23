import Foundation

/// My writing voice (the laptop's desktop/src/writing/voice.ts over backend writingvoice.rs; nexus docs/guide.md "My writing voice"):
/// the page `writing/voice.md` as the screen gets it from voiceGet, the prompts that learn it and write with it (word for word the
/// laptop's), what a check found, and the small edits of the page's text (a tone, the Never list) that leave the rest as it is.
public enum WritingVoice {
    public static let file = "writing/voice.md"

    public struct Tone: Equatable, Identifiable {
        public var name: String
        public var text: String
        public var id: String { name }
        public init(name: String, text: String) { self.name = name; self.text = text }
        public enum Line: Equatable { case plain(String), bullet(String), quote(String) }
        /// its lines as they show: who it is for, its habits, the words quoted from his own writing
        public var lines: [Line] {
            text.components(separatedBy: "\n").compactMap { l in
                let t = l.trimmingCharacters(in: .whitespaces)
                if t.isEmpty { return nil }
                if t.hasPrefix("> ") { return .quote(String(t.dropFirst(2))) }
                if t.hasPrefix("- ") || t.hasPrefix("* ") { return .bullet(String(t.dropFirst(2))) }
                return .plain(t)
            }
        }
    }

    public struct Habits: Equatable {
        public var words, sentence, contractions, dashes, exclaims: Double?
        public init(_ v: JSONValue?) {
            words = v?["words"]?.number; sentence = v?["sentence"]?.number; contractions = v?["contractions"]?.number
            dashes = v?["dashes"]?.number; exclaims = v?["exclaims"]?.number
        }
        /// "about 11 words a sentence · contractions often · no long dashes" (nothing until 50 words were measured)
        public var line: String {
            guard let words, words >= 50 else { return "" }
            var out: [String] = []
            if let s = sentence { out.append("about \(Int(s.rounded())) words a sentence") }
            if let c = contractions { out.append(c >= 1.5 ? "contractions often" : c >= 0.3 ? "some contractions" : "hardly any contractions") }
            if let d = dashes { out.append(d < 0.05 ? "no long dashes" : "long dashes") }
            if let e = exclaims, e >= 5 { out.append("exclamation marks") }
            return out.joined(separator: " · ")
        }
    }

    public struct Page: Equatable {
        public var text: String
        public var intro: String
        public var tones: [Tone]
        public var never: [String]
        public var learnedFrom: [String]
        public var updated: String?
        public var learned: Int?
        public var habits: Habits
        public init(_ v: JSONValue) {
            text = v["text"]?.string ?? ""
            intro = v["intro"]?.string ?? ""
            tones = (v["tones"]?.array ?? []).map { Tone(name: $0["name"]?.string ?? "", text: $0["text"]?.string ?? "") }
            never = (v["never"]?.array ?? []).compactMap(\.string)
            learnedFrom = (v["learnedFrom"]?.array ?? []).compactMap(\.string)
            updated = v["updated"]?.string
            learned = v["learned"]?.number.map { Int($0) }
            habits = Habits(v["habits"])
        }
        /// there is a voice to write in
        public var ready: Bool { !tones.isEmpty }
        /// "Learned from 14 pieces · 2026-12-07 · about 11 words a sentence"
        public var learnedLine: String {
            let n = learned ?? learnedFrom.count
            return ["Learned from \(n) \(n == 1 ? "piece" : "pieces")", updated.map { String($0.prefix(10)) } ?? "", habits.line].filter { !$0.isEmpty }.joined(separator: " · ")
        }
        /// the page as Claude gets it when it writes: tones, Never list and habits
        public var forClaude: String {
            guard ready else { return "" }
            let t = tones.map { "## \($0.name)\n\($0.text)" }.joined(separator: "\n\n")
            let n = never.isEmpty ? "" : "\n\n## Never\n" + never.map { "- \"\($0)\"" }.joined(separator: "\n")
            let h = habits.line.isEmpty ? "" : "\n\nMeasured habits: \(habits.line)."
            return String(((intro.isEmpty ? "" : intro + "\n\n") + t + n + h).prefix(6000))
        }
    }

    // MARK: editing the page's text (only the part asked for changes)

    /// headings of the page that aren't tones (writingvoice.rs NOT_TONES)
    static let notTones: Set<String> = ["never", "learned from"]

    /// The page's lines and where each `## ` section starts and ends, its front matter left out.
    private static func sections(_ text: String) -> (lines: [String], found: [(name: String, from: Int, to: Int)]) {
        let lines = text.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        var start = 0
        if lines.first == "---", let end = lines.dropFirst().firstIndex(of: "---") { start = end + 1 }
        let heads = lines.indices.filter { $0 >= start && lines[$0].hasPrefix("## ") }
        return (lines, heads.enumerated().map { i, at in
            (String(lines[at].dropFirst(3)).trimmingCharacters(in: .whitespaces), at, i + 1 < heads.count ? heads[i + 1] : lines.count)
        })
    }

    /// A tone's words as they go on the page: a heading typed inside it would start a tone of its own, so it goes one level down.
    static func clean(_ words: String) -> String {
        words.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
            .map { $0.hasPrefix("## ") ? "#" + $0 : $0.hasPrefix("# ") ? "##" + $0 : $0 }
            .joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func put(_ lines: [String], _ from: Int, _ to: Int, _ name: String, _ words: String) -> String {
        let block = ["## \(name)"] + clean(words).components(separatedBy: "\n") + [""]
        return (Array(lines[..<from]) + block + Array(lines[to...])).joined(separator: "\n")
    }

    /// The page with one tone's words changed (nil: it has no such tone).
    public static func setTone(_ page: String, _ name: String, to words: String) -> String? {
        let s = sections(page)
        guard let x = s.found.first(where: { $0.name == name }) else { return nil }
        return put(s.lines, x.from, x.to, x.name, words)
    }

    /// Why a new tone can't have this name (nil: it can).
    public static func nameProblem(_ name: String, in page: Page) -> String? {
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if n.isEmpty { return "Give the tone a name." }
        if notTones.contains(n.lowercased()) { return "The page already uses “\(n)” for something else." }
        if page.tones.contains(where: { $0.name.lowercased() == n.lowercased() }) { return "You already have a tone called \(n)." }
        return nil
    }

    /// The page with a new tone after his others, before Never and Learned from.
    public static func addTone(_ page: String, _ name: String, _ words: String) -> String {
        let s = sections(page)
        let n = name.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        if let x = s.found.first(where: { notTones.contains($0.name.lowercased()) }) { return put(s.lines, x.from, x.from, n, words) }
        let head = page.trimmingCharacters(in: .whitespacesAndNewlines)
        return "\(head)\n\n## \(n)\n\(clean(words))\n"
    }

    /// The page without a tone (nil: it has no such tone).
    public static func removeTone(_ page: String, _ name: String) -> String? {
        let s = sections(page)
        guard let x = s.found.first(where: { $0.name == name }), !notTones.contains(name.lowercased()) else { return nil }
        return (Array(s.lines[..<x.from]) + Array(s.lines[x.to...])).joined(separator: "\n")
    }

    /// The page with this Never list.
    public static func setNever(_ page: String, _ list: [String]) -> String {
        let words = list.map { "- \"\($0.replacingOccurrences(of: "\n", with: " "))\"" }.joined(separator: "\n")
        let s = sections(page)
        if let x = s.found.first(where: { $0.name.lowercased() == "never" }) { return put(s.lines, x.from, x.to, x.name, words) }
        if let x = s.found.first(where: { $0.name.lowercased() == "learned from" }) { return put(s.lines, x.from, x.from, "Never", words) }
        return "\(page.trimmingCharacters(in: .whitespacesAndNewlines))\n\n## Never\n\(words)\n"
    }

    // MARK: learning it

    /// one piece to learn from: a file in the data folder (`path`) or an email he sent (`mailId`)
    public struct Piece: Equatable, Identifiable {
        public enum Kind: String { case email, note, essay, board }
        public var id: String
        public var title: String
        public var kind: Kind
        public var sub: String
        public var path: String?
        public var mailId: String?
        public init(id: String, title: String, kind: Kind, sub: String, path: String? = nil, mailId: String? = nil) {
            self.id = id; self.title = title; self.kind = kind; self.sub = sub; self.path = path; self.mailId = mailId
        }
    }

    /// voiceSources' answer
    public static func filePieces(_ v: JSONValue) -> [Piece] {
        (v["sources"]?.array ?? []).compactMap { f in
            guard let path = f["path"]?.string else { return nil }
            let kind = f["kind"]?.string.flatMap(Piece.Kind.init(rawValue:)) ?? .note
            let what = kind == .board ? "Board text" : kind == .essay ? "Essay" : "Note"
            return Piece(id: "f:\(path)", title: f["title"]?.string ?? path, kind: kind,
                         sub: "\(what) · \(Int(f["words"]?.number ?? 0)) words · \((f["start"]?.string ?? "").prefix(80))", path: path)
        }
    }

    /// Mail's Sent list (mailList {view: "sent"}), the newest thirty; `day` writes a time (ms) as the device does
    public static func mailPieces(_ v: JSONValue, day: (Double) -> String) -> [Piece] {
        (v["items"]?.array ?? []).prefix(30).compactMap { m in
            guard let id = m["id"]?.string else { return nil }
            let people = (m["people"]?.array ?? []).compactMap(\.string).filter { $0 != "me" }.prefix(2).joined(separator: ", ")
            let subject = m["subject"]?.string ?? ""
            return Piece(id: "m:\(id)", title: subject.isEmpty ? "(no subject)" : subject, kind: .email,
                         sub: "To \(people.isEmpty ? m["from"]?.string ?? "" : people) · \(day(m["at"]?.number ?? 0))", mailId: id)
        }
    }

    /// the pieces ticked at first: the newest dozen emails, essays and notes; board text only when there is little else
    public static func firstTicks(_ pieces: [Piece]) -> Set<String> {
        func newest(_ k: Piece.Kind, _ n: Int) -> [String] { pieces.filter { $0.kind == k }.prefix(n).map(\.id) }
        var on = Set(newest(.email, 12) + newest(.essay, 8) + newest(.note, 6))
        if on.count < 6 { on.formUnion(newest(.board, 6 - on.count)) }
        return on
    }

    /// his own words in the last two messages he sent in a conversation (mailThread), as voiceRead takes them
    public static func mailTexts(_ thread: JSONValue) -> [JSONValue] {
        (thread["messages"]?.array ?? []).filter { $0["mine"]?.bool == true && $0["draft"]?.bool != true }.suffix(2).map { m in
            .object([("title", .string("Email: \(m["subject"]?.string ?? "")")), ("kind", .string("email")), ("text", .string(ownWords(m)))])
        }
    }

    /// his own words in a sent message: no quoted mail under it, no signature
    static func ownWords(_ m: JSONValue) -> String {
        var raw = m["text"]?.string ?? ""
        if m["text"]?.string == nil {
            raw = m["html"]?.string ?? ""
            for (from, to) in [("<br\\s*/?>", "\n"), ("</p>", "\n\n"), ("<[^>]+>", ""), ("&nbsp;", " "), ("&amp;", "&")] {
                raw = raw.replacingOccurrences(of: from, with: to, options: [.regularExpression, .caseInsensitive])
            }
        }
        raw = raw.replacingOccurrences(of: "\r\n", with: "\n")
        if let cut = raw.range(of: "\n(?:-- \n|On [^\n]+wrote:|-{5,} Forwarded message)", options: .regularExpression) { raw = String(raw[..<cut.lowerBound]) }
        return raw.components(separatedBy: "\n").filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix(">") }
            .joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public static let learnSystem = "You study how one person writes, from pieces of their own writing, and describe their voice so that another writer could write exactly as they do. Answer in markdown only. First one or two plain sentences on their voice overall. Then one section per tone: \"## Formal\" (to teachers, colleges, offices), \"## Casual\" (friends, family, quick messages) and \"## School\" (essays, notes, answers), and another \"## <Name>\" only if the pieces clearly show one more. In each tone section: one line on who it is for, then 4 to 7 bullets of concrete habits (how they open and sign off, how long their sentences are, words and phrases they really use, punctuation and capitals, how direct or warm they are, what they leave out), then one or two short lines quoted word for word from the pieces, each as a \"> \" quote. When no piece shows a tone, give what the others suggest and say \"Few pieces yet\" on its first line. Then \"## Never\": 5 to 12 bullets, each a word or short phrase in quotes that writing in general often uses but they never do (stock openers, filler, words too formal for them). Describe only what the pieces show. Never add facts about the person, and never quote anything private beyond a few words."

    /// what Claude reads to learn (voiceRead's answer): each piece with what it is, then the habits Nexus measured on all of them
    public static func learnPrompt(_ read: JSONValue) -> String {
        let samples = read["samples"]?.array ?? []
        let parts = samples.enumerated().map { i, s -> String in
            let kind = s["kind"]?.string ?? "", title = s["title"]?.string ?? ""
            return "### Piece \(i + 1) (\(kind.isEmpty ? "writing" : kind)\(title.isEmpty ? "" : ": \(title)"))\n\(s["text"]?.string ?? "")"
        }
        let h = Habits(read["habits"])
        let measured = [h.sentence.map { "about \(JSONValue.format($0)) words a sentence" }, h.contractions.map { "\(JSONValue.format($0)) contractions per 100 words" },
                        h.dashes.map { "\(JSONValue.format($0)) long dashes per 100 words" }, h.exclaims.map { "\(JSONValue.format($0))% of sentences end with \"!\"" }]
            .compactMap { $0 }.joined(separator: ", ")
        return "(Nexus writing voice) \(samples.count) pieces of the user's own writing.\(measured.isEmpty ? "" : " Measured on all of them: \(measured).")\n\n\(parts.joined(separator: "\n\n").prefix(60000))"
    }

    // MARK: writing in it, and Make it sound human

    /// what makes writing read as machine-made to the person who gets it
    public static let notAI = "Write like a person, not like AI: no stock openers or sign-offs (\"I hope this email finds you well\", \"Thank you for reaching out\"), no \"it's not X, it's Y\" turns, no lists of three again and again, no hedging (\"it's worth noting\", \"arguably\"), no big empty words (\"truly\", \"transformative\", \"invaluable\", \"delve\"), no essay signposts (\"In conclusion\", \"Firstly\"), no bold labels on every point, long dashes only if the user uses them. Uneven sentence lengths, plain words, specifics instead of adjectives, and stop when the point is made."

    public static func writeSystem(_ tone: String) -> String {
        "You write for the user, in their own voice, in their \"\(tone)\" tone: follow that section's habits closely, sound like the quotes in it, and never use anything under Never. \(notAI) Answer with only the words to send or use: no title, no notes before or after, no placeholders like [Name]. Never invent facts, names, dates or numbers the user didn't give."
    }

    public static func writePrompt(_ page: Page, _ ask: String) -> String {
        "(Nexus writing voice: write) Their voice:\n\n\(page.forClaude)\n\n---\n\nWhat to write: \(ask.trimmingCharacters(in: .whitespacesAndNewlines))"
    }

    public static let fixSystem = "You rewrite a text so it sounds like the user wrote it and nothing in it reads as AI to the person who gets it. Keep every fact, name, date, number and ask; keep its length about the same or shorter; keep the tone asked for. Fix every marked part, and anything else that reads machine-made. \(notAI) Never add facts. Answer with only the whole text, nothing before or after."

    public static func fixPrompt(_ page: Page, tone: String, text: String, flags: [Flag]) -> String {
        let marked = flags.map { "- \"\($0.words.count > 160 ? $0.words.prefix(160) + "…" : $0.words[...])\" (\($0.why))" }.joined(separator: "\n")
        return "(Nexus writing voice: make it sound human) Tone: \(tone)\n\nTheir voice:\n\(page.forClaude)\n\n---\n\n\(marked.isEmpty ? "Nothing marked: still read it as the person who gets it would, and fix what sounds like AI." : "Marked:\n\(marked)")\n\nThe text:\n\(text)"
    }

    // MARK: Check it sounds like me (voiceCheck)

    public struct Flag: Equatable {
        public var words: String
        /// where it is, in the text's characters as the backend counts them (Unicode scalars)
        public var start: Int
        public var end: Int
        public var why: String
        public var kind: String
        /// its kind as a short word for its row
        public var kindWord: String {
            ["never": "Never list", "stock": "Stock phrase", "hedge": "Hedging", "praise": "Empty words", "structure": "Too neat",
             "pattern": "Not X, but Y", "three": "List of three", "dash": "Long dash", "long": "Long sentence"][kind] ?? ""
        }
        /// it reads as AI (the others only aren't like him)
        public var readsAsAI: Bool { kind != "never" && kind != "long" }
    }

    public struct Check: Equatable {
        public var flags: [Flag]
        public var fits: Bool
        public var aiTells: Int
        public init(_ v: JSONValue) {
            flags = (v["flags"]?.array ?? []).map {
                Flag(words: $0["words"]?.string ?? "", start: Int($0["start"]?.number ?? 0), end: Int($0["end"]?.number ?? 0),
                     why: $0["why"]?.string ?? "", kind: $0["kind"]?.string ?? "")
            }
            fits = v["fits"]?.bool ?? false
            aiTells = Int(v["aiTells"]?.number ?? 0)
        }
        /// "3 things read as AI · 1 isn't like you"
        public var line: String {
            let mine = flags.count - aiTells
            return [aiTells > 0 ? "\(aiTells) \(aiTells == 1 ? "thing reads" : "things read") as AI" : "",
                    mine > 0 ? "\(mine) \(mine == 1 ? "isn't" : "aren't") like you" : ""].filter { !$0.isEmpty }.joined(separator: " · ")
        }
    }

    /// a text cut at the flags, for showing them marked: plain runs and marked runs in order
    public static func marked(_ text: String, _ flags: [Flag]) -> [(text: String, marked: Bool)] {
        let all = Array(text.unicodeScalars)
        func cut(_ a: Int, _ b: Int) -> String { var u = String.UnicodeScalarView(); u.append(contentsOf: all[a..<b]); return String(u) }
        var out: [(text: String, marked: Bool)] = []
        var at = 0
        for f in flags.sorted(by: { $0.start < $1.start }) where f.start >= at && f.end > f.start && f.end <= all.count {
            if f.start > at { out.append((cut(at, f.start), false)) }
            out.append((cut(f.start, f.end), true))
            at = f.end
        }
        if at < all.count { out.append((cut(at, all.count), false)) }
        return out
    }
}
