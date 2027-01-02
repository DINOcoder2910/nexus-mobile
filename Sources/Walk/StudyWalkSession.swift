import Foundation
import Observation
import UIKit
import NexusCore

/// Study walk on the iPhone (2027-01-02): he walks with AirPods in and the phone in his pocket, Nexus asks exam questions aloud and he
/// answers aloud. The walk itself is NexusCore's StudyWalk; this gives it the voice and the microphone (StudyWalkSound), the lock screen
/// and the AirPods' buttons (StudyWalkRemote), the backend's three commands (walkPick, walkCheck with 12 seconds, else walkRough, which
/// needs no internet), and keeps each answer (markedSave) and the time walked (Time, on the class). One at a time with Nexus Live, Talk to
/// Claude and the Browser's voice. The microphone is on until the walk ends, paused too ("carry on"); ten minutes paused end it.
/// Everything a page draws is here; `-NexusWalkDemo` is the UI check's (StudyWalkDemo).
@MainActor
@Observable
final class StudyWalkSession: StudyWalkHands {
    static let shared = StudyWalkSession()

    // MARK: before it starts

    private(set) var subjects: [StudyWalk.Subject] = []
    /// questions ready, and about how many minutes they take (every class together)
    private(set) var total = 0
    private(set) var totalMinutes = 0
    private(set) var loading = false
    /// start was pressed and it isn't talking yet
    private(set) var starting = false

    // MARK: the walk as the page draws it

    private(set) var phase = StudyWalk.Phase.before
    private(set) var pausedWhy: StudyWalk.PauseWhy?
    /// The class he chose; nil: all of them.
    private(set) var subject: String?
    private(set) var item: StudyWalk.Item?
    /// missed earlier in this walk
    private(set) var isComeback = false
    /// His words to this question so far, and the same cut into runs with what earned a point marked.
    private(set) var said = ""
    private(set) var pieces: [StudyWalkWords.Piece] = []
    /// Once it is checked; `points` with got or missed.
    private(set) var result: StudyWalk.Result?
    private(set) var gaveUp = false
    /// "Your turn", "Checking your answer"
    private(set) var doing = ""
    /// Nexus is talking
    private(set) var isSpeaking = false
    /// 0...1 for the wave: his voice, or a steady swell while Nexus talks
    private(set) var level = 0.0
    private(set) var asked = 0
    private(set) var right = 0
    private(set) var minutes = 0
    private(set) var summary = StudyWalk.Summary()
    var problem = ""

    var points: [StudyWalk.Point] { result?.points ?? [] }
    /// Between start and end.
    var on: Bool { phase != .before && phase != .done }
    var online: Bool { StudyWalkDemo.active ? StudyWalkDemo.stage != .offline : TravelNet.shared.online }

    @ObservationIgnored private var walk: StudyWalk?
    @ObservationIgnored private let sound = StudyWalkSound()
    @ObservationIgnored private let remote = StudyWalkRemote()
    @ObservationIgnored private let demo = StudyWalkDemo.Hands()
    @ObservationIgnored private var clock: Task<Void, Never>?
    @ObservationIgnored private var demoTalk: Task<Void, Never>?
    @ObservationIgnored private var checks: [Int: Task<Void, Never>] = [:]
    @ObservationIgnored private var turn = 0
    @ObservationIgnored private var recheck = false
    @ObservationIgnored private var wasOnline = true

    private init() {}

    private var now: Double { ProcessInfo.processInfo.systemUptime }
    private var folder: URL { AppServices.store.folder }

    /// The classes with questions, as the page opens.
    func load() async {
        if let stage = StudyWalkDemo.stage {
            subjects = StudyWalkDemo.subjects
            total = subjects.reduce(0) { $0 + $1.count }
            totalMinutes = subjects.reduce(0) { $0 + $1.minutes }
            if stage != .before, phase == .before { start(subject: nil) }
            return
        }
        if loading { return }
        loading = true
        defer { loading = false }
        do {
            let p = StudyWalk.Pick(try await Self.ask("walkPick", [("n", .number(1))], folder))
            subjects = p.subjects
            total = p.total
            totalMinutes = p.minutes
        } catch { problem = Self.unread(error) }
    }

    private static func unread(_ e: Error) -> String {
        "\(e)".hasPrefix("unknown command") ? "The questions come with the next update of Nexus." : "The questions couldn't be read: \(e)"
    }

    // MARK: start and end

    func start(subject: String?) {
        guard !on, !starting else { return }
        problem = ""
        self.subject = subject
        if let stage = StudyWalkDemo.stage { startDemo(stage); return }
        if RecordingService.shared.active != nil { problem = "A recording is going on. Stop it first, then start the walk."; return }
        // (the last walk may still be saying goodbye)
        stopped()
        starting = true
        turn += 1
        let mine = turn
        Task { @MainActor in
            defer { if mine == turn { starting = false } }
            LiveSession.shared.stop()
            if TalkSession.shared.phase != .off { TalkSession.shared.stop() }
            WebVoice.shared.stop()
            BackendClaude.install()
            let items: [StudyWalk.Item]
            do { items = StudyWalk.Pick(try await Self.ask("walkPick", pick(), folder)).items } catch { problem = Self.unread(error); return }
            guard mine == turn else { return }
            if items.isEmpty { problem = "No questions to ask aloud here yet."; return }
            hear()
            if let why = await sound.start() { problem = why; return }
            guard mine == turn else { sound.stop(); return }
            TimeTracker.shared.load(folder)
            wasOnline = online
            let w = StudyWalk(hands: self)
            walk = w
            remote.start { [weak self] p in self?.pressed(p) }
            w.begin(items, now: now)
            show()
            tick()
            checkRough()
        }
    }

    private func pick(skip: [String] = []) -> [(String, JSONValue)] {
        var a: [(String, JSONValue)] = [("n", .number(40))]
        if let subject { a.append(("id", .string(subject))) }
        if !skip.isEmpty { a.append(("skip", .array(skip.map { .string($0) }))) }
        return a
    }

    func togglePause() {
        guard let walk, on else { return }
        if walk.phase != .paused { walk.pause(now: now); show(); return }
        if !StudyWalkDemo.active, let why = sound.wake() { problem = why; return }
        problem = ""
        walk.carryOn(now: now)
        show()
    }

    func skip() { press { $0.skip(now: self.now) } }
    /// The question once more, or what was just explained.
    func again() { press { $0.again(now: self.now) } }

    private func press(_ act: (StudyWalk) -> Void) {
        guard let walk, on else { return }
        if walk.phase == .paused, !StudyWalkDemo.active, let why = sound.wake() { problem = why; return }
        act(walk)
        show()
    }

    /// Ends it without a word; the summary stays until `close`. Nothing when no walk is on.
    func end() {
        if starting { turn += 1; starting = false }
        // (still saying how it went)
        if phase == .done, sound.on { stopped() }
        guard let walk, on else { return }
        walk.end(aloud: false, now: now)
        show()
    }

    /// Back to before the start, from the summary.
    func close() {
        guard phase == .done else { return }
        stopped()
        walk = nil
        phase = .before
        pausedWhy = nil; item = nil; result = nil; said = ""; pieces = []; problem = ""; doing = ""
        asked = 0; right = 0; minutes = 0
    }

    /// The walk's state on the page and the lock screen (only what changed, so a page isn't drawn again for nothing).
    private func show() {
        guard let w = walk else { return }
        func set<T: Equatable>(_ path: ReferenceWritableKeyPath<StudyWalkSession, T>, _ v: T) { if self[keyPath: path] != v { self[keyPath: path] = v } }
        let before = phase
        let words = w.said, got = (w.result?.points ?? []).filter(\.got).map(\.text)
        if said != words || result != w.result { pieces = StudyWalkWords.pieces(words, got: got) }
        set(\.said, words)
        set(\.result, w.result)
        set(\.phase, w.phase)
        set(\.pausedWhy, w.pausedWhy)
        set(\.item, w.item)
        set(\.isComeback, w.isComeback)
        set(\.gaveUp, w.gaveUp)
        set(\.doing, w.doing)
        set(\.isSpeaking, w.isSpeaking)
        set(\.asked, w.asked)
        set(\.right, w.right)
        set(\.minutes, w.minutes)
        set(\.summary, w.summary)
        if StudyWalkDemo.active { return }
        if on {
            remote.show(title: w.item?.topic ?? "Study walk", under: "Study walk, \(w.asked) asked, \(w.right) right", seconds: w.walked, playing: w.phase != .paused)
        }
        if before != w.phase, w.phase == .paused || w.phase == .done { keepTime(w) }
        if before != w.phase, w.phase == .done { checkRough() }
    }

    // MARK: time passing

    private func tick() {
        clock?.cancel()
        clock = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(250))
                guard let self, !Task.isCancelled, let w = self.walk else { return }
                self.sound.look()
                if self.on, w.phase != .paused, RecordingService.shared.active != nil { self.lost("Paused while a recording is going on.") }
                w.tick(now: self.now)
                if w.isSpeaking { self.level = 0.45 + 0.2 * sin(self.now * 5) } else if w.phase != .listening && self.level != 0 { self.level = 0 }
                if self.online != self.wasOnline { self.wasOnline = self.online; if self.online { self.checkRough() } }
                self.show()
            }
        }
    }

    /// What was walked, as study time on each class (Time), one after another up to now; a timer that runs counts it already.
    private func keepTime(_ w: StudyWalk) {
        var to = Date()
        for t in w.takeTime() {
            guard let ws = AppServices.store.workstream(t.ws) else { continue }
            TimeTracker.shared.studied(ws, title: "Study walk", seconds: t.seconds, to: to, store: AppServices.store)
            to = to.addingTimeInterval(-t.seconds)
        }
    }

    // MARK: the sound

    private func hear() {
        sound.onText = { [weak self] t in
            guard let self, let w = self.walk else { return }
            w.heard(t, now: self.now)
            self.show()
        }
        sound.onLevel = { [weak self] v in
            guard let self, self.phase == .listening || self.phase == .asking, !self.isSpeaking else { return }
            self.level = v
        }
        sound.onEvent = { [weak self] e in self?.happened(e) }
    }

    private func happened(_ e: StudyWalkSound.Event) {
        guard let w = walk, on else { return }
        switch e {
        case .interrupted: w.pause(.call, now: now)
        case .back(let goOn): if goOn, w.pausedWhy == .call { w.carryOn(now: now) }
        // (silently: it would go on through the phone's own speaker)
        case .unplugged: w.pause(.earphones, now: now)
        case .restarting: w.restarting()
        case .lost(let why): lost(why)
        }
        show()
    }

    private func lost(_ why: String) {
        guard let w = walk, w.phase != .paused || problem != why else { return }
        w.pause(.sound, now: now)
        problem = why
        // (in his pocket he would only hear that it went quiet)
        if RecordingService.shared.active == nil, StudyWalkSound.earphones, UIApplication.shared.applicationState != .active { sound.say([why]) {} }
    }

    private func pressed(_ p: StudyWalkRemote.Press) {
        switch p {
        case .play: if phase == .paused { togglePause() }
        case .pause: if phase != .paused { togglePause() }
        case .toggle: togglePause()
        case .next: skip()
        case .previous: again()
        }
    }

    // MARK: StudyWalkHands

    func say(_ lines: [String], id: Int) {
        sound.say(lines) { [weak self] in
            guard let self, let w = self.walk else { return }
            w.spoke(id, now: self.now)
            self.show()
        }
    }

    func hush() { sound.hush() }
    func fresh() { sound.fresh() }

    func check(_ item: StudyWalk.Item, said: String, id: Int) {
        let args: [(String, JSONValue)] = [("ws", .string(item.ws)), ("lesson", .string(item.lessonID)), ("kind", .string(item.kind)), ("check", .string(item.check)), ("said", .string(said))]
        let folder = self.folder
        // (the walk it belongs to: another may have begun by the time it is checked)
        let w = walk
        checks[id] = Task { @MainActor [weak self] in
            let awake = Awake()
            defer { awake.end() }
            var quick: StudyWalk.Quick?
            var r: StudyWalk.Result?
            if TravelNet.shared.online {
                do {
                    r = try await Self.job("walkCheck", args, folder, seconds: 12).flatMap(StudyWalk.Result.init)
                    if r == nil { quick = TravelNet.shared.online ? .slow : .offline }
                } catch {
                    quick = TravelNet.shared.online ? .failed : .offline
                    if quick == .failed, !"\(error)".hasPrefix("unknown command") { self?.problem = "Claude couldn't check that one, so it was a quick check: \(error)" }
                }
                if r != nil, self?.phase != .paused { self?.problem = "" }
            } else { quick = .offline }
            if Task.isCancelled { return }
            if r == nil { r = (try? await Self.ask("walkRough", args, folder)).flatMap(StudyWalk.Result.init) }
            guard let self, !Task.isCancelled else { return }
            if w === self.walk { self.checks[id] = nil }
            w?.checked(id, r, quick: quick, now: self.now)
            self.show()
        }
    }

    func forget(_ id: Int) { checks.removeValue(forKey: id)?.cancel() }

    func keep(_ record: StudyWalkRecord) {
        let args = record.args(at: String(TimeLog.stamp(Date()).prefix(16)))
        let folder = self.folder
        Task { @MainActor [weak self] in
            let awake = Awake()
            defer { awake.end() }
            do {
                _ = try await Self.ask("markedSave", args, folder)
                AppServices.store.didWrite()
            } catch {
                // (a core without it: not kept, and no word about it)
                if !"\(error)".hasPrefix("unknown command") { self?.problem = "That answer couldn't be kept: \(error)" }
            }
        }
    }

    func more(than keys: [String]) {
        let args = pick(skip: keys), folder = self.folder, mine = turn
        Task { @MainActor [weak self] in
            guard let v = try? await Self.ask("walkPick", args, folder), let self, mine == self.turn else { return }
            self.walk?.add(StudyWalk.Pick(v).items)
        }
    }

    func stopped() {
        clock?.cancel()
        remote.stop()
        sound.stop()
        level = 0
    }

    // MARK: rough checks, checked again

    /// The quick checks made offline are given to Claude now that there is internet, a few at a time, and kept under the same key.
    /// Runs as a walk starts and ends and when the internet comes back; any page may ask for it too.
    func checkRough() {
        guard !StudyWalkDemo.active, !recheck, TravelNet.shared.online else { return }
        recheck = true
        BackendClaude.install()
        let folder = self.folder
        Task { @MainActor [weak self] in
            let awake = Awake()
            defer { awake.end(); self?.recheck = false }
            guard let v = try? await Self.ask("markedList", [("by", .string("rough"))], folder) else { return }
            var wrote = false
            for listed in StudyWalkRecord.Rough.list(v).prefix(12) {
                guard let all = try? await Self.ask("markedGet", listed.get, folder) else { break }
                // (one with no words can't be checked: the rest still can)
                guard let old = listed.whole(all) else { continue }
                // (the first that fails ends it: there will be a next time)
                guard let r = (try? await Self.job("walkCheck", old.check, folder, seconds: 30)).flatMap(StudyWalk.Result.init), !r.rough,
                      (try? await Self.ask("markedSave", old.save(r), folder)) != nil else { break }
                wrote = true
            }
            if wrote { AppServices.store.didWrite() }
        }
    }

    // MARK: the backend

    private struct Args: @unchecked Sendable { let list: [(String, JSONValue)] }
    private struct Value: @unchecked Sendable { let v: JSONValue? }

    /// One command, off the main thread.
    nonisolated private static func ask(_ cmd: String, _ args: [(String, JSONValue)], _ folder: URL) async throws -> JSONValue {
        let a = Args(list: args)
        let v = try await Task.detached(priority: .userInitiated) { Value(v: try SharedBackend.shared.call(cmd, a.list, folder: folder)) }.value
        return v.v ?? .null
    }

    /// A job, given up after `seconds`: nil then.
    nonisolated private static func job(_ cmd: String, _ args: [(String, JSONValue)], _ folder: URL, seconds: Double) async throws -> JSONValue? {
        let a = Args(list: args)
        return try await withThrowingTaskGroup(of: Value.self) { group in
            group.addTask { Value(v: try await SharedBackend.shared.job(cmd, a.list, folder: folder, every: .milliseconds(300))) }
            group.addTask { try await Task.sleep(for: .seconds(seconds)); return Value(v: nil) }
            defer { group.cancelAll() }
            return try await group.next()?.v
        }
    }

    /// Keeps the app running for what is under way when the walk (and with it the sound) ends.
    @MainActor private final class Awake {
        private var id = UIBackgroundTaskIdentifier.invalid
        init() { id = UIApplication.shared.beginBackgroundTask(withName: "study-walk") { [weak self] in MainActor.assumeIsolated { self?.end() } } }
        func end() {
            if id == .invalid { return }
            UIApplication.shared.endBackgroundTask(id)
            id = .invalid
        }
    }

    // MARK: the UI check

    private func startDemo(_ stage: StudyWalkDemo.Stage) {
        let w = StudyWalk(hands: demo)
        walk = w
        if stage != .run && stage != .before {
            StudyWalkDemo.play(w, demo, to: stage)
            show()
            level = phase == .asking || phase == .listening || phase == .telling ? 0.55 : 0
            return
        }
        w.begin(StudyWalkDemo.items, now: now)
        show()
        demoTalk?.cancel()
        demoTalk = Task { @MainActor [weak self] in
            var spokenAt: Double?, checkedAt: Double?, words: [String] = [], key = ""
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(200))
                guard let self, self.walk === w, w.phase != .done else { return }
                let t = self.now
                if let id = self.demo.saying {
                    if let at = spokenAt { if t - at > 1.2 { spokenAt = nil; self.demo.saying = nil; w.spoke(id, now: t) } } else { spokenAt = t }
                } else { spokenAt = nil }
                if let id = self.demo.checking, let item = w.item {
                    if let at = checkedAt { if t - at > 0.8 { checkedAt = nil; self.demo.checking = nil; w.checked(id, StudyWalkDemo.result(item), now: t) } } else { checkedAt = t }
                }
                if w.phase == .listening, let item = w.item {
                    let all = StudyWalkDemo.said(item).split(separator: " ").map(String.init)
                    if key != item.key { key = item.key; words = [] }
                    if words.count < all.count { words.append(all[words.count]); w.heard(words.joined(separator: " "), now: t) }
                }
                w.tick(now: t)
                self.level = w.phase == .listening || w.isSpeaking ? 0.5 : 0
                self.show()
            }
        }
    }
}
