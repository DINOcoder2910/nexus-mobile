import AVFoundation
import Foundation
import UIKit
import NexusCore

/// A Study walk's voice and microphone, with the screen off (StudyWalkSession). The sound is set so the lock screen and the AirPods'
/// buttons are Nexus's (no mixing with other apps), and the microphone's engine runs from the start to the end of the walk, also while
/// Nexus speaks, while Claude is asked and while it is paused: an engine started in the background may be refused, and with the engine
/// off and nothing said iOS would put the app to sleep. Only the recogniser is swapped (`fresh`).
@MainActor
final class StudyWalkSound {
    enum Event {
        /// a call or Siri took the sound
        case interrupted
        /// it is free again; `goOn`: iOS says to carry on, or it was short
        case back(goOn: Bool)
        /// the earphones came out
        case unplugged
        /// what was heard so far goes: the recogniser starts again
        case restarting
        /// the microphone is gone, and why
        case lost(String)
    }

    var onText: ((String) -> Void)?
    var onLevel: ((Double) -> Void)?
    var onEvent: ((Event) -> Void)?

    private var listener: Listener?
    private var speech: Task<Void, Never>?
    private var tooLong = Double.infinity
    private var watches: [NSObjectProtocol] = []
    private var interruptedAt: Double?
    private var again: Task<Void, Never>?
    private var gaveUpAt = 0.0
    private var fails = 0
    private var looked = 0.0
    private(set) var on = false

    private var now: Double { ProcessInfo.processInfo.systemUptime }

    // MARK: on and off

    /// Asks for the microphone if it has to, and starts it; nil, or why it can't.
    func start() async -> String? {
        if let why = await Listener.ask() { return why }
        do { try RecordingService.configureSession() } catch { return "The sound couldn't start: \(error.localizedDescription)" }
        on = true
        if let why = listen() { stop(); return why }
        watch()
        return nil
    }

    func stop() {
        guard on else { return }
        on = false
        hush()
        again?.cancel()
        drop()
        for w in watches { NotificationCenter.default.removeObserver(w) }
        watches = []
        interruptedAt = nil
        if RecordingService.shared.active != nil { return }
        // his music comes back, and the next thing to speak or listen sets the sound its own way again (Audio.configure)
        let s = AVAudioSession.sharedInstance()
        try? s.setActive(false, options: .notifyOthersOnDeactivation)
        try? s.setCategory(.soloAmbient)
    }

    private func listen() -> String? {
        drop()
        let l = Listener()
        l.onPartial = { [weak self] all in self?.fails = 0; self?.onText?(all) }
        l.onLevel = { [weak self] v in self?.onLevel?(v) }
        l.onTaken = { [weak self] in
            self?.drop()
            self?.onEvent?(.lost("Something else in Nexus is using the microphone."))
        }
        l.onGaveUp = { [weak self] in self?.gaveUp() }
        if let why = l.start() { return why }
        listener = l
        return nil
    }

    private func drop() {
        listener?.onTaken = nil
        listener?.onGaveUp = nil
        listener?.onPartial = nil
        listener?.onLevel = nil
        listener?.cancel()
        listener = nil
    }

    /// The microphone runs, started again if it has to be; nil, or why it doesn't.
    func wake() -> String? {
        guard on else { return "The walk is over." }
        interruptedAt = nil
        if let l = listener, l.running { return nil }
        do { try AVAudioSession.sharedInstance().setActive(true) } catch { return Self.refused }
        onEvent?(.restarting)
        let why = listener == nil ? listen() : listener?.reopen()
        return why == nil ? nil : Self.refused
    }

    private static let refused = "The microphone couldn't start again. Open Nexus and press play."

    /// What is heard from now on is a new text.
    func fresh() { _ = listener?.cut() }

    /// A few times a second: speech that never ends and an engine that stopped are noticed here.
    func look() {
        if now > tooLong { tooLong = .infinity; Speaker.shared.stop() }
        if now - looked < 2 { return }
        looked = now
        checkEngine()
    }

    private func checkEngine() {
        guard on, interruptedAt == nil, let l = listener, !l.running else { return }
        if let why = wake() { drop(); onEvent?(.lost(why)) }
    }

    /// Apple's recogniser stopped: a new one on the same engine, unless it stops at once every time.
    private func gaveUp() {
        guard on else { return }
        fails = now - gaveUpAt > 20 ? 1 : fails + 1
        gaveUpAt = now
        if fails > 8 {
            fails = 0
            drop()
            onEvent?(.lost(TravelNet.shared.online ? "Speech recognition stopped. Press play to try again."
                : "Speech recognition stopped. Without internet it needs the language on this iPhone: Settings › General › Keyboard › Dictation Languages."))
            return
        }
        again?.cancel()
        again = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(0.6))
            guard let self, !Task.isCancelled, self.on else { return }
            self.onEvent?(.restarting)
            self.fresh()
        }
    }

    // MARK: speaking

    /// Says the lines one after another; `done` once the last is said, never when it was stopped.
    func say(_ lines: [String], done: @escaping @MainActor () -> Void) {
        hush()
        let letters = lines.reduce(0) { $0 + $1.count }
        tooLong = now + 15 + Double(letters) / 5
        speech = Task { @MainActor [weak self] in
            for l in lines {
                if Task.isCancelled { return }
                await Speaker.shared.say(l, lang: "en")
            }
            if Task.isCancelled { return }
            await Speaker.shared.untilDone()
            if Task.isCancelled { return }
            self?.speech = nil
            self?.tooLong = .infinity
            done()
        }
    }

    func hush() {
        tooLong = .infinity
        guard let s = speech else { return }
        speech = nil
        s.cancel()
        Speaker.shared.stop()
    }

    // MARK: calls, Siri, earphones

    private func watch() {
        let c = NotificationCenter.default
        watches.append(c.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] n in
            guard let raw = n.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt, let type = AVAudioSession.InterruptionType(rawValue: raw) else { return }
            let options = AVAudioSession.InterruptionOptions(rawValue: n.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0)
            let goOn = options.contains(.shouldResume)
            Task { @MainActor in self?.interruption(began: type == .began, goOn: goOn) }
        })
        watches.append(c.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak self] n in
            guard let raw = n.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt, raw == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue else { return }
            Task { @MainActor in
                // (going from music to talking changes the AirPods' way of sending too: they are still there)
                if let self, self.on, !Self.earphones { self.onEvent?(.unplugged) }
            }
        })
        watches.append(c.addObserver(forName: NSNotification.Name.AVAudioEngineConfigurationChange, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(0.4))
                self?.checkEngine()
            }
        })
        watches.append(c.addObserver(forName: AVAudioSession.mediaServicesWereResetNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.on else { return }
                // (everything of sound made before is dead)
                self.drop()
                try? RecordingService.configureSession()
                if let why = self.wake() { self.onEvent?(.lost(why)) }
            }
        })
    }

    private func interruption(began: Bool, goOn: Bool) {
        guard on else { return }
        if began {
            interruptedAt = now
            hush()
            onEvent?(.interrupted)
            return
        }
        // (already woken by a press on play)
        guard let at = interruptedAt else { return }
        let short = now - at < 30
        if let why = wake() { drop(); onEvent?(.lost(why)) } else { onEvent?(.back(goOn: goOn || short)) }
    }

    /// Something is in his ears (or the sound goes to a speaker that isn't the phone's own).
    static var earphones: Bool {
        AVAudioSession.sharedInstance().currentRoute.outputs.contains { $0.portType != .builtInSpeaker && $0.portType != .builtInReceiver }
    }
}
