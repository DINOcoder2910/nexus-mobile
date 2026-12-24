import Foundation
import NexusCore

/// Claude writing a tool, for the backend's `myToolMake` job (BackendClaude hands its question here): a whole page is long, so it gets
/// more room than the one-question jobs, the thinking the laptop gives it, and can be stopped part way.
final class MyToolTurn: @unchecked Sendable {
    static let shared = MyToolTurn()
    /// the first words of the backend's question (nexus mytools.rs `tool_make`)
    static let mark = "(Nexus make a tool)"

    private let lock = NSLock()
    private var turn: Task<ClaudeReply, Error>?
    private var text = ""
    private var stopped = false

    /// Before a make begins.
    func reset() { lock.withLock { stopped = false; text = "" } }

    func stop() {
        let t: Task<ClaudeReply, Error>? = lock.withLock { stopped = true; return turn }
        t?.cancel()
    }

    /// The name in what Claude has written so far, and whether it has written anything.
    var heard: (name: String?, any: Bool) {
        let t = lock.withLock { text }
        guard let a = t.range(of: #""name"\s*:\s*"[^"\n]+""#, options: .regularExpression) else { return (nil, !t.isEmpty) }
        let parts = t[a].split(separator: "\"")
        return (parts.last.map(String.init), true)
    }

    func ask(system: String, content: [ClaudeBlock], model: String) async throws -> (String, String) {
        if let demo = Self.demo {
            try? await Task.sleep(for: .milliseconds(900))
            return (demo(content), "demo")
        }
        let req = ClaudeRequest(model: model, system: system, messages: [ClaudeMessage(role: "user", content: content)], maxTokens: 32_000, effort: "medium", job: "Your tools")
        let t = Task { [self] in
            try await ClaudeClient.shared.stream(req) { more in self.lock.withLock { self.text += more } }
        }
        let already: Bool = lock.withLock { turn = t; text = ""; return stopped }
        if already { t.cancel() }
        defer { lock.withLock { turn = nil } }
        let r = try await t.value
        if r.stopped { throw ClaudeError("Stopped") }
        return (r.text, r.model)
    }

    /// The UI check's stand-in for Claude (TestHooks+MyTools), never set in the app he uses.
    nonisolated(unsafe) static var demo: (([ClaudeBlock]) -> String)?
}
