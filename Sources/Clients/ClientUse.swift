import Foundation
import NexusCore

/// How much someone uses all of Nexus, asked from the hub on the G14 (`GET /v2/community`, then `/v2/community/person`). The last answer is
/// kept on this device, only what the page shows of it, so it is there without the G14 too.
@MainActor
enum ClientUse {
    struct Answer: Sendable {
        /// nil: nothing known of them, or not this time (`problem`)
        var use: ClientActivity?
        var problem: String?
        /// asking once more can help
        var again = false
    }

    /// What was kept last time, to show while the hub is asked.
    static func kept(_ client: String, _ person: String) -> ClientActivity? {
        guard !TestHooks.clientsHub, let text = try? String(contentsOf: file(client, person), encoding: .utf8), let v = try? JSONValue.parse(text) else { return nil }
        return ClientActivity(hub: v)
    }

    static func ask(_ page: ClientPersonPage) async -> Answer {
        let url = file(page.client.id, page.person.id)
        do {
            let people = try await get("/v2/community")
            guard let who = ClientActivity.install(of: page.person.name, emails: page.emails, in: people) else {
                try? FileManager.default.removeItem(at: url)
                return Answer()
            }
            let found = ClientActivity.kept(try await one(who))
            if !TestHooks.clientsHub {
                try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                try? Data(found.text.utf8).write(to: url, options: .atomic)
            }
            return Answer(use: ClientActivity(hub: found))
        } catch {
            let old = kept(page.client.id, page.person.id), why = said(error)
            return Answer(use: old, problem: why.problem, again: why.again)
        }
    }

    /// Why the hub didn't answer, and whether asking once more can help.
    static func said(_ error: Error) -> (problem: String, again: Bool) {
        if (error as? HubAsk.Failure)?.kind == "nohub" { return ("Set up sync in Settings to see this", false) }
        return ("Can't reach your G14 right now", true)
    }

    /// One of the hub's people in full, by the hub's name for them (never with read=1: that marks their messages read).
    static func one(_ who: String) async throws -> JSONValue { try await get("/v2/community/person", [("who", who)]) }

    // MARK: everyone (ClientGoingView)

    /// What was kept of everyone last time, to show while the hub is asked.
    static func keptEveryone() -> JSONValue? {
        guard !TestHooks.clientsHub, let text = try? String(contentsOf: everyoneFile, encoding: .utf8) else { return nil }
        return try? JSONValue.parse(text)
    }

    /// Everyone's reports, kept on this device as far as the page shows them.
    static func everyone() async throws -> JSONValue {
        let found = ClientGoing.kept(try await get("/v2/community"))
        if !TestHooks.clientsHub {
            let url = everyoneFile
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? Data(found.text.utf8).write(to: url, options: .atomic)
        }
        return found
    }

    /// (a person's has a dot between two names, so none is called this)
    private static var everyoneFile: URL { folder.appendingPathComponent("everyone.json") }

    private static func get(_ route: String, _ query: [(String, String)] = []) async throws -> JSONValue {
        if TestHooks.clientsHub { return try await TestHooks.clientsHubAnswer(route, who: query.first { $0.0 == "who" }?.1) }
        return try await HubAsk.call("GET", route, query: query, timeout: 15)
    }

    /// (both names are a folder's: small letters, digits and dashes)
    private static func file(_ client: String, _ person: String) -> URL { folder.appendingPathComponent("\(client).\(person).json") }
    private static var folder: URL {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first ?? FileManager.default.temporaryDirectory
        return caches.appendingPathComponent("client-use", isDirectory: true)
    }
}
