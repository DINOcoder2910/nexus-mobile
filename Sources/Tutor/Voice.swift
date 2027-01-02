import AVFoundation
import NaturalLanguage
import Speech
import NexusCore
import UIKit

/// The iPad's voices: Apple's, free and offline. Settings › Tutor › Voice keeps a voice for English and one for Spanish (any accent
/// the iPad has), and a speed. The tutor and Read aloud both speak through `Speaker.shared`, which picks the voice by the language of
/// each sentence, so a Spanish example inside an English answer is said in Spanish.
enum Voices {
    static let englishKey = "voiceEnglish", spanishKey = "voiceSpanish", rateKey = "voiceRate", listenKey = "tutorListen"

    struct Option: Identifiable, Hashable {
        var id: String
        var name: String
        var language: String
        /// "United States", "Mexico"...
        var accent: String
        /// Default, Enhanced, Premium.
        var quality: String
        var rank: Int
    }

    /// Every voice the iPad has for a language ("en", "es"), best first within each accent; novelty and eloquence voices left out.
    static func options(_ lang: String) -> [Option] {
        let here = Locale.current
        return AVSpeechSynthesisVoice.speechVoices().filter { $0.language.hasPrefix(lang + "-") || $0.language == lang }.compactMap { v in
            if v.voiceTraits.contains(.isNoveltyVoice) { return nil }
            if v.identifier.contains("eloquence") { return nil }
            let region = v.language.split(separator: "-").dropFirst().first.map(String.init) ?? ""
            let accent = here.localizedString(forRegionCode: region) ?? region
            let q: (String, Int) = v.quality == .premium ? ("Premium", 3) : v.quality == .enhanced ? ("Enhanced", 2) : ("Default", 1)
            return Option(id: v.identifier, name: v.name, language: v.language, accent: accent, quality: q.0, rank: q.1)
        }.sorted { ($0.accent, -$0.rank, $0.name) < ($1.accent, -$1.rank, $1.name) }
    }

    /// The chosen voice for a language, or the iPad's best for it (US English, Spain's Spanish first).
    static func voice(_ lang: String) -> AVSpeechSynthesisVoice? {
        let key = lang == "es" ? spanishKey : englishKey
        if let id = UserDefaults.standard.string(forKey: key), let v = AVSpeechSynthesisVoice(identifier: id) { return v }
        let all = options(lang)
        let want = lang == "es" ? "es-ES" : "en-US"
        let best = all.filter { $0.language == want }.max { $0.rank < $1.rank } ?? all.max { $0.rank < $1.rank }
        return best.flatMap { AVSpeechSynthesisVoice(identifier: $0.id) } ?? AVSpeechSynthesisVoice(language: want)
    }

    /// 0.35 (slow) ... 0.65 (fast); Apple's normal is 0.5.
    static var rate: Float {
        get { let r = UserDefaults.standard.float(forKey: rateKey); return r > 0 ? r : AVSpeechUtteranceDefaultSpeechRate }
        set { UserDefaults.standard.set(newValue, forKey: rateKey) }
    }

    /// "en" or "es" for a sentence (English when unsure).
    static func language(of text: String) -> String {
        let r = NLLanguageRecognizer()
        r.languageConstraints = [.english, .spanish]
        r.processString(text)
        guard let (lang, p) = r.languageHypotheses(withMaximum: 1).first else { return "en" }
        return lang == .spanish && p > 0.7 ? "es" : "en"
    }

    /// The language the tutor listens in: the iPad's own, unless Settings says otherwise.
    static var listenLocale: Locale {
        if let id = UserDefaults.standard.string(forKey: listenKey), !id.isEmpty { return Locale(identifier: id) }
        return Locale.current
    }
}

/// Says sentences one after another. `say` returns once that sentence starts being spoken (so a drawing goes with it); `onWord` gives
/// the range of the word being said (Read aloud highlights it).
@MainActor
final class Speaker: NSObject, AVSpeechSynthesizerDelegate {
    static let shared = Speaker()
    let synth = AVSpeechSynthesizer()
    private var started: [ObjectIdentifier: CheckedContinuation<Void, Never>] = [:]
    private var finished: [CheckedContinuation<Void, Never>] = []
    var onWord: ((NSRange, AVSpeechUtterance) -> Void)?
    var onFinish: ((AVSpeechUtterance) -> Void)?

    override init() {
        super.init()
        synth.delegate = self
        synth.usesApplicationAudioSession = true
    }

    var speaking: Bool { synth.isSpeaking }

    func utterance(_ text: String, lang: String? = nil) -> AVSpeechUtterance {
        let u = AVSpeechUtterance(string: text)
        u.voice = Voices.voice(lang ?? Voices.language(of: text))
        u.rate = Voices.rate
        u.postUtteranceDelay = 0.05
        return u
    }

    /// Queues a sentence; returns when it starts.
    func say(_ text: String, lang: String? = nil) async {
        Audio.prepareForSpeaking()
        let u = utterance(text, lang: lang)
        await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
            started[ObjectIdentifier(u)] = c
            queued.append((u, text, lang))
            synth.speak(u)
        }
    }

    // MARK: the tutor strip's Pause, Back and Next (the laptop's bar)

    /// The tutor's sentences: queued (not started yet), the one being said, the one said last.
    private var queued: [(u: AVSpeechUtterance, text: String, lang: String?)] = []
    private var current: (u: AVSpeechUtterance, text: String, lang: String?)?
    private var last: (text: String, lang: String?)?
    /// Called with a sentence said again after Back (nothing waits on it; the strip shows it).
    var onAgain: ((String) -> Void)?
    private var again = Set<ObjectIdentifier>()

    var paused: Bool { synth.isPaused }
    func pause(_ on: Bool) {
        if on { synth.pauseSpeaking(at: .immediate) } else { synth.continueSpeaking() }
    }

    /// Next: the sentence being said ends now and the next one starts.
    @discardableResult
    func skip() -> Bool {
        guard let now = current else { return false }
        last = (now.text, now.lang)
        current = nil
        requeue(again: nil)
        return true
    }

    /// Back: the sentence said before is said again, then the one being said from its start.
    @discardableResult
    func back() -> Bool {
        let cur: (text: String, lang: String?)? = current.map { (text: $0.text, lang: $0.lang) }
        guard let prev = last ?? cur else { return false }
        let redo = current
        current = nil
        requeue(again: prev, redo: redo)
        return true
    }

    /// Stops the synthesizer and speaks again: (a sentence said again), (the one being said), then the queued ones, which keep their
    /// waiting turns (each queued sentence's "started" moves to its new utterance).
    private func requeue(again prev: (text: String, lang: String?)?, redo: (u: AVSpeechUtterance, text: String, lang: String?)? = nil) {
        let rest = queued
        var moved: [(AVSpeechUtterance, CheckedContinuation<Void, Never>?)] = []
        var next: [(u: AVSpeechUtterance, text: String, lang: String?)] = []
        for q in ([redo].compactMap { $0 } + rest) {
            let u = utterance(q.text, lang: q.lang)
            moved.append((u, started.removeValue(forKey: ObjectIdentifier(q.u))))
            next.append((u, q.text, q.lang))
        }
        synth.stopSpeaking(at: .immediate)
        queued = next
        if let prev {
            let u = utterance(prev.text, lang: prev.lang)
            again.insert(ObjectIdentifier(u))
            synth.speak(u)
        }
        for (u, c) in moved { if let c { started[ObjectIdentifier(u)] = c }; synth.speak(u) }
    }

    /// Speaks a whole text now (Read aloud), replacing whatever was being said.
    @discardableResult
    func read(_ text: String, lang: String? = nil) -> AVSpeechUtterance {
        stop()
        Audio.prepareForSpeaking()
        let u = utterance(text, lang: lang)
        synth.speak(u)
        return u
    }

    /// Returns when nothing is left to say.
    func untilDone() async {
        guard synth.isSpeaking else { return }
        await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in finished.append(c) }
    }

    func stop() {
        if synth.isPaused { synth.continueSpeaking() }
        synth.stopSpeaking(at: .immediate)
        queued = []; current = nil
        release()
    }

    private func release() {
        for c in started.values { c.resume() }
        started = [:]
        for c in finished { c.resume() }
        finished = []
    }

    nonisolated func speechSynthesizer(_ s: AVSpeechSynthesizer, didStart u: AVSpeechUtterance) {
        let key = ObjectIdentifier(u)
        Task { @MainActor in
            if self.again.remove(key) != nil { self.onAgain?(u.speechString); return }
            if let i = self.queued.firstIndex(where: { ObjectIdentifier($0.u) == key }) { self.current = self.queued.remove(at: i) }
            self.started.removeValue(forKey: key)?.resume()
        }
    }

    nonisolated func speechSynthesizer(_ s: AVSpeechSynthesizer, willSpeakRangeOfSpeechString range: NSRange, utterance u: AVSpeechUtterance) {
        Task { @MainActor in self.onWord?(range, u) }
    }

    nonisolated func speechSynthesizer(_ s: AVSpeechSynthesizer, didFinish u: AVSpeechUtterance) {
        let key = ObjectIdentifier(u)
        Task { @MainActor in
            if let c = self.current, ObjectIdentifier(c.u) == key { self.last = (c.text, c.lang); self.current = nil }
            self.started.removeValue(forKey: key)?.resume()
            self.onFinish?(u)
            if !self.synth.isSpeaking { for c in self.finished { c.resume() }; self.finished = [] }
        }
    }

    nonisolated func speechSynthesizer(_ s: AVSpeechSynthesizer, didCancel u: AVSpeechUtterance) {
        let key = ObjectIdentifier(u)
        Task { @MainActor in
            self.started.removeValue(forKey: key)?.resume()
            self.onFinish?(u)
            if !self.synth.isSpeaking { for c in self.finished { c.resume() }; self.finished = [] }
        }
    }
}

/// The audio session, shared by speaking, listening and recording a class: play and record at once, through the speaker.
enum Audio {
    static func prepareForSpeaking() { configure() }

    static func configure() {
        let s = AVAudioSession.sharedInstance()
        if s.category != .playAndRecord {
            try? s.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker, .allowBluetoothA2DP, .allowBluetooth, .mixWithOthers])
        }
        try? s.setActive(true)
    }

    static func askMicrophone() async -> Bool {
        await withCheckedContinuation { c in AVAudioApplication.requestRecordPermission { c.resume(returning: $0) } }
    }
}

/// Hearing the question: Apple's speech recognition on the iPad (offline when the iPad has the language), while the button is held
/// or until it is tapped again. The recogniser starts its text over after a pause (and can stop on its own after a long one), so what
/// you say is kept whole by `SpeechJoin`, and a recogniser that stops while you are still talking is replaced by a new one (Nov 16:
/// pausing and talking on used to lose everything said before the pause).
@MainActor
final class Listener {
    /// The request the microphone feeds, swapped when the recogniser is restarted part way (the tap runs on the audio thread).
    private final class Feed: @unchecked Sendable {
        private let lock = NSLock()
        private var request: SFSpeechAudioBufferRecognitionRequest?
        func set(_ r: SFSpeechAudioBufferRecognitionRequest?) { lock.lock(); request = r; lock.unlock() }
        func append(_ b: AVAudioPCMBuffer) { lock.lock(); let r = request; lock.unlock(); r?.append(b); measure(b) }

        /// told ten times a second how loud it is, 0...1 (on the audio thread)
        var onLevel: (@Sendable (Double) -> Void)?
        private var levelAt = 0.0
        private func measure(_ b: AVAudioPCMBuffer) {
            guard let onLevel, let c = b.floatChannelData?[0], b.frameLength > 0 else { return }
            let now = ProcessInfo.processInfo.systemUptime
            if now - levelAt < 0.1 { return }
            levelAt = now
            var sum: Float = 0
            let n = Int(b.frameLength)
            for i in 0..<n { sum += c[i] * c[i] }
            let db = 10 * log10(max(sum / Float(n), 1e-10))
            onLevel(Double(max(0, min(1, (db + 50) / 40))))
        }
    }

    private var engine = AVAudioEngine()
    private let feed = Feed()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var recognizer: SFSpeechRecognizer?
    private var join = SpeechJoin()
    /// Between start and stop / cancel.
    private var listening = false
    /// Each recognition task's number: a replaced or finished task's late results are dropped.
    private var gen = 0
    private var restarts = 0
    private var taskStarted = Date()
    private var done: CheckedContinuation<String, Never>?
    private var demo: Task<Void, Never>?
    var onPartial: ((String) -> Void)?
    /// One thing listens at a time: who has the microphone, told (else cancelled) when another starts.
    private static weak var holder: Listener?
    var onTaken: (() -> Void)?
    /// Apple's recogniser stopped and isn't started again: the microphone is on but nothing is written down any more.
    var onGaveUp: (() -> Void)?
    /// The language to listen in; nil: the tutor's (Settings › Tutor). Speak live listens in Spanish.
    var locale: Locale?
    /// How loud the microphone is, 0...1, ten times a second (set before `start`).
    var onLevel: ((Double) -> Void)?

    static func ask() async -> String? {
        if TutorDemo.active { return nil }
        let speech: SFSpeechRecognizerAuthorizationStatus = await withCheckedContinuation { c in SFSpeechRecognizer.requestAuthorization { c.resume(returning: $0) } }
        guard speech == .authorized else { return "Nexus isn't allowed to use speech recognition. Turn it on in iPad Settings › Nexus." }
        guard await Audio.askMicrophone() else { return "Nexus isn't allowed to use the microphone. Turn it on in iPad Settings › Nexus." }
        return nil
    }

    /// Starts listening; nil, or why it can't.
    func start() -> String? {
        join = SpeechJoin()
        restarts = 0
        if let h = Self.holder, h !== self, h.listening { if let taken = h.onTaken { taken() } else { h.cancel() } }
        Self.holder = self
        if TutorDemo.active { startDemo(); return nil }
        guard let r = SFSpeechRecognizer(locale: locale ?? Voices.listenLocale) ?? SFSpeechRecognizer(), r.isAvailable else {
            return "Speech recognition isn't available right now."
        }
        recognizer = r
        Audio.configure()
        if onLevel != nil { feed.onLevel = { [weak self] v in Task { @MainActor in self?.onLevel?(v) } } }
        if let why = open() { return why }
        listening = true
        return nil
    }

    /// The engine with the microphone's tap, and a recogniser fed by it.
    private func open() -> String? {
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0 else { return "No microphone found." }
        input.removeTap(onBus: 0)
        let feed = self.feed
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { buf, _ in feed.append(buf) }
        begin()
        engine.prepare()
        do { try engine.start() } catch {
            input.removeTap(onBus: 0)
            task?.cancel()
            finish()
            return "The microphone couldn't start: \(error.localizedDescription)"
        }
        return nil
    }

    /// The microphone is really running: iOS stops the engine for a call, and when earphones come or go.
    var running: Bool { demo != nil || engine.isRunning }

    /// Starts a stopped engine again with the microphone there is now (Study walk). What was heard so far is gone: a new text begins.
    /// A new engine, since the old one keeps the sound format of the microphone that went away.
    func reopen() -> String? {
        guard listening, demo == nil else { return nil }
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
        let old = task
        finish()
        old?.cancel()
        join = SpeechJoin()
        restarts = 0
        engine = AVAudioEngine()
        return open()
    }

    /// A recognition request and task: at the start, and again when the recogniser stops on its own while you are still talking.
    private func begin() {
        guard let r = recognizer else { return }
        let req = SFSpeechAudioBufferRecognitionRequest()
        req.shouldReportPartialResults = true
        if r.supportsOnDeviceRecognition { req.requiresOnDeviceRecognition = true }
        req.addsPunctuation = true
        request = req
        feed.set(req)
        gen += 1
        let g = gen
        taskStarted = Date()
        task = r.recognitionTask(with: req) { [weak self] result, error in
            let text = result?.bestTranscription.formattedString ?? ""
            let start = result?.bestTranscription.segments.first?.timestamp
            let ended = result?.speechRecognitionMetadata != nil // (the recogniser's mark for the end of a stretch of speech)
            let final = result?.isFinal == true || error != nil
            Task { @MainActor in self?.heard(g, text, start: start, ended: ended || final, final: final) }
        }
    }

    private func heard(_ g: Int, _ text: String, start: Double?, ended: Bool, final: Bool) {
        guard g == gen else { return }
        let before = join.text
        let all = join.update(text, start: start, ended: ended)
        if all != before, !all.isEmpty { onPartial?(all) }
        guard final else { return }
        if listening && done == nil {
            // it stopped on its own (a long pause, an error) while you are still talking: carry on with a new one, unless it keeps
            // stopping at once (then the microphone stays on and what was heard is kept)
            if restarts < 30, Date().timeIntervalSince(taskStarted) > 1 {
                restarts += 1
                begin()
            } else {
                task = nil
                request = nil
                feed.set(nil)
                onGaveUp?()
            }
        } else {
            finish()
        }
    }

    /// The words so far, with the microphone kept on: what is said from now on starts a new stretch (Speak live's Keep listening).
    func cut() -> String {
        let words = join.text
        join = SpeechJoin()
        if TutorDemo.active || !listening { return words }
        restarts = 0
        let old = task
        request?.endAudio()
        begin()
        old?.cancel()
        return words
    }

    /// Whether a recogniser is at work (one that keeps failing is given up on, and `cut` starts a new one).
    var hearing: Bool { demo != nil || task != nil }

    /// Stops and returns what was heard (waits briefly for the last words).
    func stop() async -> String {
        listening = false
        if demo != nil { demo?.cancel(); demo = nil; return join.text }
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
        guard let req = request else { finish(); return join.text }
        req.endAudio()
        return await withCheckedContinuation { (c: CheckedContinuation<String, Never>) in
            done = c
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 1_500_000_000)
                self.finish()
            }
        }
    }

    func cancel() {
        listening = false
        if demo != nil { demo?.cancel(); demo = nil; return }
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
        task?.cancel()
        finish()
    }

    private func finish() {
        gen += 1
        task = nil
        request = nil
        feed.set(nil)
        if let d = done { done = nil; d.resume(returning: join.text) }
    }

    /// The UI check's listening (-NexusTutorDemo): the recogniser's results for a question with a pause in it, starting over after
    /// the pause as the real one does, through the same joining.
    private func startDemo() {
        listening = true
        demo = Task { @MainActor [weak self] in
            for (wait, words) in TutorDemo.heard {
                try? await Task.sleep(for: .milliseconds(wait))
                guard let self, !Task.isCancelled else { return }
                self.heard(self.gen, words, start: nil, ended: false, final: false)
            }
        }
    }
}
