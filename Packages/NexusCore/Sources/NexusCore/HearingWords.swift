import Foundation

/// What a recogniser that rewrites its last words has said for good (Dec 23 2026, Roadmap i653ligi): the pure half of listening while
/// he is still speaking. Apple's recogniser hands over the whole text again with every word and changes the last ones as it hears
/// more, so a word counts once two texts running agree on it, or once nothing has changed for `stillAfter`; a pause of `endAfter` ends
/// the stretch, and the next one starts after its words. No clock and no microphone here: the app's Hearing (Sources/Tutor/Hearing.swift)
/// feeds it and says when nothing has changed. What the words mean is the shared rule's (webVoiceCut), which takes `Take` as it is.
public struct HearingWords: Equatable, Sendable {
    /// nothing new for this long: the last words stand
    public static let stillAfter = 0.3
    /// a pause this long ends the stretch (Talk to Claude's, TalkSession)
    public static let endAfter = 0.9

    /// What the shared rule gets: this stretch's words that stand, and whether he has paused.
    public struct Take: Equatable, Sendable {
        public var text: String
        public var still: Bool
        public var end: Bool
        public init(_ text: String, still: Bool = false, end: Bool = false) { self.text = text; self.still = still; self.end = end }
    }

    private var words: [String] = []
    /// how many words of the recogniser's text belong to stretches that ended
    private var base = 0
    private var last: [String] = []
    private var sure = 0

    public init() {}

    /// This stretch's words that stand.
    public var settled: String { last.prefix(sure).joined(separator: " ") }
    /// The words the recogniser may still change.
    public var loose: String { last.dropFirst(sure).joined(separator: " ") }
    /// Nothing said since the last stretch ended.
    public var isEmpty: Bool { last.isEmpty }

    /// The recogniser's text so far (all of it, as Listener's onPartial gives it); nil when this stretch has no words yet.
    public mutating func heard(_ all: String) -> Take? {
        words = all.split(whereSeparator: \.isWhitespace).map(String.init)
        // (it put two old words together: what is new still starts at the end of what it has)
        if base > words.count { base = words.count }
        let now = Array(words.dropFirst(base))
        var same = 0
        while same < now.count && same < last.count && Self.plain(now[same]) == Self.plain(last[same]) { same += 1 }
        last = now
        sure = same
        return now.isEmpty ? nil : Take(settled)
    }

    /// Nothing has changed for `stillAfter`: every word stands.
    public mutating func still() -> Take? {
        if last.isEmpty { return nil }
        sure = last.count
        return Take(settled, still: true)
    }

    /// Nothing has changed for `endAfter`: the stretch is over, and the next text starts after it.
    public mutating func end() -> Take? {
        if last.isEmpty { return nil }
        let t = Take(last.joined(separator: " "), still: true, end: true)
        base = words.count
        last = []
        sure = 0
        return t
    }

    /// The recogniser starts over with an empty text.
    public mutating func fresh() { self = HearingWords() }

    /// a word as compared: its capital and the comma after it come and go
    private static func plain(_ w: String) -> String {
        let p = String(w.lowercased().filter { $0.isLetter || $0.isNumber })
        return p.isEmpty ? w : p
    }
}
