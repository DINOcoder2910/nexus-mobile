import Foundation

/// Voice that acts while he is still speaking, in the Browser (Dec 23 2026, Roadmap i653ligi): the iPad's and iPhone's loop, the
/// laptop's one (nexus desktop/backend webvoiceloop.rs) in Swift; change them together. What words mean, what a line of Claude's means
/// and what Claude reads are the shared backend's (`webVoice…`, `rules`). His phrases run in the order said: the instant ones at once
/// with no Claude, the rest as one conversation with a fast Claude, each line of its reply as it arrives. A step that sends or can't be
/// undone waits for his yes, with everything said after it. The page is reached through `VoiceHands` and Claude through `VoiceMind`
/// (the app's Sources/Web/WebVoice.swift), so the loop is tested without either (VoiceLoopTests).
@MainActor
public protocol VoiceHands: AnyObject {
    /// the page in front, as the shared look script gives it; throws when there is none
    func look() async throws -> JSONValue
    /// what asking him says, for a step that sends or can't be undone; nil: it may run
    func check(_ act: JSONValue) async throws -> String?
    func act(_ act: JSONValue) async throws
    /// `{n, title, url, last}` for each open tab, `last` on the one in front
    func tabs() -> [JSONValue]
    /// waits for what the last act set off (a new page, a menu)
    func settle() async
    /// names the tab in front: the numbers Claude was shown count only there
    func front() -> String
}

@MainActor
public protocol VoiceMind: AnyObject {
    /// one turn of the conversation: `line` with each line of the reply as it is finished; returns early once `cancel` is called
    func turn(_ text: String, line: @MainActor (String) async -> Void) async throws
    /// the turn running now is stopped
    func cancel()
    /// the next turn starts a new conversation
    func renew()
}

public enum VoiceEvent: Equatable, Sendable {
    case phrase(String), step(String), asks(String), answered, say(String), live(String), working(Bool), failed(String), stopped
}

@MainActor
public final class VoiceLoop {
    public typealias Rules = @MainActor (String, [(String, JSONValue)]) -> JSONValue?
    /// looks one phrase may take before it gives up
    public static let maxLooks = 12
    /// characters sent before the conversation starts over (each turn sends it whole again)
    static let maxChars = 120_000

    public var tell: @MainActor (VoiceEvent) -> Void = { _ in }
    private let rules: Rules
    private let hands: VoiceHands
    private let mind: VoiceMind

    private struct Item { var text: String; var act: JSONValue? }
    private enum Ran { case done, no(String), failed(String), cut }
    private struct Turn { var skip = false, done = false, look = false, wait = false, broken = false, over = false, moved = false; var acted = 0; var steps: [String] = [] }

    private var queue: [Item] = []
    private var used = ""
    /// goes up when he corrects or stops: lines of an older turn aren't run
    private var cut = 0
    private var asking: String?
    private var answer: Bool?
    private var waiter: CheckedContinuation<Void, Never>?
    private var working = false
    private var worker: Task<Void, Never>?
    /// for Claude's next message, from what he said (`said` below: from what ran)
    private var asides: [String] = []

    private var sent: JSONValue?
    private var sentFront = ""
    private var tabsSent = ""
    private var first = true
    private var said: [String] = []
    private var notes: [String] = []
    private var unsettled = false
    private var chars = 0

    public init(rules: @escaping Rules, hands: VoiceHands, mind: VoiceMind) { self.rules = rules; self.hands = hands; self.mind = mind }

    /// A step waits for his yes or no.
    public var isAsking: Bool { asking != nil }
    public var isBusy: Bool { working }

    // MARK: what he says and presses

    /// This stretch of speech so far (HearingWords.Take).
    public func hear(_ t: HearingWords.Take) {
        let v = rules("webVoiceCut", [("text", .string(t.text)), ("used", .string(used)), ("still", .bool(t.still)), ("end", .bool(t.end)), ("place", .string("web"))])
        used = t.end ? "" : v?["used"]?.string ?? used
        for p in v?["phrases"]?.array ?? [] {
            let text = p["text"]?.string ?? ""
            var act = p["act"]
            if case .null? = act { act = nil }
            take(text, act: act, fix: p["fix"]?.bool ?? false)
        }
        kick()
    }

    private static let yes: Set<String> = ["yes", "yeah", "yep", "yes please", "allow", "go ahead", "yes go ahead", "do it", "yes do it"]
    private static let no: Set<String> = ["no", "nope", "no thanks", "dont", "dont do it", "no dont"]
    private static let bare: Set<String> = ["no", "nope", "actually", "wait", "stop", "sorry", "not", "that", "never", "mind", "nevermind", "i", "mean"]

    private func take(_ text: String, act: JSONValue?, fix: Bool) {
        tell(.phrase(text))
        let words = text.split(whereSeparator: \.isWhitespace).map { $0.lowercased().filter { $0.isLetter || $0.isNumber } }.filter { !$0.isEmpty }
        // his answer to the step that waits, said out loud (Talk to Claude's words for it too)
        if asking != nil {
            let all = words.joined(separator: " ")
            if Self.yes.contains(all) || Self.no.contains(all) { answer(Self.yes.contains(all)); return }
            let r = rules("talkRead", [("text", .string(text)), ("waiting", .bool(true))])
            if r?["kind"]?.string == "answer", let allow = r?["allow"]?.bool { answer(allow); return }
        }
        if fix {
            cutNow()
            let only = words.allSatisfy { Self.bare.contains($0) }
            if only || act != nil { queue = [] }
            if only {
                asides.append("He said “\(text)”: what was left wasn't run.")
                if working { tell(.stopped) }
                return
            }
        }
        queue.append(Item(text: text, act: act))
    }

    /// Allow or Don't; false when nothing was waiting.
    @discardableResult
    public func answer(_ allow: Bool) -> Bool {
        guard asking != nil, answer == nil else { return false }
        answer = allow
        wake()
        return true
    }

    /// Stop: what runs is cut off and what waits is dropped; the conversation goes on with the next thing said.
    public func stop() {
        let was = working
        cutNow()
        queue = []
        if was { asides.append("He pressed Stop: what was left wasn't run.") }
        tell(.stopped)
    }

    /// Until nothing is left to do (tests).
    public func finished() async { while let w = worker { await w.value } }

    private func cutNow() { cut += 1; mind.cancel(); wake() }
    private func wake() { let w = waiter; waiter = nil; w?.resume() }

    // MARK: the work, one thing at a time

    private func kick() {
        guard worker == nil, !queue.isEmpty else { return }
        worker = Task { @MainActor [self] in await drain() }
    }

    private func drain() async {
        while !queue.isEmpty {
            if !working { working = true; tell(.working(true)) }
            var items = [queue.removeFirst()]
            if items[0].act == nil { while let q = queue.first, q.act == nil { items.append(q); queue.removeFirst() } }
            notes += asides
            asides = []
            if let act = items[0].act { await instant(items[0], act, cut) } else { await claude(items.map(\.text), cut) }
        }
        working = false
        // (nothing waits between the last look at the queue and here, so a phrase said now starts a new worker)
        worker = nil
        tell(.working(false))
    }

    private func heard(_ t: String) { said.append(t); if said.count > 8 { said.removeFirst() } }
    private func note(_ t: String) { notes.append(t); if notes.count > 12 { notes.removeFirst() } }
    private func settle() async { if unsettled { unsettled = false; await hands.settle() } }
    private static func what(_ act: JSONValue) -> String { act["do"]?.string ?? "" }
    private static func words(_ act: JSONValue) -> String { act["words"]?.string ?? "" }
    private static func why(_ e: Error) -> String { (e as? LocalizedError)?.errorDescription ?? e.localizedDescription }

    private func instant(_ it: Item, _ said: JSONValue, _ cut0: Int) async {
        var act = said
        if Self.what(act) == "click", act["ref"]?.number == nil {
            // the part he named; when the page doesn't settle which, Claude does
            await settle()
            let look = (try? await hands.look()) ?? .null
            if cut != cut0 { return }
            let m = rules("webVoiceMatch", [("name", act["name"] ?? .string("")), ("look", look), ("tabs", .array(hands.tabs()))])
            let line: String
            if let r = m?["ref"]?.number { line = "click \(Int(r))" } else if let n = m?["tab"]?.number { line = "tab \(Int(n))" } else { await claude([it.text], cut0); return }
            guard let a = rules("webVoiceLine", [("line", .string(line)), ("look", look)])?["act"] else { return }
            act = a
        }
        heard(it.text)
        switch await run(act, cut0) {
        case .done: note("He said “\(it.text)”: done (\(Self.words(act))).")
        case .no(let q): note("He said “\(it.text)”, then no to “\(q)”: not done.")
        case .failed(let e): tell(.failed(e)); note("He said “\(it.text)”: it failed (\(e)).")
        case .cut: note("He said “\(it.text)”, then stopped it: not done.")
        }
    }

    /// One act on the browser, past his yes when it sends or can't be undone.
    private func run(_ act: JSONValue, _ cut0: Int) async -> Ran {
        let what = Self.what(act)
        if !["go", "open", "search", "tab", "close"].contains(what) { await settle() }
        if cut != cut0 { return .cut }
        do {
            if ["click", "type", "select", "press"].contains(what) {
                let front = hands.front()
                if let q = try await hands.check(act) {
                    guard let yes = await ask(q, cut0) else { return .cut }
                    if !yes { return .no(q) }
                    // his yes was to that button as it was, on that page
                    let now = try await hands.check(act)
                    if now != q || hands.front() != front { return .failed("the page changed while it waited for him") }
                }
                // (he looked at another tab while the page was asked)
                if hands.front() != front { return .failed("another tab is in front now") }
            }
            if cut != cut0 { return .cut }
            try await hands.act(act)
        } catch { return .failed(Self.why(error)) }
        unsettled = what != "scroll"
        tell(.step(Self.words(act)))
        return .done
    }

    /// Asks him and waits: nil when he corrected or stopped instead.
    private func ask(_ q: String, _ cut0: Int) async -> Bool? {
        if cut != cut0 { return nil }
        asking = q
        answer = nil
        tell(.asks(q))
        while answer == nil && cut == cut0 { await withCheckedContinuation { waiter = $0 } }
        asking = nil
        tell(.answered)
        return cut == cut0 ? answer : nil
    }

    private func claude(_ asked: [String], _ start: Int) async {
        var phrases = asked, cut0 = start
        var steps: [String] = []
        var looks = 0, failing = 0
        while true {
            await settle()
            let front = hands.front()
            let look = try? await hands.look()
            if cut != cut0 { cutOff(phrases, steps); return }
            if chars > Self.maxChars { renew() }
            let tabs = hands.tabs()
            let brief = tabs.map { "\($0["n"]?.text ?? "") \($0["title"]?.text ?? "") \($0["last"]?.text ?? "")" }.joined(separator: "\n")
            let list = { (a: [String]) -> JSONValue in .array(a.map { .string($0) }) }
            let v = rules("webVoiceMessage", [("phrase", list(phrases)), ("said", list(said)), ("look", look ?? .null), ("prev", sent ?? .null),
                                              ("tabs", .array(first || brief != tabsSent ? tabs : [])), ("notes", list(notes)), ("first", .bool(first))])
            guard let text = v?["text"]?.string else { tell(.failed("Nexus can't read the page for Claude.")); return }
            chars += text.count
            tabsSent = brief
            sent = look
            sentFront = front
            first = false
            notes = []
            phrases.forEach(heard)
            phrases = []

            var b = Turn()
            do {
                try await mind.turn(text) { l in await self.line(&b, l, cut0) }
            } catch {
                renew()
                if cut != cut0 { cutOff([], steps + b.steps); return }
                tell(.failed(Self.why(error)))
                return
            }
            steps += b.steps
            if cut != cut0 { cutOff([], steps); return }
            failing = b.broken && b.acted == 0 ? failing + 1 : 0
            if failing >= 3 { tell(.failed(notes.last ?? "It kept failing.")); return }
            if b.over || (b.done && !b.broken) || b.wait || !(b.look || b.broken || b.acted > 0) { return }
            looks += 1
            // what he said meanwhile goes along
            while let q = queue.first, q.act == nil { phrases.append(q.text); queue.removeFirst(); looks = 0 }
            if looks >= Self.maxLooks {
                tell(.failed("Stopped after \(Self.maxLooks) looks at the page."))
                notes.append("That took too many looks and was stopped.")
                return
            }
            cut0 = cut
        }
    }

    private func renew() { mind.renew(); first = true; sent = nil; chars = 0 }

    private func cutOff(_ unsent: [String], _ steps: [String]) {
        for p in unsent { heard(p); notes.append("He said “\(p)”, then changed his mind before it started.") }
        if unsent.isEmpty { notes.append("He cut you off. Done before that: \(steps.isEmpty ? "nothing" : steps.joined(separator: "; ")). The rest of your lines weren't run.") }
    }

    /// One line of Claude's reply, as it streams.
    private func line(_ b: inout Turn, _ l: String, _ cut0: Int) async {
        if b.skip || b.done || cut != cut0 { return }
        let short = String(l.trimmingCharacters(in: .whitespaces).prefix(60))
        let v = rules("webVoiceLine", [("line", .string(l)), ("look", sent ?? .null)])
        if let e = v?["error"]?.string { broke(&b, "Your line `\(short)` wasn't run: \(e)."); return }
        guard let act = v?["act"], case .object = act else { return }
        let text = act["text"]?.string ?? ""
        let what = Self.what(act)
        switch what {
        case "done": b.done = true; return
        case "look": b.look = true; b.skip = true; return
        case "wait": b.wait = true; b.skip = true; return
        case "say": tell(.say(text)); return
        case "live": tell(.live(text)); return
        case "click", "type", "select", "press":
            // the numbers it has are another page's
            if b.moved || hands.front() != sentFront { b.look = true; b.skip = true; return }
        default: break
        }
        if let r = act["ref"]?.number, !(sent?["parts"]?.array ?? []).contains(where: { $0["ref"]?.number == r }) { broke(&b, "\(Int(r)) isn't on the page you were shown."); return }
        switch await run(act, cut0) {
        case .done:
            b.acted += 1
            b.steps.append(Self.words(act))
            if ["go", "open", "search", "tab", "close", "back", "forward", "reload"].contains(what) { b.moved = true }
        case .no(let q): b.skip = true; b.over = true; notes.append("He said no to “\(q)”: it wasn't done, nor anything after it.")
        case .failed(let e): broke(&b, "`\(short)` failed: \(e)")
        case .cut: b.skip = true
        }
    }

    private func broke(_ b: inout Turn, _ why: String) { b.skip = true; b.broken = true; notes.append(why) }

    // MARK: a stream into lines

    /// Claude's words as they arrive, given out a line at a time.
    public struct Lines {
        private var rest = ""
        public init() {}
        public mutating func add(_ piece: String) -> [String] {
            rest += piece
            guard rest.contains(where: \.isNewline) else { return [] }
            var out = rest.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).map(String.init)
            rest = out.removeLast()
            return out.filter { !$0.isEmpty }
        }
        /// the last line, which nothing ended
        public mutating func last() -> String? { defer { rest = "" }; return rest.isEmpty ? nil : rest }
    }
}
