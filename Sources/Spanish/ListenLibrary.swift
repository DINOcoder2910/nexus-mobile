import SwiftUI
import AVFoundation
import NexusCore

/// Spanish › Listening (IB ab initio Paper 2), without its screens: the papers as the laptop's backend running here gives them
/// (`spanishListen…`, nexus desktop/backend/src/spanishlisten.rs), the voice that reads a paper, and the sitting under way. The
/// phases, the answers and the choice of voices are NexusCore's `ListenRun`.
@MainActor
@Observable
final class ListenLibrary {
    static let shared = ListenLibrary()

    /// `spanishListen`'s answer per subject
    var homes: [String: JSONValue] = [:]
    /// subjects a paper is being written for
    var making: Set<String> = []
    var problem: String?

    /// `classes/spanish-ab/study/spanish/listening`
    static func base(_ w: Workstream) -> String { w.folder + "/study/spanish/listening" }

    static func words(_ error: Error) -> String {
        let s = (error as? SharedBackend.Failure)?.description ?? error.localizedDescription
        if s.hasPrefix("unknown command") { return "This version of Nexus can't do listening papers yet. They come with its next update." }
        return s
    }

    func load(_ store: NexusStore, _ id: String) async {
        do {
            homes[id] = try await OralLivePage.call("spanishListen", [("id", .string(id))], folder: store.folder)
        } catch {
            if homes[id] == nil { homes[id] = .object([("error", .string(Self.words(error)))]) }
        }
    }

    /// Claude writes a paper (about a minute); it goes on when the page is left.
    func make(_ store: NexusStore, _ w: Workstream, kind: String, theme: String) {
        guard !making.contains(w.id) else { return }
        BackendClaude.install()
        making.insert(w.id)
        Task {
            do {
                var args: [(String, JSONValue)] = [("id", .string(w.id)), ("kind", .string(kind))]
                if !theme.isEmpty { args.append(("theme", .string(theme))) }
                let v = try await OralLivePage.job("spanishListenMake", args, folder: store.folder)
                if let p = v["paper"]?.string { store.didWrite(touched: [Self.base(w) + "/" + p]) }
            } catch { problem = Self.words(error) }
            making.remove(w.id)
            await load(store, w.id)
        }
    }

    func drop(_ store: NexusStore, _ w: Workstream, paper: String, title: String) {
        let args: [(String, JSONValue)] = [("id", .string(w.id)), ("paper", .string(paper))]
        let path = Self.base(w) + "/" + paper
        Task {
            do {
                _ = try await OralLivePage.call("spanishListenDrop", args, folder: store.folder)
                store.didWrite(touched: [path])
                store.toast = .init(message: "Deleted “\(title)”", action: .init(label: "Undo", testId: "listen-undo", run: {
                    Task {
                        do {
                            _ = try await OralLivePage.call("spanishListenDrop", args + [("undo", .bool(true))], folder: store.folder)
                            store.didWrite(touched: [path])
                        } catch { self.problem = Self.words(error) }
                        await self.load(store, w.id)
                    }
                }))
            } catch { problem = Self.words(error) }
            await load(store, w.id)
        }
    }
}

/// The device's Spanish voices, reading a paper line by line.
@MainActor
final class ListenVoice: NSObject, AVSpeechSynthesizerDelegate {
    static let shared = ListenVoice()
    private let synth = AVSpeechSynthesizer()
    private var waiting: (key: ObjectIdentifier, done: CheckedContinuation<Bool, Never>)?
    private var said: AVSpeechUtterance?
    private var known: [ListenRun.Voice]?

    override init() {
        super.init()
        synth.delegate = self
        synth.usesApplicationAudioSession = true
    }

    /// The Spanish voices installed (listing them is slow, so off the main thread and once).
    func voices() async -> [ListenRun.Voice] {
        if let known { return known }
        let found = await Task.detached(priority: .userInitiated) { () -> [ListenRun.Voice] in
            AVSpeechSynthesisVoice.speechVoices().compactMap { v -> ListenRun.Voice? in
                guard v.language.hasPrefix("es"), !v.voiceTraits.contains(.isNoveltyVoice), !v.identifier.contains("eloquence") else { return nil }
                let gender = v.gender == .female ? "f" : v.gender == .male ? "m" : ""
                let quality = v.quality == .premium ? 3 : v.quality == .enhanced ? 2 : 1
                return ListenRun.Voice(id: v.identifier, language: v.language, gender: gender, quality: quality)
            }
        }.value
        known = found
        return found
    }

    /// Says a line; true when it was said to its end, false when it was cut off.
    func say(_ text: String, _ cast: ListenRun.Said?, speed: Double) async -> Bool {
        stop()
        if SpanishDemo.active {
            try? await Task.sleep(for: .milliseconds(700))
            return !Task.isCancelled
        }
        Audio.prepareForSpeaking()
        let u = AVSpeechUtterance(string: text)
        u.voice = cast?.voice.flatMap { AVSpeechSynthesisVoice(identifier: $0) } ?? AVSpeechSynthesisVoice(language: "es-ES")
        u.pitchMultiplier = Float(cast?.pitch ?? 1)
        u.rate = AVSpeechUtteranceDefaultSpeechRate * Float(speed)
        u.postUtteranceDelay = 0.3
        said = u
        return await withCheckedContinuation { (c: CheckedContinuation<Bool, Never>) in
            waiting = (ObjectIdentifier(u), c)
            synth.speak(u)
        }
    }

    func stop() {
        if synth.isSpeaking || synth.isPaused { synth.stopSpeaking(at: .immediate) }
        finish(nil, false)
    }

    /// Back from a call or another app that took the sound: a line left hanging is given up, for the sitting to say again.
    func wake() {
        if synth.isPaused { synth.continueSpeaking() } else if !synth.isSpeaking { finish(nil, false) }
    }

    private func finish(_ key: ObjectIdentifier?, _ whole: Bool) {
        guard let w = waiting, key == nil || key == w.key else { return }
        waiting = nil
        said = nil
        w.done.resume(returning: whole)
    }

    nonisolated func speechSynthesizer(_ s: AVSpeechSynthesizer, didFinish u: AVSpeechUtterance) {
        let key = ObjectIdentifier(u)
        Task { @MainActor in self.finish(key, true) }
    }

    nonisolated func speechSynthesizer(_ s: AVSpeechSynthesizer, didCancel u: AVSpeechUtterance) {
        let key = ObjectIdentifier(u)
        Task { @MainActor in self.finish(key, false) }
    }
}

/// One paper on this device: how to sit it, the sitting under way, its marking and its result. An exam goes on while you look
/// elsewhere (the sidebar's Running now row brings you back to its Study page); the answers are kept on the device as they are typed.
@MainActor
@Observable
final class ListenSitting {
    enum Phase: Equatable { case loading, start, sitting, marking, result, failed(String) }
    struct Spot: Equatable { var text: Int; var line: Int }

    static var kept: [String: ListenSitting] = [:]
    static func take(_ workstreamId: String, _ paper: String) -> ListenSitting {
        let key = workstreamId + "|" + paper
        if let s = kept[key] { return s }
        let s = ListenSitting(workstreamId: workstreamId, paperId: paper)
        kept[key] = s
        return s
    }
    /// the exam under way, if any: two voices at once would spoil both
    static var running: ListenSitting? { kept.values.first { $0.phase == .sitting && $0.run?.exam == true } }

    static func key(_ workstreamId: String, _ paper: String) -> String { "listenSitting:" + workstreamId + ":" + paper }
    static func saved(_ workstreamId: String, _ paper: String) -> ListenRun? {
        UserDefaults.standard.data(forKey: key(workstreamId, paper)).flatMap { try? JSONDecoder().decode(ListenRun.self, from: $0) }
    }

    let workstreamId: String
    let paperId: String
    var phase: Phase = .loading { didSet { report() } }
    /// to sit (no answers in it)
    var paper: ListenPaper?
    /// with its answers, once an attempt is shown
    var solved: ListenPaper?
    var attempt: ListenPaper.Attempt?
    var tries: [JSONValue] = []
    var run: ListenRun?
    /// the line being said now
    var saying: Spot?
    var problem: String?
    @ObservationIgnored var visible = false
    @ObservationIgnored private var spent: Double = 0
    @ObservationIgnored private var beat: Task<Void, Never>?
    @ObservationIgnored private var talk: Task<Void, Never>?
    @ObservationIgnored private var voices: [ListenRun.Voice] = []

    init(workstreamId: String, paperId: String) {
        self.workstreamId = workstreamId
        self.paperId = paperId
    }

    private var now: Double { Date().timeIntervalSince1970 }
    private var args: [(String, JSONValue)] { [("id", .string(workstreamId)), ("paper", .string(paperId))] }

    // MARK: loading

    func load(_ store: NexusStore) async {
        voices = await ListenVoice.shared.voices()
        do {
            let v = try await OralLivePage.call("spanishListenOne", args, folder: store.folder)
            guard let p = ListenPaper(v["paper"]) else { phase = .failed("This paper could not be read."); return }
            paper = p
            tries = v["attempts"]?.array ?? []
            if phase == .loading { phase = .start }
        } catch {
            if phase == .loading { phase = .failed(ListenLibrary.words(error)) }
        }
    }

    func show(_ store: NexusStore, attempt stamp: String) async {
        hush()
        do {
            let v = try await OralLivePage.call("spanishListenOne", args + [("attempt", .string(stamp))], folder: store.folder)
            guard let p = ListenPaper(v["paper"]), let a = ListenPaper.Attempt(v["attempt"]) else { problem = "This try could not be read."; phase = .start; return }
            solved = p
            attempt = a
            tries = v["attempts"]?.array ?? tries
            phase = .result
        } catch {
            problem = ListenLibrary.words(error)
            phase = .start
        }
    }

    // MARK: sitting it

    var left: ListenRun? { run == nil ? Self.saved(workstreamId, paperId) : run }

    func begin(exam: Bool) {
        guard let p = paper, free() else { return }
        hush()
        run = ListenRun(paper: paperId, exam: exam, lines: p.texts.map(\.lines.count), now: now)
        spent = 0
        phase = .sitting
        keep()
        start()
    }

    func carryOn() {
        guard let r = left, let p = paper, free() else { return }
        // (a paper changed by hand since then starts anew)
        guard r.lines == p.texts.map(\.lines.count) else { begin(exam: r.exam); return }
        hush()
        run = r
        spent = r.spent
        phase = .sitting
        start()
    }

    private func free() -> Bool {
        if let other = Self.running, other !== self {
            problem = "Another listening exam is going on. Finish it or stop it first."
            return false
        }
        return true
    }

    /// The page is on screen: practice counts its time only then.
    func appeared() {
        visible = true
        if phase == .sitting { start() }
    }

    func disappeared() {
        visible = false
        if run?.exam != true || phase != .sitting { hush() }
        keep()
    }

    private func start() {
        guard beat == nil else { return }
        beat = Task { [weak self] in
            var last = Date()
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(250))
                guard let self, !Task.isCancelled else { return }
                let at = Date()
                // (a device that slept is not counted)
                self.spent += min(at.timeIntervalSince(last), 2)
                last = at
                guard self.pulse() else { self.beat = nil; return }
            }
        }
    }

    /// Four times a second: a reading time or a pause that is over goes on, and a line due is said. False when there is nothing to do.
    private func pulse() -> Bool {
        guard phase == .sitting, var r = run, r.exam || visible else { return false }
        guard r.exam else { return true }
        if r.tick(now: now) { change(r) }
        if case .play = r.step, r.toSay == nil { r.said(now: now); change(r) }
        if let s = r.toSay, talk == nil {
            talk = Task { [weak self] in
                guard let self else { return }
                let whole = await self.say(s.text, s.line, in: self.paper, speed: 1)
                if whole, var next = self.run, self.phase == .sitting {
                    next.said(now: self.now)
                    self.change(next)
                } else if !Task.isCancelled {
                    try? await Task.sleep(for: .milliseconds(500))
                }
                if !Task.isCancelled { self.talk = nil }
            }
        }
        return true
    }

    private func say(_ text: Int, _ line: Int, in p: ListenPaper?, speed: Double) async -> Bool {
        guard let part = p?.texts[safe: text], let l = part.lines[safe: line] else { return true }
        saying = Spot(text: text, line: line)
        let cast = ListenRun.cast(part.speakers, voices)
        let whole = await ListenVoice.shared.say(l.text, cast[l.who], speed: speed)
        if saying == Spot(text: text, line: line) { saying = nil }
        return whole
    }

    private func change(_ r: ListenRun) {
        run = r
        keep()
        report()
    }

    /// "Go on": the reading time or the pause is skipped.
    func goOn() {
        guard var r = run, r.canGoOn else { return }
        r.advance(now: now)
        change(r)
    }

    /// Changes to the answers, the text open, the speed and the words, kept at once.
    func edit(_ f: (inout ListenRun) -> Void) {
        guard var r = run else { return }
        f(&r)
        run = r
        keep()
    }

    private func keep() {
        guard var r = run, phase == .sitting else { return }
        r.spent = spent
        if let d = try? JSONEncoder().encode(r) { UserDefaults.standard.set(d, forKey: Self.key(workstreamId, paperId)) }
    }

    private func forget() {
        run = nil
        UserDefaults.standard.removeObject(forKey: Self.key(workstreamId, paperId))
    }

    // MARK: practice and the result: play, pause, any line again

    func play(_ text: Int, from line: Int, only: Bool = false, in p: ListenPaper?) {
        guard let part = p?.texts[safe: text] else { return }
        guard Self.running == nil else { problem = "A listening exam is going on. Finish it or stop it first."; return }
        hush()
        let end = only ? line + 1 : part.lines.count
        let first = line < part.lines.count ? line : 0
        talk = Task { [weak self] in
            var i = first
            while i < end {
                guard let self, !Task.isCancelled else { return }
                let at = i
                self.edit { $0.line = at }
                guard await self.say(text, i, in: p, speed: self.phase == .sitting ? self.run?.speed ?? 1 : 1) else { return }
                i += 1
            }
            guard let self, !Task.isCancelled else { return }
            if !only { self.edit { $0.line = 0 } }
            self.talk = nil
        }
    }

    /// Stops what is being said.
    func hush() {
        talk?.cancel()
        talk = nil
        ListenVoice.shared.stop()
        saying = nil
    }

    // MARK: the end

    /// Stopped without marks: the answers go.
    func quit() {
        hush()
        beat?.cancel(); beat = nil
        forget()
        phase = .start
    }

    func again() {
        hush()
        attempt = nil
        solved = nil
        phase = .start
    }

    func handIn(_ store: NexusStore) {
        guard let p = paper, let r = run, let w = store.workstream(workstreamId) else { return }
        hush()
        beat?.cancel(); beat = nil
        keep()
        BackendClaude.install()
        var sent = r
        sent.spent = spent
        phase = .marking
        let ask = args + [("mode", .string(r.exam ? "exam" : "practice")), ("minutes", .number(Double(sent.minutes))), ("answers", sent.sent(p))]
        let path = ListenLibrary.base(w) + "/" + paperId
        Task {
            do {
                let v = try await OralLivePage.job("spanishListenMark", ask, folder: store.folder)
                forget()
                store.didWrite(touched: [path])
                await show(store, attempt: v["attempt"]?.string ?? "")
                await ListenLibrary.shared.load(store, workstreamId)
            } catch {
                problem = ListenLibrary.words(error)
                phase = .start
            }
        }
    }

    /// "That should count" on a written answer, with Undo.
    func count(_ store: NexusStore, _ item: ListenPaper.Item) {
        guard let m = attempt?.marks[item.n] else { return }
        set(store, item.n, got: m.max, by: "you") {
            store.toast = .init(message: "Counted answer \(item.n)", action: .init(label: "Undo", testId: "listen-count-undo", run: {
                self.set(store, item.n, got: m.got, by: m.by) {}
            }))
        }
    }

    private func set(_ store: NexusStore, _ n: Int, got: Int, by: String, then: @escaping @MainActor () -> Void) {
        guard let a = attempt, let w = store.workstream(workstreamId) else { return }
        let ask = args + [("attempt", .string(a.stamp)), ("n", .number(Double(n))), ("got", .number(Double(got))), ("by", .string(by))]
        let path = ListenLibrary.base(w) + "/" + paperId + "/attempts/" + a.stamp + ".yaml"
        Task {
            do {
                let v = try await OralLivePage.call("spanishListenSet", ask, folder: store.folder)
                store.didWrite(touched: [path])
                if attempt?.stamp == a.stamp, let changed = ListenPaper.Attempt(v) { attempt = changed }
                then()
                await ListenLibrary.shared.load(store, workstreamId)
            } catch { problem = ListenLibrary.words(error) }
        }
    }

    /// The sidebar's Running now row, and the screen kept on, while an exam goes on.
    private func report() {
        let key = "listen:" + workstreamId + ":" + paperId
        guard phase == .sitting, let r = run, r.exam else {
            if RunningNow.shared.runs.contains(where: { $0.id == key }) {
                RunningNow.shared.clear(key)
                UIApplication.shared.isIdleTimerDisabled = false
            }
            return
        }
        UIApplication.shared.isIdleTimerDisabled = true
        let until = r.ends.map { Date(timeIntervalSince1970: $0) }
        RunningNow.shared.put(.init(id: key, label: "Spanish listening", detail: r.label(paper?.texts.map(\.letter) ?? []), until: until, since: nil, screen: .studyPage(workstreamId)))
    }
}

extension Array {
    fileprivate subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil }
}
