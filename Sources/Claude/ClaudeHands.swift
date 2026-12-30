import Foundation
import NexusCore

/// The app's side of what the Claude conversation can do (NexusCore ClaudeDo): the backend for tasks and the second brain, the device's
/// calendars, and the Browser's tabs.
@MainActor
enum ClaudeHands {
    /// Web tabs to arrange: the iPad's tab row is there.
    static var hasTabs: Bool { NavTabs.front?.hands != nil }

    /// The backend and the data folder's files. Built where it is used: the calls run off the main thread.
    nonisolated static func hands(_ folder: URL) -> ClaudeDo.Hands {
        ClaudeDo.Hands(call: { cmd, args in try SharedBackend.shared.call(cmd, args, folder: folder) },
                       read: { path in try? FolderAccess.read(folder.appendingPathComponent(path)) },
                       write: { path, text in
                           let url = folder.appendingPathComponent(path)
                           if let text { try FolderAccess.write(url, text) } else { try FileManager.default.removeItem(at: url) }
                           SharedBackend.shared.changed([path])
                       })
    }

    static func wrote(_ store: NexusStore) {
        store.reload()
        store.didWrite()
    }

    /// Runs a tool that needs no Accept.
    static func run(_ tool: String, _ json: String) async throws -> ClaudeDo.Done {
        let store = AppServices.store
        let input = try ClaudeDo.input(json)
        switch tool {
        case "calendar_events": return ClaudeDo.Done(try await AppServices.calendar.claudeEvents(input))
        case "web_tabs": return ClaudeDo.Done(webTabs())
        case "web_tabs_do": return try arrange(input)
        default:
            if ClaudeDo.changes.contains(tool), let why = store.snapshot.readOnlyReason { throw ClaudeDo.Problem(why) }
            let folder = store.folder
            let done = try await Task.detached(priority: .userInitiated) { try ClaudeDo.run(tool, try ClaudeDo.input(json), hands(folder)) }.value
            if ClaudeDo.changes.contains(tool) { wrote(store) }
            return done
        }
    }

    /// Takes a change back: a word on what was kept as it is, or nil. Throws why it can't.
    static func undo(_ u: ClaudeDo.Undo) async throws -> String? {
        if let steps = u.calendar { try AppServices.calendar.claudeUndo(steps); return nil }
        if u.closeTab != nil || u.showTab != nil || u.openAgain != nil { try undoTabs(u); return nil }
        if let name = u.wallet { return try await WalletModel.shared.claudeUndo(name) }
        let store = AppServices.store
        if let why = store.snapshot.readOnlyReason { throw ClaudeDo.Problem(why) }
        let folder = store.folder
        let device = Device.isPhone ? "iphone" : "ipad"
        let kept = try await Task.detached(priority: .userInitiated) { try ClaudeDo.undo(u, device: device, hands(folder)) }.value
        wrote(store)
        return kept
    }

    // MARK: the Browser's tabs

    static func webTabs() -> String {
        if Device.isPhone {
            let tabs = PhoneWebTabs.shared
            let lines: [String] = tabs.ids.compactMap { id in
                guard let m = BrowserModel.peek(id), !m.showStart, !m.address.isEmpty else { return nil }
                return "\(NavTabs.number(id)): \(m.title.isEmpty ? m.address : m.title), \(m.address)\(id == tabs.active ? " (in front)" : "")"
            }
            return lines.isEmpty ? "No web page is open." : lines.joined(separator: "\n")
        }
        guard hasTabs, let tabs = NavTabs.front else {
            let m = BrowserModel.shared
            return m.showStart || m.address.isEmpty ? "No web page is open." : "Open in the Browser: \(m.title), \(m.address)"
        }
        let lines = tabs.webPages().map { p in
            "\(NavTabs.number(p.id)): \(p.page.title.isEmpty ? p.page.address : p.page.title), \(p.page.address)\(p.id == tabs.active ? " (in front)" : "")"
        }
        return lines.isEmpty ? "No web page is open in a tab." : lines.joined(separator: "\n")
    }

    static func arrange(_ input: JSONValue) throws -> ClaudeDo.Done {
        let act = try ClaudeDo.tabAct(input)
        guard let tabs = NavTabs.front, let h = tabs.hands else { throw ClaudeDo.Problem("There are no web tabs to arrange on this device. Give him the link in your reply instead.") }
        let pages = tabs.webPages()
        func page(_ n: Int) throws -> (id: UUID, page: BrowserModel) {
            guard let p = pages.first(where: { NavTabs.number($0.id) == n }) else { throw ClaudeDo.Problem("No web tab \(n) is open (web_tabs lists them).") }
            return p
        }
        func done(_ words: String, _ undo: ClaudeDo.Undo) -> ClaudeDo.Done { ClaudeDo.Done(words + ".", card: ClaudeDo.Card(area: "Web tabs", words: words, undo: undo)) }
        switch act {
        case .open(let url):
            let id = h.open(url)
            return done("Opened \(url.host ?? url.absoluteString) in a new tab", ClaudeDo.Undo(closeTab: id.uuidString))
        case .show(let n):
            let p = try page(n)
            let was = tabs.active
            if was == p.id { return ClaudeDo.Done("That tab is in front already.") }
            h.show(p.id)
            return done("Brought \(name(p.page)) to the front", ClaudeDo.Undo(showTab: was.uuidString))
        case .close(let ns):
            var going: [(id: UUID, page: BrowserModel)] = []
            for n in ns { let p = try page(n); if !going.contains(where: { $0.id == p.id }) { going.append(p) } }
            if going.count >= tabs.list.count { throw ClaudeDo.Problem("One tab always stays: leave one out.") }
            let addresses = going.map { $0.page.address }
            let words = going.count == 1 ? "Closed \(name(going[0].page))" : "Closed \(going.count) web tabs"
            for g in going { h.close(g.id) }
            return done(words, ClaudeDo.Undo(openAgain: addresses))
        }
    }

    private static func name(_ m: BrowserModel) -> String { m.title.isEmpty ? (URL(string: m.address)?.host ?? "the page") : "“\(m.title)”" }

    private static func undoTabs(_ u: ClaudeDo.Undo) throws {
        guard let tabs = NavTabs.front, let h = tabs.hands else { throw ClaudeDo.Problem("The tabs aren’t there any more.") }
        if let t = u.closeTab {
            guard let id = UUID(uuidString: t), tabs.index(id) != nil else { throw ClaudeDo.Problem("That tab is closed already.") }
            guard tabs.list.count > 1 else { throw ClaudeDo.Problem("It is the only tab left, so it stays.") }
            h.close(id)
        }
        if let t = u.showTab {
            guard let id = UUID(uuidString: t), tabs.index(id) != nil else { throw ClaudeDo.Problem("The tab you were on is closed.") }
            h.show(id)
        }
        for a in u.openAgain ?? [] { if let url = URL(string: a) { h.reopen(url) } }
    }
}
