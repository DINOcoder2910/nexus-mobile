import XCTest
@testable import NexusCore

/// Today's band for now and next, with the laptop's answers (Today.tsx, today.css `.nowband`).
final class NowBandTests: XCTestCase {
    func testAClassJustOverStandsBeforeTheNextTaskWithTheClockBetween() {
        for phase in [NowBand.ClassPhase.ended, .now] {
            let l = NowBand.look(lesson: phase, task: true, taskStart: 630, now: 615)
            XCTAssertEqual(l, NowBand.Look(halves: [.init(.lesson, solid: true), .init(.task, solid: false)], clock: true))
        }
    }

    func testATaskUnderWayComesBeforeAClassStillToCome() {
        let l = NowBand.look(lesson: .next, task: true, taskStart: 1200, now: 1230)
        XCTAssertEqual(l, NowBand.Look(halves: [.init(.task, solid: true), .init(.lesson, solid: false)], clock: false))
        XCTAssertEqual(NowBand.look(lesson: .next, task: true, taskStart: 1230, now: 1230).halves.first?.part, .task)
        // a class that is on stays first, whatever the task's time
        XCTAssertEqual(NowBand.look(lesson: .now, task: true, taskStart: 500, now: 560).halves.first?.part, .lesson)
    }

    func testAClassToComeStandsFirstWithoutTheClock() {
        for start in [nil, 700] as [Int?] {
            let l = NowBand.look(lesson: .next, task: true, taskStart: start, now: 600)
            XCTAssertEqual(l, NowBand.Look(halves: [.init(.lesson, solid: false), .init(.task, solid: false)], clock: false))
        }
    }

    func testOneAloneTakesTheBandAndNeitherLeavesNone() {
        XCTAssertEqual(NowBand.look(lesson: .now, task: false, taskStart: nil, now: 600), .init(halves: [.init(.lesson, solid: true)], clock: false))
        XCTAssertEqual(NowBand.look(lesson: nil, task: true, taskStart: 500, now: 600), .init(halves: [.init(.task, solid: false)], clock: false))
        XCTAssertEqual(NowBand.look(lesson: nil, task: false, taskStart: nil, now: 600), .init(halves: [], clock: false))
    }

    func testAKeyDatesLineFillsOverTwoWeeks() {
        XCTAssertEqual([6, 14, 21, 0, -2, 1].map { NowBand.gone(days: $0) }, [0.57, 0, 0, 1, 1, 0.93])
    }

    func testFromStudyGoesUnderTheShorterColumn() {
        XCTAssertFalse(NowBand.studyUnderDay(rows: 4, slipped: 1, dayHeight: 800)) // 510
        XCTAssertTrue(NowBand.studyUnderDay(rows: 8, slipped: 5, dayHeight: 800)) // 944: four of the five show
        XCTAssertFalse(NowBand.studyUnderDay(rows: 0, slipped: 9, dayHeight: 448)) // exactly as tall
    }
}
