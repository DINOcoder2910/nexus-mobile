import AVFoundation
import Observation
import Speech
import NexusCore

/// Travel's voice: the other language said aloud. (The tutor's Speaker knows English and Spanish voices only.)
@MainActor
final class TravelSpeaker {
    static let shared = TravelSpeaker()
    private lazy var synth = AVSpeechSynthesizer()

    /// Says it at once, over whatever it was saying; why it can't, or nil.
    @discardableResult
    func say(_ text: String, _ lang: String) -> String? {
        if TestHooks.travelCheck { return nil }
        stop()
        guard let voice = AVSpeechSynthesisVoice(language: TravelWords.spoken(lang)) else {
            return "This \(Device.isPhone ? "iPhone" : "iPad") has no voice for \(PhraseTranslation.name(lang)). Add one in Settings › Accessibility › Spoken Content › Voices, or press Show."
        }
        Audio.prepareForSpeaking()
        let u = AVSpeechUtterance(string: text)
        u.voice = voice
        u.rate = AVSpeechUtteranceDefaultSpeechRate * 0.92
        synth.speak(u)
        return nil
    }

    func stop() {
        if TestHooks.travelCheck { return }
        if synth.isSpeaking { synth.stopSpeaking(at: .immediate) }
    }
}

/// Travel's ear: one language at a time, on this device when it can. Stops by itself after a silence, or on a second press; the words
/// show as they are heard (`heard`) and come whole to `done`.
@MainActor
@Observable
final class TravelEar {
    struct Problem: Equatable {
        var text: String
        /// turned off in Settings: a way there
        var settings = false
    }

    /// the language it listens in
    private(set) var on: String?
    private(set) var heard = ""
    var problem: Problem?
    @ObservationIgnored private var listener: Listener?
    @ObservationIgnored private var watching: Task<Void, Never>?
    @ObservationIgnored private var last = Date()
    @ObservationIgnored private var ending = false
    /// goes up with every start and stop: an answer to an older one is dropped
    @ObservationIgnored private var turn = 0
    @ObservationIgnored private var done: ((String, String) -> Void)?

    /// The microphone's button: starts, or ends what it hears now.
    func press(_ lang: String, done: @escaping (_ words: String, _ lang: String) -> Void) {
        if on == lang { Task { await finish() }; return }
        cancel()
        self.done = done
        Task { await start(lang) }
    }

    private func start(_ lang: String) async {
        turn += 1
        let mine = turn
        problem = nil
        heard = ""
        TravelSpeaker.shared.stop()
        on = lang
        if TestHooks.travelCheck { await pretend(lang, mine); return }
        let name = PhraseTranslation.name(lang), device = Device.isPhone ? "iPhone" : "iPad"
        if RecordingService.shared.isRecording { fail("Nexus is recording. Stop that first, or type the words."); return }
        let refused = await Listener.ask()
        guard mine == turn else { return }
        if refused != nil { fail("Nexus isn't allowed to listen. Turn on Microphone and Speech Recognition for it in Settings, or type the words.", settings: true); return }
        guard let r = SFSpeechRecognizer(locale: Locale(identifier: TravelWords.spoken(lang))) else {
            fail("This \(device) can't write down spoken \(name). Type the words instead.")
            return
        }
        if !r.supportsOnDeviceRecognition, !TravelNet.shared.online || !r.isAvailable {
            fail("There is no internet, and this \(device) needs it to hear \(name). Type the words instead.")
            return
        }
        let l = Listener()
        l.locale = Locale(identifier: TravelWords.spoken(lang))
        l.onPartial = { [weak self] words in
            guard let self, mine == self.turn else { return }
            self.heard = words
            self.last = Date()
        }
        l.onTaken = { [weak self] in self?.cancel() }
        l.onGaveUp = { [weak self] in Task { @MainActor in await self?.finish() } }
        listener = l
        if let why = l.start() { listener = nil; fail(why + " Type the words instead."); return }
        last = Date()
        watching = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(200))
                guard let self, !Task.isCancelled, mine == self.turn else { return }
                // a silence after words ends it; with nothing heard it waits longer
                if Date().timeIntervalSince(self.last) > (self.heard.isEmpty ? 8 : 1.8) {
                    Task { await self.finish() }
                    return
                }
            }
        }
    }

    private func fail(_ words: String, settings: Bool = false) {
        turn += 1
        on = nil
        problem = Problem(text: words, settings: settings)
    }

    private func finish() async {
        guard let lang = on, !ending else { return }
        // (pressed again before the microphone was on)
        guard let l = listener else { cancel(); return }
        ending = true
        watching?.cancel()
        let mine = turn
        let words = await l.stop().trimmingCharacters(in: .whitespacesAndNewlines)
        ending = false
        guard mine == turn else { return }
        listener = nil
        turn += 1
        on = nil
        heard = ""
        if words.isEmpty { problem = Problem(text: "Nothing was heard. Press the microphone and speak close to it.") } else { done?(words, lang) }
    }

    /// The page left, a call came in, another part of Nexus took the microphone.
    func cancel() {
        turn += 1
        watching?.cancel()
        listener?.cancel()
        listener = nil
        on = nil
        heard = ""
    }

    private func pretend(_ lang: String, _ mine: Int) async {
        let all = TestHooks.travelHeard(lang)
        try? await Task.sleep(for: .milliseconds(300))
        guard mine == turn else { return }
        heard = String(all.prefix(all.count / 2))
        try? await Task.sleep(for: .milliseconds(700))
        guard mine == turn else { return }
        turn += 1
        on = nil
        heard = ""
        done?(all, lang)
    }
}
