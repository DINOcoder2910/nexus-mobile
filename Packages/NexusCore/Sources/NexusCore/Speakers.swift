import Foundation

/// Speakers on the iPad and iPhone (Settings › Smart home › Speakers; the laptop's Speakers section, nexus desktop/src/smarthome/
/// Speakers.tsx): his HomePod Cast app inside Nexus. The laptop plays its sound (or Spotify's) on his AirPlay speakers (the HomePod
/// minis, the Beosound A5) and on Bluetooth ones (the Echo); this device tells it what to do through the hub's asks
/// (POST /v2/ask {kind: "speakers", what: speakersState | speakersDo | studySpeakers, args}), answered by Nexus on the laptop while it is open.
/// This is the reading of those answers, the bodies to send, and the words for them.
public enum Speakers {
    public struct Speaker: Equatable, Identifiable {
        public var id: String
        public var name: String
        /// "airplay" or "bluetooth"
        public var kind: String = "airplay"
        public var on: Bool = false
        public var volume: Int = 50
        /// playing, connecting, reconnecting, idle, error
        public var status: String = "idle"
        public var error: String = ""
        public var retries: Int = 0
        public init(id: String, name: String) { self.id = id; self.name = name }
    }

    public struct State: Equatable {
        public var ready: Bool = false
        public var speakers: [Speaker] = []
        public var master: Int = 100
        public var app: String?
        public var appName: String?
        /// what plays, in a line ("Spotify · Khruangbin - Maria También"); empty when nothing does
        public var nowPlaying: String = ""
        /// another app still plays to the speakers (HomePod Cast)
        public var other: String?
        public init() {}
        public var playing: [Speaker] { speakers.filter { $0.on } }
    }

    /// the hub's answer to an ask ({result} or {error}) -> the state, or the words of what went wrong
    public static func state(_ text: String) -> Result<State, SpeakersError> {
        guard let j = try? JSONValue.parse(text) else { return .failure(SpeakersError(words: "The laptop's answer didn't read.")) }
        if let e = j["error"]?.string { return .failure(SpeakersError(words: e)) }
        let r = j["result"] ?? j
        var s = State()
        s.ready = r["ready"]?.bool ?? false
        s.master = Int(r["master"]?.number ?? 100)
        s.app = r["app"]?.string
        s.appName = r["appName"]?.string
        s.other = r["other"]?.string
        for x in r["speakers"]?.array ?? [] {
            guard let id = x["id"]?.string, let name = x["name"]?.string else { continue }
            var p = Speaker(id: id, name: name)
            p.kind = x["kind"]?.string ?? "airplay"
            p.on = x["on"]?.bool ?? false
            p.volume = Int(x["volume"]?.number ?? 50)
            p.status = x["status"]?.string ?? "idle"
            p.error = x["error"]?.string ?? ""
            p.retries = Int(x["retries"]?.number ?? 0)
            s.speakers.append(p)
        }
        if let n = r["nowPlaying"], !s.playing.isEmpty {
            s.nowPlaying = [n["app"]?.string, n["title"]?.string].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
        }
        return .success(s)
    }

    /// the body of an ask to the laptop
    public static func ask(_ what: String, _ args: [(String, JSONValue)] = []) -> JSONValue {
        .object([("kind", .string("speakers")), ("what", .string(what)), ("args", .object(args))])
    }

    // ---- study music (the laptop's Smart home › Speakers › Study music; nexus desktop/backend/src/music.rs `studySpeakers`)

    /// which speakers the study playlist plays on when a study timer starts, by name
    public struct Study: Equatable {
        /// study music is on (a study timer plays it)
        public var on: Bool = false
        /// a playlist is set on the laptop
        public var playlist: Bool = false
        public var speakers: [String] = []
        /// why the last try to play on them failed
        public var error: String = ""
        public init() {}

        public func picked(_ s: Speaker) -> Bool { speakers.contains { Study.same($0, s) } }

        /// the names once this speaker is picked, or let go of (a speaker that isn't on the network now stays picked)
        public func toggled(_ s: Speaker) -> [String] {
            picked(s) ? speakers.filter { !Study.same($0, s) } : speakers + [s.name]
        }

        static func same(_ name: String, _ s: Speaker) -> Bool { name.lowercased() == s.name.lowercased() || name == s.id }
    }

    /// the laptop's answer to `studySpeakers`; one that doesn't know the question yet runs an older Nexus
    public static func study(_ text: String) -> Result<Study, SpeakersError> {
        guard let j = try? JSONValue.parse(text) else { return .failure(SpeakersError(words: "The laptop's answer didn't read.")) }
        if let e = j["error"]?.string {
            let old = e.hasPrefix("Nexus doesn't answer")
            return .failure(SpeakersError(words: old ? "Restart Nexus on the laptop to update it, and you can pick study music's speakers here." : e))
        }
        let r = j["result"] ?? j
        var s = Study()
        s.on = r["on"]?.bool ?? false
        s.playlist = r["playlist"]?.bool ?? false
        s.speakers = (r["speakers"]?.array ?? []).compactMap(\.string)
        s.error = r["error"]?.string ?? ""
        return .success(s)
    }

    /// what study music does now, as the laptop says it
    public static func studyWords(_ s: Study) -> String {
        if !s.on { return "Study music is off." }
        if s.speakers.isEmpty { return "Pick speakers and your study playlist plays on them when a study timer starts." }
        return "When a study timer starts, \(s.playlist ? "your study playlist" : "Spotify") plays here; stopping it stops them."
    }

    /// what a pick just did
    public static func studyPicked(_ names: [String]) -> String {
        names.isEmpty ? "Study music plays on the laptop" : "Study music plays on \(names.joined(separator: ", "))"
    }

    /// a speaker's state in words, as the laptop says it
    public static func words(_ s: Speaker) -> String {
        switch s.status {
        case "playing": return "Playing"
        case "connecting": return "Connecting…"
        case "reconnecting":
            let n = s.retries > 1 ? " (\(s.retries))" : ""
            return "Dropped, trying again\(n)…"
        default: return s.error.isEmpty ? (s.kind == "bluetooth" ? "Bluetooth" : "AirPlay") : s.error
        }
    }

    /// the hub's refusals in words: no laptop waiting means Nexus isn't open there
    public static func unreachable(_ code: Int, _ text: String) -> String {
        if code == 404 { return "The hub is too old for Speakers: update it on the G14." }
        if code == 401 { return "The hub refused this device's token. Check it in Settings › Sync." }
        let e = (try? JSONValue.parse(text))?["error"]?.string ?? ""
        if code == 503 || e.contains("isn't connected") || e.contains("not connected") {
            return "The laptop isn't answering: Speakers plays the laptop's sound, so open Nexus on it."
        }
        return e.isEmpty ? "The hub answered with an error (\(code))." : e
    }
}

public struct SpeakersError: Error, Equatable { public let words: String; public init(words: String) { self.words = words } }
