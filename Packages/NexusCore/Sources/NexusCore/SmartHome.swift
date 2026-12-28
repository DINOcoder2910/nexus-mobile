import Foundation

/// Smart home on the iPad and iPhone (the laptop's Smart home page, nexus desktop/src/smarthome): his lights,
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
        /// its colour as drawn ("#ffb46b"), that colour's name ("warm white"), and whether it takes colours besides whites; missing
        /// until the hub runs the version that sends them
        public var tint: String?
        public var shade: String?
        public var hues: Bool = false
        /// it can't be reached now, whatever it was last heard to be
        public var away: Bool { notFound || !reachable }
        public var lit: Bool { on && !away }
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
        /// the name he or Claude gave it
        public var name: String? { raw["name"]?.string.flatMap { $0.isEmpty ? nil : $0 } }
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
        /// why there is no wake time, in the hub's words
        public var wakeProblem: String?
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
            x.tint = l["tint"]?.string
            x.shade = l["shade"]?.string.flatMap { $0.isEmpty ? nil : $0 }
            x.hues = l["hues"]?.bool ?? false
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
        s.wakeProblem = v["wake"]?["error"]?.string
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
            who = coversAll(s, st) ? "All lights" : names.joined(separator: ", ")
        } else if let e = s.echo {
            who = st.echos.first { $0.serial == e }?.name ?? "the Echo"
        }
        switch s.kind {
        case "on": return "\(who) on"
        case "off": return "\(who) off"
        case "brightness": return "\(who) to \(s.value)%"
        case "color": return "\(who) \(s.value.replacingOccurrences(of: "_", with: " "))"
        case "volume": return "\(who) volume \(s.value)%"
        case "routine": return "\(who): routine “\(s.value)”"
        default: return "\(who): \(s.kind) “\(s.value)”"
        }
    }

    /// a schedule for every light there is (two or more)
    public static func coversAll(_ s: Schedule, _ st: Status) -> Bool {
        s.lights.count > 1 && st.lights.allSatisfy { s.lights.contains($0.id) }
    }

    /// a schedule's row: its name, or what it does with a capital; and when: "every day at 7pm"
    public static func scheduleName(_ s: Schedule, _ st: Status) -> String {
        if let n = s.name { return n }
        let does = doWords(s, st)
        return does.prefix(1).uppercased() + String(does.dropFirst())
    }
    public static func scheduleWhen(_ s: Schedule) -> String { daysWords(s.days) + " at " + AppsResults.clockAp(s.at) }

    /// the wake-up light's row: "from 6:10am, full at 6:30am"
    public static func wakeWords(_ s: Status) -> String {
        if let p = s.wakeProblem { return p }
        if !s.wakeOn { return "comes up slowly before you wake" }
        guard let w = s.wakeTime else { return "on" }
        return "from \(AppsResults.clockAp(minus(w, s.wakeMinutes))), full at \(AppsResults.clockAp(w))"
    }

    // ---- the room (the laptop's Room.tsx)

    /// a light whose colour the hub doesn't say is drawn warm white
    public static let warmTint = "#ffc88a"

    public struct Hue: Equatable, Identifiable {
        public var id: String
        public var hex: String
        public init(_ id: String, _ hex: String) { self.id = id; self.hex = hex }
    }
    /// the colours a light with `hues` takes, as the hub draws them (tuya.js HUES)
    public static let hues: [Hue] = [
        Hue("red", "#ff0000"), Hue("orange", "#ff8000"), Hue("yellow", "#ffff00"), Hue("green", "#00ff00"),
        Hue("blue", "#0000ff"), Hue("purple", "#aa00ff"), Hue("pink", "#ff0080"),
    ]

    public enum Lamp: String, CaseIterable, Sendable { case ceiling, desk, strip }

    /// the lamp a light is drawn as, from its name: a strip under the bed, a lamp on a desk, else one from the ceiling
    public static func lampKind(_ name: String) -> Lamp {
        func has(_ pattern: String) -> Bool { name.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil }
        if has("strip|tape|\\bled\\b") { return .strip }
        return has("desk|table|reading|bedside|\\blamp\\b") ? .desk : .ceiling
    }

    /// the room's sentence: "3 of 4 lights on". `failed`: the hub couldn't be asked
    public static func said(_ s: Status?, failed: Bool = false) -> String {
        if failed { return "The lights can’t be reached" }
        guard let s = s else { return "Asking the lights…" }
        if s.lights.isEmpty { return "No lights yet" }
        let on = s.lights.filter { $0.on && $0.reachable }.count
        if on == 0 { return "All lights off" }
        return on == s.lights.count && on > 1 ? "All \(on) lights on" : "\(on) of \(s.lights.count) lights on"
    }

    /// a light's state in words: "80%, warm white", "off", "not reachable", "not found on the network yet". `level`: where its slider
    /// is while it is dragged
    public static func lightWords(_ l: Light, level: Int? = nil) -> String {
        var w = "off"
        if l.notFound {
            w = "not found on the network yet"
        } else if !l.reachable {
            w = "not reachable"
        } else if l.on {
            w = "\(level ?? l.brightness ?? 100)%" + (l.shade.map { ", " + $0 } ?? "")
        }
        return l.viaAlexa ? w + ", via Alexa" : w
    }

    /// the light as it will be once the hub did `what` ({on}, {off}, {brightness}), so the room answers at once; the hub's next
    /// answer has the last word (a colour waits for it)
    public static func lit(_ l: Light, _ what: JSONValue) -> Light {
        var x = l
        if l.away { return l }
        if what["on"]?.bool == true { x.on = true } else if what["off"]?.bool == true { x.on = false } else if let b = what["brightness"]?.number {
            x.brightness = max(0, min(100, Int(b.rounded())))
        }
        return x
    }

    /// is this white or colour (its id: "daylight_white", "purple") the one the light shows?
    public static func isShade(_ id: String, of l: Light) -> Bool {
        guard l.lit, let s = l.shade else { return false }
        return id == s || id.replacingOccurrences(of: "_", with: " ") == s || (id == "daylight_white" && s == "daylight")
    }

    /// how many columns stand under the room
    public static func homeColumns(_ width: Double) -> Int { width >= 960 ? 3 : width >= 640 ? 2 : 1 }

    // ---- the bodies the hub takes

    public static func doBody(light: String, _ kind: String, _ value: JSONValue = .bool(true)) -> JSONValue {
        .object([("light", .string(light)), ("do", .object([(kind, value)]))])
    }
    public static func echoBody(_ serial: String, _ kind: String, _ text: String) -> JSONValue {
        .object([("echo", .string(serial)), ("do", .object([(kind, .string(text))]))])
    }
    public static func wakeBody(on: Bool? = nil, lights: [String]? = nil, minutes: Int? = nil, days: [String]? = nil) -> JSONValue {
        var w: [(String, JSONValue)] = []
        if let on = on { w.append(("on", .bool(on))) }
        if let lights = lights { w.append(("lights", .array(lights.map { .string($0) }))) }
        if let m = minutes { w.append(("minutes", .number(Double(m)))) }
        if let days = days { w.append(("days", .array(days.map { .string($0) }))) }
        return .object([("wake", .object(w))])
    }
    /// a new schedule for lights: at "22:30", every day unless `days`
    public static func addBody(at: String, lights: [String], kind: String, value: JSONValue = .bool(true), days: [String] = SmartHome.days) -> JSONValue {
        .object([("add", .object([("at", .string(at)), ("days", .array(days.map { .string($0) })), ("lights", .array(lights.map { .string($0) })), ("do", .object([(kind, value)]))]))])
    }
    /// a schedule changed or switched where it stands: the hub replaces the one with its id, so everything it had goes back with it
    /// (its name, its Echo, what a newer version keeps) and only what is given here is different
    public static func changeBody(_ s: Schedule, on: Bool? = nil, at: String? = nil, days: [String]? = nil, lights: [String]? = nil, kind: String? = nil, value: JSONValue = .bool(true)) -> JSONValue {
        var o = s.raw.object ?? []
        func put(_ key: String, _ v: JSONValue) {
            if let i = o.firstIndex(where: { $0.0 == key }) { o[i] = (key, v) } else { o.append((key, v)) }
        }
        put("id", .string(s.id))
        put("on", .bool(on ?? s.on))
        if let at = at { put("at", .string(at)) }
        if let days = days { put("days", .array(days.map { .string($0) })) }
        if let lights = lights { put("lights", .array(lights.map { .string($0) })) }
        if let kind = kind { put("do", .object([(kind, value)])) }
        return .object([("add", .object(o))])
    }
    public static func removeBody(_ id: String) -> JSONValue { .object([("remove", .string(id))]) }
    public static func keysBody(id: String, secret: String, center: String) -> JSONValue {
        .object([("call", .string("keys")), ("id", .string(id.trimmingCharacters(in: .whitespaces))), ("secret", .string(secret.trimmingCharacters(in: .whitespaces))), ("region", .string(center))])
    }
    /// one light by hand: its device id and local key, its address if he knows it
    public static func handBody(name: String, id: String, key: String, ip: String) -> JSONValue {
        func clean(_ t: String) -> JSONValue { .string(t.trimmingCharacters(in: .whitespacesAndNewlines)) }
        return .object([("call", .string("add")), ("name", clean(name)), ("id", clean(id)), ("key", clean(key)), ("ip", clean(ip))])
    }
}
