import XCTest
@testable import NexusCore

/// Study walk (StudyWalk, StudyWalkWords, StudyWalkRecord): whole walks played through with a made-up clock, voice and microphone.
@MainActor
final class StudyWalkTests: XCTestCase {
    final class App: StudyWalkHands {
        var log: [String] = []
        var lines: [String] = []
        var saying: Int?
        var checks: [(key: String, said: String, id: Int)] = []
        var kept: [StudyWalkRecord] = []
        var text = ""
        var moreKeys: [String]?
        func say(_ l: [String], id: Int) { lines = l; saying = id; log.append("say " + l.joined(separator: " | ")) }
        func hush() { saying = nil; log.append("hush") }
        func fresh() { text = "" }
        func check(_ item: StudyWalk.Item, said: String, id: Int) { checks.append((item.key, said, id)); log.append("check " + said) }
        func forget(_ id: Int) { log.append("forget") }
        func keep(_ r: StudyWalkRecord) { kept.append(r) }
        func more(than keys: [String]) { moreKeys = keys }
        func stopped() { log.append("stopped") }
    }

    let app = App()
    lazy var walk = StudyWalk(hands: app)
    var now = 1000.0

    static func item(_ n: Int, ws: String = "chemistry-hl", name: String = "Chemistry HL", marks: Int = 2) -> StudyWalk.Item {
        StudyWalk.Item(.object([
            ("key", .string("\(ws)|l\(n)|c\(n)")), ("ws", .string(ws)), ("name", .string(name)), ("kind", .string("check")),
            ("lesson", .object([("id", .string("l\(n)")), ("title", .string("Lesson \(n)"))])), ("check", .string("c\(n)")),
            ("unit", .object([("code", .string("R2.3")), ("title", .string("How far?"))])), ("topic", .string("Equilibrium \(n)")),
            ("q", .string("What is a dynamic equilibrium, case \(n)?")), ("say", .string("What is a dynamic equilibrium, case \(n)?")), ("marks", .number(Double(marks))),
            ("points", .array([.object([("text", .string("Rates are equal"))]), .object([("text", .string("Concentrations stay constant"))])])), ("exact", .bool(true)),
            ("model", .string("Both rates are equal.")), ("modelSay", .string("Both reactions run at equal rates, so concentrations stay constant.")),
            ("why", .string("")), ("whySay", .string("It is a closed system.")), ("seconds", .number(45)), ("reason", .string("Weak")), ("due", .bool(false)),
        ]))!
    }

    func result(_ a: Bool, _ b: Bool, rough: Bool = false) -> StudyWalk.Result {
        StudyWalk.Result(.object([("points", .array([.object([("text", .string("Rates are equal")), ("got", .bool(a))]),
                                                     .object([("text", .string("Concentrations stay constant")), ("got", .bool(b))])])),
                                  ("say", .string("You had the rates.")), ("add", .string("The concentrations stay constant too.")), ("rough", .bool(rough))]))!
    }

    func pass(_ seconds: Double) {
        let end = now + seconds
        while now < end - 0.001 { now += 0.25; walk.tick(now: now) }
    }
    /// Nexus says everything it has begun to say
    func spoken() { now += 1; if let id = app.saying { app.saying = nil; walk.spoke(id, now: now) } }
    /// he speaks, a word at a time as the recogniser hands it over
    func speak(_ words: String) {
        for w in words.split(separator: " ") { now += 0.2; app.text += (app.text.isEmpty ? "" : " ") + w; walk.heard(app.text, now: now) }
    }
    func begin(_ n: Int = 12) { walk.begin((1...n).map { Self.item($0) }, now: now) }
    func reply(_ r: StudyWalk.Result?, quick: StudyWalk.Quick? = nil) { walk.checked(app.checks.last!.id, r, quick: quick, now: now) }

    // MARK: whole walks

    func testRightThenPartlyRight() async {
        begin()
        XCTAssertEqual(walk.phase, .asking)
        XCTAssertEqual(app.lines, ["Here we go. Chemistry.", "What is a dynamic equilibrium, case 1?", "For 2 marks."])
        spoken()
        XCTAssertEqual(walk.phase, .listening)
        speak("the rates are equal")
        pass(2)
        speak("and concentrations stay constant") // (he only stopped to think)
        XCTAssertEqual(walk.phase, .listening)
        pass(2.5)
        XCTAssertEqual(walk.phase, .checking)
        XCTAssertEqual(app.checks.last?.said, "the rates are equal and concentrations stay constant")
        reply(result(true, true))
        XCTAssertEqual(walk.phase, .telling)
        XCTAssertEqual(app.lines.count, 1)
        XCTAssertLessThanOrEqual(app.lines[0].split(separator: " ").count, 4)
        spoken(); pass(1)
        XCTAssertEqual(app.lines, ["What is a dynamic equilibrium, case 2?", "For 2 marks."])
        spoken()
        speak("the rates are equal that's it")
        pass(0.75) // no long pause after "that's it"
        XCTAssertEqual(app.checks.last?.said, "the rates are equal")
        reply(result(true, false))
        XCTAssertEqual(app.lines, ["You had the rates.", "The concentrations stay constant too."])
        XCTAssertEqual([walk.asked, walk.right], [2, 1])
        XCTAssertEqual(walk.summary.again.first?.missing, ["Concentrations stay constant"])
        XCTAssertEqual(walk.summary.again.first?.lessonID, "l2")
        XCTAssertEqual(app.kept.map(\.by), ["claude", "claude"])
    }

    func testDontKnowAsksNobody() async {
        begin(); spoken()
        speak("um I don't know"); pass(1.5)
        XCTAssertTrue(app.checks.isEmpty)
        XCTAssertEqual(walk.phase, .telling)
        XCTAssertTrue(walk.gaveUp)
        XCTAssertEqual(app.lines, ["That's fine, here it is.", "Both reactions run at equal rates, so concentrations stay constant.", "It is a closed system."])
        XCTAssertEqual([walk.asked, walk.right], [1, 0])
        XCTAssertEqual(app.kept.last?.by, "me")
        XCTAssertEqual(app.kept.last?.points.map(\.got), [false, false])
    }

    func testAnAnswerThatHoldsACommandsWord() async {
        begin(); spoken()
        speak("the next step is that the rates are equal"); pass(2.5)
        XCTAssertEqual(walk.phase, .checking)
        XCTAssertEqual(app.checks.last?.said, "the next step is that the rates are equal")
    }

    func testSkip() async {
        begin(); spoken()
        speak("okay, next one please"); pass(1)
        XCTAssertEqual(walk.item?.key, "chemistry-hl|l2|c2")
        XCTAssertEqual(walk.asked, 0)
        XCTAssertTrue(app.kept.isEmpty)
        // pressed while an answer is being checked: that one still counts, and isn't told
        spoken(); speak("rates are equal"); pass(2.5)
        walk.skip(now: now)
        XCTAssertEqual(walk.item?.key, "chemistry-hl|l3|c3")
        reply(result(true, true))
        XCTAssertEqual(walk.phase, .asking)
        XCTAssertEqual([walk.asked, walk.right, app.kept.count], [1, 1, 1])
    }

    func testRepeatKeepsWhatHeSaid() async {
        begin(); spoken()
        speak("the rates are equal")
        walk.again(now: now)
        XCTAssertEqual(app.lines, ["What is a dynamic equilibrium, case 1?"])
        spoken()
        XCTAssertEqual(walk.said, "the rates are equal")
        speak("and constant"); pass(2.5)
        XCTAssertEqual(app.checks.last?.said, "the rates are equal and constant")
    }

    func testTalkingOverTheQuestion() async {
        begin()
        speak("it is when both rates are equal")
        XCTAssertTrue(app.log.contains("hush"))
        XCTAssertEqual(walk.phase, .listening)
        pass(2.5)
        XCTAssertTrue(app.checks.last?.said.hasSuffix("when both rates are equal") == true)
    }

    func testTalkingOverTheExplanation() async {
        begin(); spoken(); speak("the rates are equal"); pass(2.5)
        reply(result(true, false))
        speak("yeah okay"); pass(1) // only nodding along
        XCTAssertFalse(app.log.contains("hush"))
        app.text = ""; walk.heard("", now: now)
        speak("wait why is that"); pass(2)
        XCTAssertTrue(app.log.contains("hush"))
        XCTAssertEqual(app.lines.first, "Here's the whole answer.")
        speak("next"); pass(0.75)
        XCTAssertEqual(walk.item?.key, "chemistry-hl|l2|c2")
        // another remark goes on to the next question
        spoken(); speak("the rates are equal"); pass(2.5)
        reply(result(true, false))
        speak("ah right I forgot those"); pass(2)
        XCTAssertEqual(walk.item?.key, "chemistry-hl|l3|c3")
    }

    func testItsOwnVoiceIsNotHis() async {
        begin(); spoken(); speak("the rates are equal"); pass(2.5)
        reply(result(true, false))
        speak("you had the rates the concentrations stay constant too"); pass(1)
        XCTAssertFalse(app.log.contains("hush"))
        XCTAssertEqual(walk.phase, .telling)
        spoken()
        XCTAssertEqual(app.text, "")
        pass(2.25)
        XCTAssertEqual(walk.item?.key, "chemistry-hl|l2|c2")
    }

    func testEchoWords() async {
        func his(_ heard: String, _ said: String) -> String {
            let w = heard.split(separator: " ").map(String.init)
            return w.dropFirst(StudyWalkWords.own(w, saying: said)).joined(separator: " ")
        }
        let said = "You had the rates. The concentrations stay constant at equilibrium too."
        XCTAssertEqual(his("you had the rates the", said), "")
        XCTAssertEqual(his("had the rate the concentration stay", said), "")
        XCTAssertEqual(his("you had the rates hold on", said), "hold on")
        XCTAssertEqual(his("the concentrations stay constant at equal librium", said), "")
        XCTAssertEqual(his("skip", said), "skip")
        XCTAssertEqual(his("say that again", said), "say that again")
        XCTAssertEqual(his("anything at all", ""), "anything at all")
    }

    func testHeGoesOnWhileItChecks() async {
        begin(); spoken(); speak("the rates are equal"); pass(2.5)
        XCTAssertEqual(walk.phase, .checking)
        let first = app.checks.last!.id
        speak("and also constant concentrations")
        XCTAssertEqual(walk.phase, .listening)
        walk.checked(first, result(true, false), now: now)
        XCTAssertEqual(walk.asked, 0)
        pass(2.5)
        XCTAssertEqual(app.checks.last?.said, "the rates are equal and also constant concentrations")
    }

    func testOfflineSaysSoOnce() async {
        begin()
        for n in 0..<2 {
            spoken(); speak("the rates are equal"); pass(2.5)
            reply(result(true, false, rough: true), quick: .offline)
            XCTAssertEqual(app.lines.contains("Offline, so that was a quick check."), n == 0)
            spoken(); pass(2.25)
        }
        XCTAssertEqual(app.kept.map(\.by), ["rough", "rough"])
        XCTAssertEqual(walk.summary.asked, 2)
    }

    func testNoCheckAtAll() async {
        begin(); spoken(); speak("the rates are equal"); pass(2.5)
        pass(5)
        XCTAssertEqual(app.lines, ["One moment."])
        spoken()
        reply(nil)
        XCTAssertEqual(app.lines.first, "I couldn't check that one. Here's the answer.")
        XCTAssertEqual(walk.asked, 0)
        XCTAssertTrue(app.kept.isEmpty)
        // and a check that never answers doesn't hold the walk
        spoken(); pass(2.25); spoken(); speak("the rates are equal"); pass(2.5)
        pass(41)
        XCTAssertEqual(walk.phase, .telling)
    }

    func testAMissedQuestionComesBackOnce() async {
        begin(30); spoken()
        speak("no idea"); pass(1.5)
        XCTAssertEqual(walk.asked, 1)
        spoken(); pass(2.25)
        var keys: [String] = []
        for _ in 0..<22 {
            keys.append(walk.item!.key)
            spoken(); pass(40)
            if let id = app.saying { app.saying = nil; walk.spoke(id, now: now) } // (the nudge)
            speak("the rates are equal now"); pass(2.5)
            // the one that came back is missed again: it doesn't come a third time
            reply(walk.isComeback ? result(false, true) : result(true, true))
            spoken(); pass(2.25)
        }
        let at = keys.indices.filter { keys[$0] == "chemistry-hl|l1|c1" }
        XCTAssertEqual(at.count, 1)
        XCTAssertGreaterThanOrEqual(at.first ?? 0, StudyWalk.comebackTurns)
        XCTAssertGreaterThanOrEqual(Double(at.first ?? 0) * 46, StudyWalk.comebackSeconds - 60)
        XCTAssertEqual(walk.summary.again.map(\.key), ["chemistry-hl|l1|c1"])
        XCTAssertTrue(app.log.contains { $0.contains("Here's one you missed earlier.") })
    }

    func testSilence() async {
        begin(); spoken()
        pass(19.5); XCTAssertNotEqual(app.lines, ["Take your time, or say skip."])
        pass(1); XCTAssertEqual(app.lines, ["Take your time, or say skip."])
        XCTAssertEqual(walk.phase, .listening)
        spoken(); pass(60)
        XCTAssertEqual(app.log.filter { $0.contains("Take your time") }.count, 1)
        pass(45)
        XCTAssertEqual(walk.phase, .paused)
        XCTAssertEqual(app.lines, ["I'll pause here. Say carry on when you're ready."])
        spoken()
        let walked = walk.walked
        speak("did you see the match stop it"); pass(3) // talk with a friend
        XCTAssertEqual(walk.phase, .paused)
        XCTAssertEqual(app.text, "")
        XCTAssertEqual(walk.walked, walked)
        speak("carry on"); pass(0.75)
        XCTAssertEqual(walk.phase, .asking)
        XCTAssertEqual(app.lines, ["What is a dynamic equilibrium, case 1?"])
    }

    func testLeftRunning() async {
        begin(); spoken()
        pass(130); spoken(); pass(601)
        XCTAssertEqual(walk.phase, .done)
        XCTAssertEqual(app.log.last, "stopped")
        XCTAssertLessThan(walk.walked, 135)
    }

    func testSomebodyElsesTalkPausesIt() async {
        begin()
        for _ in 0..<5 { spoken(); speak("so then we went to the shop"); pass(2.5); reply(result(false, false)); spoken(); pass(2.25) }
        XCTAssertEqual(walk.phase, .paused)
        XCTAssertEqual(walk.pausedWhy, .lost)
        walk.carryOn(now: now)
        XCTAssertEqual(walk.item?.key, "chemistry-hl|l6|c6")
    }

    func testPauseHalfWay() async {
        begin(); spoken()
        speak("the rates are equal")
        walk.pause(.call, now: now)
        XCTAssertEqual(walk.said, "the rates are equal")
        walk.carryOn(now: now); spoken()
        speak("and constant that's all"); pass(0.75)
        XCTAssertEqual(app.checks.last?.said, "the rates are equal and constant")
        // paused while it checks: told once he is back
        walk.pause(.earphones, now: now)
        app.lines = []
        reply(result(true, true))
        XCTAssertEqual(app.lines, [])
        XCTAssertEqual(walk.phase, .paused)
        walk.carryOn(now: now)
        XCTAssertEqual(walk.phase, .telling)
        XCTAssertEqual(app.lines.count, 1)
    }

    func testTheRecogniserStartsOverHalfWay() async {
        begin(); spoken()
        speak("the rates are")
        walk.restarting()
        XCTAssertEqual(app.text, "")
        speak("equal"); pass(2.5)
        XCTAssertEqual(app.checks.last?.said, "the rates are equal")
    }

    func testEnding() async {
        begin(); spoken(); speak("no idea"); pass(1.5); spoken(); pass(2.25); spoken()
        speak("end the walk"); pass(1)
        XCTAssertEqual(walk.phase, .done)
        XCTAssertEqual(app.lines, ["That's the walk.", "1 asked, 0 right.", "Worth another look: Equilibrium 1."])
        XCTAssertNotEqual(app.log.last, "stopped")
        spoken()
        XCTAssertEqual(app.log.last, "stopped")
    }

    func testRunsOutAndAsksForMore() async {
        begin(4)
        XCTAssertEqual(app.moreKeys?.count, 4)
        walk.add([Self.item(4), Self.item(5)])
        for _ in 0..<4 { walk.skip(now: now) }
        XCTAssertEqual(walk.item?.key, "chemistry-hl|l5|c5")
        walk.skip(now: now)
        XCTAssertEqual(walk.phase, .done)
        XCTAssertEqual(app.lines, ["That's every question I have for now."])
    }

    func testTimeOnEachClass() async {
        walk.begin([Self.item(1), Self.item(2, ws: "economics-hl", name: "Economics HL"), Self.item(3)], now: now)
        pass(70)
        walk.skip(now: now)
        XCTAssertEqual(app.lines.first, "Economics.")
        pass(20)
        XCTAssertEqual(walk.takeTime().map(\.ws), ["chemistry-hl"])
        XCTAssertEqual(walk.takeTime(atLeast: 10).map(\.ws), ["economics-hl"])
        XCTAssertTrue(walk.takeTime(atLeast: 0).isEmpty)
    }

    // MARK: the words and the record

    func testCommands() async {
        let all: [(String, StudyWalkWords.Command?)] = [("Skip.", .next), ("Okay, say that again please", .again), ("I don’t know.", .dontKnow), ("Pause", .pause), ("carry on", .carryOn),
                                                        ("Stop the walk", .end), ("explain again", .explain), ("skip the first step", nil), ("", nil), ("um", nil)]
        for (said, want) in all { XCTAssertEqual(StudyWalkWords.command(said), want, said) }
        XCTAssertEqual(StudyWalkWords.ending("Rates are equal. That's it.")?.answer, "Rates are equal")
        XCTAssertEqual(StudyWalkWords.ending("Rates are equal, done")?.answer, "Rates are equal")
        XCTAssertNil(StudyWalkWords.ending("it equals the work done"))
    }

    func testPieces() async {
        let said = "well the forward and reverse rates are equal I think"
        let p = StudyWalkWords.pieces(said, got: ["The rate of both reactions is equal"])
        XCTAssertEqual(p.map(\.text).joined(), said)
        XCTAssertEqual(p.filter(\.hit).map(\.text), [" rates are equal"])
        XCTAssertEqual(StudyWalkWords.pieces(said, got: []).count, 1)
        XCTAssertTrue(StudyWalkWords.pieces("", got: ["x"]).isEmpty)
    }

    func testTheRecord() async {
        let r = StudyWalkRecord(item: Self.item(1), result: result(true, false, rough: true), said: "rates are equal", secs: 12.4, by: "rough")
        let v = JSONValue.object(r.args(at: "2027-01-02T09:14"))
        XCTAssertEqual(v.text, #"{"id":"chemistry-hl","at":"2027-01-02T09:14","via":"voice","by":"rough","question":{"lesson":"l1","item":"c1"},"title":"Equilibrium 1","units":["R2.3"],"got":1,"of":2,"points":[{"need":"Rates are equal","of":1,"got":1},{"need":"Concentrations stay constant","of":1,"got":0}],"answer":"rates are equal","scheme":"lesson","secs":12}"#)
        XCTAssertEqual(StudyWalkRecord.question("test", "4"), "test-4")
        XCTAssertEqual(StudyWalkRecord.question("chain", "Tariffs"), "Tariffs")

        let kept = JSONValue.object([("ws", .string("chemistry-hl")), ("key", .string("2027-01-02-ab"))] + r.args(at: "2027-01-02T09:14").filter { $0.0 != "id" })
        // (the list leaves his words out: markedGet has them)
        let row = JSONValue.object((kept.object ?? []).filter { $0.0 != "answer" })
        let list = StudyWalkRecord.Rough.list(.object([("items", .array([row, .object([("by", .string("claude"))])]))]))
        XCTAssertEqual(list.count, 1)
        XCTAssertEqual(JSONValue.object(list[0].get).text, #"{"id":"chemistry-hl","key":"2027-01-02-ab"}"#)
        XCTAssertNil(list[0].whole(row))
        guard let whole = list[0].whole(kept) else { return XCTFail("the whole record has no words") }
        XCTAssertEqual(JSONValue.object(whole.check).text, #"{"ws":"chemistry-hl","lesson":"l1","item":"c1","said":"rates are equal"}"#)
        let again = JSONValue.object(whole.save(result(true, true)))
        XCTAssertEqual(again["key"]?.string, "2027-01-02-ab")
        XCTAssertEqual(again["by"]?.string, "claude")
        XCTAssertEqual(again["got"]?.number, 2)
        XCTAssertEqual(again["at"]?.string, "2027-01-02T09:14")
        XCTAssertEqual(again.object?.filter { $0.0 == "points" }.count, 1)
    }

    func testThePick() async {
        let p = StudyWalk.Pick(.object([("items", .array([.object([("key", .string("k"))])])), ("total", .number(7)), ("minutes", .number(9)),
                                        ("subjects", .array([.object([("id", .string("a")), ("name", .string("A")), ("count", .number(7)), ("minutes", .number(9))])]))]))
        XCTAssertTrue(p.items.isEmpty)
        XCTAssertEqual(p.subjects, [StudyWalk.Subject(id: "a", name: "A", count: 7, minutes: 9)])
        XCTAssertNil(StudyWalk.Result(.null))
        XCTAssertTrue(result(true, true).right)
    }

    func testAmount() {
        XCTAssertEqual(StudyWalkWords.amount(342, minutes: 361), "342 questions, about 6 hours")
        XCTAssertEqual(StudyWalkWords.amount(54, minutes: 61), "54 questions, about an hour")
        XCTAssertEqual(StudyWalkWords.amount(12, minutes: 14), "12 questions, about 14 minutes")
        XCTAssertEqual(StudyWalkWords.amount(1, minutes: 1), "1 question, about 1 minute")
        XCTAssertEqual(StudyWalkWords.amount(1, minutes: 0), "1 question")
    }
}
