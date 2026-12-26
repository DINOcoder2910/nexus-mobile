import Foundation

/// Nexus Live outside the Browser on the iPad and iPhone (Dec 23 2026, Roadmap i653ligi): he talks while he works. "Open planner" and
/// "go back" happen as their words finish, with no Claude; everything else goes to the Claude conversation at each pause, or, with
/// "Wait until I say go", when he says so. What words mean is the shared backend's (`webVoiceCut` with place "nexus" for the instant ones,
/// `talkRead` for go, "scratch that", "stop listening", accept and reject). What Nexus does with it is `LiveHands` (the app's
/// Sources/Claude/LiveSession.swift), so this is tested without the app (LiveLoopTests). Nothing here sends anything to anyone but Claude.
@MainActor
public protocol LiveHands: AnyObject {
    /// opens the place he named; false: Nexus has none by that name (Claude hears it instead)
    func open(_ name: String) -> Bool
    func back()
    /// hands words to Claude; false while it still answers
    func send(_ text: String) -> Bool
    /// a change waits for his yes
    var isWaiting: Bool { get }
    /// an answer is being read aloud
    var isReading: Bool { get }
    func answer(allow: Bool, all: Bool)
    func hush()
    /// stops Claude's turn; false when there was none
    func halt() -> Bool
    /// takes back the last thing Claude did; false when there is none
    func undo() -> Bool
    /// the microphone off
    func end()
}

@MainActor
public final class LiveLoop {
    public typealias Rules = VoiceLoop.Rules

    /// what he said that Claude hasn't had yet
    public private(set) var held: [String] = []
    /// gather what he says until a send word
    public var waitForGo = false
    /// the words that send (Settings, as Talk to Claude)
    public var sendWords = "go, send, send it, reply, over"
    /// a few words on what just happened, for the pill
    public var note: @MainActor (String) -> Void = { _ in }

    private let rules: Rules
    private weak var hands: LiveHands?
    private var used = ""
    /// this stretch's phrases that weren't done at once
    private var rest: [String] = []
    private var acted = false
    /// he said go while Claude was still answering
    private var due = false

    public init(rules: @escaping Rules, hands: LiveHands) { self.rules = rules; self.hands = hands }

    /// This stretch of speech so far (HearingWords.Take).
    public func hear(_ t: HearingWords.Take) {
        let v = rules("webVoiceCut", [("text", .string(t.text)), ("used", .string(used)), ("still", .bool(t.still)), ("end", .bool(t.end)), ("place", .string("nexus"))])
        used = t.end ? "" : v?["used"]?.string ?? used
        for p in v?["phrases"]?.array ?? [] {
            let text = p["text"]?.string ?? ""
            if at(once: p["act"], text) { acted = true } else if !text.isEmpty { rest.append(text) }
        }
        guard t.end else { return }
        // (his own words with their commas when none of it was done at once)
        let left = acted || v == nil ? rest.joined(separator: ", ") : t.text
        rest = []
        acted = false
        said(left.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    private func at(once act: JSONValue?, _ text: String) -> Bool {
        guard let hands else { return false }
        switch act?["do"]?.string {
        case "place":
            guard let name = act?["name"]?.string, hands.open(name) else { return false }
            note(act?["words"]?.string ?? text)
            return true
        case "back":
            hands.back()
            note("Back")
            return true
        default: return false
        }
    }

    private static let undoWords: Set<String> = ["undo", "undo that", "undo it", "take that back", "put it back"]
    private static let haltWords: Set<String> = ["stop", "stop it", "stop that", "cancel", "cancel that", "never mind", "nevermind"]
    /// said while thinking: nothing to send on their own
    private static let fillers: Set<String> = ["um", "uh", "hmm", "mm", "er", "ah", "oh", "so", "and", "okay", "ok"]

    nonisolated static func plain(_ s: String) -> String {
        s.lowercased().split(whereSeparator: \.isWhitespace).map { $0.filter { $0.isLetter || $0.isNumber } }.filter { !$0.isEmpty }.joined(separator: " ")
    }

    private func said(_ text: String) {
        guard let hands else { return }
        let all = Self.plain(text)
        if all.isEmpty { return }
        if hands.isReading, Self.haltWords.contains(all) { hands.hush(); return }
        let r = rules("talkRead", [("text", .string(text)), ("words", .string(sendWords)), ("waiting", .bool(hands.isWaiting)), ("reading", .bool(hands.isReading))])
        switch r?["kind"]?.string ?? "words" {
        case "answer": hands.answer(allow: r?["allow"]?.bool ?? false, all: r?["all"]?.bool ?? false)
        case "hush": hands.hush()
        case "scratch":
            if held.popLast() != nil { note("Took out the last part") }
            // ("undo that" with nothing waiting to be sent means what Claude did)
            else if Self.undoWords.contains(all) { note(hands.undo() ? "Undoing it" : "Nothing to undo") }
            else { note("Nothing to take out") }
        case "clear": held = []; due = false; note("Cleared: start again")
        case "stop": hands.end()
        case "send":
            let more = r?["rest"]?.string ?? ""
            if !more.isEmpty { held.append(more) }
            if held.isEmpty { return }
            go()
        default:
            if Self.undoWords.contains(all) { note(hands.undo() ? "Undoing it" : "Nothing to undo"); return }
            if Self.haltWords.contains(all) {
                let had = !held.isEmpty
                held = []; due = false
                note(hands.halt() || had ? "Stopped" : "Nothing to stop")
                return
            }
            if Self.fillers.contains(all) { return }
            held.append(r?["text"]?.string ?? text)
            if !waitForGo { go() }
        }
    }

    /// Everything said so far to Claude (a pause, go, or Send), at once or as soon as it has finished answering.
    public func go() {
        let text = held.joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty { due = false; return }
        if hands?.send(text) == true { held = []; due = false } else { due = true; note("Next, once Claude is done") }
    }

    /// Claude finished answering: what he said meanwhile goes now.
    public func free() { if due { go() } }

    /// What he said and Claude never had, as Live stops.
    public func leftOver() -> String {
        let s = (held + rest).joined(separator: " ")
        held = []; rest = []; used = ""; acted = false; due = false
        return s
    }
}

/// The place a spoken name means, among Go anywhere's titles ("Chemistry HL", "Chemistry HL › Tasks"). Only a sure one: the title itself,
/// or the one title whose words he said ("chemistry" for Chemistry HL, "chemistry tasks" for its Tasks). Several that fit equally ("question
/// bank", with a bank in each subject) are nobody's: Claude is asked instead.
public enum LivePlace {
    static let other = ["roadmap": "ideas", "notebooks": "search boards", "boards": "search boards", "email": "mail", "emails": "mail", "timer": "time",
                        "week": "planner", "schedule": "calendar", "web": "browser", "internet": "browser"]

    public static func pick(_ name: String, among titles: [String]) -> Int? {
        var said = LiveLoop.plain(name)
        for tail in [" page", " screen", " tab", " view"] where said.hasSuffix(tail) { said = String(said.dropLast(tail.count)) }
        if said.isEmpty { return nil }
        let labels = titles.map { LiveLoop.plain($0) }
        if let i = labels.firstIndex(of: said) { return i }
        if let o = other[said], let i = labels.firstIndex(of: o) { return i }
        let words = said.split(separator: " ")
        guard said.count >= 3 else { return nil }
        let fits = labels.indices.filter { i in
            var left = labels[i].split(separator: " ")[...]
            // each word he said starts a word of the title, in the title's order
            for w in words {
                guard let at = left.firstIndex(where: { $0.hasPrefix(w) }) else { return false }
                left = left[(at + 1)...]
            }
            return true
        }
        guard let best = fits.min(by: { labels[$0].count < labels[$1].count }) else { return nil }
        // the others must be parts of it (a subject's own Tasks, Files…)
        return fits.allSatisfy { $0 == best || labels[$0].hasPrefix(labels[best] + " ") } ? best : nil
    }
}
