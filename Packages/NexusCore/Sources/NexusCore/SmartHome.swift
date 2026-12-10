import Foundation

/// Smart home on the iPad and iPhone (Settings › Smart home; the laptop's Smart home page, nexus desktop/src/smarthome): his lights,
/// straight on the home network through the G14 hub (its helpers' home.js + tuya.js), and his Echo through Alexa as an extra. The hub
/// answers GET /v1/home (what there is) and takes POST /v1/home/do (one thing now), /v1/home/set (the wake-up light and schedules;
/// answers `was` for Undo) and /v1/home/local (the lights' keys, once). This is the reading of those answers and the words for them.
public enum SmartHome {
    public struct Light: Equatable, Identifiable {
        public var id: String
        public var name: String
        public var on: Bool = false
        public var brightness: Int?
        public var reachable: Bool = true
        public var viaAlexa: Bool = false
        public var notFound: Bool = false
        public init(id: String, name: String) { self.id = id; self.name = name }
    }

    public struct Echo: Equatable, Identifiable {
        public var serial: String
        public var name: String
        public var id: String { serial }
        public init(serial: String, name: String) { self.serial = serial; self.name = name }
    }

    public struct Schedule: Equatable, Identifiable {
        public var id: String
        public var at: String
        public var days: [String]
        public var on: Bool = true
        public var lights: [String] = []
        public var echo: String?
        /// the one thing it does: "on", "off", "brightness", "color", "say", "announce", "command", "routine", "volume"
        public var kind: String
        /// its value in words ("40", "warm_white", "Good night"); empty for on and off
        public var value: String
        public var raw: JSONValue
        public init(id: String, at: String, days: [String], kind: String, value: String, raw: JSONValue) {
            self.id = id; self.at = at; self.days = days; self.kind = kind; self.value = value; self.raw = raw
        }
    }

    public struct Status: Equatable {
        public var lights: [Light] = []
        public var echos: [Echo] = []
        public var routines: [String] = []
        public var wakeOn: Bool = false
        public var wakeLights: [String] = []
        public var wakeMinutes: Int = 20
        public var wakeDays: [String] = []
        /// the bed alarm's wake time for its next day ("06:30"), and why ("your usual time")
        public var wakeTime: String?
        public var wakeWhy: String?
        public var schedules: [Schedule] = []
        public var alexaSignedIn: Bool = false
        public var localLights: Int = 0
        public var localFound: Int = 0
        public var finding: Bool = false
        public var problems: [String] = []
        /// the whole config as the hub sent it (wake + schedules), kept for Undo
        public var config: JSONValue = .null
        public init() {}
        /// nothing to show yet: no lights on the network and no Alexa
        public var empty: Bool { localLights == 0 && !alexaSignedIn }
    }

    /// one choice of a few: a shade, a data center
    public struct Choice: Equatable, Identifiable {
        public var id: String
        public var label: String
        public init(_ id: String, _ label: String) { self.id = id; self.label = label }
    }

    public static let days = ["mon", "tue", "wed", "thu", "fri", "sat", "sun"]
    public static let shades: [Choice] = [Choice("warm_white", "Warm"), Choice("white", "White"), Choice("daylight_white", "Daylight")]
    public static let centers: [Choice] = [Choice("in", "India"), Choice("us", "US"), Choice("eu", "Europe"), Choice("sg", "Singapore"), Choice("cn", "China")]
    public static let rampMinutes: [Int] = [10, 15, 20, 30, 45]

    /// GET /v1/home's answer (or /v1/home/local's) -> the status; nil when it isn't one
    public static func status(_ text: String) -> Status? {
        guard let v = try? JSONValue.parse(text), v.object != nil, v["lights"] != nil else { return nil }
        var s = Status()
        for l in v["lights"]?.array ?? [] {
            guard let id = l["id"]?.string else { continue }
            var x = Light(id: id, name: l["name"]?.string ?? "Light")
            x.on = l["on"]?.bool ?? false
            if let b = l["brightness"]?.number { x.brightness = max(0, min(100, Int(b.rounded()))) }
            x.reachable = l["reachable"]?.bool ?? true
            x.viaAlexa = l["via"]?.string == "alexa"
            x.notFound = l["notFound"]?.bool ?? false
            s.lights.append(x)
        }
        for e in v["echos"]?.array ?? [] {
            if let serial = e["serial"]?.string { s.echos.append(Echo(serial: serial, name: e["name"]?.string ?? "Echo")) }
        }
        s.routines = (v["routines"]?.array ?? []).compactMap { $0["name"]?.string }
        let config = v["config"] ?? .null
        s.config = config
        let wake = config["wake"]
        s.wakeOn = wake?["on"]?.bool ?? false
        s.wakeLights = (wake?["lights"]?.array ?? []).compactMap(\.string)
        s.wakeMinutes = Int(wake?["minutes"]?.number ?? 20)
        s.wakeDays = (wake?["days"]?.array ?? []).compactMap(\.string)
        s.wakeTime = v["wake"]?["wake"]?.string
        s.wakeWhy = v["wake"]?["why"]?.string
        for r in config["schedules"]?.array ?? [] {
            guard let id = r["id"]?.string, let at = r["at"]?.string, let d = r["do"]?.object, let first = d.first else { continue }
            var value = ""
            if let n = first.1.number { value = String(Int(n)) } else if let t = first.1.string { value = t }
            var sc = Schedule(id: id, at: at, days: (r["days"]?.array ?? []).compactMap(\.string), kind: first.0, value: value, raw: r)
            sc.on = r["on"]?.bool ?? true
            sc.lights = (r["lights"]?.array ?? []).compactMap(\.string)
            sc.echo = r["echo"]?.string
            s.schedules.append(sc)
        }
        s.schedules.sort { $0.at < $1.at }
        s.alexaSignedIn = v["alexa"]?["signedIn"]?.bool ?? false
        s.localLights = Int(v["local"]?["lights"]?.number ?? 0)
        s.localFound = Int(v["local"]?["found"]?.number ?? 0)
        s.finding = v["local"]?["finding"]?.bool ?? false
        for p in [v["alexa"]?["problem"]?.string, v["local"]?["problem"]?.string] {
            if let p = p, !p.isEmpty { s.problems.append(p) }
        }
        return s
    }

    /// POST /v1/home/set's `was` (the config before) -> the body that puts it back
    public static func undoBody(_ answer: String) -> JSONValue? {
        guard let v = try? JSONValue.parse(answer), let was = v["was"], was.object != nil else { return nil }
        return .object([("wake", was["wake"] ?? .null), ("schedules", was["schedules"] ?? .array([]))])
    }

    /// "06:30" minus 20 minutes -> "06:10"
    public static func minus(_ hm: String, _ m: Int) -> String {
        let parts = hm.split(separator: ":").compactMap { Int($0) }
        guard parts.count == 2 else { return hm }
        let total: Int = parts[0] * 60 + parts[1] - m
        let t: Int = ((total % 1440) + 1440) % 1440
        return String(format: "%02d:%02d", t / 60, t % 60)
    }

    /// days in words: "every day", "weekdays", "weekends", "Mon, Wed"
    public static func daysWords(_ d: [String]) -> String {
        if d.count == 7 { return "every day" }
        if d.count == 5 && !d.contains("sat") && !d.contains("sun") { return "weekdays" }
        if d.count == 2 && d.contains("sat") && d.contains("sun") { return "weekends" }
        var named: [String] = []
        for day in days where d.contains(day) {
            let first: String = day.prefix(1).uppercased()
            named.append(first + String(day.dropFirst()))
        }
        return named.isEmpty ? "never" : named.joined(separator: ", ")
    }

    /// what a schedule does: "Desk lamp off", "Bedroom light to 30%", "Echo Dot: announce “Bed time”"
    public static func doWords(_ s: Schedule, _ st: Status) -> String {
        var who = "the Echo"
        if !s.lights.isEmpty {
            var names: [String] = []
            for id in s.lights { names.append(st.lights.first { $0.id == id }?.name ?? "a light") }
            who = names.joined(separator: ", ")
        } else if let e = s.echo {
            who = st.echos.first { $0.serial == e }?.name ?? "the Echo"
        }
        switch s.kind {
        case "on": return "\(who) on"
        case "off": return "\(who) off"
        case "brightness": return "\(who) to \(s.value)%"
        case "color": return "\(who) \(s.value.replacingOccurrences(of: "_", with: " "))"
        case "routine": return "\(who): routine “\(s.value)”"
        default: return "\(who): \(s.kind) “\(s.value)”"
        }
    }

    /// the line under the title: "1 of 2 lights on · Echo Dot · wake-up light from 06:10"
    public static func lede(_ s: Status) -> String {
        var parts: [String] = []
        let on = s.lights.filter(\.on).count
        if s.lights.isEmpty { parts.append("no lights yet") } else if on == 0 { parts.append("all lights off") } else { parts.append("\(on) of \(s.lights.count) lights on") }
        if !s.echos.isEmpty { parts.append(s.echos.map(\.name).joined(separator: ", ")) }
        if s.wakeOn, let w = s.wakeTime { parts.append("wake-up light from " + minus(w, s.wakeMinutes)) }
        return parts.joined(separator: " · ")
    }

    /// a light's state in words: "on · 40%", "off", "not reachable", "not found on the network yet"
    public static func lightWords(_ l: Light) -> String {
        var w = "off"
        if l.notFound { w = "not found on the network yet" } else if !l.reachable { w = "not reachable" } else if l.on { w = l.brightness.map { "on · \($0)%" } ?? "on" }
        return l.viaAlexa ? w + " · via Alexa" : w
    }

    // ---- the bodies the hub takes

    public static func doBody(light: String, _ kind: String, _ value: JSONValue = .bool(true)) -> JSONValue {
        .object([("light", .string(light)), ("do", .object([(kind, value)]))])
    }
    public static func echoBody(_ serial: String, _ kind: String, _ text: String) -> JSONValue {
        .object([("echo", .string(serial)), ("do", .object([(kind, .string(text))]))])
    }
    public static func wakeBody(on: Bool? = nil, lights: [String]? = nil, minutes: Int? = nil) -> JSONValue {
        var w: [(String, JSONValue)] = []
        if let on = on { w.append(("on", .bool(on))) }
        if let lights = lights { w.append(("lights", .array(lights.map { .string($0) }))) }
        if let m = minutes { w.append(("minutes", .number(Double(m)))) }
        return .object([("wake", .object(w))])
    }
    /// a schedule for a light: at "22:30", every day unless `days`
    public static func addBody(at: String, light: String, kind: String, value: JSONValue = .bool(true), days: [String] = SmartHome.days) -> JSONValue {
        .object([("add", .object([("at", .string(at)), ("days", .array(days.map { .string($0) })), ("lights", .array([.string(light)])), ("do", .object([(kind, value)]))]))])
    }
    public static func removeBody(_ id: String) -> JSONValue { .object([("remove", .string(id))]) }
    public static func keysBody(id: String, secret: String, center: String) -> JSONValue {
        .object([("call", .string("keys")), ("id", .string(id.trimmingCharacters(in: .whitespaces))), ("secret", .string(secret.trimmingCharacters(in: .whitespaces))), ("region", .string(center))])
    }
}
