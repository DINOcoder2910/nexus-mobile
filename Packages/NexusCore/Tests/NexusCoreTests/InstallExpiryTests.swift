import XCTest
@testable import NexusCore

/// When the sideloaded install stops (Dec 7 2026): the date read from a made-up `embedded.mobileprovision` (Fixtures/
/// sample.mobileprovision: junk bytes, the XML plist, junk bytes, as a real signed profile is), the card's 2-day window and words,
/// Settings' line, and the two 9:00 notices.
final class InstallExpiryTests: XCTestCase {
    /// UTC, so the days and times don't hang on the Mac's time zone
    var utc: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC") ?? .current
        return c
    }

    func at(_ s: String) -> Date { ISO8601DateFormatter().date(from: s) ?? .distantPast }

    func plist(_ inner: String) -> String {
        """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0">
        <dict>
        \(inner)
        </dict>
        </plist>
        """
    }

    func testReadsTheExpiryFromTheSampleProfile() throws {
        let url = try XCTUnwrap(Bundle.module.url(forResource: "Fixtures", withExtension: nil)).appendingPathComponent("sample.mobileprovision")
        let data = try Data(contentsOf: url)
        XCTAssertEqual(InstallExpiry.expiry(profile: data), at("2030-01-09T14:20:00Z"))
    }

    func testReadsThePlistBetweenBytesThatAreNotText() {
        let xml = plist("<key>ExpirationDate</key>\n<date>2030-01-09T14:20:00Z</date>")
        var blob = Data([0x30, 0x82, 0x0B, 0xFF, 0x06, 0x09, 0x2A, 0x86, 0x00])
        blob.append(Data(xml.utf8))
        blob.append(Data([0x00, 0xA0, 0x82, 0xFF, 0xFE]))
        XCTAssertEqual(InstallExpiry.expiry(profile: blob), at("2030-01-09T14:20:00Z"))
    }

    func testNoPlistOrNoDateIsNoExpiry() {
        XCTAssertNil(InstallExpiry.expiry(profile: Data()))
        XCTAssertNil(InstallExpiry.expiry(profile: Data("not a profile at all".utf8)))
        // the plist starts and never ends
        XCTAssertNil(InstallExpiry.expiry(profile: Data("<?xml version=\"1.0\"?><plist><dict>".utf8)))
        let noDate = plist("<key>CreationDate</key>\n<date>2030-01-02T14:20:00Z</date>")
        XCTAssertNil(InstallExpiry.expiry(profile: Data(noDate.utf8)))
    }

    func testTheCardShowsFromTwoDaysLeftUntilItStops() {
        let stop = at("2030-01-09T14:20:00Z") // a Wednesday
        XCTAssertEqual(InstallExpiry.daysLeft(until: stop, now: at("2030-01-06T23:00:00Z"), calendar: utc), 3)
        XCTAssertFalse(InstallExpiry.warns(until: stop, now: at("2030-01-06T23:00:00Z"), calendar: utc))
        XCTAssertEqual(InstallExpiry.daysLeft(until: stop, now: at("2030-01-07T00:30:00Z"), calendar: utc), 2)
        XCTAssertTrue(InstallExpiry.warns(until: stop, now: at("2030-01-07T00:30:00Z"), calendar: utc))
        XCTAssertEqual(InstallExpiry.warning(device: "iPad", expiry: stop, now: at("2030-01-07T08:00:00Z"), calendar: utc),
                       "Nexus on this iPad stops on Wednesday: reinstall it from the G14 with Sideloadly before then.")
        XCTAssertEqual(InstallExpiry.warning(device: "iPhone", expiry: stop, now: at("2030-01-08T20:00:00Z"), calendar: utc),
                       "Nexus on this iPhone stops on Wednesday: reinstall it from the G14 with Sideloadly before then.")
        // the last day says the time
        XCTAssertEqual(InstallExpiry.daysLeft(until: stop, now: at("2030-01-09T10:00:00Z"), calendar: utc), 0)
        XCTAssertEqual(InstallExpiry.warning(device: "iPad", expiry: stop, now: at("2030-01-09T10:00:00Z"), calendar: utc),
                       "Nexus on this iPad stops today at 14:20: reinstall it from the G14 with Sideloadly before then.")
        // once it has stopped (a clock set back can still open it) there's nothing to warn about
        XCTAssertFalse(InstallExpiry.warns(until: stop, now: at("2030-01-09T15:00:00Z"), calendar: utc))
    }

    func testSettingsSaysUntilWhen() {
        XCTAssertEqual(InstallExpiry.until(at("2030-01-09T14:20:00Z"), calendar: utc), "This install works until Wed 9 Jan at 14:20")
    }

    func testNoticesAtNineTwoDaysBeforeAndOnTheLastMorning() throws {
        let stop = at("2030-01-09T14:20:00Z")
        let r = InstallExpiry.notices(expiry: stop, now: at("2030-01-05T12:00:00Z"), device: "iPad", calendar: utc)
        XCTAssertEqual(r.map(\.id), ["in:2030-01-07", "in:2030-01-09"])
        XCTAssertEqual(r.map(\.day), ["2030-01-07", "2030-01-09"])
        XCTAssertEqual(r.map(\.minute), [9 * 60, 9 * 60])
        XCTAssertEqual(r.map(\.kind), [.install, .install])
        let first = try XCTUnwrap(r.first)
        XCTAssertEqual(first.title, "Reinstall Nexus before Wednesday")
        XCTAssertEqual(first.body, "Nexus on this iPad stops on Wednesday at 14:20: reinstall it from the G14 with Sideloadly before then.")
        let last = try XCTUnwrap(r.last)
        XCTAssertEqual(last.title, "Nexus stops today at 14:20")
        XCTAssertTrue(last.taskIds.isEmpty)
    }

    func testStoppingBeforeNineMovesTheLastMorningToTheDayBefore() throws {
        let early = at("2030-01-09T08:00:00Z")
        let r = InstallExpiry.notices(expiry: early, now: at("2030-01-05T12:00:00Z"), device: "iPhone", calendar: utc)
        XCTAssertEqual(r.map(\.day), ["2030-01-07", "2030-01-08"])
        let last = try XCTUnwrap(r.last)
        XCTAssertEqual(last.title, "Nexus stops tomorrow at 08:00")
        XCTAssertEqual(last.body, "Nexus on this iPhone stops tomorrow at 08:00: reinstall it from the G14 with Sideloadly before then.")
    }

    func testANoticeAlreadyPastIsLeftOut() {
        let stop = at("2030-01-09T14:20:00Z")
        let r = InstallExpiry.notices(expiry: stop, now: at("2030-01-08T10:00:00Z"), device: "iPad", calendar: utc)
        XCTAssertEqual(r.map(\.day), ["2030-01-09"])
        XCTAssertTrue(InstallExpiry.notices(expiry: stop, now: at("2030-01-09T09:30:00Z"), device: "iPad", calendar: utc).isEmpty)
    }
}
