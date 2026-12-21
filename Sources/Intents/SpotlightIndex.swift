import CoreSpotlight
import UniformTypeIdentifiers
import NexusCore

/// Nexus in the system search (swipe down on the Home Screen): open tasks, workstreams and boards. Tapping one opens it in the
/// app (RootView's `onContinueUserActivity`). The index is made again when the folder changes, only when what it holds changed.
@MainActor
enum SpotlightIndex {
    static let domain = "app.nexus.mobile"
    /// What the index holds: each result's id and the words it shows; nil until this run of the app has indexed once.
    private static var indexed: [String: String]?
    private static var lastAsked = ""
    /// Bumped by each update, so only the newest one is worked out and an older one that finishes late doesn't index over it.
    private static var generation = 0

    /// One result, before it is made into a search item.
    private struct Entry: Sendable {
        var id: String, title: String, words: String
        var keywords: [String] = []
        var folder = false
    }

    /// The results are worked out off the main thread a moment after the last change (a run of ticks is one update), and only what
    /// changed goes to the system: every task made into a search item on the main thread was part of what each tick waited for.
    static func update(_ store: NexusStore) {
        guard CSSearchableIndex.isIndexingAvailable() else { return }
        let s = store.snapshot
        guard s.isDataFolder else { clear(); return }
        let today = store.today
        // the same read of the folder on the same day: indexed already (every coming back to the app asks for it again)
        let stamp = "\(s.root.path)|\(s.loadedAt.timeIntervalSince1970)|\(today)"
        guard stamp != lastAsked else { return }
        lastAsked = stamp
        generation += 1
        let gen = generation, planning = store.planning
        Task.detached(priority: .utility) {
            try? await Task.sleep(for: .seconds(2))
            guard await isNewest(gen) else { return }
            let found = entries(planning, today: today)
            await finish(found, generation: gen)
        }
    }

    private static func isNewest(_ gen: Int) -> Bool { gen == generation }

    /// Open tasks, workstreams and boards (a walk of every notebook folder: over a thousand boards after the OneNote import).
    nonisolated private static func entries(_ p: Planning, today: String) -> [Entry] {
        let s = p.s
        var out: [Entry] = []
        for t in p.open where t.hasId {
            let place = s.workstream(of: t)?.name ?? "Inbox"
            var parts = [place]
            if let d = t.due { parts.append("due " + Days.relative(d, today: today)) }
            if t.key { parts.append("★ key date") }
            if let w = t.waitingOn { parts.append("waiting on \(w)") }
            out.append(Entry(id: "task:\(t.id)", title: t.text, words: parts.joined(separator: " · "), keywords: t.tags + [place]))
        }
        for w in s.workstreams.values where !w.finished {
            out.append(Entry(id: "ws:\(w.id)", title: w.name, words: w.parked ? "Workstream (parked)" : "Workstream", keywords: w.aliases, folder: true))
        }
        for nb in Notebook.list(s.root) {
            for b in nb.allBoards { out.append(Entry(id: "board:\(b.board.path)", title: b.board.name, words: "Board in \(b.place)")) }
        }
        return out
    }

    private static func finish(_ found: [Entry], generation gen: Int) {
        guard gen == generation else { return }
        let index = CSSearchableIndex.default()
        let before = indexed
        var now: [String: String] = [:]
        var items: [CSSearchableItem] = []
        for e in found {
            let key = e.title + "\n" + e.words + "\n" + e.keywords.joined(separator: ",")
            now[e.id] = key
            if before?[e.id] == key { continue }
            let a = CSSearchableItemAttributeSet(contentType: e.folder ? .folder : e.id.hasPrefix("task:") ? .text : .content)
            a.title = e.title
            a.contentDescription = e.words
            if !e.keywords.isEmpty { a.keywords = e.keywords }
            items.append(CSSearchableItem(uniqueIdentifier: e.id, domainIdentifier: domain, attributeSet: a))
        }
        indexed = now
        guard let was = before else {
            // the first time in this run of the app: what an earlier run left is cleared first
            index.deleteSearchableItems(withDomainIdentifiers: [domain]) { _ in index.indexSearchableItems(items) }
            return
        }
        let gone = was.keys.filter { now[$0] == nil }
        if !gone.isEmpty { index.deleteSearchableItems(withIdentifiers: Array(gone)) }
        if !items.isEmpty { index.indexSearchableItems(items) }
    }

    static func clear() {
        generation += 1
        lastAsked = ""
        if let indexed, indexed.isEmpty { return }
        indexed = [:]
        CSSearchableIndex.default().deleteSearchableItems(withDomainIdentifiers: [domain])
    }

    /// What a tapped result is: ("task", id), ("ws", id) or ("board", path).
    static func target(_ activity: NSUserActivity) -> (kind: String, value: String)? {
        guard let id = activity.userInfo?[CSSearchableItemActivityIdentifier] as? String, let colon = id.firstIndex(of: ":") else { return nil }
        return (String(id[..<colon]), String(id[id.index(after: colon)...]))
    }
}
