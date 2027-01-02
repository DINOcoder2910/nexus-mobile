import XCTest
@testable import NexusCore

/// Studio's films (NexusCore Studio.swift): film.json, every device's notes together, cuts, and where everything is once they are out.
final class StudioTests: XCTestCase {
    /// 300 frames at 30: three clips of 100, music under all of it, a second song under the last one
    private func film(rev: String = "r1", clips: [StudioFilm.Clip]? = nil) -> StudioFilm {
        let own: [StudioFilm.Clip] = [
            .init(id: "a", main: true, start: 0, dur: 100, name: "Opening"),
            .init(id: "b", kind: "scene", main: true, start: 100, dur: 100, name: "Middle"),
            .init(id: "c", main: true, start: 200, dur: 100, name: "End"),
            .init(id: "m", kind: "audio", track: "a1", start: 0, dur: 300, name: "Song", runs: true),
        ]
        return StudioFilm(id: "f1", name: "Trip", rev: rev, width: 1280, height: 720, fps: 30, frames: 300, clips: clips ?? own)
    }

    private func r(_ list: [(Int, Int)]) -> [StudioRange] { list.map { StudioRange($0.0, $0.1) } }

    private func day(_ s: Int) -> Date { Date(timeIntervalSince1970: 1_797_900_000 + Double(s)) }

    func testReadsTheFilm() throws {
        let text = #"{"v": 1, "id": "f1", "project": "trip", "name": "Trip to Hampi", "device": "Duo", "rev": "9ab3", "at": "2026-12-22T10:00:00.000Z", "w": 720, "h": 1280, "fps": 30, "frames": 300, "size": 12345, "clips": [{"id": "b", "kind": "video", "track": "v1", "main": true, "start": 100, "dur": 200, "name": "Boat"}, {"id": "a", "kind": "video", "track": "v1", "main": true, "start": 0, "dur": 100, "name": "Bus"}, {"id": "m", "kind": "audio", "track": "a1", "start": 0, "dur": 300, "name": "Song", "runs": true}, {"id": "x", "start": 4}], "markers": [{"t": 30, "name": "Drums"}]}"#
        let f = try XCTUnwrap(StudioFilm.parse(text))
        XCTAssertEqual(f.name, "Trip to Hampi")
        XCTAssertEqual(f.mainClips.map(\.id), ["a", "b"])
        XCTAssertEqual(f.clips.count, 3, "a clip without a length is left out")
        XCTAssertEqual(f.picturePath, "Studio/f1/film-9ab3.mp4")
        XCTAssertEqual(f.underPath, "Studio/f1/under-9ab3.m4a")
        XCTAssertEqual(f.markers.first?.name, "Drums")
        XCTAssertEqual(f.mainClip(at: 130)?.off, 30)
        XCTAssertNil(StudioFilm.parse("{\"id\": \"f1\""), "half written")
        XCTAssertNil(StudioFilm.parse(text.replacingOccurrences(of: "\"9ab3\"", with: "\"../9\"")), "a rev is part of a file's name")
        XCTAssertNil(StudioFilm.parse(text.replacingOccurrences(of: "\"frames\": 300", with: "\"frames\": 0")))
    }

    func testTimes() {
        var f = film()
        XCTAssertEqual(f.ticks(45).value, 45)
        XCTAssertEqual(f.ticks(45).scale, 30)
        f.fps = 29.97
        XCTAssertEqual(f.ticks(2).value, 2002)
        XCTAssertEqual(f.ticks(2).scale, 30000)
        f.fps = 12.5
        XCTAssertEqual(f.ticks(2).value, 2000)
        XCTAssertEqual(f.ticks(2).scale, 12500)
        for fps in [23.976, 24, 25, 29.97, 30, 59.94, 60] {
            f.fps = fps
            for n in [0, 1, 7, 299, 100_003] { XCTAssertEqual(f.frame(atSeconds: f.seconds(n)), n, "frame \(n) at \(fps)") }
        }
        XCTAssertEqual(Studio.length(1265, fps: 30), "0:42")
        XCTAssertEqual(Studio.length(3723 * 30, fps: 30), "1:02:03")
        XCTAssertEqual(Studio.moment(371, fps: 30), "0:12.3")
        XCTAssertEqual(Studio.span(96, fps: 30), "3.2 s")
        XCTAssertEqual(Studio.span(65 * 30, fps: 30), "1:05")
    }

    func testRangesJoinAndComeApart() {
        XCTAssertEqual(StudioRange.joined(r([(50, 60), (-5, 10), (10, 20), (55, 400), (30, 30)]), limit: 300), r([(0, 20), (50, 300)]))
        XCTAssertEqual(StudioRange.without(r([(0, 100)]), r([(20, 30), (90, 120)])), r([(0, 20), (30, 90)]))
        XCTAssertEqual(StudioRange.without(r([(0, 10), (20, 30)]), r([(0, 30)])), [])
    }

    func testFramesBothWays() {
        let t = StudioTime(frames: 300, cuts: r([(0, 20), (100, 150)]))
        XCTAssertEqual(t.kept, r([(20, 100), (150, 300)]))
        XCTAssertEqual(t.total, 230)
        XCTAssertEqual(t.now(20), 0)
        XCTAssertEqual(t.now(5), 0, "cut out: where the film goes on")
        XCTAssertEqual(t.now(120), 80)
        XCTAssertEqual(t.now(299), 229)
        XCTAssertEqual(t.now(300), 230)
        XCTAssertEqual(t.sent(0), 20)
        XCTAssertEqual(t.sent(79), 99)
        XCTAssertEqual(t.sent(80), 150)
        XCTAssertEqual(t.sent(900), 299)
        XCTAssertTrue(t.isOut(110))
        XCTAssertFalse(t.isOut(150))
        for n in 0..<t.total { XCTAssertEqual(t.now(t.sent(n)), n) }
    }

    func testMusicRunsOnUnderACut() {
        XCTAssertEqual(StudioSound.under(film(), cuts: []), [StudioSound(from: 0, at: 0, count: 300, short: false)])
        // out of the middle: from its own beginning, only shorter
        XCTAssertEqual(StudioSound.under(film(), cuts: r([(100, 150)])), [StudioSound(from: 0, at: 0, count: 250, short: true)])
        // off the front: what was cut off is skipped, as on the laptop
        XCTAssertEqual(StudioSound.under(film(), cuts: r([(0, 30)])), [StudioSound(from: 30, at: 0, count: 270, short: false)])
        // two songs, one after the other: the second keeps its own beginning and moves up
        let two: [StudioFilm.Clip] = [
            .init(id: "a", main: true, start: 0, dur: 300),
            .init(id: "m", kind: "audio", track: "a1", start: 0, dur: 150, runs: true),
            .init(id: "n", kind: "audio", track: "a1", start: 150, dur: 150, runs: true),
            // (a title across both says nothing about the music)
            .init(id: "t", kind: "text", track: "t1", start: 140, dur: 40, runs: true),
        ]
        XCTAssertEqual(StudioSound.under(film(clips: two), cuts: r([(50, 100)])),
                       [StudioSound(from: 0, at: 0, count: 100, short: true), StudioSound(from: 150, at: 100, count: 150, short: false)])
        // a cut across where they meet
        XCTAssertEqual(StudioSound.under(film(clips: two), cuts: r([(140, 160)])),
                       [StudioSound(from: 0, at: 0, count: 140, short: true), StudioSound(from: 160, at: 140, count: 140, short: false)])
        // sounds over each other are one in the file: they move together
        let over: [StudioFilm.Clip] = [
            .init(id: "m", kind: "audio", track: "a1", start: 0, dur: 200, runs: true), .init(id: "s", kind: "audio", track: "a2", start: 50, dur: 200, runs: true),
        ]
        XCTAssertEqual(StudioSound.under(film(clips: over), cuts: r([(100, 120)])), [StudioSound(from: 0, at: 0, count: 230, short: true)])
        // all of it out
        XCTAssertEqual(StudioSound.under(film(clips: [.init(id: "s", kind: "audio", track: "a2", start: 50, dur: 20, runs: true)]), cuts: r([(40, 90)])), [])
    }

    func testPiecesTrimAndPutBack() throws {
        var e = StudioEdit(film: film())
        XCTAssertEqual(e.pieces.map(\.name), ["Opening", "Middle", "End"])
        XCTAssertTrue(e.trim("b@100", from: 130))
        XCTAssertEqual(e.ranges, r([(100, 130)]))
        XCTAssertTrue(e.trim("b@100", to: 180))
        XCTAssertEqual(e.ranges, r([(100, 130), (180, 200)]))
        XCTAssertEqual(e.shorter, 50)
        XCTAssertEqual(e.time.total, 250)
        // out again, as far as it was sent and no further
        XCTAssertTrue(e.trim("b@100", from: 20))
        XCTAssertEqual(e.ranges, r([(180, 200)]))
        XCTAssertFalse(e.trim("b@100", from: 20), "it is as long as it was sent")
        // never to nothing
        XCTAssertTrue(e.trim("b@100", to: 0))
        XCTAssertEqual(e.piece("b@100")?.count, 3)
        XCTAssertTrue(e.canPutBack("b@100"))
        XCTAssertTrue(e.putBack("b@100"))
        XCTAssertEqual(e.ranges, [])
        XCTAssertFalse(e.canPutBack("b@100"))
    }

    func testRemoveSplitUndoRedo() throws {
        var e = StudioEdit(film: film())
        XCTAssertFalse(e.canSplit(at: 1), "too near its end")
        XCTAssertTrue(e.split(at: 150))
        XCTAssertEqual(e.pieces.map(\.id), ["a@0", "b@100", "b@150", "c@200"])
        XCTAssertTrue(e.remove("b@150"))
        XCTAssertEqual(e.ranges, r([(150, 200)]))
        XCTAssertEqual(e.pieces.count, 4, "what is out is still there to put back")
        XCTAssertEqual(e.piece("b@150")?.out, true)
        XCTAssertFalse(e.trim("b@150", from: 160))
        XCTAssertTrue(e.undo())
        XCTAssertEqual(e.ranges, [])
        XCTAssertEqual(e.splits, [150])
        XCTAssertTrue(e.undo())
        XCTAssertEqual(e.splits, [])
        XCTAssertFalse(e.canUndo)
        XCTAssertTrue(e.redo())
        XCTAssertTrue(e.redo())
        XCTAssertEqual(e.ranges, r([(150, 200)]))
        XCTAssertFalse(e.canRedo)
        XCTAssertTrue(e.undo())
        XCTAssertTrue(e.remove("a@0"))
        XCTAssertFalse(e.canRedo, "a new cut ends what could be done again")
        // the last piece can't go
        XCTAssertTrue(e.remove("b@100"))
        XCTAssertTrue(e.remove("b@150"))
        XCTAssertFalse(e.canRemove("c@200"))
        XCTAssertFalse(e.remove("c@200"))
    }

    func testAMiddleCutFromAnotherDeviceMakesTwoPieces() {
        var n = StudioNotes(files: [StudioLine.cuts(cutting([(120, 140)]), device: "iPhone", now: day(0))])
        var e = StudioEdit(film: film(), notes: n)
        XCTAssertEqual(e.pieces.map(\.id), ["a@0", "b@100", "b@100.1", "c@200"])
        // the first half grows up to the second, not over it
        XCTAssertTrue(e.trim("b@100", to: 190))
        XCTAssertEqual(e.ranges, [])
        XCTAssertTrue(e.undo())
        XCTAssertTrue(e.trim("b@100.1", from: 130))
        XCTAssertEqual(e.ranges, r([(120, 130)]))
        // the other device cut again: this one follows
        n = StudioNotes(files: [StudioLine.cuts(cutting([(0, 10)]), device: "iPhone", now: day(5))])
        XCTAssertTrue(e.follow(n))
        XCTAssertEqual(e.ranges, r([(0, 10)]))
        XCTAssertFalse(e.canUndo)
        XCTAssertFalse(e.follow(n))
    }

    private func cutting(_ list: [(Int, Int)]) -> StudioEdit {
        let line = #"{"id":"q","t":"cuts","at":"2026-12-01T00:00:00.000Z","device":"x","rev":"r1","ranges":[\#(list.map { "[\($0.0),\($0.1)]" }.joined(separator: ","))]}"#
        return StudioEdit(film: film(), notes: StudioNotes(files: [line]))
    }

    func testWhatTheLaptopTookStaysOut() throws {
        let took = #"{"id":"k","t":"took","at":"2026-12-22T11:00:00.000Z","device":"Duo","rev":"r1","ranges":[[180,200]]}"#
        let mine = StudioLine.cuts(cutting([(100, 110), (180, 200)]), device: "iPad", now: day(0))
        var e = StudioEdit(film: film(), notes: StudioNotes(files: [took + "\n", mine]))
        XCTAssertEqual(e.waiting, r([(100, 110)]))
        XCTAssertFalse(e.trim("b@100", to: 200), "the laptop has cut that")
        XCTAssertTrue(e.putBack("b@100"))
        XCTAssertEqual(e.ranges, r([(180, 200)]))
        XCTAssertFalse(e.canPutBack("b@100"))
        // it takes more while the film is open: Undo can't bring that back
        var f = StudioEdit(film: film())
        XCTAssertTrue(f.remove("a@0"))
        XCTAssertTrue(f.follow(StudioNotes(files: [StudioLine.cuts(f, device: "iPad", now: day(1)), took.replacingOccurrences(of: "[180,200]", with: "[0,100]")])))
        XCTAssertTrue(f.canUndo)
        XCTAssertTrue(f.undo())
        XCTAssertEqual(f.ranges, r([(0, 100)]))
        // nothing of it can go out twice, and the line has it whole
        XCTAssertTrue(StudioLine.cuts(e, device: "iPad", now: day(2)).contains(#""ranges":[[180,200]]"#))
    }

    func testEveryDevicesNotesTogether() throws {
        let f = film()
        let ipad = StudioLine.note("Too slow here", at: 130, film: f, by: "iPad", device: "iPad", now: day(0), id: "n1")
            + StudioLine.note("And this word", at: 10, film: f, by: "iPad", device: "iPad", now: day(1), id: "n2")
            + StudioLine.done("n2", true, device: "iPad", now: day(9))
            + "{\"id\":\"half"
        let duo = StudioLine.note("Cut it there?", at: 130, film: f, to: "n1", by: "Duo", device: "Duo", now: day(3), id: "d1")
            + StudioLine.edit("n1", text: "Too slow from here", device: "Duo", now: day(4))
            + #"{"id":"z","t":"later-kind","at":"2026-12-22T10:00:00.000Z"}"# + "\n"
        let phone = StudioLine.note("Yes", at: 130, film: f, to: "d1", by: "iPhone", device: "iPhone", now: day(5), id: "p1")
            + StudioLine.note("Never mind", at: 200, film: f, by: "iPhone", device: "iPhone", now: day(6), id: "p2")
            + StudioLine.gone("p2", device: "iPhone", now: day(7))
        for files in [[ipad, duo, phone], [phone, duo, ipad]] {
            let n = StudioNotes(files: files)
            XCTAssertEqual(n.notes.map(\.id), ["n1", "n2"])
            XCTAssertEqual(n.notes[0].text, "Too slow from here")
            XCTAssertTrue(n.notes[0].edited)
            XCTAssertEqual(n.notes[0].answers.map(\.id), ["d1", "p1"], "an answer to an answer is under the comment")
            XCTAssertTrue(n.notes[1].done)
            XCTAssertEqual(n.open, 1)
        }
        // the comment gone, its answers go with it
        XCTAssertEqual(StudioNotes(files: [ipad, duo, phone, StudioLine.gone("n1", device: "Duo", now: day(20))]).notes.map(\.id), ["n2"])
        // ticked off again
        XCTAssertFalse(StudioNotes(files: [ipad, StudioLine.done("n2", false, device: "Duo", now: day(30))]).notes[1].done)
    }

    func testTheNewestCutsOfAVersionCount() {
        let old = StudioLine.cuts(cutting([(0, 50)]), device: "iPhone", now: day(10))
        let new = StudioLine.cuts(cutting([(60, 70)]), device: "iPad", now: day(11))
        let n = StudioNotes(files: [new, old])
        XCTAssertEqual(n.cuts["r1"]?.ranges, r([(60, 70)]))
        XCTAssertNil(n.cuts["r2"])
        XCTAssertEqual(StudioEdit(film: film(rev: "r2"), notes: n).ranges, [], "cuts are of one version")
    }

    func testACommentStaysWithItsPicture() throws {
        let line = StudioLine.note("Here", at: 130, film: film(), by: "iPad", device: "iPad", now: day(0), id: "n1")
        XCTAssertEqual(line, #"{"id":"n1","t":"note","at":"\#(DropFolder.stamp(day(0)))","device":"iPad","rev":"r1","f":130,"clip":"b","off":30,"text":"Here","by":"iPad"}"# + "\n")
        let n = try XCTUnwrap(StudioNotes(files: [line]).notes.first)
        let later = StudioFilm(id: "f1", name: "Trip", rev: "r2", width: 1280, height: 720, fps: 30, frames: 180, clips: [
            .init(id: "b", main: true, start: 40, dur: 100), .init(id: "c", main: true, start: 140, dur: 40),
        ])
        XCTAssertEqual(film().place(rev: n.rev, frame: n.frame, clip: n.clip, off: n.off), 130)
        XCTAssertEqual(later.place(rev: n.rev, frame: n.frame, clip: n.clip, off: n.off), 70)
        XCTAssertEqual(later.place(rev: "r1", frame: 250, clip: "gone", off: 4), 179, "its clip is gone: the nearest frame")
        XCTAssertEqual(later.place(rev: "r1", frame: 299, clip: "c", off: 99), 179, "its clip is shorter now")
        // the laptop says where each part went: its first 20 frames came out there
        let text = #"{"v":1,"id":"f1","name":"Trip","rev":"r3","w":1280,"h":720,"fps":30,"frames":280,"clips":[{"id":"b","main":true,"start":100,"dur":80}],"was":{"r1":[["b",20,80,100]]}}"#
        let told = try XCTUnwrap(StudioFilm.parse(text))
        XCTAssertEqual(told.was["r1"], [StudioFilm.Stretch(id: "b", off: 20, len: 80, at: 100)])
        XCTAssertEqual(told.place(rev: "r1", frame: 130, clip: "b", off: 30), 110)
        XCTAssertEqual(told.place(rev: "r1", frame: 105, clip: "b", off: 5), 105, "that part is gone: as far into its clip as it was")
    }

    func testAFriendsCommentAndWhereItPoints() throws {
        // as the laptop writes it down: the friend's line, their other words, their answer to his
        let laptop = #"{"id":"k1","t":"note","at":"2026-12-22T10:00:00.000Z","device":"Duo","rev":"r1","f":130,"clip":"b","off":30,"x":0.25,"y":1,"text":"Who is this?","by":"Kyra","from":"room"}"# + "\n"
            + #"{"id":"k2","t":"edit","at":"2026-12-22T10:01:00.000Z","device":"Duo","of":"k1","text":"Who is that?","by":"Kyra","from":"room"}"# + "\n"
        let n = try XCTUnwrap(StudioNotes(files: [laptop, StudioLine.done("k1", true, device: "iPad", now: day(9))]).notes.first)
        XCTAssertTrue(n.friend)
        XCTAssertEqual(n.by, "Kyra")
        XCTAssertEqual(n.text, "Who is that?")
        XCTAssertTrue(n.done, "he can tick it")
        XCTAssertEqual(n.spot, StudioSpot(x: 0.25, y: 1))
        // half a spot, one outside the picture, or words where a number goes: a comment without one
        for bad in [#""x":0.5"#, #""x":1.2,"y":0.5"#, #""x":0.5,"y":-0.1"#, #""x":"0.5","y":0.5"#, #""x":null,"y":0.5"#, #""from":7"#] {
            let m = try XCTUnwrap(StudioNotes(files: [#"{"id":"a","t":"note","at":"x","rev":"r1","f":1,\#(bad),"text":"Hm"}"#]).notes.first, bad)
            XCTAssertNil(m.spot, bad)
            XCTAssertFalse(m.friend, bad)
        }
    }

    func testANewCommentPointsAndIsSaidAgainWhole() throws {
        let spot = try XCTUnwrap(StudioSpot(x: 1.0 / 3, y: 0.5))
        let line = StudioLine.note("Here", at: 130, film: film(), spot: spot, by: "iPad", device: "iPad", now: day(0), id: "n1")
        XCTAssertEqual(line, #"{"id":"n1","t":"note","at":"\#(DropFolder.stamp(day(0)))","device":"iPad","rev":"r1","f":130,"clip":"b","off":30,"x":0.3333,"y":0.5,"text":"Here","by":"iPad"}"# + "\n")
        var n = try XCTUnwrap(StudioNotes(files: [line]).notes.first)
        XCTAssertEqual(n.spot, spot)
        XCTAssertFalse(n.friend)
        n.from = "room"
        let again = try XCTUnwrap(StudioNotes(files: [StudioLine.again(n, device: "iPad", now: day(1), id: "n2")]).notes.first)
        XCTAssertEqual(again.spot, spot)
        XCTAssertTrue(again.friend)
    }

    func testASpotOnAPictureWithBlackRoundIt() throws {
        // 1280 by 720 in a square: 400 by 225, with 87.5 of black over and under
        let f = film()
        let mid = try XCTUnwrap(StudioSpot.pressed(100, 200, film: f, width: 400, height: 400))
        XCTAssertEqual(mid, StudioSpot(x: 0.25, y: 0.5))
        let at = try XCTUnwrap(mid.place(film: f, width: 400, height: 400))
        XCTAssertEqual(at.x, 100, accuracy: 0.1)
        XCTAssertEqual(at.y, 200, accuracy: 0.1)
        XCTAssertNil(StudioSpot.pressed(100, 80, film: f, width: 400, height: 400), "the black isn't the picture")
        // black beside it
        let wide = try XCTUnwrap(StudioSpot(x: 0, y: 1)?.place(film: f, width: 2280, height: 720))
        XCTAssertEqual(wide.x, 500, accuracy: 0.1)
        XCTAssertEqual(wide.y, 720, accuracy: 0.1)
        XCTAssertNil(StudioSpot.pressed(0, 0, film: f, width: 0, height: 0))
    }

    func testTheFolder() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("studio-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        XCTAssertEqual(StudioShelf.films(root), [])
        func put(_ rel: String, _ text: String) throws {
            let u = root.appendingPathComponent(rel)
            try FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(text.utf8).write(to: u)
        }
        try put("Studio/f1/film.json", #"{"v":1,"id":"f1","name":"Trip","rev":"r1","at":"2026-12-20T10:00:00.000Z","w":1280,"h":720,"fps":30,"frames":300,"clips":[]}"#)
        try put("Studio/f1/film-r1.mp4", "x")
        try put(Studio.notesPath(film: "f1", device: "Ali's iPad"), StudioLine.note("Hello", at: 4, film: film(), by: "iPad", device: "iPad", now: day(0)))
        try put("Studio/f1/notes/iphone.jsonl", StudioLine.cuts(cutting([(0, 50)]), device: "iPhone", now: day(1)))
        try put("Studio/f2/film.json", #"{"v":1,"id":"f2","name":"Newer","rev":"r9","at":"2026-12-21T10:00:00.000Z","w":720,"h":1280,"fps":30,"frames":90,"clips":[]}"#)
        try put("Studio/f3/film.json", "{")
        try put("open.jsonl", "{}\n{\"id\"")
        XCTAssertTrue(StudioShelf.endsOpen(root.appendingPathComponent("open.jsonl")))
        XCTAssertFalse(StudioShelf.endsOpen(root.appendingPathComponent("Studio/f1/notes/iphone.jsonl")))
        XCTAssertFalse(StudioShelf.endsOpen(root.appendingPathComponent("none.jsonl")))
        let list = StudioShelf.films(root)
        XCTAssertEqual(list.map(\.id), ["f2", "f1"])
        XCTAssertNil(list[0].picture, "still on its way")
        XCTAssertNotNil(list[1].picture)
        XCTAssertNil(list[1].under)
        XCTAssertEqual(list[1].notes.open, 1)
        XCTAssertEqual(list[1].edit.waiting, r([(0, 50)]))
        XCTAssertEqual(Studio.notesPath(film: "f1", device: "Ali's iPad"), "Studio/f1/notes/ali-s-ipad.jsonl")
        XCTAssertNil(StudioShelf.film("../f1", root))
        XCTAssertTrue(Studio.touches(["tasks.yaml", "Studio/f1/film.json"], film: "f1"))
        XCTAssertFalse(Studio.touches(["Studio/f10/film.json"], film: "f1"))
    }
}
