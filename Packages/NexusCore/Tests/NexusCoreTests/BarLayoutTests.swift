import XCTest
@testable import NexusCore

final class BarLayoutTests: XCTestCase {
    private let std = BarLayout.standard(phone: false)

    func testTheStandardBar() {
        XCTAssertEqual(Array(std.top.off.prefix(5)), ["tools", "syllabus", "read", "link", "links"], "his five start in the menu")
        for phone in [false, true] {
            let l = BarLayout.standard(phone: phone)
            for r in [l.top, l.draw] { XCTAssertEqual(Set(r.on + r.off).count, r.on.count + r.off.count, "each once") }
            XCTAssertEqual(Set(l.draw.on + l.draw.off).count, 9)
        }
        XCTAssertTrue(BarLayout.elsewhere.isSubset(of: std.top.off))
    }

    func testMovingBetweenTheBarAndTheMenu() {
        var l = std
        l.top.set("links", on: true)
        XCTAssertEqual(l.top.on.last, "links")
        XCTAssertFalse(l.top.off.contains("links"))
        l.top.set("undo", on: false)
        XCTAssertEqual(l.top.off.first, "undo")
        l.top.set("undo", on: false)
        XCTAssertEqual(l.top.off.filter { $0 == "undo" }.count, 1, "twice does nothing more")
        var one = BarLayout.Row(on: ["pen"], off: [])
        one.set("pen", on: false, keepOne: true)
        XCTAssertEqual(one.on, ["pen"], "the drawing row keeps one tool")
    }

    func testReordering() {
        var r = BarLayout.Row(on: ["a", "b", "c", "d"], off: [])
        r.move(from: IndexSet(integer: 0), to: 3)
        XCTAssertEqual(r.on, ["b", "c", "a", "d"])
        r.move(from: IndexSet(integer: 3), to: 0)
        XCTAssertEqual(r.on, ["d", "b", "c", "a"])
        r.move(from: IndexSet(integer: 1), to: 4)
        XCTAssertEqual(r.on, ["d", "c", "a", "b"])
        r.move(from: IndexSet(integer: 9), to: 0)
        XCTAssertEqual(r.on, ["d", "c", "a", "b"])
    }

    func testASavedLayoutIsMended() throws {
        var l = std
        l.top.set("links", on: true)
        l.colors = 4
        XCTAssertEqual(BarLayout.read(l.data(), phone: false), l)
        // from another version: a button that is gone, one twice, and the new ones missing
        let old = BarLayout(top: .init(on: ["tutor", "gone", "tutor", "undo"], off: ["record"]), draw: .init(on: ["nib"], off: []))
        let m = BarLayout.read(old.data(), phone: false)
        XCTAssertEqual(Array(m.top.on.prefix(2)), ["tutor", "undo"])
        XCTAssertFalse(m.top.on.contains("record"), "what he moved to the menu stays there")
        XCTAssertTrue(m.top.on.contains("redo"), "a new one goes where the app puts it")
        XCTAssertTrue(m.top.off.contains("links"))
        XCTAssertEqual(Set(m.top.on + m.top.off), Set(std.top.on + std.top.off))
        XCTAssertEqual(m.draw, std.draw)
        XCTAssertEqual(BarLayout.read(Data("no".utf8), phone: false), std)
        XCTAssertEqual(BarLayout.read(nil, phone: true), BarLayout.standard(phone: true))
        // every tool in the menu: the row would be empty
        let none = BarLayout(top: std.top, draw: .init(on: [], off: std.draw.on))
        XCTAssertEqual(BarLayout.read(none.data(), phone: false).draw, std.draw)
    }

    func testColoursAndSizesShown() {
        XCTAssertEqual(BarLayout.shown(nil, of: 3, picked: 0), [0, 1, 2])
        XCTAssertEqual(BarLayout.shown(4, of: 10, picked: 2), [0, 1, 2, 3])
        XCTAssertEqual(BarLayout.shown(4, of: 10, picked: 8), [0, 1, 2, 8], "the picked one always shows")
        XCTAssertEqual(BarLayout.shown(6, of: 3, picked: 0), [0, 1, 2])
        XCTAssertEqual(BarLayout.shown(0, of: 6, picked: 2), [])
    }

    func testWhatFits() {
        XCTAssertEqual(BarLayout.fitting([40, 40, 40], room: 120), 3)
        XCTAssertEqual(BarLayout.fitting([40, 40, 40], room: 100), 2)
        XCTAssertEqual(BarLayout.fitting([40], room: -5), 0)
    }
}
