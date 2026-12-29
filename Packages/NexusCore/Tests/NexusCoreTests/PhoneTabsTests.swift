import XCTest
@testable import NexusCore

final class PhoneTabsTests: XCTestCase {
    private let a = UUID(), b = UUID(), c = UUID()
    private func tab(_ id: UUID, _ url: String = "", _ title: String = "") -> PhoneTabs.Tab { PhoneTabs.Tab(id: id, url: url, title: title) }

    func testAfterClose() {
        XCTAssertEqual(PhoneTabs.afterClose(b, ids: [a, b, c], used: [b, c, a], active: b), c, "the one looked at last")
        XCTAssertEqual(PhoneTabs.afterClose(b, ids: [a, b, c], used: [b], active: b), a, "else the one beside it")
        XCTAssertEqual(PhoneTabs.afterClose(a, ids: [a, b], used: [a], active: a), b)
        XCTAssertEqual(PhoneTabs.afterClose(a, ids: [a, b, c], used: [c, a], active: c), c, "closing another keeps his place")
        XCTAssertNil(PhoneTabs.afterClose(a, ids: [a], used: [a], active: a))
    }

    func testSwipe() {
        let tabs = [tab(a, "https://a.com"), tab(b, "https://b.com")]
        XCTAssertEqual(PhoneTabs.swipe(next: true, tabs: tabs, active: a), .show(b))
        XCTAssertEqual(PhoneTabs.swipe(next: false, tabs: tabs, active: b), .show(a))
        XCTAssertEqual(PhoneTabs.swipe(next: false, tabs: tabs, active: a), .stay)
        XCTAssertEqual(PhoneTabs.swipe(next: true, tabs: tabs, active: b), .new)
        XCTAssertEqual(PhoneTabs.swipe(next: true, tabs: [tab(a)], active: a), .stay, "one start page is enough")
    }

    func testPlace() {
        let tabs = [tab(a, "https://a.com/x/"), tab(b), tab(c, "https://c.com")]
        XCTAssertEqual(PhoneTabs.place(for: "https://a.com/x?utm_source=q", tabs: tabs, active: c), .show(a))
        XCTAssertEqual(PhoneTabs.place(for: "https://new.com", tabs: tabs, active: c), .fill(b))
        XCTAssertEqual(PhoneTabs.place(for: "https://new.com", tabs: [tabs[0], tabs[2]], active: c), .new, "never over the page he is on")
        XCTAssertEqual(PhoneTabs.place(for: "", tabs: [tabs[0]], active: a), .new, "a start page asked for")
    }

    func testKept() throws {
        let k = PhoneTabs.Kept(tabs: [tab(a, "https://a.com", "A"), tab(b), tab(c, "https://c.com")], active: c)
        let back = PhoneTabs.kept(try JSONEncoder().encode(k))
        XCTAssertEqual(back?.tabs.map(\.id), [a, c], "an empty start page isn't brought back")
        XCTAssertEqual(back?.tabs.first?.title, "A")
        XCTAssertEqual(back?.active, c)
        let onStart = PhoneTabs.Kept(tabs: [tab(a, "https://a.com"), tab(b)], active: b)
        XCTAssertEqual(PhoneTabs.kept(try JSONEncoder().encode(onStart)), onStart)
        let lost = PhoneTabs.Kept(tabs: [tab(a, "https://a.com"), tab(a, "https://a.com")], active: b)
        XCTAssertEqual(PhoneTabs.kept(try JSONEncoder().encode(lost)), PhoneTabs.Kept(tabs: [tab(a, "https://a.com")], active: a))
        XCTAssertNil(PhoneTabs.kept(Data("x".utf8)))
        XCTAssertNil(PhoneTabs.kept(nil))
    }

    func testSuggest() {
        let tabs = [tab(a, "https://japan-guide.com/kyoto", "Kyoto to Nara"), tab(b, "https://here.com", "Kyoto here")]
        let before = [PhoneTabs.Page(url: "https://japan-guide.com/kyoto/", title: "Kyoto to Nara"), PhoneTabs.Page(url: "https://kyoto.travel", title: "Bus map"),
                      PhoneTabs.Page(url: "https://kyoto.travel/", title: "Bus map again"), PhoneTabs.Page(url: "https://x.org", title: "Other")]
        let got = PhoneTabs.suggest("kyo", tabs: tabs, active: b, before: before)
        XCTAssertEqual(got.open.map(\.id), [a], "not the tab he is on")
        XCTAssertEqual(got.before.map(\.url), ["https://kyoto.travel"])
        XCTAssertEqual(PhoneTabs.suggest("", tabs: tabs, active: b, before: before).before.count, 2)
        XCTAssertEqual(PhoneTabs.suggest("", tabs: tabs, active: b, before: before, most: 1).before.count, 1)
    }

    func testBarShrinks() {
        var s = BarShrink()
        XCTAssertFalse(s.moved(to: 20, end: 2000, his: true))
        XCTAssertTrue(s.moved(to: 60, end: 2000, his: true))
        XCTAssertTrue(s.small)
        XCTAssertFalse(s.moved(to: 400, end: 2000, his: true))
        XCTAssertFalse(s.moved(to: 390, end: 2000, his: true), "a small way up isn't reading up")
        XCTAssertTrue(s.moved(to: 370, end: 2000, his: true))
        XCTAssertFalse(s.small)
        s.moved(to: 420, end: 2000, his: true)
        XCTAssertTrue(s.small)
        XCTAssertTrue(s.moved(to: 0, end: 2000, his: false), "the top brings it back whoever scrolls")
    }

    func testBarStays() {
        var s = BarShrink()
        s.moved(to: 80, end: 90, his: true)
        XCTAssertFalse(s.small, "a short page keeps its bar")
        s.moved(to: 600, end: 2000, his: false)
        XCTAssertFalse(s.small, "the page moved itself")
        s.moved(to: 640, end: 2000, his: true)
        XCTAssertTrue(s.small)
        s.whole(at: 640)
        XCTAssertFalse(s.moved(to: 650, end: 2000, his: true))
        s.moved(to: 2000, end: 2000, his: true)
        XCTAssertTrue(s.small)
        s.moved(to: 2060, end: 2000, his: true)
        XCTAssertFalse(s.moved(to: 2000, end: 2000, his: true), "the bounce at the end isn't reading up")
    }

    func testStrip() {
        XCTAssertTrue(PageStripColour.suits(red: 0.06, green: 0.06, blue: 0.07, dark: true))
        XCTAssertFalse(PageStripColour.suits(red: 1, green: 1, blue: 1, dark: true))
        XCTAssertTrue(PageStripColour.suits(red: 1, green: 1, blue: 1, dark: false))
        XCTAssertFalse(PageStripColour.suits(red: 0, green: 0, blue: 0, dark: false))
    }
}
