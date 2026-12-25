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
            // (never with read=1: that marks their messages read)
            let found = ClientActivity.kept(try await get("/v2/community/person", [("who", who)]))
            if !TestHooks.clientsHub {
                try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                try? Data(found.text.utf8).write(to: url, options: .atomic)
            }
            return Answer(use: ClientActivity(hub: found))
        } catch {
            let old = kept(page.client.id, page.person.id)
            if (error as? HubAsk.Failure)?.kind == "nohub" { return Answer(use: old, problem: "Set up sync in Settings to see this") }
            return Answer(use: old, problem: "Can't reach your G14 right now", again: true)
        }
    }

    private static func get(_ route: String, _ query: [(String, String)] = []) async throws -> JSONValue {
        if TestHooks.clientsHub { return try await TestHooks.clientsHubAnswer(route) }
        return try await HubAsk.call("GET", route, query: query, timeout: 15)
    }

    /// (both names are a folder's: small letters, digits and dashes)
    private static func file(_ client: String, _ person: String) -> URL {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first ?? FileManager.default.temporaryDirectory
        return caches.appendingPathComponent("client-use", isDirectory: true).appendingPathComponent("\(client).\(person).json")
    }
}
