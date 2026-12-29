import Foundation

/// Apps on the laptop, on the iPad and iPhone (Settings › Smart home; the laptop's "Apps on this laptop", nexus desktop/backend/src/
/// mixer.rs): the laptop's own volume, each app that uses its sound, and the switch that lowers music while someone talks. Asked as
/// Speakers is (POST /v2/ask {kind: "speakers", what: appVolumes | appVolumesDo, args}). This is the reading of the answers, the
/// bodies to send, the words, and `Desk`, which keeps a slider under his finger while answers come late.
public enum AppVolumes {
    /// the laptop's own output, or one app's
    public struct Level: Equatable {
        /// 0-100; an app's own level, also while it is `lowered`
        public var volume: Int
        public var muted: Bool
        public init(volume: Int, muted: Bool) { self.volume = volume; self.muted = muted }
    }

    public struct App: Equatable, Identifiable {
        /// the app's file name in small letters ("spotify.exe"), "system" for Windows' own sounds
        public var id: String
        public var name: String
        public var level: Level
        public var playing: Bool = false
        public var system: Bool = false
        /// at a quarter of its level now, because someone talks
        public var lowered: Bool = false
        public init(id: String, name: String, level: Level) { self.id = id; self.name = name; self.level = level }
    }

    public struct State: Equatable {
        /// false where the laptop's Nexus can't reach the volumes (not Windows)
        public var available: Bool = false
        /// nil while the laptop has no sound output
        public var laptop: Level?
        public var apps: [App] = []
        public var dip: Bool = false
        /// app id -> its icon as a PNG, only in an answer to `ask(icons: true)`
        public var icons: [String: Data] = [:]
        public init() {}
    }

    /// one thing done here
    public enum Change: Equatable {
        case volume(app: String, Int)
        case mute(app: String, Bool)
        case laptopVolume(Int)
        case laptopMute(Bool)
        case dip(Bool)

        var args: [(String, JSONValue)] {
            switch self {
            case .volume(let app, let n): return [("call", .string("volume")), ("app", .string(app)), ("value", .number(Double(n)))]
            case .mute(let app, let m): return [("call", .string("mute")), ("app", .string(app)), ("value", .bool(m))]
            case .laptopVolume(let n): return [("call", .string("laptopVolume")), ("value", .number(Double(n)))]
            case .laptopMute(let m): return [("call", .string("laptopMute")), ("value", .bool(m))]
            case .dip(let on): return [("call", .string("dip")), ("value", .bool(on))]
            }
        }

        /// two changes of the same thing: only the newer has to be sent
        func replaces(_ other: Change) -> Bool {
            switch (self, other) {
            case let (.volume(a, _), .volume(b, _)), let (.mute(a, _), .mute(b, _)): return a == b
            case (.laptopVolume, .laptopVolume), (.laptopMute, .laptopMute), (.dip, .dip): return true
            default: return false
            }
        }
    }

    // ---- asking and reading

    public static func ask(icons: Bool) -> JSONValue { Speakers.ask("appVolumes", icons ? [("icons", .bool(true))] : []) }
    public static func ask(_ change: Change) -> JSONValue { Speakers.ask("appVolumesDo", change.args) }

    /// the hub's answer ({result} or {error}, with its code) -> the state, or the words of what went wrong
    public static func state(_ code: Int, _ text: String) -> Result<State, SpeakersError> {
        let j = try? JSONValue.parse(text)
        if let e = j?["error"]?.string { return .failure(SpeakersError(words: words(code, e))) }
        if code != 200 { return .failure(SpeakersError(words: words(code, ""))) }
        let r = j?["result"] ?? j
        guard let r, let available = r["available"]?.bool else { return .failure(SpeakersError(words: "The laptop's answer didn't read.")) }
        var s = State()
        s.available = available
        if let l = r["laptop"] { s.laptop = level(l) }
        s.dip = r["dip"]?["on"]?.bool ?? false
        for x in r["apps"]?.array ?? [] {
            guard let id = x["id"]?.string, let name = x["name"]?.string, let l = level(x) else { continue }
            var a = App(id: id, name: name, level: l)
            a.playing = x["playing"]?.bool ?? false
            a.system = x["system"]?.bool ?? false
            a.lowered = x["lowered"]?.bool ?? false
            s.apps.append(a)
            if let png = x["icon"]?.string.flatMap(picture) { s.icons[id] = png }
        }
        return .success(s)
    }

    private static func level(_ j: JSONValue) -> Level? {
        guard let n = j["volume"]?.number, n.isFinite else { return nil }
        return Level(volume: Int(min(100, max(0, n.rounded()))), muted: j["muted"]?.bool ?? false)
    }

    /// "data:image/png;base64,…" -> the picture's bytes
    static func picture(_ url: String) -> Data? {
        guard url.hasPrefix("data:image/"), let mark = url.range(of: ";base64,") else { return nil }
        return Data(base64Encoded: String(url[mark.upperBound...]))
    }

    // ---- words

    /// what went wrong, in words: the hub's own for a laptop that is closed or away
    static func words(_ code: Int, _ error: String) -> String {
        if code == 404 { return "The hub is too old for this: update it on the G14." }
        if code == 401 { return "The hub refused this device's token. Check it in Settings › Sync." }
        if error.contains("doesn't answer appVolumes") { return "Nexus on the laptop needs its update first: close it there and open it again." }
        if !error.isEmpty { return error }
        return code == 503 ? "Nexus on the laptop isn't connected: it is closed, asleep or offline." : "The hub answered with an error (\(code))."
    }

    /// the line under an app's name; empty when there is nothing to say
    public static func note(_ a: App) -> String {
        if a.lowered { return "Lowered while someone talks" }
        return a.playing ? "Making sound now" : ""
    }

    /// the closed row's fact: who makes sound now (not one that is muted, nor Windows' own sounds)
    public static func line(_ s: State) -> String {
        if !s.available { return "works with a Windows laptop" }
        let loud = s.apps.filter { $0.playing && !$0.level.muted && !$0.system }.map(\.name)
        if loud.isEmpty { return "a volume for each app" }
        let more = loud.count > 2 ? " and \(loud.count - 2) more" : ""
        return loud.prefix(2).joined(separator: ", ") + more + " playing"
    }

    // ---- while he drags

    /// What the section shows and what still has to go to the laptop. A change shows here at once and goes out one at a time, the
    /// newest of its kind only, so they reach the laptop in order however fast he drags. An answer counts only when nothing was
    /// done here since it was asked for: a late one never pulls a slider back.
    public struct Desk {
        public private(set) var state: State?
        private var waiting: [Change] = []
        private var sending = false
        private var turn = 0
        public init() {}

        public mutating func put(_ c: Change) {
            turn += 1
            waiting.removeAll { c.replaces($0) }
            waiting.append(c)
            guard var s = state else { return }
            switch c {
            // a level set on something muted makes it heard, as the laptop does
            case .volume(let app, let n): s.set(app) { $0 = Level(volume: n, muted: false) }
            case .mute(let app, let m): s.set(app) { $0.muted = m }
            case .laptopVolume(let n): s.laptop = Level(volume: n, muted: false)
            case .laptopMute(let m): s.laptop?.muted = m
            case .dip(let on): s.dip = on
            }
            state = s
        }

        /// the next change to send; nil when there is none, or one is on its way
        public mutating func next() -> Change? {
            guard !sending, !waiting.isEmpty else { return nil }
            sending = true
            return waiting.removeFirst()
        }

        /// the laptop did the one sent
        public mutating func done(_ s: State) {
            sending = false
            if waiting.isEmpty { state = s }
        }

        /// it didn't: what waits is dropped, and the laptop is asked how things are
        public mutating func failed() {
            sending = false
            waiting = []
            turn += 1
        }

        /// before asking how things are: the mark to give back with the answer; nil while a change is under way, whose answer says it
        public func look() -> Int? { sending || !waiting.isEmpty ? nil : turn }

        public mutating func looked(_ s: State, _ mark: Int) {
            if mark == turn { state = s }
        }

        /// the laptop can't be asked: nothing to show
        public mutating func lost(_ mark: Int) {
            if mark == turn { state = nil }
        }
    }
}

private extension AppVolumes.State {
    mutating func set(_ app: String, _ change: (inout AppVolumes.Level) -> Void) {
        guard let i = apps.firstIndex(where: { $0.id == app }) else { return }
        change(&apps[i].level)
    }
}
