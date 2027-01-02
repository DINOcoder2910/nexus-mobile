import Foundation

/// What a Study walk asks of the app (Sources/Walk/StudyWalkSession.swift): the voice, the microphone, the check and the keeping.
@MainActor
public protocol StudyWalkHands: AnyObject {
    /// says these one after another, then tells the walk `spoke(id)`; anything still being said stops first
    func say(_ lines: [String], id: Int)
    /// stops talking at once
    func hush()
    /// what the microphone hears from now on is a new text
    func fresh()
    /// checks an answer, then tells the walk `checked(id, …)`
    func check(_ item: StudyWalk.Item, said: String, id: Int)
    /// that check isn't wanted any more (he talked on)
    func forget(_ id: Int)
    func keep(_ record: StudyWalkRecord)
    /// few questions are left: more of them than these, given to `add`
    func more(than keys: [String])
    /// the walk is over and its last words are said
    func stopped()
}

/// Study walk (2027-01-02): he walks with the phone in his pocket, Nexus asks exam questions aloud, he answers aloud, it says what he
/// missed and goes on. This is the whole walk with no clock, microphone or screen: what was heard, what was said to the end, each
/// check's result and the passing time come in with `now` (seconds, any start), and what to do goes out through `StudyWalkHands`.
/// The questions and their order are the backend's (`walkPick`), the marking too (`walkCheck`, `walkRough`).
@MainActor
public final class StudyWalk {
    // MARK: what the backend gives

    public struct Point: Equatable, Sendable {
        public var text: String
        public var got: Bool
        public init(_ text: String, got: Bool) { self.text = text; self.got = got }
    }

    /// One question of `walkPick`.
    public struct Item: Equatable, Identifiable, Sendable {
        public var key, ws, name: String
        /// check, chain or test
        public var kind: String
        public var lessonID, lessonTitle: String
        public var check: String
        public var unitCode, unitTitle, topic: String
        /// the question as written, and as read aloud
        public var q, say: String
        public var marks: Int
        public var points: [String]
        /// the points are the markscheme's own
        public var exact: Bool
        public var model, modelSay, why, whySay: String
        public var seconds: Double
        /// why this one now ("You missed this on Tuesday")
        public var reason: String
        public var due: Bool
        public var id: String { key }

        /// nil when it has no key, class or question.
        public init?(_ v: JSONValue) {
            func s(_ k: String) -> String { v[k]?.string ?? "" }
            func or(_ k: String, _ other: String) -> String { let t = s(k); return t.isEmpty ? other : t }
            key = s("key"); ws = s("ws"); q = s("q")
            if key.isEmpty || ws.isEmpty || q.isEmpty { return nil }
            name = or("name", ws)
            kind = or("kind", "check")
            lessonID = v["lesson"]?["id"]?.string ?? ""
            lessonTitle = v["lesson"]?["title"]?.string ?? ""
            check = v["check"]?.string ?? v["check"]?.number.map { JSONValue.format($0) } ?? ""
            unitCode = v["unit"]?["code"]?.string ?? ""
            unitTitle = v["unit"]?["title"]?.string ?? ""
            topic = or("topic", lessonTitle)
            say = or("say", q)
            points = (v["points"]?.array ?? []).compactMap { $0["text"]?.string ?? $0.string }
            marks = max(1, v["marks"]?.number.map { Int($0) } ?? points.count)
            exact = v["exact"]?.bool ?? false
            model = s("model")
            modelSay = or("modelSay", model)
            why = s("why")
            whySay = or("whySay", why)
            seconds = v["seconds"]?.number ?? 60
            reason = s("reason")
            due = v["due"]?.bool ?? false
        }
    }

    /// A class that has questions to ask.
    public struct Subject: Equatable, Identifiable, Sendable {
        public var id, name: String
        public var count, minutes: Int
        public init(id: String, name: String, count: Int, minutes: Int) { self.id = id; self.name = name; self.count = count; self.minutes = minutes }
    }

    public struct Pick: Equatable, Sendable {
        public var items: [Item]
        public var total, minutes: Int
        public var subjects: [Subject]
        public init(_ v: JSONValue) {
            func n(_ v: JSONValue?) -> Int { Int(v?.number ?? 0) }
            items = (v["items"]?.array ?? []).compactMap(Item.init)
            total = v["total"] == nil ? items.count : n(v["total"])
            minutes = n(v["minutes"])
            subjects = (v["subjects"]?.array ?? []).compactMap { s in
                guard let id = s["id"]?.string else { return nil }
                return Subject(id: id, name: s["name"]?.string ?? id, count: n(s["count"]), minutes: n(s["minutes"]))
            }
        }
    }

    /// How an answer did (`walkCheck`, `walkRough`).
    public struct Result: Equatable, Sendable {
        public var points: [Point]
        public var right: Bool
        public var got, of: Int
        public var say, add: String
        public var rough: Bool

        init(points: [Point], rough: Bool = false) {
            self.points = points
            got = points.filter(\.got).count
            of = points.count
            right = got == of && of > 0
            say = ""; add = ""
            self.rough = rough
        }

        /// nil when it says nothing about any point.
        public init?(_ v: JSONValue) {
            let p: [Point] = (v["points"]?.array ?? []).compactMap { r in
                guard let t = r["text"]?.string else { return nil }
                return Point(t, got: r["got"]?.bool ?? ((r["got"]?.number ?? 0) > 0))
            }
            if p.isEmpty { return nil }
            self.init(points: p, rough: v["rough"]?.bool ?? false)
            say = v["say"]?.string ?? ""
            add = v["add"]?.string ?? ""
        }
    }

    /// Why a check was the quick one.
    public enum Quick: Equatable, Sendable { case offline, slow, failed }

    // MARK: where the walk is

    public enum Phase: String, Equatable, Sendable { case before, asking, listening, checking, telling, paused, done }

    public enum PauseWhy: Equatable, Sendable {
        /// he said so, or pressed it
        case asked
        case silence
        /// five answers in a row with nothing in them: likely somebody else's talk
        case lost
        /// a call or Siri
        case call
        /// the AirPods came out
        case earphones
        /// something else took the microphone, or it stopped
        case sound
    }

    /// A question to go back over.
    public struct Missed: Equatable, Identifiable, Sendable {
        public var key, ws, name, topic, lessonID, lessonTitle, q: String
        /// the points he didn't have
        public var missing: [String]
        public var id: String { key }
    }

    public struct Summary: Equatable, Sendable {
        public var asked, right, minutes: Int
        public var again: [Missed]
        public init(asked: Int = 0, right: Int = 0, minutes: Int = 0, again: [Missed] = []) { self.asked = asked; self.right = right; self.minutes = minutes; self.again = again }
    }

    public static let answerPause = 2.5
    public static let nudgeAfter = 20.0
    public static let pauseAfter = 120.0
    /// an answer never runs longer than this
    public static let longest = 180.0
    /// paused this long, the walk ends by itself and lets the microphone go
    public static let endAfter = 600.0
    public static let comebackSeconds = 600.0
    public static let comebackTurns = 6
    private static let lostAfter = 5

    public private(set) var phase = Phase.before
    public private(set) var pausedWhy: PauseWhy?
    public private(set) var item: Item?
    /// this question was missed earlier in the walk
    public private(set) var isComeback = false
    public private(set) var result: Result?
    /// he said he didn't know (nothing was checked)
    public private(set) var gaveUp = false
    public private(set) var asked = 0
    public private(set) var right = 0
    /// seconds walked, without the pauses
    public private(set) var walked = 0.0
    public private(set) var missed: [Missed] = []
    /// What he has said to this question so far.
    public var said: String { phase == .asking || phase == .listening ? [before, mine].filter { !$0.isEmpty }.joined(separator: " ") : before }
    public var isSpeaking: Bool { saying != nil }

    private weak var hands: StudyWalkHands?
    private var queue: [Item] = []
    private var seen: [String] = []
    private var wantsMore = true
    private var back: [(item: Item, walked: Double, turn: Int)] = []
    private var cameBack: Set<String> = []
    private var turn = 0
    private var lastClass = ""
    private var time: [String: Double] = [:]
    private var lastNow: Double?

    private var saying: (id: Int, text: String)?
    private var ids = 0
    /// the microphone's text since `fresh`, and how many of its words aren't his
    private var heardWords: [String] = []
    private var base = 0
    private var heardAt = 0.0
    /// what he said to this question before the microphone's text started over
    private var before = ""
    private var turnAt = 0.0
    /// when he began to speak
    private var talkAt: Double?
    private var quietSince = 0.0
    private var nudged = false
    private var checkAt = 0.0
    private var checkID = 0
    private var toldWait = false
    private var pending: [Int: (item: Item, said: String, secs: Double)] = [:]
    private var lines: [String] = []
    private var nextAt: Double?
    private var pausedFrom = Phase.listening
    private var pausedAt = 0.0
    private var saidOffline = false, saidSlow = false
    private var nothings = 0

    public init(hands: StudyWalkHands) { self.hands = hands }

    public var minutes: Int { Int(walked / 60) }
    public var summary: Summary { Summary(asked: asked, right: right, minutes: minutes, again: missed) }

    /// What it is doing, in words for the page.
    public var doing: String {
        switch phase {
        case .before: return "Ready when you are"
        case .asking: return "Asking"
        case .listening: return said.isEmpty ? "Your turn" : "Listening"
        case .checking: return "Checking your answer"
        case .telling: return result?.right == true ? "Yes, that's it" : "Explaining what you missed"
        case .done: return "Walk finished"
        case .paused:
            switch pausedWhy {
            case .silence, .lost: return "Paused, it was quiet. Say carry on"
            case .call: return "Paused for a call"
            case .earphones: return "Paused, your earphones came out"
            case .sound: return "Paused, the microphone stopped"
            default: return "Paused. Say carry on"
            }
        }
    }

    /// The seconds walked on each class since the last time this was asked; those under `least` stay for the next time.
    public func takeTime(atLeast least: Double = 60) -> [(ws: String, seconds: Double)] {
        let ready = time.filter { $0.value >= least }
        for k in ready.keys { time[k] = nil }
        return ready.map { (ws: $0.key, seconds: $0.value) }.sorted { $0.ws < $1.ws }
    }

    // MARK: what he presses (and says)

    public func begin(_ items: [Item], now: Double) {
        guard phase == .before else { return }
        lastNow = now
        add(items)
        next(now)
    }

    /// More questions (`more`): the ones it hasn't had.
    public func add(_ items: [Item]) {
        let new = items.filter { !seen.contains($0.key) }
        seen += new.map(\.key)
        queue += new
        wantsMore = !new.isEmpty
    }

    /// Leaves this question without a mark. An answer being checked is still counted and kept.
    public func skip(now: Double) {
        guard phase != .before && phase != .done else { return }
        next(now)
    }

    /// The question once more, or what was just explained.
    public func again(now: Double) {
        switch phase {
        case .asking, .listening: repeatQuestion(now)
        case .telling: tell(now)
        case .paused: carryOn(now: now)
        case .before, .checking, .done: break
        }
    }

    public func pause(_ why: PauseWhy = .asked, aloud: Bool = false, now: Double) {
        guard phase != .before && phase != .done else { return }
        // (a call while paused: coming back from it isn't a reason to start talking)
        if phase == .paused { return }
        if phase == .asking || phase == .listening { before = said }
        stopTalking()
        pausedFrom = phase
        phase = .paused
        pausedWhy = why
        pausedAt = now
        startOver()
        guard aloud else { return }
        switch why {
        case .silence: speak([StudyWalkWords.silence])
        case .lost: speak([StudyWalkWords.lost])
        default: speak([StudyWalkWords.paused])
        }
    }

    public func carryOn(now: Double) {
        guard phase == .paused else { return }
        stopTalking()
        startOver()
        let lost = pausedWhy == .lost
        pausedWhy = nil
        phase = pausedFrom
        switch pausedFrom {
        case .checking: checkAt = now
        case .telling: if lost { next(now) } else { tell(now) }
        default: repeatQuestion(now)
        }
    }

    /// Over. `aloud`: he said so, so he hears how it went.
    public func end(aloud: Bool, now: Double) { finish(aloud: aloud, ranOut: false) }

    // MARK: what the app tells it

    /// The microphone's whole text since `fresh`.
    public func heard(_ all: String, now: Double) {
        guard phase != .before && phase != .done else { return }
        let words = all.split(whereSeparator: \.isWhitespace).map(String.init)
        if words == heardWords { return }
        heardWords = words
        heardAt = now
        if let s = saying { base = StudyWalkWords.own(words, saying: s.text) } else { base = min(base, words.count) }
        judge(now)
    }

    /// The recogniser has to be started again part way: what he said so far stays.
    public func restarting() {
        if phase == .asking || phase == .listening { before = said }
        startOver()
    }

    /// Everything of `say(id)` was said.
    public func spoke(_ id: Int, now: Double) {
        guard saying?.id == id else { return }
        saying = nil
        // (what it heard of its own voice goes; a word of his that had begun stays)
        if mine.isEmpty && !heardWords.isEmpty { startOver() }
        switch phase {
        case .asking: listen(now)
        case .telling: nextAt = now + (result?.right == true ? 0.7 : 2)
        case .done: hands?.stopped()
        default: break
        }
    }

    /// An answer was checked; nil: it couldn't be, not even roughly.
    public func checked(_ id: Int, _ r: Result?, quick: Quick? = nil, now: Double) {
        guard let p = pending.removeValue(forKey: id) else { return }
        if let r { tally(p, r, by: r.rough ? "rough" : "claude") }
        guard id == checkID, item?.key == p.item.key else { return }
        let waiting = phase == .paused && pausedFrom == .checking
        guard phase == .checking || waiting else { return }
        result = r
        if let r {
            lines = StudyWalkWords.telling(r, p.item, n: asked)
            if r.rough, quick == .offline, !saidOffline { saidOffline = true; lines.insert(StudyWalkWords.offline, at: 0) }
            if r.rough, quick == .slow, !saidSlow { saidSlow = true; lines.insert(StudyWalkWords.slow, at: 0) }
        } else { lines = StudyWalkWords.answer(p.item, lead: StudyWalkWords.unchecked) }
        if waiting { pausedFrom = .telling } else { tell(now) }
    }

    /// Time passing, a few times a second.
    public func tick(now: Double) {
        let gone = min(max(0, now - (lastNow ?? now)), 5)
        lastNow = now
        if phase == .before || phase == .done { return }
        if phase != .paused {
            walked += gone
            if let ws = item?.ws { time[ws, default: 0] += gone }
        }
        judge(now)
        switch phase {
        case .listening:
            if !mine.isEmpty || saying != nil { return }
            let quiet = now - quietSince
            if quiet >= Self.pauseAfter { pause(.silence, aloud: true, now: now) }
            else if quiet >= Self.nudgeAfter, !nudged, before.isEmpty { nudged = true; speak([StudyWalkWords.nudge]) }
            // (the recogniser started over while he thought, and he says no more: what he said is his answer)
            else if quiet >= Self.nudgeAfter, !before.isEmpty { answer(before, now) }
        case .checking:
            if now - checkAt > 40 { checked(checkID, nil, now: now) }
            else if now - checkAt > 4, !toldWait, saying == nil, mine.isEmpty { toldWait = true; speak([StudyWalkWords.moment]) }
        case .telling:
            guard saying == nil, mine.isEmpty else { return }
            // (he said something over it and the recogniser lost it: on after a moment)
            guard let at = nextAt else { nextAt = now + 1; return }
            if now < at { return }
            if nothings >= Self.lostAfter { nothings = 0; pause(.lost, aloud: true, now: now) } else { next(now) }
        case .paused:
            if now - pausedAt >= Self.endAfter { finish(aloud: false, ranOut: false) }
        default: break
        }
    }

    // MARK: what his words mean

    private var mine: String { heardWords.dropFirst(base).joined(separator: " ") }

    private func judge(_ now: Double) {
        let text = mine
        if text.isEmpty { return }
        let quiet = now - heardAt
        let command = StudyWalkWords.command(text)
        switch phase {
        case .asking: if overTalk(text, command, quiet, now) { listen(now) }
        case .listening:
            if saying != nil { _ = overTalk(text, command, quiet, now); return }
            if talkAt == nil { talkAt = now }
            if let c = command {
                if quiet < (c == .dontKnow ? 1.5 : 0.8) { return }
                if c == .dontKnow, !before.isEmpty { answer(before, now) } else { act(c, now) }
            } else if let e = StudyWalkWords.ending(text), quiet >= e.wait {
                let all = [before, e.answer].filter { !$0.isEmpty }.joined(separator: " ")
                if all.isEmpty { startOver() } else { answer(all, now) }
            } else if quiet >= Self.answerPause || now - (talkAt ?? now) >= Self.longest {
                if before.isEmpty, StudyWalkWords.isFiller(text) { startOver(); quietSince = now } else { answer(said, now) }
            }
        case .checking:
            if let c = command { if quiet >= 0.6 { act(c, now) }; return }
            if isTalk(text), quiet >= 0.3 || text.split(separator: " ").count >= 4 {
                // he had only stopped to think: his answer goes on
                stopTalking()
                pending[checkID] = nil
                hands?.forget(checkID)
                phase = .listening
                quietSince = now
            } else if quiet >= Self.answerPause { startOver() }
        case .telling:
            if saying != nil { _ = overTalk(text, command, quiet, now); return }
            if let c = command { if quiet >= 0.6 { act(c, now) }; return }
            if quiet < 1.5 { return }
            startOver()
            if StudyWalkWords.isNod(text) || !isTalk(text) { if nextAt == nil { nextAt = now } }
            else if StudyWalkWords.isQuestion(text) { explain(now) }
            else { nextAt = now }
        case .paused:
            if quiet >= 0.6, command == .carryOn { carryOn(now: now) }
            else if quiet >= 0.6, StudyWalkWords.endsWhilePaused(text) { finish(aloud: true, ranOut: false) }
            // (talk with somebody else: nothing of it is kept)
            else if quiet >= Self.answerPause { startOver() }
        case .before, .done: break
        }
    }

    private func isTalk(_ text: String) -> Bool { text.split(separator: " ").count >= 2 && !StudyWalkWords.isNod(text) }

    /// He talks while Nexus does: a command is done, and two words or more stop it. True when it stopped for his words.
    private func overTalk(_ text: String, _ command: StudyWalkWords.Command?, _ quiet: Double, _ now: Double) -> Bool {
        if let c = command {
            if quiet >= 0.5 { act(c, now) }
            return false
        }
        guard isTalk(text), quiet >= 0.3 || text.split(separator: " ").count >= 4 else { return false }
        stopTalking()
        nextAt = nil
        return true
    }

    private func act(_ c: StudyWalkWords.Command, _ now: Double) {
        startOver()
        switch c {
        case .next: skip(now: now)
        case .again: again(now: now)
        case .pause: pause(.asked, aloud: true, now: now)
        case .end: finish(aloud: true, ranOut: false)
        case .dontKnow: if phase == .asking || phase == .listening { giveUp(now) } else if phase == .telling { explain(now) }
        case .explain: if phase == .telling { explain(now) } else if phase != .checking { repeatQuestion(now) }
        case .carryOn: if phase == .telling { next(now) } else if phase == .asking { repeatQuestion(now) }
        }
    }

    // MARK: the walk's steps

    private func next(_ now: Double) {
        stopTalking()
        startOver()
        var comeback = false
        let was = item?.key
        if let i = back.firstIndex(where: { walked - $0.walked >= Self.comebackSeconds && turn - $0.turn >= Self.comebackTurns && $0.item.key != was }) {
            item = back.remove(at: i).item
            comeback = true
        } else if !queue.isEmpty {
            item = queue.removeFirst()
        } else { finish(aloud: true, ranOut: true); return }
        if queue.count <= 3, wantsMore { wantsMore = false; hands?.more(than: seen) }
        guard let item else { return }
        let first = turn == 0
        turn += 1
        isComeback = comeback
        result = nil
        gaveUp = false
        before = ""
        pausedWhy = nil
        nudged = false
        nextAt = nil
        turnAt = now
        talkAt = nil
        phase = .asking
        speak(StudyWalkWords.ask(item, first: first, sameClass: item.ws == lastClass, comeback: comeback))
        lastClass = item.ws
    }

    private func repeatQuestion(_ now: Double) {
        guard let item else { return }
        before = said
        stopTalking()
        startOver()
        phase = .asking
        speak([item.say])
    }

    private func listen(_ now: Double) {
        phase = .listening
        quietSince = now
        turnAt = now
        talkAt = nil
    }

    private func answer(_ text: String, _ now: Double) {
        guard let item else { return }
        before = text
        talkAt = nil
        startOver()
        phase = .checking
        checkAt = now
        toldWait = false
        ids += 1
        checkID = ids
        pending[checkID] = (item: item, said: text, secs: max(1, now - turnAt - Self.answerPause))
        hands?.check(item, said: text, id: checkID)
    }

    private func giveUp(_ now: Double) {
        guard let item else { return }
        let points = item.points.isEmpty ? [item.model] : item.points
        let r = Result(points: points.map { Point($0, got: false) })
        gaveUp = true
        result = r
        before = ""
        // (his own word for it, so it needs no check)
        tally((item: item, said: "I don't know", secs: max(1, now - turnAt)), r, by: "me")
        nothings = 0
        lines = StudyWalkWords.answer(item, lead: StudyWalkWords.gaveUp)
        tell(now)
    }

    private func tell(_ now: Double) {
        startOver()
        phase = .telling
        nextAt = nil
        speak(lines)
    }

    private func explain(_ now: Double) {
        guard let item else { return }
        lines = StudyWalkWords.answer(item, lead: StudyWalkWords.whole)
        tell(now)
    }

    private func tally(_ p: (item: Item, said: String, secs: Double), _ r: Result, by: String) {
        asked += 1
        nothings = r.got == 0 ? nothings + 1 : 0
        missed.removeAll { $0.key == p.item.key }
        if r.right { right += 1 } else {
            missed.append(Missed(key: p.item.key, ws: p.item.ws, name: p.item.name, topic: p.item.topic, lessonID: p.item.lessonID, lessonTitle: p.item.lessonTitle,
                                 q: p.item.q, missing: r.points.filter { !$0.got }.map(\.text)))
            if cameBack.insert(p.item.key).inserted { back.append((item: p.item, walked: walked, turn: turn)) }
        }
        hands?.keep(StudyWalkRecord(item: p.item, result: r, said: p.said, secs: p.secs, by: by))
    }

    private func finish(aloud: Bool, ranOut: Bool) {
        guard phase != .before && phase != .done else { return }
        stopTalking()
        startOver()
        phase = .done
        pausedWhy = nil
        if aloud { speak(StudyWalkWords.goodbye(summary, ranOut: ranOut)) } else { hands?.stopped() }
    }

    private func speak(_ lines: [String]) {
        ids += 1
        startOver()
        saying = (id: ids, text: lines.joined(separator: " "))
        hands?.say(lines, id: ids)
    }

    private func stopTalking() {
        guard saying != nil else { return }
        saying = nil
        hands?.hush()
    }

    private func startOver() {
        base = 0
        if heardWords.isEmpty { return }
        heardWords = []
        hands?.fresh()
    }
}
