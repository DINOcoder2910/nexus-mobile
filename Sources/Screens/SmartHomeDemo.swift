import SwiftUI
import NexusCore

/// The hub's Smart home as the UI tests see it. -NexusTestSmartHome: no lights until the Access Secret "test-secret", then two;
/// -NexusTestSmartHomeFull: four lights from the start, the wake-up light on, three schedules, one of them off. In both
/// the wake time 06:30 from the bed alarm; schedules kept here, with `was` for Undo.
@MainActor
final class SmartHomeDemo {
    static let shared = SmartHomeDemo()

    struct Bulb {
        var id: String
        var name: String
        var on: Bool
        var brightness: Int
        var shade = "warm white"
        var hues = false
        var tint: String {
            switch shade {
            case "warm white": return "#ffb46b"
            case "white": return "#ffe4ce"
            case "daylight": return "#dfe8ff"
            default: return SmartHome.hues.first { $0.id == shade }?.hex ?? SmartHome.warmTint
            }
        }
    }
    var bulbs: [Bulb] = []
    var wakeOn = false
    var wakeLights: [String] = []
    var wakeMinutes = 20
    var wakeDays = SmartHome.days
    var schedules: [JSONValue] = []

    private init() {
        guard SmartHomeView.full else { return }
        bulbs = [
            Bulb(id: "tuya:ceiling", name: "Ceiling", on: true, brightness: 80),
            Bulb(id: "tuya:desk", name: "Desk lamp", on: true, brightness: 60, shade: "white"),
            Bulb(id: "tuya:strip", name: "Bed strip", on: true, brightness: 45, shade: "purple", hues: true),
            Bulb(id: "tuya:hall", name: "Hall", on: false, brightness: 75),
        ]
        wakeOn = true
        wakeLights = ["tuya:ceiling"]
        schedules = [
            Self.schedule("s1", "19:00", ["tuya:desk"], "on", on: true),
            Self.schedule("s2", "22:00", ["tuya:hall"], "off", on: false),
            Self.schedule("s3", "23:30", bulbs.map(\.id), "off", on: true),
        ]
    }

    private static func schedule(_ id: String, _ at: String, _ lights: [String], _ what: String, on: Bool) -> JSONValue {
        .object([
            ("id", .string(id)), ("at", .string(at)), ("days", .array(SmartHome.days.map { .string($0) })), ("on", .bool(on)),
            ("lights", .array(lights.map { .string($0) })), ("do", .object([(what, .bool(true))])),
        ])
    }

    private func config() -> JSONValue {
        let wake: JSONValue = .object([
            ("on", .bool(wakeOn)), ("lights", .array(wakeLights.map { .string($0) })),
            ("minutes", .number(Double(wakeMinutes))), ("days", .array(wakeDays.map { .string($0) })),
        ])
        return .object([("wake", wake), ("schedules", .array(schedules))])
    }

    private func status(added: Int? = nil) -> String {
        var lights: [JSONValue] = []
        for b in bulbs {
            lights.append(.object([
                ("id", .string(b.id)), ("name", .string(b.name)), ("on", .bool(b.on)), ("brightness", .number(Double(b.brightness))),
                ("via", .string("local")), ("reachable", .bool(true)), ("tint", .string(b.tint)), ("shade", .string(b.shade)), ("hues", .bool(b.hues)),
            ]))
        }
        var o: [(String, JSONValue)] = [
            ("alexa", .object([("signedIn", .bool(false))])),
            ("local", .object([("lights", .number(Double(bulbs.count))), ("found", .number(Double(bulbs.count))), ("finding", .bool(false))])),
            ("lights", .array(lights)), ("echos", .array([])), ("routines", .array([])),
            ("config", config()),
            ("wake", .object([("day", .string("2026-12-11")), ("wake", .string("06:30")), ("why", .string("your usual time"))])),
        ]
        if let a = added { o.append(("added", .number(Double(a)))) }
        return JSONValue.object(o).text
    }

    private func error(_ words: String) -> String { JSONValue.object([("error", .string(words))]).text }

    func answer(_ route: String, _ body: JSONValue?) -> String {
        switch route {
        case "v1/home":
            return status()
        case "v1/home/local":
            if body?["call"]?.string == "add" {
                bulbs.append(Bulb(id: "tuya:" + (body?["id"]?.string ?? ""), name: body?["name"]?.string ?? "Light", on: false, brightness: 100))
                return status(added: 1)
            }
            guard body?["call"]?.string == "keys" || body?["call"]?.string == "find" else { return status() }
            if body?["call"]?.string == "find" { return status(added: 0) }
            if body?["secret"]?.string != "test-secret" { return error("Tuya refused the Access ID or Secret: copy both again from the project's Overview.") }
            bulbs = [Bulb(id: "tuya:bfaaaaaaaaaaaa", name: "Bedroom light", on: true, brightness: 40), Bulb(id: "tuya:bfbbbbbbbbbbbb", name: "Desk lamp", on: false, brightness: 100, shade: "white", hues: true)]
            return status(added: 2)
        case "v1/home/do":
            let which = body?["light"]?.string ?? ""
            let d = body?["do"]
            for i in bulbs.indices where which == "all" || bulbs[i].id == which {
                if d?["on"] != nil { bulbs[i].on = true }
                if d?["off"] != nil { bulbs[i].on = false }
                if let b = d?["brightness"]?.number { bulbs[i].brightness = Int(b) }
                if let c = d?["color"]?.string {
                    bulbs[i].on = true
                    bulbs[i].shade = c == "daylight_white" ? "daylight" : c.replacingOccurrences(of: "_", with: " ")
                }
            }
            return JSONValue.object([("did", .string("ok"))]).text
        case "v1/home/set":
            let was = config()
            if let w = body?["wake"] {
                if let on = w["on"]?.bool { wakeOn = on }
                if let l = w["lights"]?.array { wakeLights = l.compactMap(\.string) }
                if let m = w["minutes"]?.number { wakeMinutes = Int(m) }
                if let d = w["days"]?.array { wakeDays = d.compactMap(\.string) }
            }
            if let all = body?["schedules"]?.array { schedules = all }
            if let add = body?["add"], var o = add.object {
                if let id = add["id"]?.string, let i = schedules.firstIndex(where: { $0["id"]?.string == id }) {
                    schedules[i] = add // (changed in place, as the hub does)
                } else {
                    if add["id"] == nil { o.insert(("id", .string("s\(schedules.count + 1)x")), at: 0) }
                    schedules.append(.object(o))
                }
            }
            if let gone = body?["remove"]?.string { schedules.removeAll { $0["id"]?.string == gone } }
            return JSONValue.object([("config", config()), ("was", was)]).text
        default:
            return error("no such route")
        }
    }
}
