import SwiftUI
import UIKit
import NexusCore

/// What is being made smaller, one after another, kept here and not on a screen, so you can go on working while a long film is made.
/// The box (SmallerSheet) shows one of them; closed while it works, the work goes on and a toast says when it is done.
@MainActor @Observable
final class SmallerJobs {
    static let shared = SmallerJobs()

    struct Job: Identifiable {
        enum State { case waiting, going, done, failed }
        let id = UUID()
        let ask: SmallerAsk
        /// under so many megabytes; nil keeps the quality
        let mb: Double?
        var state = State.waiting
        var k = 0.0
        var note = "Waiting for the one before it…"
        var left: Double?
        var out: Smaller.Out?
        var made: URL?
        var error: String?
        let stop = SmallerStop()
        var going: Bool { state == .waiting || state == .going }
    }

    private(set) var jobs: [Job] = []
    /// goes up when a file was made or taken away: Files lists its folder again
    private(set) var changed = 0
    /// the job a box shows now: its end needs no toast
    var shown: UUID?
    @ObservationIgnored private var running = false
    @ObservationIgnored private weak var store: NexusStore?

    func job(_ id: UUID?) -> Job? { id.flatMap { i in jobs.first { $0.id == i } } }
    /// the one still going for a file, so asking again shows it and doesn't start a second
    func going(_ file: URL) -> Job? { jobs.first { $0.going && $0.ask.url == file } }

    @discardableResult
    func start(_ ask: SmallerAsk, mb: Double?, store: NexusStore) -> UUID {
        self.store = store
        let j = Job(ask: ask, mb: mb)
        jobs.append(j)
        if !running { running = true; Task { await run() } }
        return j.id
    }

    func cancel(_ id: UUID) {
        guard let j = job(id) else { return }
        j.stop.press()
        // (one that is going ends itself; the box closes at once)
        jobs.removeAll { $0.id == id }
        if shown == id { shown = nil }
    }

    /// the box closed: one that is over is forgotten
    func close(_ id: UUID?) {
        if shown == id { shown = nil }
        jobs.removeAll { $0.id == id && !$0.going }
    }

    private func set(_ id: UUID, _ f: (inout Job) -> Void) {
        guard let i = jobs.firstIndex(where: { $0.id == id }) else { return }
        f(&jobs[i])
    }

    private func run() async {
        defer { running = false }
        while let j = jobs.first(where: { $0.state == .waiting }) {
            let id = j.id, stop = j.stop, ask = j.ask, mb = j.mb
            set(id) { $0.state = .going; $0.note = "Starting…" }
            // a long film needs the screen on: iOS takes the encoder from an app that isn't in front
            let awake = UIApplication.shared.isIdleTimerDisabled
            UIApplication.shared.isIdleTimerDisabled = true
            let beat = Beat()
            let said: SmallerSaid = { k, note, left in
                if stop.pressed { throw CancellationError() }
                guard beat.due(note) else { return }
                Task { @MainActor in
                    SmallerJobs.shared.set(id) { x in
                        guard x.going else { return }
                        if k >= 0 { x.k = k }
                        x.note = note
                        x.left = left
                    }
                }
            }
            let r: Result<(Smaller.Out, URL?), Error> = await Task.detached(priority: .userInitiated) {
                do { return .success(try await SmallerWork.run(ask.url, name: ask.name, kind: ask.kind, mb: mb, stop: stop, said: said)) } catch { return .failure(error) }
            }.value
            if !awake { UIApplication.shared.isIdleTimerDisabled = false }
            finish(id, ask, r, stopped: stop.pressed)
        }
    }

    private func finish(_ id: UUID, _ ask: SmallerAsk, _ r: Result<(Smaller.Out, URL?), Error>, stopped: Bool) {
        switch r {
        case .success(let (out, made)):
            // (Cancel pressed in its last moment: what was made goes again)
            if stopped, let made { try? FileManager.default.removeItem(at: made); return }
            set(id) { $0.state = .done; $0.out = out; $0.made = made; $0.k = 1 }
            if made != nil { wrote(ask, made) }
        case .failure(let e):
            set(id) { $0.state = .failed; $0.error = e.localizedDescription }
        }
        guard shown != id, let j = job(id) else { return }
        if let made = j.made, let out = j.out {
            store?.toast = .init(message: "\(ask.name) is smaller: \(Self.size(out.before)) → \(Self.size(out.after))", action: .init(label: "Undo", testId: "smaller-toast-undo") { [weak self] in
                self?.undo(ask, made)
            })
        } else {
            store?.toast = .init(message: "\(ask.name) wasn’t made smaller. " + (j.out.map { Smaller.whyNot(mb: j.mb, $0) } ?? j.error ?? ""))
        }
        jobs.removeAll { $0.id == id }
    }

    /// The file made goes to the bin of this device's Nexus folder, as Delete does (a shared thing's just goes).
    func undo(_ ask: SmallerAsk, _ made: URL) {
        let fm = FileManager.default
        do {
            if let store, let rel = ask.beside(made.lastPathComponent) {
                let stamp = Date().formatted(.iso8601.year().month().day().time(includingFractionalSeconds: false)).replacingOccurrences(of: ":", with: "")
                let bin = store.folder.appendingPathComponent(".trash/\(stamp)", isDirectory: true).appendingPathComponent(rel)
                try fm.createDirectory(at: bin.deletingLastPathComponent(), withIntermediateDirectories: true)
                try fm.moveItem(at: made, to: bin)
            } else { try fm.removeItem(at: made) }
            wrote(ask, made)
            store?.toast = .init(message: "Undone: \(made.lastPathComponent) is gone")
        } catch { store?.problem = "Couldn’t undo it: \(error.localizedDescription)" }
    }

    private func wrote(_ ask: SmallerAsk, _ made: URL?) {
        guard let made, let rel = ask.beside(made.lastPathComponent) else { return }
        store?.didWrite(listChanged: true, touched: [rel])
        changed += 1
    }

    /// a size as Files shows it
    static func size(_ n: Int) -> String { ByteCountFormatter.string(fromByteCount: Int64(n), countStyle: .file) }

    /// how often the box is told how far it is: five times a second, and at each new word
    private final class Beat: @unchecked Sendable {
        private let lock = NSLock()
        private var last = Date.distantPast, words = ""
        func due(_ note: String) -> Bool {
            lock.lock()
            defer { lock.unlock() }
            guard note != words || Date().timeIntervalSince(last) > 0.2 else { return false }
            last = Date(); words = note
            return true
        }
    }
}

/// A file to make smaller, and how the box opens on it.
struct SmallerAsk: Identifiable {
    /// `choose`: the ways to pick from; `typing`: on Under a size; `go`: straight to work
    enum Open: Equatable { case choose, typing, go(Double?) }
    let id = UUID()
    let url: URL
    let name: String
    let kind: Smaller.Kind
    /// its path in the data folder; nil for a thing shared into Nexus, whose smaller file stays out of the folder
    var rel: String?
    var open = Open.choose

    /// the path of a file beside it in the data folder
    func beside(_ name: String) -> String? {
        rel.map { r in let d = (r as NSString).deletingLastPathComponent; return d.isEmpty ? name : d + "/" + name }
    }
}
