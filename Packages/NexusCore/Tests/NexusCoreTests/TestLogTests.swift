import XCTest
@testable import NexusCore

/// A project's test log as the shared backend answers it (nexus docs/data-format.md "Test log"), on a made-up leaf picker.
final class TestLogTests: XCTestCase {
    private func detail(_ sums: String, by: String = "\"pad\"") throws -> TestLog.Detail {
        let text = """
        {"id":"leaf-picker","name":"Leaf picker","folder":"projects/leaf-picker","test":"lift-one-leaf","path":"projects/leaf-picker/test-log/lift-one-leaf.yaml",
         "about":{"title":"Lift one leaf","ask":"Which pad lifts one?","fields":[
           {"id":"pad","name":"Pad","role":"set","kind":"choice","options":["Foam","Rubber"]},
           {"id":"volt","name":"Voltage","role":"set","kind":"number","unit":"V"},
           {"id":"old","name":"Old","role":"set","kind":"number","hidden":true},
           {"id":"lifted","name":"Lifted","role":"result","kind":"choice","options":["One","Two"],"good":["One"]}],"chart":{"of":"lifted","by":\(by)}},
         "last":{"pad":"Foam","volt":6},"sums":\(sums),
         "tries":[{"id":"b2","at":"2026-12-23T14:05","v":{"pad":"Foam","volt":6,"lifted":"Two"},"note":"slipped","photos":["projects/leaf-picker/test-log/lift-one-leaf/x.jpg"],"out":true,"why":"Bumped the table","edited":"2026-12-23T13:06:00Z"},
                  {"id":"a1","at":"2026-12-23T14:00","v":{"pad":"Rubber","volt":4.5,"lifted":"One"},"by":"Leaf Claude"}]}
        """
        return try XCTUnwrap(TestLog.detail(JSONValue.parse(text)))
    }
    private let worked = """
    {"of":"lifted","by":"pad","kind":"worked","groups":[{"label":"Foam","x":"Foam","n":20,"good":18,"share":0.9,"percent":90},{"label":"Rubber","x":"Rubber","n":3,"good":1,"share":0.3333,"percent":33,"few":true}],
     "overall":{"n":24,"good":20,"share":0.8333,"percent":83},"headline":"20 of 24 tries worked (83%)","left":{"out":3,"blank":0,"noBy":1}}
    """

    func testReads() throws {
        let d = try detail(worked)
        XCTAssertEqual(d.settings.map(\.id), ["pad", "volt"], "a field taken off isn't asked")
        XCTAssertEqual(d.oneTap?.options, ["One", "Two"])
        XCTAssertEqual(d.last, ["pad": .text("Foam"), "volt": .number(6)])
        XCTAssertEqual(d.tries[0].photos.count, 1)
        XCTAssertTrue(d.tries[0].out)
        XCTAssertEqual(d.tries[1].by, "Leaf Claude")
        XCTAssertEqual(TestLog.words(d.tries[1].v, d.settings), "Rubber · 4.5 V")
        let l = try XCTUnwrap(TestLog.summaries(JSONValue.parse(#"{"tests":[{"test":"lift-one-leaf","title":"Lift one leaf","ask":null,"count":2,"out":1,"last":"2026-12-23","headline":null}]}"#)))
        XCTAssertEqual(l, [.init(test: "lift-one-leaf", title: "Lift one leaf", count: 2, headline: nil)])
        XCTAssertNil(TestLog.summaries(.null))
    }

    func testWorkedWordsAndBars() throws {
        let d = try detail(worked)
        XCTAssertEqual(TestLog.bars(d.sums), [.init(title: nil, bars: [.init(label: "Foam", share: 0.9, says: "18 of 20"), .init(label: "Rubber", share: 0.3333, says: "1 of 3")])])
        XCTAssertEqual(TestLog.countWords(d), "24 tries counted · 3 left out · 1 with no Pad")
        XCTAssertEqual(TestLog.fewWords(d), "Only 3 tries with Rubber")
        XCTAssertEqual(TestLog.chartName(d), "Lifted by Pad")
        XCTAssertEqual(TestLog.shareText(d), "Lift one leaf\n20 of 24 tries worked (83%)\nFoam: 18 of 20\nRubber: 1 of 3\n24 tries counted · 3 left out · 1 with no Pad")
    }

    func testCountsByDay() throws {
        let d = try detail("""
        {"of":"lifted","by":"day","kind":"counts","groups":[{"label":"2026-12-23","x":"2026-12-23","n":4,"counts":[{"label":"One","n":3,"share":0.75,"percent":75},{"label":"Two","n":1,"share":0.25,"percent":25}],"few":true}],
         "overall":{"n":4,"counts":[]},"headline":"4 tries: One 3, Two 1","left":{"out":0,"blank":2,"noBy":0}}
        """)
        XCTAssertEqual(TestLog.bars(d.sums).first?.title, "Wed 23 Dec (4 tries)")
        XCTAssertEqual(TestLog.bars(d.sums).first?.bars.map(\.says), ["3 of 4", "1 of 4"])
        XCTAssertEqual(TestLog.fewWords(d), "Only 4 tries on Wed 23 Dec")
        XCTAssertEqual(TestLog.countWords(d), "4 tries counted · 2 with no Lifted")
    }

    func testNumbersStandOnATrueScale() throws {
        let d = try detail("""
        {"of":"g","by":"volt","kind":"number","unit":"m/s²","xUnit":"V","groups":[{"label":"3 V","x":3,"n":2,"mean":2,"median":2,"min":2,"max":2,"few":true},{"label":"4 V","x":4,"n":1,"mean":3,"few":true},{"label":"9 V","x":9,"n":1,"mean":4.0004,"few":true}],
         "overall":{"n":4,"mean":2.75},"headline":"Average 2.8 m/s² over 4 tries (2.0 to 4.0)","left":{"out":0,"blank":0,"noBy":0},
         "points":[{"x":3,"y":2,"try":"a"},{"x":3,"y":2,"try":"b"},{"x":4,"y":3,"try":"c"},{"x":9,"y":4,"try":"d"}]}
        """, by: "\"volt\"")
        let p = try XCTUnwrap(TestLog.plot(d.sums))
        XCTAssertEqual(p.dots.count, 4)
        let near = p.dots[2].x - p.dots[0].x, far = p.dots[3].x - p.dots[2].x
        XCTAssertEqual(far / near, 5, accuracy: 0.001, "4 to 9 V is five times 3 to 4 V")
        XCTAssertEqual(p.dots.map(\.beside), [0, 1, 0, 0], "two on one spot stand beside each other")
        XCTAssertEqual(p.xTicks.map(\.label), ["3 V", "4 V", "9 V"])
        XCTAssertEqual(p.meanLabels, ["2", "3", "4"])
        for t in p.yTicks { XCTAssertTrue(t.at >= 0 && t.at <= 1) }
        XCTAssertEqual(TestLog.fewWords(d), "Only 2 tries at 3 V, 1 at 4 V, 1 at 9 V")
    }

    func testScales() {
        XCTAssertEqual(TestLog.nice(0, 4).ticks, [0, 1, 2, 3, 4])
        XCTAssertEqual(TestLog.nice(0.1, 0.3).ticks, [0.1, 0.15, 0.2, 0.25, 0.3])
        XCTAssertEqual(TestLog.nice(-3, 7).ticks, [-5, 0, 5, 10])
        let one = TestLog.nice(5, 5)
        XCTAssertTrue(one.lo < 5 && one.hi > 5, "one value has a scale around it")
        XCTAssertEqual(TestLog.xTicks([7], whole: true), [7])
        XCTAssertTrue(TestLog.xTicks((1...50).map(Double.init), whole: true).count <= 6)
        XCTAssertEqual(TestLog.short(3.14159), 3.14)
        XCTAssertEqual(TestLog.short(1234.5), 1235)
    }

    func testTypedNumbers() {
        XCTAssertEqual(TestLog.number(" 2,5 "), 2.5)
        XCTAssertEqual(TestLog.number("\u{2212}3"), -3)
        for bad in ["", "-", "two", "nan", "inf", "0x10", "1,2,3"] { XCTAssertNil(TestLog.number(bad), bad) }
        XCTAssertEqual(TestLog.flipped("3"), "-3")
        XCTAssertEqual(TestLog.flipped("-3"), "3")
        XCTAssertEqual(TestLog.flipped(""), "-")
    }

    func testWhatIsSent() throws {
        let d = try detail(worked)
        let add = try XCTUnwrap(TestLog.addArgs(["volt": .number(6), "lifted": .text("One"), "old": .number(1)], fields: d.fields, note: " held ", photos: [Data([1])]))
        XCTAssertEqual(JSONValue.object(add).text, #"{"v":{"volt":6,"lifted":"One"},"note":"held","photos":[{"name":"Photo 1.jpg","data":"AQ=="}]}"#)
        XCTAssertNil(TestLog.addArgs(["pad": .text("Foam")], fields: d.fields), "settings alone aren't a try")

        let t = d.tries[0]
        XCTAssertNil(TestLog.editArgs(t, v: t.v, fields: d.fields, note: t.note, out: true, why: t.why))
        let was = try XCTUnwrap(TestLog.moment(t.at))
        XCTAssertNil(TestLog.editArgs(t, v: t.v, fields: d.fields, note: t.note, out: true, why: t.why, at: was), "the same time is no change")
        let later = try XCTUnwrap(TestLog.editArgs(t, v: t.v, fields: d.fields, note: t.note, out: true, why: t.why, at: was.addingTimeInterval(60)))
        XCTAssertEqual(JSONValue.object(later).text, #"{"at":"\#(TestLog.stamp(was.addingTimeInterval(60)))"}"#)
        var v = t.v
        v["volt"] = nil; v["lifted"] = .text("One")
        let edit = try XCTUnwrap(TestLog.editArgs(t, v: v, fields: d.fields, note: "", dropped: t.photos, out: false, why: t.why))
        XCTAssertEqual(JSONValue.object(edit).text, #"{"v":{"volt":null,"lifted":"One"},"note":"","dropPhotos":["projects/leaf-picker/test-log/lift-one-leaf/x.jpg"],"out":false}"#)
    }

    func testForm() throws {
        var set = TestLog.FieldDraft(isResult: false, name: "Pad", options: [.init("Foam"), .init(" ")])
        let shape = TestLog.Shape.worked.field
        XCTAssertEqual(TestLog.missing(title: " ", fields: [shape]), "Give the test a name first")
        XCTAssertEqual(TestLog.missing(title: "Lift", fields: [shape, set]), "Pad needs at least two choices")
        set.options.append(.init("Rubber"))
        XCTAssertNil(TestLog.missing(title: "Lift", fields: [shape, set]))
        XCTAssertEqual(JSONValue.object(TestLog.startArgs(project: "leaf-picker", title: "Lift ", ask: "", fields: [shape, set])).text,
                       #"{"id":"leaf-picker","title":"Lift","fields":[{"role":"set","name":"Pad","kind":"choice","options":["Foam","Rubber"]},{"role":"result","name":"Result","kind":"choice","options":["Worked","Didn’t"],"good":["Worked"]}]}"#)
    }

    func testChangingATest() throws {
        let d = try detail(worked)
        var f = (d.settings + d.results).map { TestLog.FieldDraft($0) }
        XCTAssertEqual(TestLog.setCalls(d, title: d.title, ask: d.ask, fields: f).count, 0, "nothing changed, nothing sent")
        f[0].options[0].name = "Soft foam"
        f[0].options.append(.init("Cork"))
        f[2].options[1].good = true
        f.remove(at: 1)
        f.append(.init(isResult: true, name: "Grip", isNumber: true, unit: "N"))
        let calls = TestLog.setCalls(d, title: "Lift a leaf", ask: d.ask, fields: f).map { JSONValue.object($0).text }
        XCTAssertEqual(calls, [
            #"{"title":"Lift a leaf","ask":"Which pad lifts one?"}"#,
            #"{"rename":{"field":"pad","from":"Foam","to":"Soft foam"}}"#,
            #"{"field":{"id":"pad","name":"Pad","kind":"choice","options":["Soft foam","Rubber","Cork"]}}"#,
            #"{"field":{"id":"lifted","name":"Lifted","kind":"choice","options":["One","Two"],"good":["One","Two"]}}"#,
            #"{"field":{"role":"result","name":"Grip","kind":"number","unit":"N"}}"#,
            #"{"removeField":"volt"}"#,
        ])
    }
}
