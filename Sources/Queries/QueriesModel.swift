import Foundation
import NexusCore

/// A project's queries on this device (NexusCore Queries): asked of the G14 through the hub's mail door each time the page shows, kept
/// in memory only (they are strangers' details, so no file and no index here ever holds them). His changes to a draft are kept here
/// until the G14 has them, so a dropped connection loses nothing he typed.
@MainActor
@Observable
final class QueriesModel {
    static let shared = QueriesModel()

    private(set) var pages: [String: Queries.Page] = [:]
    /// why the last look failed, by project
    private(set) var trouble: [String: String] = [:]
    /// changed drafts not saved yet: "project/person/channel"
    private(set) var edits: [String: Queries.Draft] = [:]
    /// counts what was changed from here, so an answer asked for before a change never puts the old words back
    @ObservationIgnored private var stamp = 0
    @ObservationIgnored private var saving: Set<String> = []

    private static func known(_ project: String) -> String { "queries.known." + project }

    /// The project's page has a Queries section: it has a mailbox (or people kept from one), or it had one when last asked.
    func shows(_ project: String) -> Bool {
        if let p = pages[project] { return p.shows }
        return trouble[project] != nil && UserDefaults.standard.bool(forKey: Self.known(project))
    }

    func person(_ project: String, _ id: String) -> Queries.Person? {
        pages[project]?.people.first { $0.id == id }
    }

    static func words(_ error: Error) -> String { (error as? MailError)?.words ?? error.localizedDescription }

    func load(_ project: String) async {
        let asked = stamp
        do {
            let v = try await MailService.shared.call("queries", [("project", .string(project))])
            guard asked == stamp else { return }
            let page = Queries.page(v)
            if pages[project] != page { pages[project] = page }
            trouble[project] = nil
            UserDefaults.standard.set(page.shows, forKey: Self.known(project))
        } catch {
            if error is CancellationError || (error as? URLError)?.code == .cancelled { return }
            trouble[project] = Self.words(error)
        }
    }

    /// While the page is on screen: again every few seconds while Claude reads or writes, else once a minute.
    func watch(_ project: String) async {
        while !Task.isCancelled {
            await load(project)
            // a project with no mailbox is asked once
            guard shows(project) else { return }
            let busy = pages[project]?.busy ?? false
            try? await Task.sleep(for: .seconds(busy ? 4 : 60))
        }
    }

    /// Looks in the mailbox now. The G14's Claude reads what is new within a minute, and the page shows it then.
    func readNow(_ project: String) async throws {
        _ = try await MailService.shared.call("mailSync", [("box", .string(project))])
        await load(project)
    }

    struct Done {
        var words: String
        /// `queryUndo`'s arguments, when it can be taken back
        var undo: JSONValue?
    }

    /// `queryDo`: sent, replied, called (with `more`: when, answered, minutes, note), close, reopen or redraft.
    func act(_ project: String, _ id: String, _ what: String, _ channel: Queries.Channel? = nil, more: [(String, JSONValue)] = []) async throws -> Done {
        var args: [(String, JSONValue)] = [("project", .string(project)), ("id", .string(id)), ("do", .string(what))]
        if let c = channel { args.append(("channel", .string(c.rawValue))) }
        args += more
        let v = try await MailService.shared.call("queryDo", args)
        stamp += 1
        // written again: Claude's new words take the place of his changes, as the button says
        if what == "redraft" { for c in Queries.Channel.allCases { edits[Self.key(project, id, c)] = nil } }
        await load(project)
        return Done(words: v["words"]?.string ?? "Done", undo: v["undo"])
    }

    /// Takes one back; the words to show.
    func undo(_ project: String, _ token: JSONValue) async throws -> String {
        let v = try await MailService.shared.call("queryUndo", token.object ?? [])
        stamp += 1
        await load(project)
        if let kept = v["kept"]?.string { return "Not undone: " + kept }
        return "Undone"
    }

    // MARK: drafts

    private static func key(_ project: String, _ id: String, _ c: Queries.Channel) -> String { "\(project)/\(id)/\(c.rawValue)" }

    /// The draft as he has it now: his unsaved changes, else what the G14 holds.
    func draft(_ project: String, _ p: Queries.Person, _ c: Queries.Channel) -> Queries.Draft {
        edits[Self.key(project, p.id, c)] ?? p.drafts[c] ?? Queries.Draft()
    }

    func edit(_ project: String, _ p: Queries.Person, _ c: Queries.Channel, _ d: Queries.Draft) {
        // (a text field also "changes" to what it already holds when it is drawn)
        guard d != draft(project, p, c) else { return }
        edits[Self.key(project, p.id, c)] = d
    }

    func unsaved(_ project: String, _ id: String, _ c: Queries.Channel) -> Bool { edits[Self.key(project, id, c)] != nil }

    /// Saves his changes to a draft, one save at a time. Throws when the G14 didn't take them (they stay here).
    func save(_ project: String, _ id: String, _ c: Queries.Channel) async throws {
        let key = Self.key(project, id, c)
        while saving.contains(key) { try await Task.sleep(for: .milliseconds(60)) }
        guard let d = edits[key] else { return }
        saving.insert(key)
        defer { saving.remove(key) }
        var args: [(String, JSONValue)] = [("project", .string(project)), ("id", .string(id)), ("do", .string("draft"))]
        args.append(("channel", .string(c.rawValue)))
        args.append(("body", .string(d.body)))
        if c == .email { args.append(("subject", .string(d.subject))) }
        _ = try await MailService.shared.call("queryDo", args)
        stamp += 1
        if var page = pages[project], let i = page.people.firstIndex(where: { $0.id == id }) {
            page.people[i].drafts[c] = d
            pages[project] = page
        }
        if edits[key] == d { edits[key] = nil }
    }

    /// The composer's start for their email, from what the G14 holds now (after `save`).
    func mail(_ project: String, _ id: String) async throws -> MailBox.Draft {
        let v = try await MailService.shared.call("queries", [("project", .string(project))])
        let page = Queries.page(v)
        guard let b = page.mailbox, b.connected else { throw MailError(words: "The G14 isn't signed in to this project's mailbox. Copy the words instead.") }
        guard let p = page.people.first(where: { $0.id == id }), let d = Queries.mail(p, on: page) else {
            throw MailError(words: "There is no email to write to them yet.")
        }
        return d
    }

    /// Sends it from the project's mailbox: it waits a few seconds on the G14 for Undo, like any mail (the bar at the page's foot).
    func send(_ d: MailBox.Draft) async throws {
        let mail = MailService.shared
        var args: [(String, JSONValue)] = d.args.object ?? []
        let html: String = RichWords.shared.mailHtml(d.body)
        if !html.isEmpty { args.append(("html", .string(html))) }
        args.append(("undo", .bool(true)))
        let v = try await mail.call("mailSend", args)
        if let q = v["queued"]?.string {
            mail.queued(MailPending(id: q, at: v["at"]?.number ?? 0, later: false, thread: d.threadId, box: d.box))
        } else {
            mail.changed()
        }
    }

    // MARK: the country a number written without its code is from

    private static func countryKey(_ project: String) -> String { "queries.country." + project }
    func number(_ project: String, _ p: Queries.Person) -> String? {
        p.wa ?? Queries.waNumber(p.phone, country: UserDefaults.standard.string(forKey: Self.countryKey(project)) ?? "")
    }
    func setCountry(_ project: String, _ code: String) { UserDefaults.standard.set(code, forKey: Self.countryKey(project)) }
}
