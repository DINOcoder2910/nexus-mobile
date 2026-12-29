import XCTest
@testable import NexusCore

/// What Settings opens on: facts in, what needs him and the one line out (SettingsNeeds), and the groups its sections are listed in.
final class SettingsNeedsTests: XCTestCase {
    private var utc: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; return c }
    private let now = Date(timeIntervalSince1970: 1_798_020_000) // Wed 23 Dec 2026, 10:00 UTC

    private func well() -> SettingsNeeds.Facts {
        var f = SettingsNeeds.Facts()
        f.sync = .inSync; f.lastSynced = now; f.calendars = .allowed; f.notices = .allowed; f.claudeOnKey = true; f.hasKey = true; f.shortcutClashes = 0
        return f
    }
    private func needs(_ f: SettingsNeeds.Facts) -> [SettingsNeeds.Need] { SettingsNeeds.needs(f, now: now, calendar: utc) }
    private func ids(_ f: SettingsNeeds.Facts) -> [String] { needs(f).map(\.id) }

    func testAllIsWellSaysOnlyWhatIsKnown() {
        var f = well()
        XCTAssertEqual(ids(f), [])
        XCTAssertEqual(SettingsNeeds.line(f, needs: []), "All is well: calendars connected, in sync, reminders on.")
        f.calendars = .unknown; f.notices = .unknown; f.sync = .working; f.shortcutClashes = nil
        XCTAssertEqual(ids(f), [], "what isn't known is no problem")
        XCTAssertEqual(SettingsNeeds.line(f, needs: []), "All is well.")
        f.sync = .off
        XCTAssertEqual(ids(f), [], "sync switched off is his choice")
    }

    func testWhatStoppedComesFirst() {
        var f = well()
        f.conflicts = 2; f.shortcutClashes = 1; f.calendars = .refused; f.notices = .refused
        XCTAssertEqual(ids(f), ["calendar", "notices", "conflicts", "shortcuts"])
        XCTAssertEqual(needs(f).map(\.press), [.appSettings, .noticeSettings, .page, .shortcuts])
        XCTAssertEqual(SettingsNeeds.line(f, needs: needs(f)), "4 things need you")
        f.remindersOn = false
        XCTAssertFalse(ids(f).contains("notices"), "reminders switched off need no permission")
    }

    func testTheHubAwayForLong() {
        var f = well()
        f.sync = .offline; f.lastSynced = now.addingTimeInterval(-3600); f.waiting = 3
        XCTAssertEqual(ids(f), [], "an hour away is no problem")
        XCTAssertEqual(SettingsNeeds.marks(f, needs: [])["sync"]?.word, "Offline")
        f.lastSynced = now.addingTimeInterval(-2 * 86400)
        XCTAssertEqual(needs(f).first?.sub, "Last synced 2 days ago. 3 changes wait here.")
        XCTAssertEqual(needs(f).first?.press, .syncNow)
        f.lastSynced = nil; f.waiting = 0
        XCTAssertEqual(needs(f).first?.sub, "It hasn't synced yet.")
    }

    func testSyncAsks() {
        var f = well()
        for (s, button) in [(SettingsNeeds.Sync.notSetUp, "Set it up"), (.held(40), "Choose"), (.choose, "Choose"), (.hubEmpty, "Look"), (.problem("The hub said no."), "Sync now")] {
            f.sync = s
            XCTAssertEqual(needs(f).map(\.button), [button], "\(s)")
            XCTAssertEqual(needs(f).first?.section, "sync")
        }
        XCTAssertEqual(needs(f).first?.sub, "The hub said no.")
    }

    func testTheFolder() {
        var f = well()
        f.folderFound = false
        XCTAssertEqual(needs(f).map(\.section), ["folder"])
        f.sync = .noFolder
        XCTAssertEqual(needs(f).map(\.section), ["sync"], "said once, where it can be downloaded again")
        f = well(); f.readOnly = "A newer Nexus wrote it."; f.fileProblems = 1
        XCTAssertEqual(ids(f), ["readonly", "files"])
        XCTAssertEqual(needs(f).first?.sub, "A newer Nexus wrote it.")
    }

    func testClaude() {
        var f = well()
        f.hasKey = false
        XCTAssertEqual(needs(f).map(\.press), [.addKey])
        f.claudeOnKey = false
        XCTAssertEqual(ids(f), [], "his plan needs no key")
        f.hubSet = false; f.sync = .off
        XCTAssertEqual(needs(f).map(\.section), ["sync"])
        f.sync = .notSetUp
        XCTAssertEqual(ids(f), ["sync"], "one missing address is one need")
    }

    func testTheInstall() {
        var f = well()
        f.installUntil = now.addingTimeInterval(5 * 86400)
        XCTAssertEqual(ids(f), [])
        f.installUntil = now.addingTimeInterval(2 * 86400)
        XCTAssertEqual(needs(f).map(\.text), ["Nexus stops on Friday"])
        XCTAssertEqual(needs(f).first?.bad, false)
        f.installUntil = now.addingTimeInterval(4 * 3600)
        XCTAssertEqual(needs(f).map(\.text), ["Nexus stops today at 14:00"])
        XCTAssertEqual(needs(f).first?.bad, true)
    }

    func testMarks() {
        var f = well()
        f.conflicts = 1
        let m = SettingsNeeds.marks(f, needs: needs(f))
        XCTAssertEqual(m["sync"], .init("Needs you", needs: true))
        XCTAssertEqual(m["calendar"], .init("On"))
        XCTAssertEqual(m["claude"], .init("API key"))
        XCTAssertNil(m["tutor"], "nothing known, nothing said")
        f = well(); f.calendars = .notAsked
        XCTAssertEqual(SettingsNeeds.marks(f, needs: needs(f))["calendar"]?.word, "Not connected")
    }

    func testEverySectionIsInOneGroup() {
        let listed = SettingsGroups.all.flatMap(\.keys)
        XCTAssertEqual(listed.count, Set(listed).count)
        XCTAssertEqual(Set(listed), Set(SettingsFind.sections.map { SettingsGroups.row($0.key) }))
        XCTAssertEqual(SettingsGroups.found(""), SettingsGroups.all)
        XCTAssertEqual(SettingsGroups.found("notifcation").flatMap(\.keys), ["reminders"])
        XCTAssertEqual(SettingsGroups.found("xyzzy"), [])
    }

    func testWhatIsOpenToStart() {
        var f = well()
        XCTAssertEqual(SettingsGroups.start(needs(f)), "calendar")
        f.shortcutClashes = 1
        XCTAssertEqual(SettingsGroups.start(needs(f)), SettingsGroups.needsYou)
        XCTAssertFalse(SettingsGroups.all.flatMap(\.keys).contains(SettingsGroups.needsYou), "a section has Needs you's key")
    }

    func testWhatAPageSaysFirst() {
        func first(_ section: String, _ f: SettingsNeeds.Facts) -> [String] { SettingsNeeds.first(on: section, f, needs: needs(f)).map(\.id) }
        var f = well()
        XCTAssertEqual(first("calendar", f), [])
        f.calendars = .refused
        XCTAssertEqual(first("calendar", f), ["calendar"])
        XCTAssertEqual(first("sync", f), [])
        f.calendars = .notAsked
        XCTAssertEqual(first("calendar", f), ["calendar"])
        f.sync = .problem("No room"); f.conflicts = 2
        XCTAssertEqual(first("sync", f), ["sync"], "the page lists the conflict copies itself")
        f.sync = .held(3)
        XCTAssertEqual(first("sync", f), [], "the page asks about held deletions itself")
        f.hasKey = false
        XCTAssertEqual(first("claude", f), [], "only Calendars and Sync say theirs again")
    }

    func testTheLineUnderAName() {
        XCTAssertEqual(SettingsGroups.about("sync", device: "iPhone"), "Keeps this iPhone the same as the laptop")
        XCTAssertNil(SettingsGroups.about("about", device: "iPad"))
    }
}
