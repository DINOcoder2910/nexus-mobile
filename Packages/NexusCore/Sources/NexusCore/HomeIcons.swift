import Foundation

/// Home Screen icons (Dec 24 2026): places of Nexus as icons of their own, each opening Nexus there by its nexus:// link. iOS puts
/// such an icon on the Home Screen from a configuration profile with a web clip per place; this makes the profile, and what the
/// small server that hands it to Safari answers (Sources/HomeIcons/HomeIconServer.swift). Pure, so it is tested here.
public enum HomeIcons {
    /// A place that can have an icon: its id (`Launcher.places`, its nexus:// link and its picture, Resources/HomeIcons/<id>.png)
    /// and the name under the icon.
    public struct Place: Sendable, Identifiable, Equatable {
        public let id: String
        public let name: String
        public init(id: String, name: String) {
            self.id = id
            self.name = name
        }
        public var link: String { "nexus://" + id }
    }

    public static let places: [Place] = [
        Place(id: "mail", name: "Mail"),
        Place(id: "calendar", name: "Calendar"),
        Place(id: "tasks", name: "Tasks"),
        Place(id: "study", name: "Study"),
        Place(id: "recordings", name: "Recordings"),
        Place(id: "claude", name: "Claude"),
        Place(id: "browser", name: "Browser"),
        Place(id: "time", name: "Time"),
    ]

    /// The chosen places in the stored words ("mail,time"; `Launcher.toggled` changes them), in `places`' order.
    public static func chosen(_ raw: String) -> [Place] {
        let ids: Set<String> = Launcher.hidden(raw)
        return places.filter { ids.contains($0.id) }
    }

    // MARK: the profile

    /// The profile's own identifier: always the same, so iOS replaces the profile that is there instead of adding a second.
    public static let profileId = "nexus.homeicons"

    /// The .mobileconfig for these places; nil when none is chosen (or none has a picture). `app` is the installed app's bundle id
    /// (the sideloading tool changes it, so it is read from the running app); "" leaves the opening app to the link.
    public static func profile(_ chosen: [Place], app: String, picture: (String) -> Data?) -> Data? {
        var clips: [[String: Any]] = []
        for p in chosen {
            guard let png = picture(p.id) else { continue }
            let id = profileId + "." + p.id
            var clip: [String: Any] = [
                "PayloadType": "com.apple.webClip.managed",
                "PayloadVersion": 1,
                "PayloadIdentifier": id,
                "PayloadUUID": uuid(id),
                "PayloadDisplayName": p.name,
                "Label": p.name,
                "URL": p.link,
                "Icon": png,
                "IsRemovable": true,
                "FullScreen": true,
                "Precomposed": true,
                "IgnoreManifestScope": true,
            ]
            if !app.isEmpty { clip["TargetApplicationBundleIdentifier"] = app }
            clips.append(clip)
        }
        guard !clips.isEmpty else { return nil }
        let whole: [String: Any] = [
            "PayloadType": "Configuration",
            "PayloadVersion": 1,
            "PayloadIdentifier": profileId,
            "PayloadUUID": uuid(profileId),
            "PayloadDisplayName": "Nexus icons",
            "PayloadDescription": "Puts places of Nexus on the Home Screen. It only adds icons.",
            "PayloadRemovalDisallowed": false,
            "PayloadContent": clips,
        ]
        return try? PropertyListSerialization.data(fromPropertyList: whole, format: .xml, options: 0)
    }

    /// How many icons a profile holds (0 when it isn't one).
    public static func count(_ profile: Data) -> Int {
        let read = try? PropertyListSerialization.propertyList(from: profile, options: [], format: nil)
        let whole = read as? [String: Any]
        let clips = whole?["PayloadContent"] as? [[String: Any]]
        return clips?.count ?? 0
    }

    /// The same UUID for the same words, always (two FNV-1a hashes, marked as a name-based UUID).
    static func uuid(_ words: String) -> String {
        func hash(_ s: String) -> UInt64 {
            var h: UInt64 = 0xcbf2_9ce4_8422_2325
            for b in s.utf8 {
                h ^= UInt64(b)
                h = h &* 0x0000_0100_0000_01b3
            }
            return h
        }
        var bytes: [UInt8] = []
        for h in [hash("a:" + words), hash("b:" + words)] {
            for shift in stride(from: 56, through: 0, by: -8) { bytes.append(UInt8(truncatingIfNeeded: h >> UInt64(shift))) }
        }
        bytes[6] = (bytes[6] & 0x0f) | 0x50
        bytes[8] = (bytes[8] & 0x3f) | 0x80
        var out = ""
        for (i, b) in bytes.enumerated() {
            if [4, 6, 8, 10].contains(i) { out += "-" }
            let hex = String(b, radix: 16, uppercase: true)
            out += hex.count == 1 ? "0" + hex : hex
        }
        return out
    }

    // MARK: handing it to Safari

    /// What the server does with what a connection has sent so far.
    public enum Answer: Equatable, Sendable {
        /// The request's head isn't all here yet.
        case wait
        /// A GET for the profile's own path.
        case profile
        /// Anything else.
        case notFound
    }

    /// A request's head is a few hundred bytes; more than this is not Safari asking for the profile.
    static let longestHead = 16_384

    public static func answer(_ sent: Data, path: String) -> Answer {
        guard let end = sent.range(of: Data("\r\n\r\n".utf8)) else { return sent.count > longestHead ? .notFound : .wait }
        let head = String(decoding: sent[sent.startIndex..<end.lowerBound], as: UTF8.self)
        let first: String = head.components(separatedBy: "\r\n").first ?? ""
        let words: [String] = first.components(separatedBy: " ")
        guard words.count == 3, words[0] == "GET", words[1] == path, words[2].hasPrefix("HTTP/1.") else { return .notFound }
        return .profile
    }

    /// The whole reply: the profile with the type iOS installs, or a 404. The connection closes after it.
    public static func reply(_ answer: Answer, profile: Data) -> Data {
        let found = answer == .profile
        let body: Data = found ? profile : Data("Not found".utf8)
        let lines: [String] = [
            found ? "HTTP/1.1 200 OK" : "HTTP/1.1 404 Not Found",
            "Content-Type: " + (found ? "application/x-apple-aspen-config" : "text/plain"),
            "Content-Length: \(body.count)",
            "Cache-Control: no-store",
            "Connection: close",
        ]
        var out = Data((lines.joined(separator: "\r\n") + "\r\n\r\n").utf8)
        out.append(body)
        return out
    }
}
