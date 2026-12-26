import XCTest
@testable import NexusCore

/// Launch films and ads (NexusCore StudioSet.swift): set.json, every device's lines laid over it, what waits for the laptop, and what he
/// asked for from a device.
final class StudioSetTests: XCTestCase {
    private let launch = #"""
    {"v": 1, "id": "s1", "kind": "launch", "project": "tide", "name": "Tide", "device": "Duo", "at": "2026-12-23T10:00:00.000Z", "link": "https://tide.example", "later": {"x": 1},
     "board": {"idea": "Know the water", "for": "sailors", "state": "draft", "beats": [
       {"id": "b1", "name": "Opening", "secs": 2.5, "what": "A grey sea", "words": "Know the water", "pic": "pic-b1-a.jpg", "way": "w1",
        "ways": [{"id": "w1", "name": "Sea", "pic": "pic-b1w1-a.jpg"}, {"id": "w2", "name": "Phone", "what": "A phone on deck", "words": "Tides, now", "pic": "pic-b1w2-a.jpg"}, {"name": "no id"}]},
       {"id": "b2", "name": "The app", "secs": 4, "what": "The tide table", "voice": "Every tide.", "pic": "../../Tasks/x.jpg"}, {"name": "no id"}]},
     "pieces": [{"id": "p1", "name": "Story", "kind": "film", "file": "film-p1-a.mp4", "bytes": 10, "w": 1080, "h": 1920, "secs": 15, "pic": "pic-p1-a.jpg", "old": true},
                {"id": "p2", "name": "Bad", "kind": "film", "file": "../film.mp4"}, {"id": "p3", "name": "Sound", "kind": "sound", "file": "a.mp3"},
                {"id": "p4", "name": "Store 1", "kind": "picture", "file": "pic-p4-a.jpg", "w": 1290, "h": 2796}],
     "words": "# Words\n\n## App Store\n\n### Title\nTide\n\n### Subtitle\nKnow the water\n\n## Launch post\nIt is here.\n#sailing"}
    """#
    private let ads = #"""
    {"v": 1, "id": "s2", "kind": "ads", "project": "tea", "name": "Leaf", "at": "2026-12-23T10:00:00.000Z",
     "ads": [{"id": "a1", "name": "Winter tin", "idea": "Warm hands", "month": "2026-12", "copy": {"text": "Tea.", "headline": "Warm", "line": "Free post"}, "claims": [{"says": "Free post", "from": "leaf.example/post"}], "wrong": ["Too small", 3]},
             {"id": "a2", "name": "Two", "month": "2026-12", "state": "good"}, {"id": "a3", "name": "Three", "month": "2026-11", "state": "odd"}],
     "pieces": [{"id": "a1-story", "kind": "picture", "file": "pic-a1-1.jpg", "w": 1080, "h": 1350, "ad": "a1", "size": "feed"}]}
    """#

    private func day(_ s: Int) -> Date { Date(timeIntervalSince1970: 1_797_000_000 + Double(s)) }
    private func stamp(_ s: Int) -> String { DropFolder.stamp(day(s)) }
    private func took(_ of: [String], _ s: Int, said: String? = nil) -> String {
        let ids: String = of.map { "\"\($0)\"" }.joined(separator: ",")
        let more: String = said.map { ",\"said\":\"\($0)\"" } ?? ""
        return "{\"id\":\"t\(s)\",\"t\":\"took\",\"at\":\"\(stamp(s))\",\"device\":\"Duo\",\"of\":[\(ids)]\(more)}\n"
    }
    private func sent(_ text: String, at s: Int) throws -> StudioSet {
        var x = try XCTUnwrap(StudioSet.parse(text))
        x.at = stamp(s)
        return x
    }
    private func entry(_ s: StudioSet, _ files: [String], there: Set<String> = []) -> StudioSetEntry {
        StudioSetEntry(sent: s, notes: StudioSetNotes(files: files), there: there, folder: URL(fileURLWithPath: "/tmp/none"))
    }

    func testReadsALaunch() throws {
        let s = try XCTUnwrap(StudioSet.parse(launch))
        XCTAssertEqual(s.kind, .launch)
        XCTAssertEqual(s.board?.beats.map(\.id), ["b1", "b2"], "a beat without an id is left out")
        XCTAssertEqual(s.board?.beats[0].ways.count, 2)
        XCTAssertEqual(s.board?.beats[0].shownPic, "pic-b1w1-a.jpg")
        XCTAssertEqual(s.board?.beats[0].shownWhat, "A grey sea", "a way without words of its own keeps the beat's")
        XCTAssertNil(s.board?.beats[1].pic, "a picture is a file of the set's own folder")
        XCTAssertEqual(s.board?.secs, 6.5)
        XCTAssertEqual(s.pieces.map(\.id), ["p1", "p4"], "a file outside the folder, or a kind not known, is left out")
        XCTAssertTrue(s.pieces[0].old)
        XCTAssertEqual(s.pieces[0].sizeName, "Story")
        XCTAssertEqual(s.pieces[1].sizeName, "1290 × 2796")
        XCTAssertNil(StudioSet.parse(String(launch.dropLast(9))), "half written")
        XCTAssertNil(StudioSet.parse(launch.replacingOccurrences(of: "\"launch\"", with: "\"poster\"")))
        XCTAssertNil(StudioSet.parse(launch.replacingOccurrences(of: "\"s1\"", with: "\"../s1\"")))
        let parts = Studio.wordParts(s.words)
        XCTAssertEqual(parts.map(\.title), ["App Store: Title", "App Store: Subtitle", "Launch post"])
        XCTAssertEqual(parts.last?.text, "It is here.\n#sailing", "a tag is no heading")
    }

    func testReadsAds() throws {
        let s = try XCTUnwrap(StudioSet.parse(ads))
        XCTAssertEqual(s.ads.map(\.state), [nil, .good, nil])
        XCTAssertEqual(s.ads[0][.headline], "Warm")
        XCTAssertEqual(s.ads[0].wrong, ["Too small"])
        XCTAssertEqual(s.pieces(of: "a1").first?.sizeName, "Feed")
        XCTAssertEqual(Studio.monthName("2026-12"), "December 2026")
        XCTAssertEqual(Studio.monthName("spring"), "spring")
        XCTAssertEqual(entry(s, []).waits, "2 new ads")
    }

    func testALinkHeTyped() {
        XCTAssertEqual(Studio.address(" tide.example/app "), "https://tide.example/app")
        XCTAssertEqual(Studio.address("http://tide.example"), "http://tide.example")
        for no in ["", "tide", "https://", "two words.com", "javascript://a.b", "a..b", "https://tide"] { XCTAssertNil(Studio.address(no), no) }
    }

    func testFileNames() {
        for ok in ["pic-a-1.jpg", "film-a.b-1.mp4", "x"] { XCTAssertTrue(Studio.isPlainFile(ok), ok) }
        for bad in ["", ".", "..", ".set", "a/b.jpg", "..a", "a..b", "a\\b", "é.jpg", "a b.jpg"] { XCTAssertFalse(Studio.isPlainFile(bad), bad) }
        XCTAssertEqual(Studio.asksPath(device: "iPhone"), "Studio/asks/iphone.jsonl")
    }

    func testTheNewestPickShowsAndWaits() throws {
        let s = try sent(launch, at: 0)
        // two devices, written out of order
        let phone: String = StudioLine.way(beat: "b1", way: "w1", device: "iPhone", now: day(30), id: "x2")
        let pad: String = StudioLine.way(beat: "b1", way: "w2", device: "iPad", now: day(20), id: "x1")
        var e = entry(s, [phone, pad])
        XCTAssertEqual(e.shown.board?.beats[0].way, "w1")
        XCTAssertEqual(e.notes.waiting.map(\.id), ["x2"], "one pick waits, not two")
        // the newest taken back: the one before it counts again
        e = entry(s, [phone + StudioLine.gone("x2", device: "iPhone", now: day(31)), pad])
        XCTAssertEqual(e.shown.board?.beats[0].way, "w2")
        XCTAssertEqual(e.shown.board?.beats[0].shownWords, "Tides, now")
        XCTAssertTrue(e.notes.waits(.way(beat: "b1", way: "")))
        XCTAssertFalse(e.notes.waits(.way(beat: "b2", way: "")))
        // a way or beat that isn't there any more changes nothing
        e = entry(s, [StudioLine.way(beat: "b1", way: "w9", device: "iPad", now: day(5)), "not json\n{\"id\":\"q\"}\n"])
        XCTAssertEqual(e.shown, s)
    }

    func testAPickTheLaptopTookStaysUntilItsSetComes() throws {
        let lines: String = StudioLine.state(ad: "a1", .off, device: "iPad", now: day(10), id: "x1")
            + StudioLine.copy(ad: "a1", .headline, "Warmer \"still\"", device: "iPad", now: day(11), id: "x2")
        var e = entry(try sent(ads, at: 0), [lines, took(["x1", "x2"], 20)])
        XCTAssertEqual(e.shown.ads[0].state, .off)
        XCTAssertEqual(e.shown.ads[0].headline, "Warmer \"still\"")
        XCTAssertTrue(e.notes.waiting.isEmpty)
        // a set made since: what it says counts
        e = entry(try sent(ads, at: 25), [lines, took(["x1", "x2"], 20)])
        XCTAssertNil(e.shown.ads[0].state)
        XCTAssertEqual(e.shown.ads[0].headline, "Warm")
        // and back to not decided is a pick too
        e = entry(try sent(ads, at: 0), [StudioLine.state(ad: "a2", nil, device: "iPad", now: day(10))])
        XCTAssertNil(e.shown.ads[1].state)
        XCTAssertEqual(e.newAds, 3)
        XCTAssertEqual(e.waits, "3 new ads. Waiting for your laptop")
    }

    func testMakeTheFilm() throws {
        let s = try sent(launch, at: 0)
        XCTAssertEqual(entry(s, []).yes, .wanted)
        XCTAssertEqual(entry(s, []).waits, "Storyboard waiting for your yes")
        let make: String = StudioLine.make(device: "iPhone", now: day(10), id: "m1")
        XCTAssertEqual(entry(s, [make]).yes, .waiting)
        XCTAssertEqual(entry(s, [make]).waits, "Waiting for your laptop")
        let back: String = StudioLine.gone("m1", device: "iPhone", now: day(11))
        XCTAssertEqual(entry(s, [make + back]).yes, .wanted)
        XCTAssertEqual(entry(s, [make + back, took(["m1"], 20)]).yes, .making, "taken before it could be taken back")
        let e = entry(s, [make, took(["m1"], 20, said: "Making it now.")])
        XCTAssertEqual(e.yes, .making)
        XCTAssertEqual(e.notes.answer?.said, "Making it now.")
        XCTAssertEqual(entry(try sent(launch, at: 30), [make, took(["m1"], 20)]).yes, .wanted, "sent again as a draft: his yes is wanted again")
        XCTAssertEqual(entry(try sent(launch.replacingOccurrences(of: "\"draft\"", with: "\"made\""), at: 30), []).yes, .no)
    }

    func testWordsForClaudeAndItsAnswer() throws {
        let lines: String = StudioLine.say("Slower", on: "beat:b1", device: "iPad", now: day(1), id: "n1")
            + StudioLine.say("Warmer light", on: "all", device: "iPad", now: day(2), id: "n2")
            + StudioLine.say("And a gull", on: "all", device: "iPad", now: day(9), id: "n3")
        let n = StudioSetNotes(files: [lines, took(["n1", "n2"], 5, said: "Done, both.")])
        XCTAssertEqual(n.said(on: "all").map(\.id), ["n2", "n3"])
        XCTAssertNil(n.said(on: "beat:b1").first?.said, "an answer to several is shown once, on the last")
        XCTAssertEqual(n.said(on: "all").first?.said, "Done, both.")
        XCTAssertEqual(n.waiting.map(\.id), ["n3"])
        XCTAssertNil(n.answer)
    }

    func testAsks() {
        let mine: String = StudioLine.ask(.launch, link: "https://a.example", text: "", device: "iPhone", now: day(1), id: "q1")
            + StudioLine.ask(.ads, link: "https://b.example", text: "For spring", device: "iPhone", now: day(2), id: "q2")
            + StudioLine.ask(.ads, link: "https://c.example", text: "", device: "iPhone", now: day(3), id: "q3")
            + StudioLine.gone("q3", device: "iPhone", now: day(4))
        func open(_ laptop: String, _ projects: Set<String> = [], _ now: Int = 60) -> [String] {
            StudioAsk.open(files: [mine, laptop], projects: projects, now: day(now)).map(\.id)
        }
        XCTAssertEqual(open(""), ["q2", "q1"])
        XCTAssertEqual(open(took(["q1"], 10)), ["q2"], "turned down on the laptop")
        let started: String = took(["q1"], 10).replacingOccurrences(of: "\"of\"", with: "\"project\":\"tide\",\"of\"")
        XCTAssertEqual(open(started), ["q2", "q1"], "started, and nothing of it here yet")
        XCTAssertEqual(open(started, ["tide"]), ["q2"], "its set is here")
        XCTAssertEqual(open(started, [], 8 * 86400), ["q2"])
        XCTAssertEqual(StudioAsk.open(files: [mine], projects: [], now: day(60)).first?.text, "For spring")
    }

    func testFilmsAndSetsStayApart() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("studioset-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        func put(_ rel: String, _ text: String) throws {
            let u = root.appendingPathComponent(rel)
            try FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(text.utf8).write(to: u)
        }
        try put("Studio/s1/set.json", launch)
        try put("Studio/s1/pic-b1w1-a.jpg", "x")
        try put("Studio/s1/notes/ipad.jsonl", StudioLine.make(device: "iPad", now: day(1)))
        try put("Studio/s9/set.json", launch)
        try put("Studio/f1/film.json", #"{"v":1,"id":"f1","name":"Trip","rev":"r1","w":1280,"h":720,"fps":30,"frames":300}"#)
        try put("Studio/asks/iphone.jsonl", StudioLine.ask(.ads, link: "https://b.example", text: "", device: "iPhone"))
        XCTAssertEqual(StudioShelf.films(root).map(\.id), ["f1"])
        let sets = StudioShelf.sets(root)
        XCTAssertEqual(sets.map(\.id), ["s1"], "a folder with another set's id is no set")
        XCTAssertEqual(sets.first?.cover, "pic-b1w1-a.jpg")
        XCTAssertEqual(sets.first?.coming, 2)
        XCTAssertNotNil(sets.first?.file("pic-b1w1-a.jpg"))
        XCTAssertNil(sets.first?.file("film-p1-a.mp4"))
        XCTAssertEqual(sets.first?.yes, .waiting)
        XCTAssertEqual(StudioShelf.asks(root, sets: sets).count, 1)
        XCTAssertNil(StudioShelf.set("../s1", root))
    }
}
