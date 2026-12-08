import XCTest
@testable import NexusCore

/// The Exams page's grade forecast (nexus desktop/backend/src/forecast.rs `gradeForecast`, words from Forecast.tsx) and a
/// subject's mistakes (mistakes.rs `mistakeStack`), read as the laptop's backend answers them.
final class StudyForecastTests: XCTestCase {
    func testForecast() throws {
        let v = try JSONValue.parse(#"""
        {"subjects":[
          {"id":"chemistry-hl","name":"Chemistry HL","color":"green","pct":66.5,"grade":5,"low":5,"high":6,"sure":true,
           "parts":[{"kind":"schoology","pct":72.4,"note":"Semester 1"},{"kind":"papers","pct":61,"note":"3 papers"},{"kind":"mastery","pct":58.2,"note":"9 of 22 units practised"}],
           "next":{"grade":6,"by":1.5},
           "move":{"code":"R2.2","title":"How fast?","score":0.31,"why":"R2.2 How fast? is your weakest unit from class, at 31%","start":{"label":"3 questions on R2.2","at":"bank"}}},
          {"id":"maths-aa-hl","name":"Maths AA HL","color":"blue","pct":91,"grade":7,"low":7,"high":7,"sure":true,"parts":[{"kind":"papers","pct":91,"note":""}],"next":null,"move":null},
          {"id":"physics-hl","name":"Physics HL","color":"blue","pct":null,"grade":null,"low":null,"high":null,"sure":false,"parts":[],"next":null,"move":null}]}
        """#)
        let rows = GradeForecast.read(v)
        XCTAssertEqual(rows.map(\.id), ["chemistry-hl", "maths-aa-hl", "physics-hl"])
        let c = rows[0]
        XCTAssertEqual(c.grade, 5)
        XCTAssertEqual(GradeForecast.range(c), "5 to 6")
        XCTAssertEqual(GradeForecast.range(rows[1]), "7")
        // Cram's line (the laptop's likelyLine)
        XCTAssertEqual(GradeForecast.likelyLine(c), "Likely 5 (5 to 6)")
        XCTAssertEqual(GradeForecast.likelyLine(rows[1]), "Likely 7")
        XCTAssertNil(GradeForecast.likelyLine(GradeForecast.Row(id: "x", name: "X")))
        XCTAssertEqual(GradeForecast.partsLine(c), "Schoology 72% · Papers 61% · Mastery 58%")
        XCTAssertEqual(GradeForecast.nextLine(c), "1.5 points below a 6")
        XCTAssertNil(GradeForecast.nextLine(rows[1]))
        XCTAssertEqual(c.move?.code, "R2.2")
        XCTAssertEqual(c.move?.start, "3 questions on R2.2")
        XCTAssertNil(rows[1].move)
        XCTAssertNil(rows[2].grade)
        XCTAssertEqual(GradeForecast.noneLine(rows), "No marks kept yet for Physics.")
        XCTAssertNil(GradeForecast.noneLine([c]))
        XCTAssertEqual(GradeForecast.nextLine(.init(id: "x", name: "X", nextGrade: 4, nextBy: 1)), "1 point below a 4")
    }

    func testMistakes() throws {
        let v = try JSONValue.parse(#"""
        {"items":[
          {"id":"chemistry-hl|papers/2023 May P2.pdf#3a","ws":{"id":"chemistry-hl","name":"Chemistry HL","color":"green"},"paper":"papers/2023 May P2.pdf","title":"2023 May P2","q":"3a","kind":"review","why":"forgot units","at":"2026-12-01","due":true,"units":["R2.2"]},
          {"id":"physics-hl|p.pdf#1","ws":{"id":"physics-hl","name":"Physics HL","color":"blue"},"paper":"p.pdf","title":"p","q":"1","kind":"hard","why":null,"at":null,"due":false,"units":[]},
          {"id":"chemistry-hl|papers/2022 Nov P2.pdf#5","ws":{"id":"chemistry-hl","name":"Chemistry HL","color":"green"},"paper":"papers/2022 Nov P2.pdf","title":"2022 Nov P2","q":"5","kind":"hard","why":"","at":"2026-12-06","due":false,"units":["S1.4","R1.1"]}],
         "groups":[{"ws":{"id":"chemistry-hl"},"kind":"redo","count":2,"label":"Paper 1 mistakes to redo","sub":"the ones you got wrong, again","at":"paper1"},
                   {"ws":{"id":"physics-hl"},"kind":"redo","count":1,"label":"Paper 1 redo due","sub":"","at":"physics:mistakes"}],
         "total":6,"due":4}
        """#)
        let all = MistakeStack.read(v)
        XCTAssertEqual(all.items.count, 3)
        XCTAssertEqual(all.total, 6)
        let chem = MistakeStack.read(v, ws: "chemistry-hl")
        XCTAssertEqual(chem.items.map(\.q), ["3a", "5"], "this subject's, in the backend's order")
        XCTAssertEqual(chem.due, 1)
        XCTAssertEqual(chem.total, 4)
        XCTAssertEqual(chem.items[0].units, ["R2.2"])
        XCTAssertNil(chem.items[1].why, "an empty why is none")
        XCTAssertEqual(MistakeStack.line(chem), "2 questions to go through · 1 due · 2 Paper 1 mistakes to redo")
        // the subject overview's Mistakes fact counts the groups too, as the laptop's At a glance
        XCTAssertEqual(MistakeStack.fact(chem), "4 mistakes to go back over · 1 due now")
        XCTAssertEqual(MistakeStack.fact(MistakeStack.Stack(items: [chem.items[1]], groups: [])), "1 mistake to go back over")
        XCTAssertEqual(MistakeStack.detail(chem.items[1]), "2022 Nov P2 · Hard · S1.4, R1.1 · marked \(Days.label("2026-12-06"))")
        XCTAssertTrue(MistakeStack.detail(chem.items[0]).hasPrefix("2023 May P2 · Review later · R2.2 · forgot units"))
        XCTAssertEqual(MistakeStack.line(MistakeStack.read(try JSONValue.parse(#"{"items":[],"groups":[]}"#))),
                       "Nothing to redo: the questions you mark Hard or Review later gather here")
    }
}
