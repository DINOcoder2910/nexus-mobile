import Foundation

/// The sitting of a Spanish listening paper, without its screen: which phase it is in and when that ends, what is said next, the
/// answers so far (kept on the device as he types), and which voice says each speaker. Exam mode goes as the IB's paper does: three
/// minutes' reading, the text three times with two minutes between, then the next text; practice mode has no clock.
public struct ListenRun: Codable, Equatable, Sendable {
    public static let reading: Double = 180
    public static let pause: Double = 120
    public static let times = 3
    public static let speeds: [Double] = [0.8, 0.9, 1]

    public enum Step: Codable, Equatable, Sendable {
        case reading(text: Int)
        /// `time` counts from 1
        case play(text: Int, time: Int)
        case pause(text: Int, next: Int)
        /// the last text has been played: nothing more is said, the answers can be looked over and handed in
        case over

        public var text: Int? {
            switch self {
            case .reading(let t), .play(let t, _), .pause(let t, _): return t
            case .over: return nil
            }
        }
    }

    public var paper: String
    public var exam: Bool
    /// lines per text
    public var lines: [Int]
    public var step: Step
    /// when a reading time or a pause ends (seconds since 1970)
    public var ends: Double?
    /// the line being said, or to say next
    public var line = 0
    /// practice: the text open, the speed, the words shown
    public var open = 0
    public var speed: Double = 1
    public var words = false
    /// seconds spent on it so far
    public var spent: Double = 0
    public var answers: [Int: [String]] = [:]

    public init(paper: String, exam: Bool, lines: [Int], now: Double) {
        self.paper = paper
        self.exam = exam
        self.lines = lines
        step = .reading(text: 0)
        ends = exam ? now + Self.reading : nil
    }

    // MARK: the exam's phases

    /// What comes after a step.
    public static func after(_ s: Step, texts: Int) -> Step {
        switch s {
        case .reading(let t): return .play(text: t, time: 1)
        case .play(let t, let time):
            if time < times { return .pause(text: t, next: time + 1) }
            return t + 1 < texts ? .reading(text: t + 1) : .over
        case .pause(let t, let next): return .play(text: t, time: next)
        case .over: return .over
        }
    }

    /// Goes on to the next step.
    public mutating func advance(now: Double) {
        step = Self.after(step, texts: lines.count)
        line = 0
        switch step {
        case .reading: ends = now + Self.reading
        case .pause: ends = now + Self.pause
        case .play, .over: ends = nil
        }
        if let t = step.text { open = t }
    }

    /// Exam: a reading time or a pause that is over goes on by itself. True when it did. However late it is asked (the iPad was
    /// locked), it goes on one step only, so no text is ever skipped.
    @discardableResult
    public mutating func tick(now: Double) -> Bool {
        guard exam, let e = ends, now >= e else { return false }
        advance(now: now)
        return true
    }

    /// "Go on" skips a reading time or a pause, never a text being played.
    public var canGoOn: Bool {
        guard exam else { return false }
        switch step {
        case .reading, .pause: return true
        case .play, .over: return false
        }
    }

    /// Exam: the line to say now, or nil when nothing is being played.
    public var toSay: (text: Int, line: Int)? {
        guard exam, case .play(let t, _) = step, t < lines.count, line < lines[t] else { return nil }
        return (t, line)
    }

    /// A line was said to its end: the next one, or the next step after the last.
    public mutating func said(now: Double) {
        guard exam, case .play(let t, _) = step else { return }
        line += 1
        if t >= lines.count || line >= lines[t] { advance(now: now) }
    }

    /// "Reading time · Text A", "Playing 2 of 3 · Text B"
    public func label(_ letters: [String]) -> String {
        let name = { (t: Int) in "Text " + (t < letters.count ? letters[t] : "\(t + 1)") }
        switch step {
        case .reading(let t): return "Reading time · " + name(t)
        case .play(let t, let time): return "Playing \(time) of \(Self.times) · " + name(t)
        case .pause(let t, let next): return "Pause before play \(next) of \(Self.times) · " + name(t)
        case .over: return "All played"
        }
    }

    /// "2:05"
    public static func clock(_ seconds: Double) -> String {
        let s = Int(max(0, seconds).rounded(.up))
        let rest = s % 60
        return "\(s / 60):" + (rest < 10 ? "0\(rest)" : "\(rest)")
    }

    // MARK: answers

    public func text(_ n: Int) -> String { (answers[n] ?? []).joined(separator: " ") }

    public mutating func write(_ n: Int, _ words: String) {
        answers[n] = words.isEmpty ? nil : [words]
    }

    /// A letter tapped: with one allowed it takes the other's place, with more it is added until there are `most`; a second tap takes it off.
    public mutating func tick(_ n: Int, _ letter: String, most: Int) {
        var now = answers[n] ?? []
        if let i = now.firstIndex(of: letter) {
            now.remove(at: i)
        } else if most <= 1 {
            now = [letter]
        } else if now.count < most {
            now.append(letter)
        }
        answers[n] = now.isEmpty ? nil : now
    }

    /// Answered marks of a text, for "3 of 5 answered".
    public func answered(_ part: ListenPaper.Part) -> Int {
        part.questions.flatMap(\.items).reduce(0) { sum, i in
            let given = (answers[i.n] ?? []).filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
            return sum + min(i.marks, given.count)
        }
    }

    /// The answers as `spanishListenMark` takes them: words, one letter, or the letters ticked.
    public func sent(_ paper: ListenPaper) -> JSONValue {
        var out: [(String, JSONValue)] = []
        for q in paper.texts.flatMap(\.questions) {
            for i in q.items {
                let given = answers[i.n] ?? []
                if given.joined().trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { continue }
                if q.type == "true" {
                    out.append((String(i.n), .array(given.sorted().map { .string($0) })))
                } else {
                    out.append((String(i.n), .string(given.joined(separator: " "))))
                }
            }
        }
        return .object(out)
    }

    public var minutes: Int { Int((spent / 60).rounded(.up)) }

    // MARK: the voices

    /// A Spanish voice the device has.
    public struct Voice: Equatable, Sendable {
        public var id: String
        public var language: String
        /// "f", "m", or "" when the voice doesn't say
        public var gender: String
        /// 1 default, 2 enhanced, 3 premium
        public var quality: Int
        public init(id: String, language: String, gender: String, quality: Int) {
            self.id = id; self.language = language; self.gender = gender; self.quality = quality
        }
    }

    public struct Said: Equatable, Sendable {
        /// nil: the device has no Spanish voice at all
        public var voice: String?
        /// 1 is the voice as it is
        public var pitch: Double
    }

    static let latam = ["es-MX", "es-US", "es-AR", "es-CO", "es-CL"]

    /// A voice for each speaker: the accent first (es-ES for Spain, Mexico's and the others for Latin America), then a woman's or a
    /// man's voice where the voice says it, then one nobody has yet, then the best quality. A voice standing in for the other sex, or
    /// shared by two speakers, is pitched up or down so they can be told apart.
    public static func cast(_ speakers: [ListenPaper.Speaker], _ voices: [Voice]) -> [String: Said] {
        var out: [String: Said] = [:]
        var pitches: [String: [Double]] = [:]
        for s in speakers {
            let spain = s.accent != "latam"
            let rank = { (v: Voice) -> [Int] in
                let home = v.language == "es-ES"
                let away = home == spain ? 0 : 1
                let sex = v.gender == s.voice ? 0 : v.gender.isEmpty ? 1 : 2
                let taken = pitches[v.id] == nil ? 0 : 1
                let region = latam.firstIndex(of: v.language) ?? (home ? 0 : latam.count)
                return [away, sex, taken, -v.quality, region]
            }
            let best = voices.min { a, b in
                let x = rank(a), y = rank(b)
                return x == y ? a.id < b.id : x.lexicographicallyPrecedes(y)
            }
            guard let v = best else { out[s.name] = Said(voice: nil, pitch: 1); continue }
            let wrong = !v.gender.isEmpty && v.gender != s.voice
            let base: Double = wrong ? (s.voice == "m" ? 0.78 : 1.25) : 1
            let used = pitches[v.id] ?? []
            let tries: [Double] = [base, base * 0.88, base * 1.12, base * 0.8, base * 1.2]
            let pitch = tries.first { p in !used.contains { abs($0 - p) < 0.08 } } ?? base
            pitches[v.id, default: []].append(pitch)
            out[s.name] = Said(voice: v.id, pitch: pitch)
        }
        return out
    }
}

/// Speak live's "Keep listening": what the recogniser has heard so far is cut into a piece after `quiet` seconds with nothing new, and
/// it stops by itself after `giveUp` seconds of silence. The screen gives it each partial result and asks it a few times a second.
public struct KeepListening: Equatable, Sendable {
    public static let quiet: Double = 1.2
    public static let giveUp: Double = 180

    public enum Now: Equatable, Sendable { case wait, cut, stop }

    private var text = ""
    private var last: Double

    public init(now: Double) { last = now }

    /// The words so far. Only words that changed count as talking.
    public mutating func heard(_ words: String, now: Double) {
        guard words != text else { return }
        text = words
        last = now
    }

    /// What to do now. After `.cut` the next stretch starts empty.
    public mutating func ask(now: Double) -> Now {
        let silent = now - last
        if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            guard silent >= Self.quiet else { return .wait }
            text = ""
            return .cut
        }
        return silent >= Self.giveUp ? .stop : .wait
    }
}
