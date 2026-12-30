import Foundation
import Network
import Observation
import SwiftUI
import Translation
import NexusCore

/// Whether there is internet right now, told as it changes.
@MainActor
@Observable
final class TravelNet {
    static let shared = TravelNet()
    private(set) var online = true
    @ObservationIgnored private let monitor = NWPathMonitor()

    private init() {
        if TestHooks.travelCheck { return }
        monitor.pathUpdateHandler = { path in
            let now = path.status == .satisfied
            Task { @MainActor in TravelNet.shared.online = now }
        }
        monitor.start(queue: DispatchQueue(label: "nexus.travel.net"))
    }
}

/// Travel's translations: Google when there is internet, else Apple's own on this device (and Apple's too when Google fails or is slow
/// where the signal is poor). The camera asks Apple's first, it asks so often. Apple's sessions only come through a view: `TravelApple`
/// has to stand on the page that asks.
@MainActor
@Observable
final class TravelTranslator {
    enum Offline { case unknown, installed, canDownload, never }

    struct Failure: Error, LocalizedError {
        var words: String
        var errorDescription: String? { words }
    }

    /// Apple's translation between the page's two languages
    private(set) var offline = Offline.unknown
    /// the system's sheet that asks to download them is wanted
    var downloading = false
    @ObservationIgnored let line = TravelAppleLine()

    /// Looks whether Apple's has these two languages on this device.
    func look(_ a: String, _ b: String) async {
        if TestHooks.travelCheck { offline = .canDownload; return }
        guard #available(iOS 18.0, *) else { offline = .never; return }
        let status = await LanguageAvailability().status(from: Locale.Language(identifier: TravelWords.apple(a)),
                                                         to: Locale.Language(identifier: TravelWords.apple(b)))
        if Task.isCancelled { return }
        switch status {
        case .installed: offline = .installed
        case .supported: offline = .canDownload
        case .unsupported: offline = .never
        @unknown default: offline = .never
        }
    }

    /// Other languages were picked: nothing is known of them yet.
    func forget() { offline = .unknown; downloading = false }

    func translate(_ text: String, from: String, to: String, appleFirst: Bool = false) async throws -> (text: String, engine: TravelWords.Turn.Engine) {
        if TestHooks.travelCheck { return (try await TestHooks.travelAnswer(text, to: to), .google) }
        let here = offline == .installed
        if here, appleFirst || !TravelNet.shared.online {
            do { return (try await line.ask(text, from: from, to: to), .device) } catch {
                if Task.isCancelled { throw CancellationError() }
                guard TravelNet.shared.online else { throw Failure(words: "It couldn't be translated without internet just now.") }
            }
            return (try await Self.google(text, from: from, to: to, within: 15), .google)
        }
        guard TravelNet.shared.online else {
            throw Failure(words: offline == .canDownload ? "There is no internet, and the languages aren't downloaded for offline yet." : "There is no internet to translate with.")
        }
        do { return (try await Self.google(text, from: from, to: to, within: here ? 4 : 20), .google) } catch {
            if Task.isCancelled { throw CancellationError() }
            guard here else { throw error }
            return (try await line.ask(text, from: from, to: to), .device)
        }
    }

    /// Many texts at once, in as few requests as will do (TravelOverlay).
    func translate(all texts: [String], from: String, to: String, appleFirst: Bool = false) async throws -> [String: TravelOverlay.Answer] {
        try await TravelOverlay.translate(texts) { [self] joined in
            let r = try await translate(joined, from: from, to: to, appleFirst: appleFirst)
            return TravelOverlay.Answer(text: r.text, engine: r.engine)
        }
    }

    private static func google(_ text: String, from: String, to: String, within seconds: Double) async throws -> String {
        let ask = GoogleTranslate.ask
        return try await withThrowingTaskGroup(of: String.self) { group in
            group.addTask { try await ask(text, from, to).text }
            group.addTask {
                try await Task.sleep(for: .seconds(seconds))
                throw PhraseTranslation.unreachable
            }
            defer { group.cancelAll() }
            guard let first = try await group.next(), !first.isEmpty else { throw PhraseTranslation.unreachable }
            return first
        }
    }
}

/// The asks waiting for one of Apple's sessions, a line for each direction. An ask is answered once: by the session, or by its time
/// running out (a session goes with its view, and using it after that stops the app, so nothing here holds on to one).
@MainActor
final class TravelAppleLine {
    struct Job { let id: Int; let text: String }

    private var next = 0
    private var asked: [Int: CheckedContinuation<String, Error>] = [:]
    private var waiting: [String: [Job]] = [:]
    private var lines: [String: (serving: Int, feed: AsyncStream<Job>.Continuation)] = [:]

    private static func key(_ from: String, _ to: String) -> String { from + ">" + to }

    func ask(_ text: String, from: String, to: String) async throws -> String {
        next += 1
        let job = Job(id: next, text: text), key = Self.key(from, to)
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(10))
            self?.answer(job.id, .failure(TravelTranslator.Failure(words: "The translation on this device took too long. Try again.")))
        }
        return try await withCheckedThrowingContinuation { c in
            asked[job.id] = c
            if let l = lines[key] { l.feed.yield(job) } else { waiting[key, default: []].append(job) }
        }
    }

    /// The jobs for a session that has just come, the ones that waited for it first.
    func jobs(from: String, to: String) -> AsyncStream<Job> {
        let key = Self.key(from, to)
        next += 1
        let serving = next
        let (stream, feed) = AsyncStream<Job>.makeStream()
        lines[key]?.feed.finish()
        lines[key] = (serving, feed)
        for j in waiting.removeValue(forKey: key) ?? [] { feed.yield(j) }
        feed.onTermination = { [weak self] _ in
            Task { @MainActor in if self?.lines[key]?.serving == serving { self?.lines[key] = nil } }
        }
        return stream
    }

    /// Whether anyone still waits for it.
    func wanted(_ id: Int) -> Bool { asked[id] != nil }

    func answer(_ id: Int, _ r: Result<String, Error>) { asked.removeValue(forKey: id)?.resume(with: r) }
}

/// Stands unseen on a page that translates: Apple's sessions for both directions once the languages are here, and its download sheet
/// when that is asked for. On iOS 17 there is nothing.
struct TravelApple: View {
    let translator: TravelTranslator
    let mine: String
    let theirs: String

    var body: some View {
        ZStack {
            if #available(iOS 18.0, *), !TestHooks.travelCheck {
                if translator.offline == .installed {
                    TravelAppleSession(line: translator.line, from: mine, to: theirs).id("a" + mine + theirs)
                    TravelAppleSession(line: translator.line, from: theirs, to: mine).id("b" + mine + theirs)
                }
                if translator.downloading {
                    TravelAppleDownload(from: mine, to: theirs) { translator.downloading = false }.id("d" + mine + theirs)
                }
            }
        }
        .frame(width: 1, height: 1)
        .accessibilityHidden(true)
        .task(id: mine + ">" + theirs) { await translator.look(mine, theirs) }
        .task(id: translator.downloading) {
            // the download goes on by itself after the sheet: looked at until it is here
            guard translator.offline == .canDownload, !TestHooks.travelCheck else { return }
            for _ in 0..<60 {
                try? await Task.sleep(for: .seconds(5))
                if Task.isCancelled || translator.offline != .canDownload { return }
                await translator.look(mine, theirs)
            }
        }
    }
}

@available(iOS 18.0, *)
private struct TravelAppleSession: View {
    let line: TravelAppleLine
    let from: String
    let to: String
    /// (kept, so the page being drawn again never changes it: the session dies with a change)
    @State private var way: TranslationSession.Configuration

    init(line: TravelAppleLine, from: String, to: String) {
        self.line = line
        self.from = from
        self.to = to
        _way = State(initialValue: TranslationSession.Configuration(source: Locale.Language(identifier: TravelWords.apple(from)),
                                                                    target: Locale.Language(identifier: TravelWords.apple(to))))
    }

    var body: some View {
        Color.clear.translationTask(way) { session in await serve(session) }
    }

    /// Until the view goes: the task is cancelled then, which ends the line.
    @MainActor
    private func serve(_ session: TranslationSession) async {
        for await job in line.jobs(from: from, to: to) {
            if Task.isCancelled { break }
            guard line.wanted(job.id) else { continue }
            do {
                let r = try await session.translate(job.text)
                line.answer(job.id, .success(r.targetText))
            } catch {
                line.answer(job.id, .failure(error))
            }
        }
    }
}

@available(iOS 18.0, *)
private struct TravelAppleDownload: View {
    let done: () -> Void
    @State private var way: TranslationSession.Configuration

    init(from: String, to: String, done: @escaping () -> Void) {
        self.done = done
        _way = State(initialValue: TranslationSession.Configuration(source: Locale.Language(identifier: TravelWords.apple(from)),
                                                                    target: Locale.Language(identifier: TravelWords.apple(to))))
    }

    var body: some View {
        Color.clear.translationTask(way) { session in await prepare(session) }
    }

    @MainActor
    private func prepare(_ session: TranslationSession) async {
        try? await session.prepareTranslation()
        if !Task.isCancelled { done() }
    }
}
