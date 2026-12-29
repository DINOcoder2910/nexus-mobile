import Foundation

/// Your devices together, Phone Link-style (the laptop's docs/sync.md "Between your devices"): the clipboard passed between the
/// iPhone or iPad and the laptop, Ring my laptop, and each device's battery. Nothing new on the hub: each device writes only its
/// own small file in the data folder, `devices/<slug>.device` (JSON), and a copied picture beside it as `devices/<slug>-clip.png`;
/// sync carries them like any file. The same shape and slug rule as the laptop's backend devices.rs.
///
/// ```json
/// { "version": 1, "device": "Murtaza's iPhone", "app": "nexus-mobile", "at": "2026-12-01T14:02:11.000Z",
///   "battery": { "level": 0.82, "charging": true, "at": "…" },
///   "clip": { "id": "…", "at": "…", "kind": "text", "text": "…" },      (or "kind": "image", "file": "devices/<slug>-clip.png")
///   "ring": { "id": "…", "at": "…", "to": "Zephyrus Duo 16" } }         (to: null rings every other device)
/// ```
public enum DeviceLink {
    public static let folder = "devices"
    public static let app = "nexus-mobile"
    public static let laptopApp = "nexus-desktop"
    /// a clip or a ring older than this is not acted on
    public static let freshSeconds: TimeInterval = 120
    /// what a shared copy may be: longer text or bigger pictures stay on the device they were copied on
    public static let textMax = 256 * 1024
    public static let imageMax = 12 * 1024 * 1024
    public static let gitignore = "# your devices' clipboard and status (Nexus): synced between them, never backed up\n*\n!.gitignore\n"

    /// The device's name as a file name: "Zephyrus Duo 16" -> "zephyrus-duo-16", "Murtaza’s iPhone" -> "murtaza-s-iphone".
    public static func slug(_ name: String) -> String {
        var out = ""
        for u in name.trimmingCharacters(in: .whitespacesAndNewlines).unicodeScalars {
            let ascii = u.isASCII ? Character(u).lowercased() : ""
            if let c = ascii.first, c.isLetter || c.isNumber {
                out.append(c)
            } else if !out.isEmpty && !out.hasSuffix("-") {
                out.append("-")
            }
        }
        while out.hasSuffix("-") { out.removeLast() }
        return out.isEmpty ? "device" : out
    }

    public static func filePath(_ device: String) -> String { "\(folder)/\(slug(device)).device" }
    public static func clipPath(_ device: String) -> String { "\(folder)/\(slug(device))-clip.png" }

    /// A fresh id for a clip or a ring.
    public static func newId() -> String { String(UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(16)).lowercased() }

    /// Every device's file in a data folder (conflict copies and unreadable files left out), the newest first.
    public static func all(_ root: URL) -> [DeviceInfo] {
        let dir = root.appendingPathComponent(folder, isDirectory: true)
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: dir.path) else { return [] }
        var out: [DeviceInfo] = []
        for n in names.sorted() where n.hasSuffix(".device") && !n.contains(" (conflict ") {
            guard let d = try? Data(contentsOf: dir.appendingPathComponent(n)), let v = DeviceInfo.parse(d) else { continue }
            out.append(v)
        }
        return out.sorted { $0.at > $1.at }
    }

    /// The laptop (the newest-heard of, when there are several), from this device's point of view.
    public static func laptop(_ root: URL, me: String) -> DeviceInfo? {
        all(root).first { $0.app == laptopApp && $0.device.caseInsensitiveCompare(me) != .orderedSame }
    }

    /// The newest copy shared by another device that is still worth pasting (any age: Paste from laptop is asked for by hand).
    public static func newestClip(_ root: URL, me: String) -> (from: DeviceInfo, clip: DeviceClip)? {
        let others = all(root).filter { $0.device.caseInsensitiveCompare(me) != .orderedSame }
        return others.compactMap { d in d.clip.map { (d, $0) } }.max { $0.1.at < $1.1.at }
    }

    /// Whether a clip's or a ring's time is within the last two minutes (a minute ahead allowed for clocks).
    public static func isFresh(_ at: String, now: Date = Date()) -> Bool {
        guard let d = DropFolder.date(at) else { return false }
        let age = now.timeIntervalSince(d)
        return age <= freshSeconds && age >= -60
    }

    /// This device's file changed by `change` (what was there kept), as the text to write; with the battery, clip or ring set.
    public static func updated(_ old: Data?, device: String, now: Date = Date(), _ change: (inout [String: Any]) -> Void) -> String {
        var o: [String: Any] = (old.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any]) ?? [:]
        change(&o)
        o["version"] = 1
        o["device"] = device
        o["app"] = app
        o["at"] = DropFolder.stamp(now)
        let d = (try? JSONSerialization.data(withJSONObject: o, options: [.prettyPrinted, .sortedKeys])) ?? Data("{}".utf8)
        return String(decoding: d, as: UTF8.self) + "\n"
    }

    /// The battery as the file keeps it (level 0...1, rounded to a hundredth).
    public static func battery(level: Double, charging: Bool, now: Date = Date()) -> [String: Any] {
        ["level": (min(max(level, 0), 1) * 100).rounded() / 100, "charging": charging, "at": DropFolder.stamp(now)]
    }

    /// Whether the battery is worth writing again: moved 5% or more, started or stopped charging, or 15 minutes since.
    public static func batteryChanged(_ old: DeviceBattery?, level: Double, charging: Bool, now: Date = Date()) -> Bool {
        guard let old, let at = DropFolder.date(old.at) else { return true }
        return abs(old.level - level) >= 0.05 || old.charging != charging || now.timeIntervalSince(at) >= 15 * 60
    }

    /// A text clip, or nil when it is empty or too long to share.
    public static func textClip(_ text: String, now: Date = Date()) -> [String: Any]? {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, text.utf8.count <= textMax else { return nil }
        return ["id": newId(), "at": DropFolder.stamp(now), "kind": "text", "text": text]
    }

    /// A picture clip pointing at this device's PNG beside the file.
    public static func imageClip(device: String, now: Date = Date()) -> [String: Any] {
        ["id": newId(), "at": DropFolder.stamp(now), "kind": "image", "file": clipPath(device)]
    }

    /// A ring for one device (or every other one, `to` nil).
    public static func ring(to: String?, now: Date = Date()) -> [String: Any] {
        ["id": newId(), "at": DropFolder.stamp(now), "to": to.map { $0 as Any } ?? NSNull()]
    }

    // MARK: rounds 2 and 3 (the laptop's devices.rs): Continue where you were, a photo for a board, the phone as a remote

    /// what is open here, for Continue on the laptop (it offers it for 15 minutes)
    public static let hereSeconds: TimeInterval = 15 * 60
    /// how long the laptop's ask for a photo stands
    public static let askSeconds: TimeInterval = 10 * 60
    /// what the laptop does as a remote (devices.rs REMOTE_ACTIONS): anything else is ignored there
    public static let remoteActions = ["next", "prev", "play", "up", "down", "today", "home", "calendar"]
    public static func photoPath(_ device: String) -> String { "\(folder)/\(slug(device))-photo.jpg" }

    /// What is open on this device: a board ("board"), a PDF, a note or a file, by its path in the data folder.
    public static func here(kind: String, path: String, title: String, now: Date = Date()) -> [String: Any] {
        ["id": newId(), "at": DropFolder.stamp(now), "kind": kind, "path": path, "title": title]
    }
    /// The photo taken for the laptop's ask, saved at `photoPath`.
    public static func photo(ask: String, device: String, now: Date = Date()) -> [String: Any] {
        ["id": newId(), "at": DropFolder.stamp(now), "ask": ask, "file": photoPath(device)]
    }
    /// One press on the remote, for the laptop named `to`.
    public static func remote(_ action: String, to: String?, now: Date = Date()) -> [String: Any]? {
        guard remoteActions.contains(action) else { return nil }
        return ["id": newId(), "at": DropFolder.stamp(now), "to": to.map { $0 as Any } ?? NSNull(), "action": action]
    }
    /// Whether `at` is within the last `seconds` (a minute ahead allowed for clocks).
    public static func isWithin(_ at: String, seconds: TimeInterval, now: Date = Date()) -> Bool {
        guard let d = DropFolder.date(at) else { return false }
        let age = now.timeIntervalSince(d)
        return age <= seconds && age >= -60
    }
    /// A path another device's file may point at: inside the data folder, never devices/ itself.
    public static func safePath(_ p: String) -> Bool {
        !p.isEmpty && !p.hasPrefix("/") && !p.contains(":") && !p.hasPrefix(folder + "/") && !p.split(separator: "/").contains { $0 == ".." || $0 == "." }
    }

    /// "2 min ago", "just now", "3 h ago", "2 days ago" (as the laptop's Settings › Phone and iPad says it).
    public static func ago(_ iso: String?, now: Date = Date()) -> String {
        guard let iso, let d = DropFolder.date(iso) else { return "" }
        let m = Int((now.timeIntervalSince(d) / 60).rounded())
        if m < 1 { return "just now" }
        if m < 60 { return "\(m) min ago" }
        if m < 48 * 60 { return "\(Int((Double(m) / 60).rounded())) h ago" }
        return "\(Int((Double(m) / 1440).rounded())) days ago"
    }

    // MARK: browser round 9 (Dec 12 2026, the laptop's devices.rs devicesTabs / devicesSend): tabs between devices

    /// a sent tab opens on its device while this fresh
    public static let sendSeconds: TimeInterval = 10 * 60
    /// and stays listed ("Sent from your …") this long
    public static let sentListSeconds: TimeInterval = 3 * 86_400
    /// a web page's address: only these are shared or sent
    public static func webURL(_ u: String) -> Bool { (u.hasPrefix("https://") || u.hasPrefix("http://")) && u.count < 2048 }
    /// this device's open pages for the file's "tabs" (web pages only, at most 40, titles cut at 200)
    public static func tabs(_ items: [DeviceTab], now: Date = Date()) -> [String: Any] {
        var seen = Set<String>()
        let list: [[String: Any]] = items.filter { webURL($0.url) && seen.insert($0.url).inserted }.prefix(40)
            .map { ["url": $0.url, "title": String($0.title.prefix(200))] }
        return ["at": DropFolder.stamp(now), "items": list]
    }
    /// a page sent to the device named `to` (nil: every other one), or nil when it isn't a web page
    public static func send(url: String, title: String, to: String?, now: Date = Date()) -> [String: Any]? {
        let u = url.trimmingCharacters(in: .whitespaces)
        guard webURL(u) else { return nil }
        var target: Any = NSNull()
        if let t = to?.trimmingCharacters(in: .whitespaces), !t.isEmpty { target = t }
        return ["id": newId(), "at": DropFolder.stamp(now), "to": target, "url": u, "title": String(title.prefix(200))]
    }
    /// (Dec 15 2026) a laptop tab closed from here stays asked for this long: a laptop asleep longer doesn't close it on waking
    public static let closeSeconds: TimeInterval = 120
    /// The file's "close" with `url` added: tabs to close on the device named `to` (the laptop's devicesPoll closes each once, by
    /// its id). The ones asked in the last two minutes stay beside it, so closing three in a row closes all three.
    /// `{ "to": "Duo", "items": [{ "id", "at", "url" }] }`; nil when it isn't a web page.
    public static func close(_ old: Any?, url: String, to: String?, now: Date = Date()) -> [String: Any]? {
        guard webURL(url) else { return nil }
        let before = ((old as? [String: Any])?["items"] as? [[String: Any]]) ?? []
        var items = before.filter { ($0["at"] as? String).map { isWithin($0, seconds: closeSeconds, now: now) } ?? false }.suffix(39).map { $0 }
        items.append(["id": newId(), "at": DropFolder.stamp(now), "url": url])
        var target: Any = NSNull()
        if let t = to?.trimmingCharacters(in: .whitespaces), !t.isEmpty { target = t }
        return ["to": target, "items": items]
    }

    /// The tabs other devices sent here in the last three days, the newest first.
    public static func sentHere(_ devices: [DeviceInfo], me: String, now: Date = Date()) -> [(from: DeviceInfo, send: DeviceSend)] {
        devices.filter { $0.device.caseInsensitiveCompare(me) != .orderedSame }
            .compactMap { d in d.send.map { (from: d, send: $0) } }
            .filter { $0.send.isFor(me) && isWithin($0.send.at, seconds: sentListSeconds, now: now) }
            .sorted { $0.send.at > $1.send.at }
    }
}

/// A page open on a device (its file's "tabs").
public struct DeviceTab: Equatable, Sendable {
    public var url: String
    public var title: String
    public init(url: String, title: String) { self.url = url; self.title = title }
}

/// A page one device sent to another (its file's "send").
public struct DeviceSend: Equatable, Sendable {
    public var id: String
    public var at: String
    /// the device it is for; nil: every other one
    public var to: String?
    public var url: String
    public var title: String
    /// whether it is for the device named `me` (its name, any case, or every device)
    public func isFor(_ me: String) -> Bool {
        guard let to, !to.trimmingCharacters(in: .whitespaces).isEmpty else { return true }
        return to.trimmingCharacters(in: .whitespaces).caseInsensitiveCompare(me) == .orderedSame
    }
}

public struct DeviceBattery: Equatable, Sendable {
    public var level: Double
    public var charging: Bool
    public var at: String
    public init(level: Double, charging: Bool, at: String) { self.level = level; self.charging = charging; self.at = at }
    /// "64%, charging"
    public var words: String { "\(Int((level * 100).rounded()))%\(charging ? ", charging" : "")" }
}

public struct DeviceClip: Equatable, Sendable {
    public var id: String
    public var at: String
    /// "text" or "image"
    public var kind: String
    public var text: String?
    /// the picture, relative to the data folder ("devices/<slug>-clip.png")
    public var file: String?
    public init(id: String, at: String, kind: String, text: String? = nil, file: String? = nil) {
        self.id = id; self.at = at; self.kind = kind; self.text = text; self.file = file
    }
    /// A picture's path only when it is inside devices/ (a file can't point elsewhere in the folder).
    public var safeFile: String? {
        guard let f = file, f.hasPrefix(DeviceLink.folder + "/"), !f.contains("..") else { return nil }
        return f
    }
}

public struct DeviceRing: Equatable, Sendable {
    public var id: String
    public var at: String
    public var to: String?
}

/// What another device has open (Continue here).
public struct DeviceHere: Equatable, Sendable {
    public var id: String
    public var at: String
    public var kind: String
    public var path: String
    public var title: String
}

/// The laptop asking this phone for a photo for one of its boards.
public struct DeviceAsk: Equatable, Sendable, Identifiable {
    public var id: String
    public var at: String
    public var kind: String
    public var board: String
    public var title: String
}

/// One device's file, read.
public struct DeviceInfo: Equatable, Sendable {
    public var device: String
    public var app: String
    public var at: String
    public var battery: DeviceBattery?
    public var clip: DeviceClip?
    public var ring: DeviceRing?
    public var here: DeviceHere?
    public var ask: DeviceAsk?
    /// the laptop's ask this device last answered with a photo
    public var photoAsk: String?
    /// what it runs (Dec 11, the laptop's Roadmap › Ships "What you're on"): its build (a commit), the day an iPad or iPhone build was
    /// made, and a laptop's ship ("Ship 23: …" or a ship queue's title)
    public var build: String?
    public var built: String?
    public var ship: String?
    /// its open web pages (browser round 9), and when it last said so
    public var tabs: [DeviceTab] = []
    public var tabsAt: String?
    /// the last page it sent to another device
    public var send: DeviceSend?
    /// a laptop's live remote: where it listens on Tailscale, and this start's key (Dec 17 2026; PadRemote.swift)
    public var pad: DevicePad?
    /// where a laptop's standby hub answers when it is on (Dec 29 2026; StandbyHub.swift)
    public var standby: String?

    public var isLaptop: Bool { app == DeviceLink.laptopApp }

    public static func parse(_ data: Data) -> DeviceInfo? {
        guard let o = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any], let device = o["device"] as? String, !device.isEmpty else { return nil }
        var v = DeviceInfo(device: device, app: o["app"] as? String ?? "", at: o["at"] as? String ?? "")
        if let b = o["battery"] as? [String: Any], let level = (b["level"] as? NSNumber)?.doubleValue {
            v.battery = DeviceBattery(level: level, charging: (b["charging"] as? Bool) ?? false, at: b["at"] as? String ?? "")
        }
        if let c = o["clip"] as? [String: Any], let at = c["at"] as? String {
            v.clip = DeviceClip(id: c["id"] as? String ?? "", at: at, kind: c["kind"] as? String ?? "text", text: c["text"] as? String, file: c["file"] as? String)
        }
        if let r = o["ring"] as? [String: Any], let at = r["at"] as? String {
            v.ring = DeviceRing(id: r["id"] as? String ?? "", at: at, to: r["to"] as? String)
        }
        if let h = o["here"] as? [String: Any], let at = h["at"] as? String, let path = h["path"] as? String, DeviceLink.safePath(path) {
            v.here = DeviceHere(id: h["id"] as? String ?? "", at: at, kind: h["kind"] as? String ?? "file", path: path, title: h["title"] as? String ?? path)
        }
        if let a = o["ask"] as? [String: Any], let at = a["at"] as? String, let board = a["board"] as? String, DeviceLink.safePath(board) {
            v.ask = DeviceAsk(id: a["id"] as? String ?? "", at: at, kind: a["kind"] as? String ?? "camera", board: board, title: a["title"] as? String ?? board)
        }
        if let p = o["photo"] as? [String: Any] { v.photoAsk = p["ask"] as? String }
        v.build = Self.word(o["build"])
        v.built = Self.word(o["built"])
        v.ship = Self.word(o["ship"])
        if let t = o["tabs"] as? [String: Any] {
            v.tabsAt = t["at"] as? String
            v.tabs = ((t["items"] as? [[String: Any]]) ?? []).compactMap { x in
                guard let u = x["url"] as? String, DeviceLink.webURL(u) else { return nil }
                return DeviceTab(url: u, title: x["title"] as? String ?? "")
            }.prefix(40).map { $0 }
        }
        if let sd = o["send"] as? [String: Any], let u = sd["url"] as? String, DeviceLink.webURL(u), let at = sd["at"] as? String {
            v.send = DeviceSend(id: sd["id"] as? String ?? "", at: at, to: sd["to"] as? String, url: u, title: sd["title"] as? String ?? "")
        }
        v.pad = DevicePad.parse(o["pad"])
        v.standby = StandbyHub.url(o["standby"])
        return v
    }

    /// a text field, nil when missing, empty or a dev build's "dev"
    private static func word(_ any: Any?) -> String? {
        guard let s = any as? String, !s.isEmpty, s != "dev" else { return nil }
        return s
    }
}

/// What a device runs, in words, for What's new's "What you're on" (the laptop's Roadmap › Ships side panel says the same).
public enum WhatYoureOn {
    /// the build stamp this app writes in its own file: the commit, and the day CI built it (Info.plist NexusBuild, NexusBuilt)
    public static func stamp(build: String, built: String) -> [String: Any] {
        var o: [String: Any] = [:]
        if !build.isEmpty, build != "dev" { o["build"] = String(build.prefix(7)) }
        if !built.isEmpty, !built.hasPrefix("$(") { o["built"] = built }
        return o
    }
    /// two builds are the same when one commit starts the other
    public static func same(_ a: String?, _ b: String?) -> Bool {
        guard let a, let b, !a.isEmpty, !b.isEmpty else { return false }
        return a.hasPrefix(b) || b.hasPrefix(a)
    }
    /// a ship's title made short: "Ship 23: Learn videos" -> "Ship 23"; a ship queue's run of changes -> its first change and how many more
    /// ("Ship queue (11): Go, the iPhone's launch grid (guide and card); The website …" -> "Go, the iPhone's launch grid and 10 more")
    public static func shipWords(_ title: String) -> String {
        let t = title.trimmingCharacters(in: .whitespaces)
        if let r = t.range(of: #"^(?i)(combined )?ship (\d+)"#, options: .regularExpression) { return String(t[r]).capitalizedFirst }
        guard let r = t.range(of: #"^(?i)ship queue \((\d+)\):\s*"#, options: .regularExpression) else { return t }
        let n = Int(t[r].filter(\.isNumber)) ?? 1
        let rest = String(t[r.upperBound...])
        let first = rest.components(separatedBy: "; ").first?.components(separatedBy: " (").first ?? rest
        return n > 1 ? "\(first) and \(n - 1) more" : first
    }
}

private extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}
