import Foundation

/// What is said on a Study walk (StudyWalk.swift), both ways: his commands, where his answer ends, Nexus's own voice coming back through
/// the microphone, and the sentences Nexus says. Pure rules on words, no clock and no microphone (StudyWalkTests).
public enum StudyWalkWords {
    public enum Command: Equatable, Sendable { case next, again, dontKnow, pause, carryOn, end, explain }

    /// Words as compared: small letters, no punctuation ("that's" is "thats").
    static func plain(_ s: String) -> [String] { LiveLoop.plain(s).split(separator: " ").map(String.init) }

    private static let commands: [String: Command] = {
        var d: [String: Command] = [:]
        let all: [(Command, [String])] = [
            (.next, ["next", "skip", "skip it", "skip that", "skip this", "skip this one", "next one", "next question", "the next one", "move on", "pass"]),
            (.again, ["repeat", "repeat that", "repeat it", "repeat the question", "say that again", "say it again", "again", "one more time",
                      "what was the question", "come again", "pardon", "say again"]),
            (.dontKnow, ["i dont know", "dont know", "i do not know", "no idea", "i have no idea", "ive no idea", "not sure", "im not sure", "dunno", "i dunno",
                         "i give up", "give up", "tell me", "tell me the answer", "whats the answer", "i cant remember", "i dont remember", "i forgot"]),
            (.pause, ["pause", "pause it", "pause the walk", "hold on", "wait", "one second", "one moment", "hang on"]),
            (.carryOn, ["carry on", "continue", "resume", "go on", "keep going", "unpause", "start again", "im back", "im ready"]),
            (.end, ["stop", "end", "end the walk", "stop the walk", "end walk", "stop walking", "finish the walk", "end it", "stop it", "were done", "im done walking"]),
            (.explain, ["explain", "explain again", "explain that", "explain that again", "explain it again", "explain it", "why", "tell me more", "i dont understand",
                        "i dont get it"]),
        ]
        for (c, words) in all { for w in words { d[w] = c } }
        return d
    }()

    private static let around: Set<String> = ["um", "uh", "er", "ah", "oh", "hmm", "mm", "okay", "ok", "so", "well", "please", "nexus", "hey", "sorry", "just", "now"]
    private static let nods: Set<String> = around.union(["yes", "yeah", "yep", "right", "mhm", "no", "true", "cool", "nice", "i", "see", "and", "the", "a"])

    /// A command, only when it is all he said ("skip", "okay, next one please").
    public static func command(_ text: String) -> Command? {
        var w = plain(text)[...]
        while let f = w.first, around.contains(f) { w = w.dropFirst() }
        while let l = w.last, around.contains(l) { w = w.dropLast() }
        return commands[w.joined(separator: " ")]
    }

    /// While paused he may be talking to somebody: only words that can hardly mean anything else end the walk then.
    static func endsWhilePaused(_ text: String) -> Bool { command(text) == .end && plain(text).contains("walk") }

    /// Only "um", "yeah", "I see": nothing to answer with and no reason to stop talking.
    static func isNod(_ text: String) -> Bool { plain(text).allSatisfy(nods.contains) }

    /// Only "um": not an answer ("no" and "true" can be one).
    static func isFiller(_ text: String) -> Bool { plain(text).allSatisfy(around.contains) }

    /// He asks about what he just heard ("wait, why is that").
    static func isQuestion(_ text: String) -> Bool {
        let w = plain(text)
        return !Set(w).isDisjoint(with: ["why", "what", "how", "explain", "understand", "repeat", "again", "confused"])
    }

    /// "…that's it" and "…done" end an answer without the long pause: the answer without those words, and how long nothing may change before they count.
    static func ending(_ text: String) -> (answer: String, wait: Double)? {
        let raw = text.split(whereSeparator: \.isWhitespace).map(String.init)
        let w = raw.map { LiveLoop.plain($0) }
        let sure = [["thats", "my", "answer"], ["thats", "it"], ["thats", "all"], ["that", "is", "it"], ["that", "is", "all"], ["im", "done"], ["i", "am", "done"]]
        func cut(_ n: Int) -> String {
            raw.dropLast(n).joined(separator: " ").trimmingCharacters(in: CharacterSet(charactersIn: " ,.;:"))
        }
        for tail in sure where w.count >= tail.count && Array(w.suffix(tail.count)) == tail { return (cut(tail.count), 0.6) }
        // ("the work done" is an answer's own word: on its own it takes a longer wait)
        if w.last == "done" {
            let alone = w.count == 1 || raw[w.count - 2].hasSuffix(".") || raw[w.count - 2].hasSuffix(",")
            return alone ? (cut(1), 0.8) : nil
        }
        return nil
    }

    // MARK: Nexus hearing itself

    /// How many of the first words heard are Nexus's own, said aloud just now and picked up by the microphone: the rest are his. The two
    /// run side by side, so a word is Nexus's when it comes about where it would in what is being said; words the recogniser got wrong in
    /// between go with them, and so does a piece that only sounds like what comes next ("equal librium").
    static func own(_ heard: [String], saying: String) -> Int {
        let said = plain(saying), h = heard.map { LiveLoop.plain($0) }
        if said.isEmpty || h.isEmpty { return 0 }
        var at = 0, mine = 0, missed = 0, found = false
        for (i, w) in h.enumerated() {
            if w.isEmpty { if mine == i { mine = i + 1 }; continue }
            let near = min(said.count, at + missed + 3)
            let hit: Int?
            if !found { hit = w.count >= 4 ? said.firstIndex { same($0, w) } : said[0] == w ? 0 : nil }
            else if w.count >= 4 { hit = at < near ? (at..<near).first { same(said[$0], w) } : nil }
            else { hit = [at, at + missed].first { $0 < said.count && said[$0] == w } }
            if let hit { at = hit + 1; mine = i + 1; missed = 0; found = true } else { missed += 1 }
        }
        let tail = h[mine...].joined()
        if !tail.isEmpty, at < said.count {
            var next = ""
            for w in said[at...] { if next.count >= tail.count { break }; next += w }
            if distance(Array(tail), Array(next.prefix(tail.count + 1))) * 5 <= tail.count * 2 { return h.count }
        }
        return mine
    }

    private static func same(_ a: String, _ b: String) -> Bool {
        if a == b { return true }
        return a.count >= 4 && b.count >= 4 && a.prefix(4) == b.prefix(4)
    }

    private static func distance(_ a: [Character], _ b: [Character]) -> Int {
        var row = Array(0...b.count)
        for i in 0..<a.count {
            var was = row[0]
            row[0] = i + 1
            for j in 0..<b.count {
                let up = row[j + 1]
                let change = was + (a[i] == b[j] ? 0 : 1)
                row[j + 1] = min(change, up + 1, row[j] + 1)
                was = up
            }
        }
        return row[b.count]
    }

    /// How much there is to ask: "342 questions, about 6 hours".
    public static func amount(_ count: Int, minutes: Int) -> String {
        let n = count == 1 ? "1 question" : "\(count) questions"
        if minutes < 1 { return n }
        if minutes < 55 { return n + ", about \(minutes == 1 ? "1 minute" : "\(minutes) minutes")" }
        let hours = max(1, Int((Double(minutes) / 60).rounded()))
        return n + ", about \(hours == 1 ? "an hour" : "\(hours) hours")"
    }

    // MARK: his words with what earned a point

    /// A run of his words, and whether it earned a point.
    public struct Piece: Equatable, Sendable {
        public var text: String
        public var hit: Bool
        public init(_ text: String, hit: Bool) { self.text = text; self.hit = hit }
    }

    private static let small: Set<String> = ["that", "this", "with", "from", "when", "then", "than", "they", "them", "there", "their", "have", "will", "would", "which",
                                             "because", "into", "more", "less", "some", "what", "where", "were", "been", "also", "only", "each", "other", "your", "about"]

    private static func stem(_ w: String) -> String {
        for end in ["ations", "ation", "ings", "ing", "ies", "ed", "es", "s", "ly", "y"] where w.count - end.count >= 4 && w.hasSuffix(end) { return String(w.dropLast(end.count)) }
        return w
    }

    /// What he said cut into runs; joined they are his words again. A run is marked when its words are in a point he got.
    public static func pieces(_ said: String, got points: [String]) -> [Piece] {
        let words = said.split(whereSeparator: \.isWhitespace).map(String.init)
        if words.isEmpty { return [] }
        let keys = Set(points.flatMap(plain).filter { ($0.count >= 4 || Int($0) != nil) && !small.contains($0) }.map(stem))
        var hit = words.map { keys.contains(stem(LiveLoop.plain($0))) }
        // (a word or two between two that count belong to the same run)
        var last: Int?
        for i in hit.indices where hit[i] {
            if let l = last, i - l <= 3 { for j in l..<i { hit[j] = true } }
            last = i
        }
        var out: [Piece] = []
        for (i, w) in words.enumerated() {
            let t = i == 0 ? w : " " + w
            if let l = out.last, l.hit == hit[i] { out[out.count - 1].text += t } else { out.append(Piece(t, hit: hit[i])) }
        }
        return out
    }

    // MARK: what Nexus says

    /// "Chemistry HL" read aloud: the level says nothing.
    static func spokenName(_ name: String) -> String {
        for end in [" HL", " SL"] where name.hasSuffix(end) { return String(name.dropLast(end.count)) }
        return name
    }

    static func ask(_ item: StudyWalk.Item, first: Bool, sameClass: Bool, comeback: Bool) -> [String] {
        var lead: [String] = []
        if first { lead.append("Here we go.") }
        if comeback { lead.append("Here's one you missed earlier.") } else if !sameClass { lead.append("\(spokenName(item.name)).") }
        var out = lead.isEmpty ? [] : [lead.joined(separator: " ")]
        out.append(item.say)
        if item.marks > 1 { out.append("For \(item.marks) marks.") }
        return out
    }

    private static let praise = ["Yes, all of it.", "That's right.", "Exactly.", "Yes, full marks.", "Right, well said."]

    static func right(_ n: Int) -> String { praise[abs(n) % praise.count] }

    static func telling(_ r: StudyWalk.Result, _ item: StudyWalk.Item, n: Int) -> [String] {
        if r.right { return [right(n)] }
        var say = r.say
        if say.isEmpty { say = r.got == 0 ? "Not that one yet." : "You had \(r.got) of \(r.of)." }
        var add = r.add
        if add.isEmpty { add = item.modelSay }
        return [say, add].filter { !$0.isEmpty }
    }

    static func answer(_ item: StudyWalk.Item, lead: String) -> [String] { [lead, item.modelSay, item.whySay].filter { !$0.isEmpty } }

    static let gaveUp = "That's fine, here it is."
    static let whole = "Here's the whole answer."
    static let unchecked = "I couldn't check that one. Here's the answer."
    static let nudge = "Take your time, or say skip."
    static let moment = "One moment."
    static let paused = "Paused."
    static let silence = "I'll pause here. Say carry on when you're ready."
    static let lost = "I'll pause here for a bit. Say carry on when you want to go on."
    static let offline = "Offline, so that was a quick check."
    static let slow = "The connection is slow, so that was a quick check."

    static func goodbye(_ s: StudyWalk.Summary, ranOut: Bool) -> [String] {
        if s.asked == 0 { return [ranOut ? "That's every question I have for now." : "Okay, that's the walk."] }
        var out = [ranOut ? "That's every question I have for now." : "That's the walk.", "\(s.asked) asked, \(s.right) right."]
        var topics: [String] = []
        for m in s.again where !topics.contains(m.topic) { topics.append(m.topic) }
        if topics.isEmpty { out.append("Nothing to go back over.") }
        else { out.append("Worth another look: \(topics.prefix(2).joined(separator: ", and ")).") }
        return out
    }
}
