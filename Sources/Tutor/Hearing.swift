import Foundation
import Observation
import NexusCore

/// Listening that says what he has said while he is still speaking (Dec 23 2026, Roadmap i653ligi): the tutor's Listener with the
/// words that stand told from the ones Apple may still change (NexusCore HearingWords: two texts running agree, or 0.3 s with nothing
/// new; a pause of 0.9 s ends the stretch). Anything that acts on speech as it comes takes `onTake` to the shared rule: the Browser's
/// voice does (WebVoice). It listens on while Claude works, `rest()`s while an answer is read aloud, and starts Apple's recogniser again
/// by itself, since one run of it doesn't last. One thing has the microphone at a time: when something else starts listening
/// (Listener), this one is off and `onGone` says so.
///
///     let h = Hearing()
///     h.onTake = { take in … }        // the stretch's words that stand, `still`, `end`
///     h.onGone = { why in … }         // off by itself: another took the microphone (nil), or why it stopped
///     if let why = await h.start() { … }   // nil: it listens
///     h.rest(); h.resume(); h.stop()
///
/// `settled` and `loose` are for the screen; `heard(_:)` stands in for the microphone in UI checks (start(quiet: true)).
@MainActor
@Observable
final class Hearing {
    enum Phase { case off, listening, resting }
    private(set) var phase: Phase = .off
    private var words = HearingWords()
    /// the stretch before, shown until he says something new
    private var before = ""

    @ObservationIgnored var onTake: ((HearingWords.Take) -> Void)?
    @ObservationIgnored var onGone: ((String?) -> Void)?
    /// The language to listen in; nil: the one the tutor listens in.
    @ObservationIgnored var locale: Locale?

    @ObservationIgnored private var listener: Listener?
    @ObservationIgnored private var since = Date()
    @ObservationIgnored private var clock: Task<Void, Never>?
    @ObservationIgnored private var again: Task<Void, Never>?
    @ObservationIgnored private var fails = 0
    @ObservationIgnored private var noMicrophone = false
    @ObservationIgnored private var starting = 0

    /// The words that stand (the last stretch's until he speaks again).
    var settled: String { words.isEmpty ? before : words.settled }
    /// The words that may still change.
    var loose: String { words.loose }
    /// He isn't in the middle of saying something.
    var quiet: Bool { words.isEmpty }

    /// Asks for the microphone if it has to and listens; nil, or why it can't.
    func start(quiet: Bool = false) async -> String? {
        guard phase == .off else { return nil }
        noMicrophone = quiet
        starting += 1
        let mine = starting
        if !quiet, let why = await Listener.ask() { return why }
        // (stopped, or started twice, while iOS asked him)
        guard mine == starting, phase == .off else { return nil }
        words.fresh()
        before = ""
        fails = 0
        phase = .listening
        if let why = open() { stop(); return why }
        return nil
    }

    func stop() {
        starting += 1
        phase = .off
        close()
        words.fresh()
        before = ""
    }

    /// The microphone off while an answer is read aloud, so Nexus never hears itself. What he was in the middle of saying is given out.
    func rest() {
        guard phase == .listening else { return }
        if let t = words.end() { finish(t) }
        guard phase == .listening else { return }
        phase = .resting
        close()
    }

    func resume() {
        guard phase == .resting else { return }
        phase = .listening
        words.fresh()
        if let why = open() { gone(why) }
    }

    /// The recogniser's text so far.
    func heard(_ all: String) {
        guard phase == .listening else { return }
        fails = 0
        if let t = words.heard(all) { onTake?(t) }
        clock?.cancel()
        if words.isEmpty { return }
        clock = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(HearingWords.stillAfter))
            guard let self, !Task.isCancelled else { return }
            if let t = self.words.still() { self.onTake?(t) }
            try? await Task.sleep(for: .seconds(HearingWords.endAfter - HearingWords.stillAfter))
            guard !Task.isCancelled else { return }
            if let t = self.words.end() { self.finish(t) }
            // a quiet moment after a long run: start the recogniser over, so its text never grows without end
            try? await Task.sleep(for: .seconds(1.5))
            guard !Task.isCancelled, self.phase == .listening, Date().timeIntervalSince(self.since) > 120 else { return }
            self.restart()
        }
    }

    private func finish(_ t: HearingWords.Take) {
        before = t.text
        onTake?(t)
    }

    private func close() {
        clock?.cancel()
        again?.cancel()
        listener?.onTaken = nil
        listener?.onGaveUp = nil
        listener?.cancel()
        listener = nil
    }

    private func open() -> String? {
        since = Date()
        if noMicrophone { return nil }
        let l = Listener()
        l.locale = locale
        l.onPartial = { [weak self] all in self?.heard(all) }
        l.onTaken = { [weak self] in self?.gone(nil) }
        l.onGaveUp = { [weak self] in self?.gaveUp() }
        if let why = l.start() { return why }
        listener = l
        return nil
    }

    private func restart() {
        close()
        words.fresh()
        if let why = open() { gone(why) }
    }

    /// Apple's recogniser stopped and Listener won't start it again: a new one, unless it stops at once every time.
    private func gaveUp() {
        guard phase == .listening else { return }
        if let t = words.end() { finish(t) }
        guard phase == .listening else { return }
        fails += 1
        if fails > 4 { gone("The iPad stopped listening. Tap the microphone to start again."); return }
        again?.cancel()
        again = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(0.6))
            guard let self, !Task.isCancelled, self.phase == .listening else { return }
            self.restart()
        }
    }

    private func gone(_ why: String?) {
        guard phase != .off else { return }
        stop()
        onGone?(why)
    }
}
