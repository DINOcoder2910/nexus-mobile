import NexusCore
import SwiftUI

/// What Money's page and every idea's page read and write (backend `money.rs`, `moneytried.rs` through SharedBackend): one copy, so a step
/// done on an idea's page is done on the page under it too.
@MainActor @Observable final class MoneyModel {
    var v: JSONValue?
    var page = MoneyIdeas.Page()
    var stands = MoneyMap.Stands()
    var colours: [String: String] = [:]
    var rows: [MoneyTable.Row] = []
    var brands: JSONValue?
    var income: JSONValue?
    /// samples, messages, tests and lessons of every idea; nil until it is read
    var tried: MoneyTried?
    /// one idea's own, with its files
    var ideas: [String: MoneyTried] = [:]
    var loaded = false
    var problem: String?

    var states: [String] { (v?["states"]?.array ?? []).compactMap(\.string) }
    var ready: Bool { loaded && v?["broken"]?.string == nil && v?["project"]?["id"]?.string != nil && v?["set"]?.bool == true }
    func lines(_ k: String) -> [JSONValue] { v?[k]?.array ?? [] }
    func isIdea(_ x: MoneyMap.Stream) -> Bool { stands.ideas.contains { $0.id == x.id } }
    /// what came in so far, in words
    var earned: String? { MoneyMap.sums((income?["total"]?.object ?? []).compactMap { cur, n in n.number.map { (cur, $0) } }) }
    /// the brands a stream is part of (Money › Brands), named on its row
    func brandNames(_ id: String) -> [String] { (brands?["byStream"]?[id]?.array ?? []).compactMap { $0["name"]?.string } }

    /// the clock on this device, as bids say when they close
    static var clock: String {
        let c = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day, .hour, .minute], from: Date())
        return String(format: "%04d-%02d-%02dT%02d:%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0, c.hour ?? 0, c.minute ?? 0)
    }

    private func ask(_ cmd: String, _ args: [(String, JSONValue)], _ store: NexusStore) async throws -> JSONValue {
        let folder = store.folder
        return try await Task.detached(priority: .userInitiated) { try SharedBackend.shared.call(cmd, args, folder: folder) }.value
    }

    func load(_ store: NexusStore) async {
        do {
            let got = try await ask("money", [], store)
            v = got
            let next = MoneyIdeas.page(got)
            if next != page { page = next }
            stands = MoneyMap.stands(got, next.streams)
            colours = MoneyMap.colours(next.streams)
            fill()
            problem = nil
        } catch { problem = "Couldn't read Money: \(error.localizedDescription)" }
        // a core built before one of these has none of it: that part stays away
        brands = try? await ask("brands", [], store)
        fill()
        income = try? await ask("income", [], store)
        loaded = true
        if let got = try? await ask("moneyTried", [], store) { tried = MoneyTried(got, streams: page.streams, now: Self.clock) }
        for id in Array(ideas.keys) { await loadIdea(id, store) }
    }

    func loadIdea(_ id: String, _ store: NexusStore) async {
        let got = try? await ask("moneyTried", [("stream", .string(id))], store)
        let next = MoneyTried(got, streams: page.streams, now: Self.clock)
        if ideas[id] != next { ideas[id] = next }
    }

    private func fill() {
        func s(_ x: JSONValue, _ k: String) -> String { x[k]?.string ?? "" }
        let by: [(String, [MoneyTable.Brand])] = (brands?["byStream"]?.object ?? []).map { id, list in
            (id, (list.array ?? []).map { MoneyTable.Brand(slug: s($0, "slug"), name: s($0, "name")) })
        }
        let next = MoneyTable.rows(page.streams, brands: Dictionary(by, uniquingKeysWith: { $1 }), look: Set(lines("quiet").map { s($0, "id") }))
        if next != rows { rows = next }
    }

    // MARK: changes

    /// writes one change; `quiet` leaves the reading again to the caller (Go through them, which goes on at once)
    @discardableResult func run(_ cmd: String, _ args: [(String, JSONValue)], _ store: NexusStore, quiet: Bool = false) async -> Bool {
        guard store.snapshot.readOnlyReason == nil else { problem = "The folder is read-only here, so nothing was written."; return false }
        do {
            _ = try await ask(cmd, args, store)
            if quiet { return true }
            store.reload()
            await load(store)
            return true
        } catch {
            if !quiet { await load(store) }
            problem = "Couldn't save that: \(error.localizedDescription)"
            return false
        }
    }

    @discardableResult func set(_ id: String, _ args: [(String, JSONValue)], _ store: NexusStore, quiet: Bool = false) async -> Bool {
        await run("moneyStream", [("stream", .string(id))] + args, store, quiet: quiet)
    }

    /// what a change says, with the way back
    private func say(_ words: String, _ store: NexusStore, undo: @escaping @MainActor () async -> Void) {
        store.toast = .init(message: words, action: .init(label: "Undo", testId: "money-undo") { Task { await undo() } })
    }

    /// the step is done (logged in Money ideas); Undo writes it back
    func done(_ x: MoneyMap.Stream, _ store: NexusStore) async {
        guard await set(x.id, [("did", .bool(true))], store) else { return }
        say("Done: \(x.next)", store) { await self.set(x.id, [("next", .string(x.next)), ("due", .string(x.due)), ("unlocks", .string(x.unlocks))], store) }
    }

    /// as it was before it was put aside or started: `moving` only where it was written, nothing where it was not
    static func before(_ x: MoneyMap.Stream) -> [(String, JSONValue)] { [("aside", .string("")), ("state", .string(x.started ? "moving" : x.open ? "" : x.state))] }

    func aside(_ x: MoneyMap.Stream, _ store: NexusStore) async {
        guard await set(x.id, [("aside", .string(Self.why)), ("state", .string("paused"))], store) else { return }
        say("Set aside: \(x.title)", store) { await self.set(x.id, Self.before(x), store) }
    }
    static let why = "You set it aside"

    /// A paused one is open again, not started. One set aside for its age or its date was never paused: he has looked at it now, which is enough, and
    /// starts nothing.
    func back(_ x: MoneyMap.Stream, why: String, _ store: NexusStore) async {
        guard x.state == "paused" else {
            if await set(x.id, [("looked", .bool(true))], store) { store.toast = .init(message: "Back: \(x.title)") }
            return
        }
        guard await set(x.id, [("state", .string("")), ("looked", .bool(true))], store) else { return }
        say("Back: \(x.title)", store) { await self.set(x.id, [("aside", .string(why)), ("state", .string("paused"))], store) }
    }

    func bid(_ b: MoneyTried.Bid, _ state: String, _ store: NexusStore) async {
        guard await run("moneyBid", [("id", .string(b.id)), ("state", .string(state))], store) else { return }
        say("\(b.title): \(MoneyTried.Bid.says(state).lowercased())", store) {
            await self.run("moneyBid", [("id", .string(b.id)), ("state", .string(b.state)), ("sent", .string(b.sent))], store)
        }
    }

    /// Claude's chat beside (iPad) or over (iPhone) the page, with the question written and not sent
    func talk(_ x: MoneyMap.Stream) {
        ClaudeChatSession.open(looking: "Money", draft: x.next.isEmpty ? "What should the next step for “\(x.title)” be?" : "Help me with my next money step for “\(x.title)”: \(x.next)")
    }

    func think(_ x: MoneyMap.Stream) {
        ClaudeChatSession.open(looking: "Money", draft: "What do you think of “\(x.title)” as a way to make money, now? Read what has been tried on it (Nexus › Money, id \(x.id)). Say in a few plain sentences whether to go on, change it or stop, and why, then save that as what you think of it.")
    }
}
