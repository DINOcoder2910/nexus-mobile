import SwiftUI
import NexusCore

/// My writing voice's page, what it learns from and the draft in its box (NexusCore WritingVoice; the laptop's backend writingvoice.rs
/// through SharedBackend). One for the app, so Claude goes on reading when he leaves the page, and his draft is there when he is back.
@MainActor
@Observable
final class VoiceModel {
    static let shared = VoiceModel()

    /// what Claude is doing, since when
    struct Work: Equatable { var words: String; var since: Date }
    /// what didn't work, where it shows
    struct Trouble: Equatable { var what: String; var details: String }
    /// the page before the last change here (nil text: there was none), and the page that change made
    private struct Before { var text: String?; var made: String }

    private(set) var page: WritingVoice.Page?
    private(set) var pageTrouble: Trouble?
    private var before: Before?
    /// there is a last version to bring back, and nothing changed the page since (the laptop, another edit)
    var canGoBack: Bool { before.map { $0.made == page?.text } ?? false }

    // learning
    private(set) var pieces: [WritingVoice.Piece]?
    /// why emails he sent aren't listed
    private(set) var mailNote: String?
    var ticked: Set<String> = []
    var learnAgain = false
    private(set) var learning: Work?
    private(set) var learnTrouble: Trouble?
    @ObservationIgnored private var learnTask: Task<Void, Never>?

    // writing in it
    var tone = ""
    var ask = ""
    var text = ""
    private(set) var writing: Work?
    private(set) var writeTrouble: Trouble?
    @ObservationIgnored private var writeTask: Task<Void, Never>?
    private var checked: (text: String, answer: WritingVoice.Check)?
    /// what the check found, while the words are the ones it read
    var check: WritingVoice.Check? { checked.flatMap { $0.text == text ? $0.answer : nil } }

    private func call(_ cmd: String, _ args: [(String, JSONValue)] = [], _ store: NexusStore) async throws -> JSONValue {
        let folder = store.folder
        return try await Task.detached(priority: .userInitiated) { try SharedBackend.shared.call(cmd, args, folder: folder) }.value
    }

    private static func words(_ e: Error) -> String {
        (e as? MailError)?.words ?? (e as? ClaudeError)?.message ?? (e as? SharedBackend.Failure)?.description ?? e.localizedDescription
    }

    // MARK: the page

    func load(_ store: NexusStore) async {
        VoiceDemo.prepare(store)
        do {
            show(WritingVoice.Page(try await call("voiceGet", [], store)))
            pageTrouble = nil
        } catch { pageTrouble = Trouble(what: "Your voice page couldn't be read.", details: Self.words(error)) }
    }

    private func show(_ p: WritingVoice.Page) {
        page = p
        if !p.tones.contains(where: { $0.name == tone }) { tone = p.tones.first?.name ?? "" }
    }

    /// The page's text with a change of his; true when it is saved.
    @discardableResult
    func save(_ text: String, _ said: String, _ store: NexusStore) async -> Bool {
        await write([("text", .string(text))], said, store)
    }

    private func write(_ args: [(String, JSONValue)], _ said: String, _ store: NexusStore) async -> Bool {
        guard writable(store) else { return false }
        do {
            let v = try await call("voiceSave", args, store)
            let p = WritingVoice.Page(v)
            before = Before(text: v["before"]?.string, made: p.text)
            pageTrouble = nil
            show(p)
            wrote(store)
            store.toast = .init(message: said, action: .init(label: "Undo", testId: "voice-undo", run: { Task { await self.bringBack(store) } }))
            return true
        } catch {
            pageTrouble = Trouble(what: "That wasn't saved. Your page is as it was.", details: Self.words(error))
            return false
        }
    }

    /// The last version again (voiceRestore; no page, when there was none).
    func bringBack(_ store: NexusStore) async {
        guard canGoBack, let b = before, writable(store) else { return }
        do {
            _ = try await call("voiceRestore", [("text", b.text.map { .string($0) } ?? .null)], store)
            before = nil
            wrote(store)
            await load(store)
            store.toast = .init(message: b.text == nil ? "Took your voice page away again" : "Brought back the last version")
        } catch { pageTrouble = Trouble(what: "The last version didn't come back. Your page is as it was.", details: Self.words(error)) }
    }

    private func writable(_ store: NexusStore) -> Bool {
        guard let why = store.snapshot.readOnlyReason else { return true }
        pageTrouble = Trouble(what: "The folder is read-only here, so nothing was written.", details: why)
        return false
    }

    private func wrote(_ store: NexusStore) {
        store.reload()
        store.didWrite(touched: [WritingVoice.file])
    }

    // MARK: learning it

    func findPieces(_ store: NexusStore) async {
        var mails: [WritingVoice.Piece] = []
        do {
            let v = try await MailService.shared.call("mailList", [("view", .string("sent"))])
            if let e = v["error"]?.string { throw MailError(words: e) }
            mails = WritingVoice.mailPieces(v) { Date(timeIntervalSince1970: $0 / 1000).formatted(date: .abbreviated, time: .omitted) }
            mailNote = nil
        } catch {
            mailNote = "Emails you sent can't be reached from this \(Device.name) right now: \(Self.words(error)) Connect Gmail on the laptop (Settings › Mail) to learn from them too."
        }
        let files = (try? await call("voiceSources", [], store)).map(WritingVoice.filePieces) ?? []
        let first = pieces == nil
        pieces = mails + files
        if first { ticked = WritingVoice.firstTicks(mails + files) }
    }

    func learn(_ store: NexusStore) {
        let picked = (pieces ?? []).filter { ticked.contains($0.id) }
        guard learning == nil, !picked.isEmpty, writable(store) else { return }
        let had = page?.ready == true
        learnTrouble = nil
        let since = Date()
        learning = Work(words: "Reading your writing", since: since)
        learnTask = Task {
            defer { learning = nil }
            do {
                var texts: [JSONValue] = []
                for p in picked {
                    guard let id = p.mailId else { continue }
                    // (one that won't open is left out)
                    if let t = try? await MailService.shared.call("mailThread", [("id", .string(id)), ("markRead", .bool(false))]) { texts += WritingVoice.mailTexts(t) }
                    try Task.checkCancellation()
                }
                let paths = picked.compactMap(\.path).map { JSONValue.string($0) }
                let got = try await call("voiceRead", [("paths", .array(paths)), ("texts", .array(texts))], store)
                let n = got["samples"]?.array?.count ?? 0
                guard n > 0 else { throw ClaudeError("Those pieces have no words to learn from.") }
                learning = Work(words: "Claude is reading \(n) \(n == 1 ? "piece" : "pieces")", since: since)
                let body = try await claude(WritingVoice.learnSystem, WritingVoice.learnPrompt(got))
                try Task.checkCancellation()
                let from = picked.map { JSONValue.string($0.title + ($0.kind == .email ? " (email)" : "")) }
                if await write([("body", .string(body)), ("habits", got["habits"] ?? .null), ("from", .array(from))], had ? "Learned your voice again" : "Learned your voice", store) { learnAgain = false }
            } catch {
                if !Task.isCancelled { learnTrouble = Trouble(what: "Claude couldn't learn it.", details: Self.words(error)) }
            }
        }
    }

    func stopLearning() { learnTask?.cancel() }

    // MARK: writing in it

    private func claude(_ system: String, _ prompt: String) async throws -> String {
        let (reply, _) = try await BackendClaude.ask(system: system, content: [.text(prompt)], model: "sonnet")
        let t = reply.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { throw ClaudeError("Claude wrote nothing.") }
        return t
    }

    private func read(_ words: String, _ store: NexusStore) async throws -> WritingVoice.Check {
        let c = WritingVoice.Check(try await call("voiceCheck", [("text", .string(words))], store))
        checked = (words, c)
        return c
    }

    func checkIt(_ store: NexusStore) async {
        writeTrouble = nil
        do { _ = try await read(text, store) } catch { writeTrouble = Trouble(what: "It couldn't be checked.", details: Self.words(error)) }
    }

    func write(_ store: NexusStore) {
        guard let page, writing == nil, !ask.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        work("Claude is writing", "Claude couldn't write it.") { [self] in
            let t = try await claude(WritingVoice.writeSystem(tone), WritingVoice.writePrompt(page, ask))
            try Task.checkCancellation()
            text = t
            _ = try await read(t, store)
        }
    }

    /// Make it sound human: the whole text again in his voice with what was marked gone, then checked again; twice at most.
    func soundHuman(_ store: NexusStore) {
        guard let page, writing == nil, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        work("Making it sound human", "Claude couldn't change it. Your words are as they were.") { [self] in
            var found: WritingVoice.Check
            if let check { found = check } else { found = try await read(text, store) }
            for round in 1...2 where round == 1 || !found.flags.isEmpty {
                if round == 2, let w = writing { writing = Work(words: "One more pass", since: w.since) }
                let t = try await claude(WritingVoice.fixSystem, WritingVoice.fixPrompt(page, tone: tone, text: text, flags: found.flags))
                try Task.checkCancellation()
                text = t
                found = try await read(t, store)
            }
        }
    }

    private func work(_ words: String, _ failed: String, _ job: @escaping @MainActor () async throws -> Void) {
        writeTrouble = nil
        writing = Work(words: words, since: Date())
        writeTask = Task {
            defer { writing = nil }
            do { try await job() } catch {
                if !Task.isCancelled { writeTrouble = Trouble(what: failed, details: Self.words(error)) }
            }
        }
    }

    func stopWriting() { writeTask?.cancel() }
}

/// The UI check's voice (`-NexusVoiceDemo`): no page at the start, one essay to learn from, and Claude's answers made up here
/// (BackendClaude.demoReply), so real Claude is never asked.
enum VoiceDemo {
    static let active = ProcessInfo.processInfo.arguments.contains("-NexusVoiceDemo")
    @MainActor private static var prepared = false

    @MainActor static func prepare(_ store: NexusStore) {
        guard active, !prepared, store.snapshot.isDataFolder else { return }
        prepared = true
        let essay = "Personal statement.md"
        let line = "I built a small weather station in the garden because the forecast was always wrong about our street. It broke twice. I fixed it, and I'm still not sure why it works. "
        try? FileManager.default.removeItem(at: store.folder.appendingPathComponent(WritingVoice.file))
        try? Data(String(repeating: line, count: 4).utf8).write(to: store.folder.appendingPathComponent(essay))
        SharedBackend.shared.changed([essay, WritingVoice.file])
    }

    static func reply(_ prompt: String) -> String? {
        if prompt.hasPrefix("(Nexus writing voice: write)") {
            return "Hi Ms Rao,\n\nI hope this email finds you well. Could I hand in the lab report on Friday?\n\nThanks!"
        }
        if prompt.hasPrefix("(Nexus writing voice: make it sound human)") {
            return "Hi Ms Rao,\n\nCould I hand in the lab report on Friday? One reading needs doing again.\n\nThanks!"
        }
        guard prompt.hasPrefix("(Nexus writing voice)") else { return nil }
        return """
        Plain and direct, with short sentences.

        ## Formal
        To teachers, colleges and offices.
        - Opens with "Hi" and the name
        - Asks in the first line
        > It broke twice.

        ## Casual
        To friends and family.
        - One line at a time

        ## School
        Essays, notes and answers.
        - Says what happened, then why

        ## Never
        - "delve"
        - "I am writing to"
        """
    }
}
