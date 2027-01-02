import SwiftUI
import NexusCore

/// His page alerts (NexusCore `PageAlerts`; nexus pagealerts.rs), through the shared backend on the laptop's files. The computer at home
/// looks at the pages; here an alert is made, listed and changed. The core on the iPad opens no web page itself, so this device reads
/// the page and hands it in (`pages`), as for a card of a link (SourceReader).
@MainActor @Observable
final class PageAlertsModel {
    static let shared = PageAlertsModel()
    /// changed and unseen first; empty until read
    private(set) var items: [PageAlerts.Alert] = []
    /// this build's core knows page alerts: without it nothing of them shows
    private(set) var able = false
    @ObservationIgnored private var asked = 0

    func load(_ store: NexusStore) async {
        guard store.snapshot.isDataFolder else { items = []; able = false; return }
        let folder = store.folder, knew = able
        asked += 1
        let mine = asked
        let got = await Task.detached(priority: .userInitiated) { () -> (Bool, [PageAlerts.Alert]) in
            // (asked with no alert it writes nothing and says what is missing)
            guard knew || SharedBackend.shared.knows("pageAlertPut", folder: folder) else { return (false, []) }
            return (true, ((try? SharedBackend.shared.call("pageAlerts", [], folder: folder)).map(PageAlerts.list)) ?? [])
        }.value
        guard mine == asked else { return } // a later read is on its way
        able = got.0
        if items != got.1 { items = got.1 }
    }

    // MARK: the commands that read the page

    /// The page as it is now: what can be watched on it, or why it can't.
    func look(_ url: String, _ store: NexusStore) async throws -> PageAlerts.Look {
        PageAlerts.Look(try await Self.ask("pageAlertLook", [("url", .string(url))], store.folder))
    }

    /// What making or changing one came to: made (`already`: what he waits for is so now), or why not.
    enum Answer: Equatable { case done(already: Bool), no(String) }

    func make(url: String, title: String, _ d: PageAlerts.Draft, _ store: NexusStore) async throws -> Answer {
        let alert: JSONValue = .object([("url", .string(url)), ("title", .string(title)), ("on", .bool(true))] + d.fields())
        let v = try await Self.ask("pageAlertMake", [("alert", alert)], store.folder)
        return await finish(v, store)
    }

    func change(_ a: PageAlerts.Alert, _ set: [(String, JSONValue)], _ store: NexusStore, words: String) async throws -> Answer {
        let v = try await Self.ask("pageAlertChange", [("id", .string(a.id)), ("set", .object(set))], store.folder)
        let answer = await finish(v, store)
        if case .done = answer, let before = v["before"], before.object != nil { offerUndo(before, words, store) }
        return answer
    }

    private func finish(_ v: JSONValue, _ store: NexusStore) async -> Answer {
        if let why = PageAlerts.refusal(v) { return .no(why) }
        store.didWrite()
        await load(store)
        return .done(already: v["already"]?.bool == true)
    }

    // MARK: the ones that only write a file

    func remove(_ a: PageAlerts.Alert, _ store: NexusStore) async {
        guard let v = await run("pageAlertDrop", [("id", .string(a.id))], store), let before = v["before"] else { return }
        offerUndo(before, "Page alert removed", store)
    }

    func pause(_ a: PageAlerts.Alert, _ store: NexusStore) async {
        do {
            if case .no(let why) = try await change(a, [("on", .bool(!a.on))], store, words: a.on ? "Page alert paused" : "Page alert on again") { store.toast = .init(message: why) }
        } catch { store.toast = .init(message: Self.words(error)) }
    }

    func seen(_ a: PageAlerts.Alert, _ store: NexusStore) async {
        guard a.unseen > 0 else { return }
        _ = await run("pageAlertSeen", [("id", .string(a.id))], store)
    }

    @discardableResult
    private func run(_ cmd: String, _ args: [(String, JSONValue)], _ store: NexusStore) async -> JSONValue? {
        let folder = store.folder
        do {
            let v = try await Task.detached(priority: .userInitiated) { try SharedBackend.shared.call(cmd, args, folder: folder) }.value
            store.didWrite()
            await load(store)
            return v
        } catch {
            store.toast = .init(message: Self.words(error))
            return nil
        }
    }

    private func offerUndo(_ before: JSONValue, _ words: String, _ store: NexusStore) {
        store.toast = .init(message: words)
        store.toast?.action = NexusStore.ToastAction(label: "Undo", testId: "toast-undo-action") {
            Task { @MainActor in await PageAlertsModel.shared.run("pageAlertPut", [("alert", before)], store) }
        }
    }

    static func words(_ error: Error) -> String { (error as? SharedBackend.Failure)?.description ?? error.localizedDescription }

    // MARK: reading the page

    /// as the computer at home asks for it (nexus studioshop.rs `UA`), so both are shown the same page
    private nonisolated static let agent = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/130 Safari/537.36 Nexus/1.0"

    private nonisolated static func ask(_ cmd: String, _ args: [(String, JSONValue)], _ folder: URL) async throws -> JSONValue {
        let v = try await SourceCard.handed(args, ask: { all in
            try await Task.detached(priority: .userInitiated) { try SharedBackend.shared.call(cmd, all, folder: folder) }.value
        }, fetch: { want in
            var out: [String: SourceCard.Page] = [:]
            for a in want { out[a] = PageAlertTest.on ? PageAlertTest.page(a) : await SourceReader.page(a, most: 4 << 20, agent: agent) }
            return out
        })
        guard let v else { throw SharedBackend.Failure(description: "This page sends Nexus round in circles, so it can't be watched.") }
        return v
    }
}

/// The UI tests' pages and alerts (`-NexusTestPageAlerts`, with `-NexusTestBrowser`; UITests/PageAlertsTests): no site is asked.
enum PageAlertTest {
    static let on = ProcessInfo.processInfo.arguments.contains("-NexusTestPageAlerts")
    static let shop = "https://shop.example/robot-arm"

    static func page(_ address: String) -> SourceCard.Page {
        if address.hasPrefix("https://private.example") { return .status(403) }
        guard address == shop else {
            return .words("<title>Applications</title><main><h1>Undergraduate applications</h1><p>Applications open on 3 March 2027.</p><p>Each course has a form of its own, and the dates are the same for all of them.</p></main>")
        }
        return .words("<title>Robot arm kit | Shop</title><script type='application/ld+json'>{\"@type\":\"Product\",\"name\":\"Robot arm kit\",\"offers\":{\"price\":\"8499\",\"priceCurrency\":\"INR\",\"availability\":\"https://schema.org/OutOfStock\"}}</script><main><h1>Robot arm kit</h1><p>Six servo motors, an aluminium frame and every screw it needs.</p><p>Sent within two days of the order.</p></main>")
    }

    /// Three alerts as the laptop writes them, one with a change he hasn't seen, and the looks of the computer at home.
    static func seed(_ root: URL) {
        try? FileManager.default.removeItem(at: root.appendingPathComponent("page-alerts"))
        let now: Double = Date().timeIntervalSince1970 * 1000, hour: Double = 3_600_000
        let made: Double = now - 72 * hour
        func alert(_ id: String, _ url: String, _ title: String, _ rest: String, on: Bool = true, ago: Double) {
            let at = Int(made - ago * hour)
            write(root, "page-alerts/\(id).json", "{\"id\": \"\(id)\", \"url\": \"\(url)\", \"title\": \"\(title)\", \(rest), \"every\": \"6h\", \"on\": \(on), \"made\": \(at), \"since\": \(at)}")
        }
        func looks(_ id: String, _ base: String, _ changes: String, ago: Double) {
            write(root, "page-alerts/looks/\(id)-g14.json", "{\"since\": \(Int(made - ago * hour)), \"at\": \(Int(now - 2 * hour)), \"next\": \(Int(now + 4 * hour)), \"base\": {\"at\": \(Int(now - 5 * hour)), \"day\": \"\", \"v\": \(base)}, \"noise\": [], \"size\": 900, \"changes\": [\(changes)]}")
        }
        alert("sensor-0a1b2c", "https://shop.example/sensor", "Distance sensor", "\"look\": {\"kind\": \"price\"}, \"counts\": {\"kind\": \"drop\"}", ago: 0)
        looks("sensor-0a1b2c", "{\"price\": 6999, \"currency\": \"INR\"}",
              "{\"id\": \"c2\", \"at\": \(Int(now - 5 * hour)), \"kind\": \"price\", \"words\": \"Distance sensor is ₹6,999 (was ₹7,499)\", \"detail\": \"\", \"was\": \"₹7,499\", \"now\": \"₹6,999\", \"told\": true},"
              + "{\"id\": \"c1\", \"at\": \(Int(now - 30 * hour)), \"kind\": \"price\", \"words\": \"Distance sensor is ₹7,499 (was ₹6,899)\", \"detail\": \"\", \"was\": \"₹6,899\", \"now\": \"₹7,499\", \"told\": false}", ago: 0)
        alert("dates-3d4e5f", "https://uni.example/apply", "Undergraduate applications", "\"look\": {\"kind\": \"page\"}, \"counts\": {\"kind\": \"appear\", \"words\": \"Applications are open\"}, \"only\": \"only for 2027 entry\"", ago: -1)
        looks("dates-3d4e5f", "{\"present\": false}", "", ago: -1)
        alert("results-6a7b8c", "https://exams.example/results", "Results day", "\"look\": {\"kind\": \"page\"}, \"counts\": {\"kind\": \"any\"}", on: false, ago: -2)
    }

    private static func write(_ root: URL, _ rel: String, _ text: String) {
        let u = root.appendingPathComponent(rel)
        try? FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? FolderAccess.write(u, text + "\n")
    }
}
