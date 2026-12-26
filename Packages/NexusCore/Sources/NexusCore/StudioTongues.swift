import Foundation

// A film heard in other languages (nexus docs/studio.md "Languages of a film"): what the laptop sends of them, and what he asks for
// here. The laptop does the work; until its `took` names a line, that line waits.

/// The languages the laptop's voice speaks, and its ten voices (nexus desktop/src/studio/video/tongues.ts).
public enum StudioTongues {
    /// the film as it was said first
    public static let first = "first"

    public static let all: [(code: String, name: String)] = [
        ("ar", "Arabic"), ("bg", "Bulgarian"), ("hr", "Croatian"), ("cs", "Czech"), ("da", "Danish"), ("nl", "Dutch"), ("en", "English"),
        ("et", "Estonian"), ("fi", "Finnish"), ("fr", "French"), ("de", "German"), ("el", "Greek"), ("hi", "Hindi"), ("hu", "Hungarian"),
        ("id", "Indonesian"), ("it", "Italian"), ("ja", "Japanese"), ("ko", "Korean"), ("lv", "Latvian"), ("lt", "Lithuanian"),
        ("pl", "Polish"), ("pt", "Portuguese"), ("ro", "Romanian"), ("ru", "Russian"), ("sk", "Slovak"), ("sl", "Slovenian"),
        ("es", "Spanish"), ("sv", "Swedish"), ("tr", "Turkish"), ("uk", "Ukrainian"), ("vi", "Vietnamese"),
    ]

    public static let speakers: [(code: String, name: String)] = [
        ("M1", "Man 1"), ("M2", "Man 2"), ("M3", "Man 3"), ("M4", "Man 4"), ("M5", "Man 5"),
        ("F1", "Woman 1"), ("F2", "Woman 2"), ("F3", "Woman 3"), ("F4", "Woman 4"), ("F5", "Woman 5"),
    ]

    public static func name(_ lang: String) -> String {
        lang == first ? "Original" : all.first { $0.code == lang }?.name ?? lang
    }

    public static func voice(_ code: String) -> String { speakers.first { $0.code == code }?.name ?? code }
}

/// One language of a film.
public struct StudioTongue: Equatable, Sendable, Identifiable {
    public struct Line: Equatable, Sendable, Identifiable {
        public var id: String
        public var start: Int
        public var dur: Int
        public var text: String
        public var voice: String
        /// who says it; lines with the same (or none) are one person
        public var who: String?
        public init(id: String, start: Int, dur: Int, text: String, voice: String, who: String? = nil) {
            self.id = id; self.start = start; self.dur = dur; self.text = text; self.voice = voice; self.who = who
        }
    }

    public var lang: String
    /// whether it has a file of what is cut with the picture, and of what runs on under a cut
    public var cut: Bool
    public var under: Bool
    public var lines: [Line]
    public var id: String { lang }

    public init(lang: String, cut: Bool = false, under: Bool = false, lines: [Line] = []) {
        self.lang = lang; self.cut = cut; self.under = under; self.lines = lines
    }

    static func list(_ v: JSONValue?) -> [StudioTongue] {
        var out: [StudioTongue] = []
        for t in v?.array ?? [] {
            // (the language is a part of its files' names)
            guard let lang = t["lang"]?.string, Studio.isPlain(lang), !out.contains(where: { $0.lang == lang }) else { continue }
            var lines: [Line] = []
            for l in t["lines"]?.array ?? [] {
                guard let id = l["id"]?.string, let text = l["text"]?.string else { continue }
                lines.append(Line(id: id, start: StudioFilm.whole(l["start"]), dur: StudioFilm.whole(l["dur"]), text: text,
                                  voice: l["voice"]?.string ?? "", who: l["who"]?.string))
            }
            lines.sort { $0.start < $1.start }
            out.append(StudioTongue(lang: lang, cut: t["cut"]?.number != nil, under: t["under"]?.number != nil, lines: lines))
        }
        return out
    }
}

extension StudioFilm {
    public func cutPath(_ lang: String) -> String { "\(Studio.folder)/\(id)/film-\(rev)-\(lang).m4a" }
    public func underPath(_ lang: String) -> String { "\(Studio.folder)/\(id)/under-\(rev)-\(lang).m4a" }

    public func tongue(_ lang: String) -> StudioTongue? { tongues.first { $0.lang == lang } }

    /// The languages it can be heard in, as it was said first at the front. Empty when there is only that.
    public var languages: [String] {
        let others: [String] = tongues.map { $0.lang }.filter { $0 != StudioTongues.first }
        return others.isEmpty ? [] : [StudioTongues.first] + others
    }

    /// Everything the person of this line says in that language.
    public func sameVoice(_ line: String, _ lang: String) -> [StudioTongue.Line] {
        guard let all = tongue(lang)?.lines, let one = all.first(where: { $0.id == line }) else { return [] }
        return all.filter { ($0.who ?? "") == (one.who ?? "") }
    }
}

/// Something he asked for about a film's languages.
public struct StudioTongueAsk: Equatable, Sendable, Identifiable {
    public enum What: Equatable, Sendable {
        case dub(lang: String)
        case speaks(lang: String, faint: Bool?)
        case text(lang: String, line: String, String)
        case voice(lang: String, line: String, String)
    }

    public enum State: Equatable, Sendable {
        /// the laptop hasn't taken it yet
        case waiting
        /// the laptop did it, and the film that shows it isn't here yet
        case done
        /// the laptop couldn't
        case refused
        /// it is in the film that is here
        case past
    }

    public var id: String
    public var at: String
    public var what: What
    /// when the laptop took it, what it said, and whether that was a no
    public var took: String?
    public var said: String?
    public var wrong = false

    public func state(_ film: StudioFilm) -> State {
        guard let took else { return .waiting }
        // (both times are the laptop's own)
        if film.at > took { return .past }
        if wrong { return .refused }
        // a film that doesn't say when it was made can't be told from an older one: it is taken as it is
        return film.at.isEmpty ? .past : .done
    }

    /// Whether it shows here in place of what the film has.
    func stands(_ film: StudioFilm) -> Bool {
        let s: State = state(film)
        return s == .waiting || s == .done
    }

    /// What it is about: of two about the same, the newer counts.
    func about(_ film: StudioFilm) -> [String] {
        switch what {
        case .dub(let lang): return ["dub", lang]
        case .speaks: return ["speaks"]
        case .text(let lang, let line, _): return ["text", lang, line]
        case .voice(let lang, let line, _):
            // a person is known by the first thing they say
            return ["voice", lang, film.sameVoice(line, lang).first?.id ?? line]
        }
    }

    static func read(_ id: String, _ at: String, _ v: JSONValue) -> StudioTongueAsk? {
        guard let lang = v["lang"]?.string, Studio.isPlain(lang) else { return nil }
        switch v["t"]?.string ?? "" {
        case "dub": return StudioTongueAsk(id: id, at: at, what: .dub(lang: lang))
        case "speaks": return StudioTongueAsk(id: id, at: at, what: .speaks(lang: lang, faint: v["faint"]?.bool))
        case "line":
            guard let line = v["clip"]?.string else { return nil }
            if let text = v["text"]?.string { return StudioTongueAsk(id: id, at: at, what: .text(lang: lang, line: line, text)) }
            if let voice = v["voice"]?.string { return StudioTongueAsk(id: id, at: at, what: .voice(lang: lang, line: line, voice)) }
            return nil
        default: return nil
        }
    }
}

extension StudioNotes {
    /// The asks in every device's lines (`lines` in order), without those taken back before the laptop took them; and whether he was told
    /// about the voice that has to be fetched.
    static func asks(_ lines: [(at: String, id: String, v: JSONValue)], gone: Set<String>) -> (asks: [StudioTongueAsk], told: Bool) {
        var out: [StudioTongueAsk] = []
        var seen: Set<String> = []
        var told = false
        for l in lines {
            guard let a = StudioTongueAsk.read(l.id, l.at, l.v), seen.insert(l.id).inserted else { continue }
            if case .dub = a.what, l.v["voice"]?.bool == true { told = true }
            out.append(a)
        }
        guard !out.isEmpty else { return ([], told) }
        for l in lines where l.v["t"]?.string == "took" {
            for of in l.v["of"]?.array ?? [] {
                guard let id = of.string, let i = out.firstIndex(where: { $0.id == id }), out[i].took == nil else { continue }
                out[i].took = l.at
                out[i].said = l.v["said"]?.string
                out[i].wrong = l.v["wrong"]?.bool == true
            }
        }
        return (out.filter { $0.took != nil || !gone.contains($0.id) }, told)
    }

    /// What he last asked about each thing, oldest first: an older ask about the same is overruled.
    public func current(_ film: StudioFilm) -> [StudioTongueAsk] {
        var seen: Set<[String]> = []
        var out: [StudioTongueAsk] = []
        for a in asks.reversed() where seen.insert(a.about(film)).inserted { out.append(a) }
        return out.reversed()
    }

    /// Everything still waiting about the same thing: taking one back takes these back, or the one before it would come up again.
    public func waiting(like ask: StudioTongueAsk, _ film: StudioFilm) -> [StudioTongueAsk] {
        let about: [String] = ask.about(film)
        return asks.filter { $0.took == nil && $0.about(film) == about }
    }

    /// The language the film is to be heard in: what he last picked, until a film made after the laptop took that is here; else the film's.
    public func heard(_ film: StudioFilm) -> String {
        for a in current(film) {
            if case .speaks(let lang, _) = a.what, a.stands(film), lang == film.speaks || film.languages.contains(lang) { return lang }
        }
        return film.speaks
    }

    /// Whether the first voices are to be left faint under the dubbing.
    public func faint(_ film: StudioFilm) -> Bool {
        for a in asks.reversed() {
            guard case .speaks(_, let faint) = a.what else { continue }
            if a.state(film) == .past { break }
            if let faint, a.stands(film) { return faint }
        }
        return film.faint
    }

    /// The lines of a language as they are to be: his words and voices in place.
    public func lines(_ lang: String, _ film: StudioFilm) -> [StudioTongue.Line] {
        var out: [StudioTongue.Line] = film.tongue(lang)?.lines ?? []
        for a in current(film) where a.stands(film) {
            switch a.what {
            case .text(lang, let line, let text):
                if let i = out.firstIndex(where: { $0.id == line }) { out[i].text = text }
            case .voice(lang, let line, let voice):
                let theirs: Set<String> = Set(film.sameVoice(line, lang).map { $0.id })
                for i in out.indices where theirs.contains(out[i].id) { out[i].voice = voice }
            default: continue
            }
        }
        return out
    }

    /// What he asked about one line (its words, or the voice picked at it) that isn't in the film yet, or was refused.
    public func asked(_ line: String, _ lang: String, _ film: StudioFilm) -> [StudioTongueAsk] {
        current(film).filter { a in
            switch a.what {
            case .text(lang, line, _), .voice(lang, line, _): return a.state(film) != .past
            default: return false
            }
        }
    }

    /// The languages asked for that aren't in the film yet, or were refused.
    public func dubs(_ film: StudioFilm) -> [(ask: StudioTongueAsk, lang: String)] {
        var out: [(ask: StudioTongueAsk, lang: String)] = []
        for a in current(film) {
            if case .dub(let lang) = a.what, a.state(film) != .past { out.append((a, lang)) }
        }
        return out
    }

    /// What he picked to hear, while it isn't what the film itself is, or was refused.
    public func pick(_ film: StudioFilm) -> StudioTongueAsk? {
        for a in current(film) {
            guard case .speaks = a.what else { continue }
            switch a.state(film) {
            case .past: return nil
            case .refused: return a
            case .waiting, .done:
                let h: String = heard(film)
                return h != film.speaks || (h != StudioTongues.first && faint(film) != film.faint) ? a : nil
            }
        }
        return nil
    }
}

extension StudioLine {
    /// `voice`: he was told of the voice that has to be fetched, and said yes.
    public static func dub(_ lang: String, voice: Bool, device: String, now: Date = Date(), id: String = newId()) -> String {
        var o: [(String, JSONValue)] = [("lang", .string(lang))]
        if voice { o.append(("voice", .bool(true))) }
        return line("dub", o, device, now, id)
    }

    public static func speaks(_ lang: String, faint: Bool? = nil, device: String, now: Date = Date(), id: String = newId()) -> String {
        var o: [(String, JSONValue)] = [("lang", .string(lang))]
        if let faint { o.append(("faint", .bool(faint))) }
        return line("speaks", o, device, now, id)
    }

    /// One line in other words.
    public static func words(_ text: String, line clip: String, lang: String, film: StudioFilm, device: String, now: Date = Date(), id: String = newId()) -> String {
        line("line", [("rev", .string(film.rev)), ("lang", .string(lang)), ("clip", .string(clip)), ("text", .string(text))], device, now, id)
    }

    /// Another voice for everything the person of that line says.
    public static func voice(_ voice: String, line clip: String, lang: String, film: StudioFilm, device: String, now: Date = Date(), id: String = newId()) -> String {
        line("line", [("rev", .string(film.rev)), ("lang", .string(lang)), ("clip", .string(clip)), ("voice", .string(voice))], device, now, id)
    }
}

/// Where a film's sound comes from in one language.
public struct StudioHeard: Equatable, Sendable {
    public var lang: String
    /// it is the film's own: what is cut with the picture is in the picture's file
    public var own: Bool
    public var cut: URL?
    public var under: URL?
}

extension StudioEntry {
    /// The language to be heard, once its files are here.
    public var wish: String { notes.heard(film) }

    /// The sound of a language: nil when it isn't one of the film's, or a file of it is still on its way.
    public func sound(_ lang: String) -> StudioHeard? {
        if lang == film.speaks { return StudioHeard(lang: lang, own: true, cut: picture, under: under) }
        guard let t = film.tongue(lang) else { return nil }
        let files: StudioFiles = tongueFiles[lang] ?? StudioFiles()
        if (t.cut && files.cut == nil) || (t.under && files.under == nil) { return nil }
        return StudioHeard(lang: lang, own: false, cut: t.cut ? files.cut : nil, under: t.under ? files.under : nil)
    }

    /// What plays: what he picked, else (its files still on their way) what was heard before, else the film's own.
    public func plays(before: String? = nil) -> StudioHeard {
        if let s = sound(wish) { return s }
        if let before, let s = sound(before) { return s }
        return StudioHeard(lang: film.speaks, own: true, cut: picture, under: under)
    }
}

/// The files of one language that are here.
public struct StudioFiles: Equatable, Sendable {
    public var cut: URL?
    public var under: URL?
    public init(cut: URL? = nil, under: URL? = nil) { self.cut = cut; self.under = under }
}

extension StudioShelf {
    /// Whether nothing has to be asked before a film is dubbed: the voice is on its laptop already, or he said yes to it before.
    public static func voiceAgreed(_ film: StudioFilm, _ root: URL) -> Bool {
        if film.voice { return true }
        return films(root).contains { $0.notes.told || ($0.film.voice && $0.film.device == film.device && !film.device.isEmpty) }
    }
}
