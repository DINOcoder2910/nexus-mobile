import XCTest
@testable import NexusCore

/// Smart home through the G14 (SmartHome.swift): the hub's GET /v1/home answer read, Undo's body from `was`, the words.
final class SmartHomeTests: XCTestCase {
    let answer = """
    {"alexa":{"signedIn":false,"page":null,"problem":null},"local":{"lights":2,"found":1,"since":"2026-12-10","finding":false,"problem":"Not found on the network: Desk lamp."},
     "lights":[{"id":"tuya:bfaa","name":"Bedroom light","via":"local","on":true,"brightness":40,"reachable":true},{"id":"tuya:bfbb","name":"Desk lamp","via":"local","notFound":true},{"id":"L3","name":"Hall light","via":"alexa","on":false}],
     "echos":[{"serial":"E1","name":"Echo Dot"}],"routines":[{"id":"R1","name":"Good morning"}],
     "config":{"wake":{"on":true,"lights":["tuya:bfaa"],"minutes":20,"days":["mon","tue","wed","thu","fri","sat","sun"]},
       "schedules":[{"id":"ab12cd","at":"22:30","days":["mon","tue","wed","thu","fri","sat","sun"],"on":true,"lights":["tuya:bfbb"],"do":{"off":true}},{"id":"ef34gh","at":"07:00","days":["sat","sun"],"on":true,"echo":"E1","do":{"announce":"Up!"}}]},
     "wake":{"day":"2026-12-11","wake":"06:30","why":"your usual time"}}
    """

    func testTheHubsAnswer() throws {
        let s = try XCTUnwrap(SmartHome.status(answer))
        XCTAssertEqual(s.lights.map(\.name), ["Bedroom light", "Desk lamp", "Hall light"])
        XCTAssertEqual(s.lights[0].brightness, 40)
        XCTAssertTrue(s.lights[1].notFound)
        XCTAssertTrue(s.lights[2].viaAlexa)
        XCTAssertEqual(s.echos.first?.name, "Echo Dot")
        XCTAssertEqual(s.routines, ["Good morning"])
        XCTAssertTrue(s.wakeOn)
        XCTAssertEqual(s.wakeLights, ["tuya:bfaa"])
        XCTAssertEqual(s.wakeTime, "06:30")
        XCTAssertEqual(s.schedules.map(\.at), ["07:00", "22:30"], "soonest first")
        XCTAssertEqual(s.localLights, 2)
        XCTAssertEqual(s.localFound, 1)
        XCTAssertEqual(s.problems, ["Not found on the network: Desk lamp."])
        XCTAssertFalse(s.empty)
        XCTAssertNil(SmartHome.status("{\"error\":\"x\"}"), "an error isn't a status")
    }

    func testWords() throws {
        let s = try XCTUnwrap(SmartHome.status(answer))
        XCTAssertEqual(SmartHome.minus("00:10", 20), "23:50")
        XCTAssertEqual(SmartHome.daysWords(SmartHome.days), "every day")
        XCTAssertEqual(SmartHome.daysWords(["sat", "sun"]), "weekends")
        XCTAssertEqual(SmartHome.daysWords(["wed", "mon"]), "Mon, Wed")
        XCTAssertEqual(SmartHome.doWords(s.schedules[1], s), "Desk lamp off")
        XCTAssertEqual(SmartHome.doWords(s.schedules[0], s), "Echo Dot: announce “Up!”")
        XCTAssertEqual(SmartHome.lightWords(s.lights[0]), "40%", "a hub that doesn't say the shade: left out")
        XCTAssertEqual(SmartHome.lightWords(s.lights[1]), "not found on the network yet")
        XCTAssertEqual(SmartHome.lightWords(s.lights[2]), "off, via Alexa")
    }

    func testBodies() {
        XCTAssertEqual(SmartHome.doBody(light: "all", "off").text, #"{"light":"all","do":{"off":true}}"#)
        XCTAssertEqual(SmartHome.wakeBody(on: true).text, #"{"wake":{"on":true}}"#)
        XCTAssertEqual(SmartHome.keysBody(id: " cid ", secret: "s", center: "in").text, #"{"call":"keys","id":"cid","secret":"s","region":"in"}"#)
        XCTAssertEqual(SmartHome.wakeBody(days: ["mon"]).text, #"{"wake":{"days":["mon"]}}"#)
        XCTAssertEqual(SmartHome.addBody(at: "22:30", lights: ["a", "b"], kind: "off", days: ["mon"]).text, #"{"add":{"at":"22:30","days":["mon"],"lights":["a","b"],"do":{"off":true}}}"#)
        XCTAssertEqual(SmartHome.handBody(name: "Lamp", id: " x ", key: "k", ip: "").text, #"{"call":"add","name":"Lamp","id":"x","key":"k","ip":""}"#)
        let undo = SmartHome.undoBody(#"{"config":{},"was":{"wake":{"on":false},"schedules":[]}}"#)
        XCTAssertEqual(undo?.text, #"{"wake":{"on":false},"schedules":[]}"#)
    }

    // ---- the room and what happens by itself (the laptop's Room.tsx and SmartHome.tsx)

    private func light(_ name: String = "Lamp", on: Bool = true, _ b: Int? = 80, shade: String? = nil) -> SmartHome.Light {
        var l = SmartHome.Light(id: name, name: name)
        l.on = on
        l.brightness = b
        l.shade = shade
        return l
    }

    func testALightsColourIsRead() throws {
        let s = try XCTUnwrap(SmartHome.status(##"{"lights":[{"id":"a","name":"Strip","on":true,"tint":"#aa00ff","shade":"purple","hues":true},{"id":"b","name":"Old"}]}"##))
        XCTAssertEqual(s.lights[0].tint, "#aa00ff")
        XCTAssertEqual(s.lights[0].shade, "purple")
        XCTAssertTrue(s.lights[0].hues)
        XCTAssertNil(s.lights[1].tint)
        XCTAssertNil(s.lights[1].shade)
        XCTAssertFalse(s.lights[1].hues)
    }

    func testTheLampFromTheName() {
        for n in ["Bed strip", "LED behind the TV", "Light tape"] { XCTAssertEqual(SmartHome.lampKind(n), .strip, n) }
        for n in ["Desk lamp", "Bedside", "READING light", "Table", "Lamp 2"] { XCTAssertEqual(SmartHome.lampKind(n), .desk, n) }
        for n in ["Ceiling", "Hall", "Coupled light", "Lampshade"] { XCTAssertEqual(SmartHome.lampKind(n), .ceiling, n) }
    }

    func testTheRoomsWords() {
        XCTAssertEqual(SmartHome.said(nil), "Asking the lights…")
        XCTAssertEqual(SmartHome.said(nil, failed: true), "The lights can’t be reached")
        var s = SmartHome.Status()
        XCTAssertEqual(SmartHome.said(s), "No lights yet")
        s.lights = [light("a", on: false), light("b", on: false)]
        XCTAssertEqual(SmartHome.said(s), "All lights off")
        s.lights[0].on = true
        XCTAssertEqual(SmartHome.said(s), "1 of 2 lights on")
        s.lights[1].on = true
        XCTAssertEqual(SmartHome.said(s), "All 2 lights on")
        s.lights[1].reachable = false
        XCTAssertEqual(SmartHome.said(s), "1 of 2 lights on", "one that can't be reached isn't counted on")
        s.lights = [light("a")]
        XCTAssertEqual(SmartHome.said(s), "1 of 1 lights on")

        XCTAssertEqual(SmartHome.lightWords(light(shade: "warm white")), "80%, warm white")
        XCTAssertEqual(SmartHome.lightWords(light(shade: "warm white"), level: 35), "35%, warm white", "while its slider is dragged")
        XCTAssertEqual(SmartHome.lightWords(light("x", nil)), "100%")
        XCTAssertEqual(SmartHome.lightWords(light(on: false, shade: "white")), "off")
        XCTAssertEqual(SmartHome.lightWords(s.lights[0]), "80%")
    }

    func testTheRoomAnswersAtOnce() {
        let off = light(on: false, 40)
        XCTAssertTrue(SmartHome.lit(off, .object([("on", .bool(true))])).on)
        XCTAssertFalse(SmartHome.lit(light(), .object([("off", .bool(true))])).on)
        XCTAssertEqual(SmartHome.lit(light(), .object([("brightness", .number(12))])).brightness, 12)
        XCTAssertEqual(SmartHome.lit(light(), .object([("color", .string("red"))])), light(), "a colour waits for the hub")
        var away = off
        away.reachable = false
        XCTAssertEqual(SmartHome.lit(away, .object([("on", .bool(true))])), away)
    }

    func testTheCurrentShade() {
        XCTAssertTrue(SmartHome.isShade("warm_white", of: light(shade: "warm white")))
        XCTAssertTrue(SmartHome.isShade("daylight_white", of: light(shade: "daylight")))
        XCTAssertTrue(SmartHome.isShade("purple", of: light(shade: "purple")))
        XCTAssertFalse(SmartHome.isShade("white", of: light(shade: "warm white")))
        XCTAssertFalse(SmartHome.isShade("purple", of: light(on: false, shade: "purple")), "none while it is off")
        XCTAssertFalse(SmartHome.isShade("white", of: light()))
        XCTAssertEqual(SmartHome.hues.map(\.id), ["red", "orange", "yellow", "green", "blue", "purple", "pink"])
    }

    func testColumns() {
        XCTAssertEqual([1200, 960, 959, 640, 639, 0].map { SmartHome.homeColumns($0) }, [3, 3, 2, 2, 1, 1])
    }

    func testARowsWords() throws {
        var s = try XCTUnwrap(SmartHome.status(answer))
        XCTAssertEqual(SmartHome.wakeWords(s), "from 6:10am, full at 6:30am")
        XCTAssertEqual(SmartHome.scheduleName(s.schedules[1], s), "Desk lamp off")
        XCTAssertEqual(SmartHome.scheduleWhen(s.schedules[1]), "every day at 10:30pm")
        s.schedules[1].lights = s.lights.map(\.id)
        XCTAssertEqual(SmartHome.scheduleName(s.schedules[1], s), "All lights off")
        s.wakeTime = nil
        XCTAssertEqual(SmartHome.wakeWords(s), "on")
        s.wakeOn = false
        XCTAssertEqual(SmartHome.wakeWords(s), "comes up slowly before you wake")
        s.wakeProblem = "No bed alarm"
        XCTAssertEqual(SmartHome.wakeWords(s), "No bed alarm")
    }

    /// a schedule goes back whole: the fields this app doesn't know stay, and only what he changed is different
    func testAScheduleChangedInPlace() throws {
        let s = try XCTUnwrap(SmartHome.status(#"{"lights":[],"config":{"schedules":[{"id":"q","name":"Bed time","at":"22:30","days":["mon"],"on":true,"lights":["a"],"do":{"brightness":30},"fade":5}]}}"#))
        let q = try XCTUnwrap(s.schedules.first)
        XCTAssertEqual(SmartHome.scheduleName(q, s), "Bed time")
        XCTAssertEqual(SmartHome.changeBody(q, on: false).text, #"{"add":{"id":"q","name":"Bed time","at":"22:30","days":["mon"],"on":false,"lights":["a"],"do":{"brightness":30},"fade":5}}"#)
        XCTAssertEqual(SmartHome.changeBody(q, at: "23:00", days: ["tue"], lights: ["a", "b"], kind: "off").text,
                       #"{"add":{"id":"q","name":"Bed time","at":"23:00","days":["tue"],"on":true,"lights":["a","b"],"do":{"off":true},"fade":5}}"#)
    }
}
