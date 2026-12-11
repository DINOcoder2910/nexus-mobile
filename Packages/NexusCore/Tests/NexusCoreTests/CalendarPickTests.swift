import XCTest
@testable import NexusCore

/// Where an event made on the iPad or iPhone goes: his pick, else the Google calendar the laptop adds to, else the device's default
/// (iCloud, which the laptop never sees).
final class CalendarPickTests: XCTestCase {
    let icloud = CalendarPick.Cal(id: "ic", title: "Home", source: "iCloud", calDAV: true, writable: true)
    let gmail = CalendarPick.Cal(id: "g1", title: "me@gmail.com", source: "Gmail", calDAV: true, writable: true)
    let gmailStudy = CalendarPick.Cal(id: "g2", title: "Study", source: "Gmail", calDAV: true, writable: true)
    let holidays = CalendarPick.Cal(id: "g3", title: "Holidays in India", source: "Gmail", calDAV: true, writable: false)
    let school = CalendarPick.Cal(id: "ex", title: "Calendar", source: "Exchange", calDAV: false, writable: true)
    let local = CalendarPick.Cal(id: "lo", title: "Calendar", source: "On My iPad", calDAV: false, writable: true)

    func testGoogleBeatsTheDeviceDefault() {
        let c = CalendarPick.choose([icloud, gmailStudy, gmail, holidays], picked: nil, deviceDefault: "ic")
        XCTAssertEqual(c, CalendarPick.Choice(id: "g1", why: .google))
    }

    func testTheAddressNamedCalendarIsTheLaptops() {
        XCTAssertEqual(CalendarPick.google([gmailStudy, gmail])?.id, "g1")
        XCTAssertEqual(CalendarPick.google([holidays, gmailStudy])?.id, "g2")
        XCTAssertNil(CalendarPick.google([holidays, icloud, school]))
    }

    func testAGoogleAccountRenamedInSettingsIsStillFoundByItsAddress() {
        let renamed = CalendarPick.Cal(id: "g9", title: "someone@gmail.com", source: "Personal", calDAV: true, writable: true)
        XCTAssertTrue(CalendarPick.isGoogle(renamed))
        XCTAssertFalse(CalendarPick.isGoogle(CalendarPick.Cal(id: "x", title: "someone@gmail.com", source: "iCloud", calDAV: true, writable: true)))
        XCTAssertTrue(CalendarPick.isGoogle(CalendarPick.Cal(id: "y", title: "Work", source: "Google", calDAV: true, writable: true)))
    }

    func testHisPickWinsWhileItIsThere() {
        XCTAssertEqual(CalendarPick.choose([icloud, gmail], picked: "ic", deviceDefault: "ic"), CalendarPick.Choice(id: "ic", why: .picked))
        // gone, or read only: back to Google
        XCTAssertEqual(CalendarPick.choose([icloud, gmail], picked: "gone", deviceDefault: "ic")?.why, .google)
        XCTAssertEqual(CalendarPick.choose([icloud, gmail, holidays], picked: "g3", deviceDefault: "ic")?.id, "g1")
    }

    func testWithoutGoogleTheDeviceDefaultAndItSaysSo() {
        let c = CalendarPick.choose([local, icloud, school], picked: nil, deviceDefault: "ic")
        XCTAssertEqual(c, CalendarPick.Choice(id: "ic", why: .deviceDefault))
        XCTAssertTrue(CalendarPick.note(c, title: "Home", device: "iPad").contains("the laptop won't see them"))
        XCTAssertEqual(CalendarPick.choose([local], picked: nil, deviceDefault: nil)?.id, "lo")
        XCTAssertNil(CalendarPick.choose([holidays], picked: nil, deviceDefault: nil))
        XCTAssertTrue(CalendarPick.note(nil, title: "", device: "iPhone").contains("No calendar"))
    }

    func testTheGoogleNoteNamesTheLaptop() {
        let c = CalendarPick.Choice(id: "g1", why: .google)
        XCTAssertTrue(CalendarPick.note(c, title: "me@gmail.com", device: "iPad").contains("the one the laptop adds to"))
    }
}
