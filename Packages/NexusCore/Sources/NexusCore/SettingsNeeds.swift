import Foundation

/// What Settings says before a section opens (Dec 23 2026, the laptop's settingsState.ts): what needs him, each with the one press
/// that fixes it, or one line when nothing does; and a word on each section's row. Only from what this device already knows: nothing
/// here asks the network, and a fact that isn't known is left out, never guessed.
public enum SettingsNeeds {
    /// Where sync stands, in the terms Settings needs.
    public enum Sync: Equatable, Sendable {
        case off, notSetUp, working, inSync, offline, problem(String)
        /// many deletions here, held until he says
        case held(Int)
        /// the first sync's question: this device's files or the hub's
        case choose
        case noFolder, hubEmpty
    }
    /// A permission iOS keeps: `unknown` until it has been read.
    public enum Access: Equatable, Sendable { case unknown, notAsked, allowed, refused }

    public struct Facts: Equatable, Sendable {
        public var device = "iPad"
        public var folderFound = true
        public var readOnly: String?
        /// files in the folder that couldn't be read as they are
        public var fileProblems = 0
        public var sync: Sync = .off
        /// changes here the hub hasn't got
        public var waiting = 0
        /// files changed in two places
        public var conflicts = 0
        /// files sync could not send or fetch
        public var notSynced = 0
        public var lastSynced: Date?
        public var calendars: Access = .unknown
        public var remindersOn = true
        public var notices: Access = .unknown
        /// Claude uses the API key (else his plan, through the hub)
        public var claudeOnKey = false
        public var hasKey = false
        /// the hub's address and token are filled in (his plan answers through it)
        public var hubSet = true
        public var installUntil: Date?
        /// nil until they have been compared
        public var shortcutClashes: Int?
        public init() {}
    }

    /// What the press does; `page` opens the need's section.
    public enum Press: Equatable, Sendable { case page, syncNow, askCalendars, appSettings, noticeSettings, addKey, shortcuts }

    public struct Need: Equatable, Sendable, Identifiable {
        public let id: String
        public let text: String
        public let sub: String
        public let button: String
        public let press: Press
        /// the section it belongs to (SettingsFind's key)
        public let section: String
        /// something has stopped, not only waits
        public let bad: Bool
    }

    /// The hub counts as away once it hasn't answered for this long: a laptop bag or a train is not a problem.
    public static let longAway: TimeInterval = 12 * 3600

    /// What needs him: what stopped first, then what waits, each in the order below.
    public static func needs(_ f: Facts, now: Date, calendar: Calendar = .current) -> [Need] {
        let all: [Need] = folder(f) + sync(f, now: now) + access(f) + claude(f) + install(f, now: now, calendar: calendar) + small(f)
        return all.filter(\.bad) + all.filter { !$0.bad }
    }

    private static func folder(_ f: Facts) -> [Need] {
        if !f.folderFound {
            // sync's page has the button that downloads it again
            let bySync: Bool = f.sync == .noFolder
            return [Need(id: "folder", text: "No data folder here", sub: "The folder has no nexus.yaml, so there is nothing to show.",
                         button: bySync ? "Get it back" : "Choose one", press: .page, section: bySync ? "sync" : "folder", bad: true)]
        }
        if let why = f.readOnly {
            return [Need(id: "readonly", text: "The data folder is read only", sub: why, button: "Look", press: .page, section: "folder", bad: true)]
        }
        return []
    }

    private static func sync(_ f: Facts, now: Date) -> [Need] {
        var out: [Need] = []
        func add(_ text: String, _ sub: String, _ button: String, _ press: Press = .page, bad: Bool = false) {
            out.append(Need(id: "sync", text: text, sub: sub, button: button, press: press, section: "sync", bad: bad))
        }
        switch f.sync {
        case .notSetUp: add("Sync isn't set up yet", "It needs the hub's address and token.", "Set it up")
        case .problem(let why): add("Sync has a problem", why.isEmpty ? "The last sync didn't finish." : why, "Sync now", .syncNow, bad: true)
        case .held(let n): add(n == 1 ? "1 deletion is held" : "\(n) deletions are held", "Files are gone from this \(f.device). Bring them back, or delete them everywhere.", "Choose")
        case .choose: add("Sync waits for you", "This \(f.device) and the hub both have files. Choose how to start.", "Choose")
        case .hubEmpty: add("The hub is empty", "Sync the laptop with it first.", "Look")
        case .noFolder where f.folderFound: add("Sync can't find the data folder", "The folder has no nexus.yaml.", "Look")
        case .offline where away(f, now: now):
            var sub: String = f.lastSynced.map { "Last synced \(SyncChip.ago($0, now))." } ?? "It hasn't synced yet."
            if f.waiting > 0 { sub += f.waiting == 1 ? " 1 change waits here." : " \(f.waiting) changes wait here." }
            add("The hub can't be reached", sub, "Try again", .syncNow)
        default: break
        }
        guard f.sync != .off else { return out }
        if f.conflicts > 0 {
            out.append(Need(id: "conflicts", text: f.conflicts == 1 ? "1 file changed in two places" : "\(f.conflicts) files changed in two places",
                            sub: "Both versions were kept.", button: f.conflicts == 1 ? "See it" : "See them", press: .page, section: "sync", bad: false))
        }
        if f.notSynced > 0 {
            out.append(Need(id: "notsynced", text: f.notSynced == 1 ? "1 file didn't sync" : "\(f.notSynced) files didn't sync",
                            sub: "Everything else did.", button: "See why", press: .page, section: "sync", bad: false))
        }
        return out
    }

    private static func away(_ f: Facts, now: Date) -> Bool {
        guard let last = f.lastSynced else { return true }
        return now.timeIntervalSince(last) >= longAway
    }

    private static func access(_ f: Facts) -> [Need] {
        var out: [Need] = []
        if f.calendars == .refused {
            out.append(Need(id: "calendar", text: "Nexus can't see your calendars", sub: "Calendar access is off in the \(f.device)'s Settings.",
                            button: "Turn it on", press: .appSettings, section: "calendar", bad: true))
        }
        if f.remindersOn && f.notices == .refused {
            out.append(Need(id: "notices", text: "Reminders can't reach you", sub: "Notifications are off in the \(f.device)'s Settings.",
                            button: "Turn them on", press: .noticeSettings, section: "reminders", bad: true))
        }
        return out
    }

    private static func claude(_ f: Facts) -> [Need] {
        if f.claudeOnKey {
            guard !f.hasKey else { return [] }
            return [Need(id: "claude", text: "Claude has no API key", sub: "Add one, or let Claude use your plan.", button: "Add a key",
                         press: .addKey, section: "claude", bad: false)]
        }
        // (sync says it already when it is on without an address)
        guard !f.hubSet, f.sync != .notSetUp else { return [] }
        return [Need(id: "claude", text: "Claude can't reach your plan", sub: "It answers through the hub, whose address or token is missing.",
                     button: "Set it up", press: .page, section: "sync", bad: false)]
    }

    private static func install(_ f: Facts, now: Date, calendar: Calendar) -> [Need] {
        guard let until = f.installUntil, InstallExpiry.warns(until: until, now: now, calendar: calendar) else { return [] }
        let last: Bool = InstallExpiry.daysLeft(until: until, now: now, calendar: calendar) <= 0
        return [Need(id: "install", text: "Nexus stops \(InstallExpiry.stops(until, now: now, calendar: calendar))",
                     sub: "Reinstall it from the G14 with Sideloadly before then.", button: "Look", press: .page, section: "about", bad: last)]
    }

    private static func small(_ f: Facts) -> [Need] {
        var out: [Need] = []
        if f.folderFound && f.fileProblems > 0 {
            out.append(Need(id: "files", text: f.fileProblems == 1 ? "1 file to check" : "\(f.fileProblems) files to check",
                            sub: "Nexus couldn't read all of what is in the data folder.", button: "Look", press: .page, section: "folder", bad: false))
        }
        if let n = f.shortcutClashes, n > 0 {
            out.append(Need(id: "shortcuts", text: n == 1 ? "1 shortcut clashes" : "\(n) shortcuts clash", sub: "The same key does two things.",
                            button: "Fix", press: .shortcuts, section: "shortcuts", bad: false))
        }
        // last: nothing is broken, but nothing comes in either
        if f.calendars == .notAsked {
            out.append(Need(id: "calendar", text: "Your calendars aren't here yet", sub: "Today and the Planner can't see your events.",
                            button: "Show them", press: .askCalendars, section: "calendar", bad: false))
        }
        return out
    }

    /// The line over them, or the one line when nothing needs him: only what is known to be fine.
    public static func line(_ f: Facts, needs: [Need]) -> String {
        if needs.count == 1 { return "1 thing needs you" }
        if !needs.isEmpty { return "\(needs.count) things need you" }
        var good: [String] = []
        if f.calendars == .allowed { good.append("calendars connected") }
        if f.sync == .inSync { good.append("in sync") }
        if f.remindersOn && f.notices == .allowed { good.append("reminders on") }
        return good.isEmpty ? "All is well." : "All is well: \(good.joined(separator: ", "))."
    }

    /// What a section's own page says first, before its settings: Calendars and Sync. What Sync asks in a block of its own there (how to
    /// start, deletions held, a missing folder, both versions of a file) is left to that block, so nothing is said twice.
    public static func first(on section: String, _ f: Facts, needs: [Need]) -> [Need] {
        let ids: Set<String>
        switch (section, f.sync) {
        case ("calendar", _): ids = ["calendar"]
        case ("sync", .choose), ("sync", .held), ("sync", .noFolder): ids = ["claude"]
        case ("sync", _): ids = ["sync", "claude"]
        default: return []
        }
        return needs.filter { $0.section == section && ids.contains($0.id) }
    }

    /// The word on a section's row.
    public struct Mark: Equatable, Sendable {
        public let word: String
        public let needs: Bool
        public init(_ word: String, needs: Bool = false) { self.word = word; self.needs = needs }
    }

    /// A word for each section where one is known; one that needs him says so instead.
    public static func marks(_ f: Facts, needs: [Need]) -> [String: Mark] {
        var out: [String: Mark] = [:]
        switch f.sync {
        case .off: out["sync"] = Mark("Off")
        case .working: out["sync"] = Mark("Syncing")
        case .offline: out["sync"] = Mark("Offline")
        case .inSync: out["sync"] = Mark("On")
        default: break
        }
        if f.calendars == .allowed { out["calendar"] = Mark("On") }
        if f.calendars == .notAsked { out["calendar"] = Mark("Not connected") }
        if !f.remindersOn { out["reminders"] = Mark("Off") } else if f.notices == .allowed { out["reminders"] = Mark("On") }
        if !f.claudeOnKey { out["claude"] = Mark("Your plan") } else if f.hasKey { out["claude"] = Mark("API key") }
        for n in needs where n.press != .askCalendars { out[n.section] = Mark("Needs you", needs: true) }
        return out
    }
}

/// Settings' sections in a few named groups, in the order they are listed (the iPad's list, the iPhone's rows).
public enum SettingsGroups {
    public struct Group: Equatable, Sendable, Identifiable {
        public let name: String
        public let keys: [String]
        public var id: String { name }
    }
    public static let all: [Group] = [
        Group(name: "You and your day", keys: ["calendar", "reminders", "live", "widgets"]),
        Group(name: "Connected", keys: ["sync", "laptop", "share", "smarthome"]),
        Group(name: "Claude and voice", keys: ["claude", "chat", "tutor", "recordings", "usage", "voice", "duet"]),
        Group(name: "This app", keys: ["look", "notes", "shortcuts", "homeicons", "folder", "about"]),
    ]
    /// "Your actions" and "What Claude did" are one row to History.
    static func row(_ key: String) -> String { key == "actions" ? "duet" : key }

    /// The groups with only the sections a search finds, empty groups left out (all of them for no words).
    public static func found(_ q: String) -> [Group] {
        let keys: Set<String> = Set(SettingsFind.found(q).map { row($0.key) })
        return all.compactMap { g in
            let some: [String] = g.keys.filter { keys.contains($0) }
            return some.isEmpty ? nil : Group(name: g.name, keys: some)
        }
    }

    /// The list's first row while something needs him, a page like the sections.
    public static let needsYou = "needs"

    /// What is open beside the list to start: Needs you when something does, else the first section.
    public static func start(_ needs: [SettingsNeeds.Need]) -> String { needs.isEmpty ? all[0].keys[0] : needsYou }

    /// The line under an open section's name: where it shows or what it is for. Nil where the name says it.
    public static func about(_ key: String, device: String) -> String? {
        switch key {
        case "calendar": return "Shows in Today, Planner and Calendar"
        case "reminders": return "What this \(device) tells you, and when"
        case "live": return "Shows on the Lock Screen"
        case "widgets": return "Shows on the Home Screen"
        case "sync": return "Keeps this \(device) the same as the laptop"
        case "laptop": return "Reach the laptop from this \(device)"
        case "share": return "Send things to Nexus from other apps"
        case "claude": return "For every Claude feature on this \(device)"
        case "chat": return "Shows in Claude"
        case "tutor": return "The voices that read to you"
        case "recordings": return "Shows while a class or meeting records"
        case "look": return "How Nexus looks on this \(device)"
        case "notes": return "Shows in boards"
        case "folder": return "Where your files are on this \(device)"
        default: return nil
        }
    }
}
