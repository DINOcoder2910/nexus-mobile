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
        XCTAssertEqual(SmartHome.lede(s), "1 of 3 lights on · Echo Dot · wake-up light from 06:10")
        XCTAssertEqual(SmartHome.minus("00:10", 20), "23:50")
        XCTAssertEqual(SmartHome.daysWords(SmartHome.days), "every day")
        XCTAssertEqual(SmartHome.daysWords(["sat", "sun"]), "weekends")
        XCTAssertEqual(SmartHome.daysWords(["wed", "mon"]), "Mon, Wed")
        XCTAssertEqual(SmartHome.doWords(s.schedules[1], s), "Desk lamp off")
        XCTAssertEqual(SmartHome.doWords(s.schedules[0], s), "Echo Dot: announce “Up!”")
        XCTAssertEqual(SmartHome.lightWords(s.lights[0]), "on · 40%")
        XCTAssertEqual(SmartHome.lightWords(s.lights[1]), "not found on the network yet")
        XCTAssertEqual(SmartHome.lightWords(s.lights[2]), "off · via Alexa")
    }

    func testBodies() {
        XCTAssertEqual(SmartHome.doBody(light: "all", "off").text, #"{"light":"all","do":{"off":true}}"#)
        XCTAssertEqual(SmartHome.wakeBody(on: true).text, #"{"wake":{"on":true}}"#)
        XCTAssertEqual(SmartHome.keysBody(id: " cid ", secret: "s", center: "in").text, #"{"call":"keys","id":"cid","secret":"s","region":"in"}"#)
        let undo = SmartHome.undoBody(#"{"config":{},"was":{"wake":{"on":false},"schedules":[]}}"#)
        XCTAssertEqual(undo?.text, #"{"wake":{"on":false},"schedules":[]}"#)
    }
}
