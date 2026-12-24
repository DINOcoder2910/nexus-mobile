import XCTest
@testable import NexusCore

/// The Planner's bars, band and repeat lines, with the laptop's answers (nexus `planHead.tsx`, `Planner.tsx` DayBands).
final class DayShapeTests: XCTestCase {
    func testTheDaysShareOneScale() {
        XCTAssertEqual(DayShape.scale([(415, 345), (210, 360), (550, 360)]), 550, "the longest day, planned or free")
        XCTAssertEqual(DayShape.scale([(0, 360), (30, 345)]), 360)
        XCTAssertEqual(DayShape.scale([(0, 0)]), 60, "an hour at least")
        XCTAssertEqual(DayShape.scale([]), 60)
    }

    func testTheTrackIsTheFreeTimeAndWhatDoesntFitRunsPastIt() {
        let calm = DayShape.bar(load: 180, free: 360, over: false, scale: 600)
        XCTAssertEqual(calm, .init(track: 0.6, fill: 0.5, extra: 0))
        let over = DayShape.bar(load: 540, free: 360, over: true, scale: 600)
        XCTAssertEqual(over.track, 0.6, accuracy: 0.0001)
        XCTAssertEqual(over.fill, 1)
        XCTAssertEqual(over.extra, 0.3, accuracy: 0.0001)
        XCTAssertEqual(DayShape.bar(load: 0, free: 360, over: false, scale: 360), .init(track: 1, fill: 0, extra: 0))
    }

    func testADayWithNoFreeTimeAndADayGoneBy() {
        XCTAssertEqual(DayShape.bar(load: 60, free: 0, over: true, scale: 120), .init(track: 0, fill: 1, extra: 0.5), "all of it is over")
        XCTAssertEqual(DayShape.bar(load: 120, free: 60, over: false, scale: 120), .init(track: 1, fill: 1, extra: 0), "a day gone by is never over")
        XCTAssertEqual(DayShape.bar(load: 0, free: 0, over: false, scale: 60), .init(track: 0, fill: 0, extra: 0))
    }

    func testTheBandKeepsToFiveLines() {
        XCTAssertEqual(DayBand.fit(lines: []), 0)
        XCTAssertEqual(DayBand.fit(lines: [1, 1, 1, 1]), 4, "four fit whole")
        XCTAssertEqual(DayBand.fit(lines: [2, 1, 2]), 3, "five lines in three items fit")
        XCTAssertEqual(DayBand.fit(lines: [1, 1, 1, 1, 1]), 3, "a fuller day leaves room for “2 more”")
        XCTAssertEqual(DayBand.fit(lines: [1, 2, 1, 1]), 2)
        XCTAssertEqual(DayBand.fit(lines: [2, 2, 2]), 2)
        XCTAssertEqual(DayBand.fit(lines: [6, 1]), 1, "one always shows")
    }

    func testKeyDeadlinesLeadTheBand() {
        XCTAssertEqual(DayBand.keyFirst(["a", "B", "c", "D"]) { $0 == $0.uppercased() }, ["B", "D", "a", "c"])
    }

    func testARepeatIsOneLineAcrossTheDays() {
        let lines = RepeatLine.lines([["cards"], ["cards", "run"], [], ["run", "cards"]])
        XCTAssertEqual(lines.map(\.id), ["cards", "run"], "in the order they are first met")
        XCTAssertEqual(lines[0].days, [true, true, false, true])
        XCTAssertEqual([lines[1].first, lines[1].last], [1, 3])
        XCTAssertEqual((0..<4).map { lines[1].runs(after: $0) }, [false, true, true, false], "the line runs over a day it skips")
        XCTAssertTrue(RepeatLine.lines([[], []]).isEmpty)
    }
}
