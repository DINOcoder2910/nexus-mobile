import Foundation

/// Where a laptop's live remote listens (its device file's `pad`; the laptop's backend padremote.rs and docs/sync.md "The live
/// remote"): its Tailscale address, the port and this start's key. The iPad and iPhone connect there straight, so the touchpad
/// moves the pointer with no wait (round 3's Remote presses go through the hub, a second or two each).
public struct DevicePad: Equatable, Sendable {
    public var addrs: [String]
    public var port: Int
    public var key: String

    public init(addrs: [String], port: Int, key: String) {
        self.addrs = addrs
        self.port = port
        self.key = key
    }

    /// the `pad` block, or nil when it is missing or offers no Tailscale address
    public static func parse(_ any: Any?) -> DevicePad? {
        guard let o = any as? [String: Any], let port = (o["port"] as? NSNumber)?.intValue, port > 0, port < 65536,
              let key = o["key"] as? String, key.count >= 32 else { return nil }
        let all: [Any] = (o["addrs"] as? [Any]) ?? []
        var addrs: [String] = []
        for a in all {
            if let s = a as? String, PadRemote.tailnet(s) { addrs.append(s) }
        }
        if addrs.isEmpty { return nil }
        return DevicePad(addrs: addrs, port: port, key: key)
    }
}

/// One of the laptop's open windows, for the remote's Windows list.
public struct PadWindow: Equatable, Sendable, Identifiable {
    public var hwnd: Int64
    public var title: String
    public var app: String
    public var front: Bool
    public var id: Int64 { hwnd }

    public init(hwnd: Int64, title: String, app: String, front: Bool) {
        self.hwnd = hwnd
        self.title = title
        self.app = app
        self.front = front
    }
}

/// What the laptop says back.
public enum PadReply: Equatable, Sendable {
    /// after the key: the laptop's name
    case hi(String)
    /// its open windows
    case windows([PadWindow])
    /// a ping come back
    case pong(Int)
    /// whether a window came to the front
    case focused(Bool)

    public static func parse(_ line: String) -> PadReply? {
        guard let d = line.data(using: .utf8), let o = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] else { return nil }
        if let hi = o["hi"] as? [String: Any] { return .hi(hi["name"] as? String ?? "your laptop") }
        if let list = o["windows"] as? [[String: Any]] {
            var out: [PadWindow] = []
            for w in list {
                guard let h = (w["hwnd"] as? NSNumber)?.int64Value else { continue }
                let title = w["title"] as? String ?? ""
                if title.isEmpty { continue }
                out.append(PadWindow(hwnd: h, title: title, app: w["app"] as? String ?? "", front: (w["front"] as? Bool) ?? false))
            }
            return .windows(out)
        }
        if let z = (o["z"] as? NSNumber)?.intValue { return .pong(z) }
        if let f = o["focused"] as? Bool { return .focused(f) }
        return nil
    }
}

/// One of Nexus's places on the laptop, for the remote's Nexus keys.
public struct PadPlace: Equatable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var icon: String

    public init(_ id: String, _ name: String, _ icon: String) {
        self.id = id
        self.name = name
        self.icon = icon
    }
}

/// The lines the phone sends, one JSON object each (the laptop's padremote.rs `parse` reads them).
public enum PadRemote {
    /// the laptop's places the remote opens (padremote.rs PLACES), with their names and symbols
    public static let places: [PadPlace] = [
        PadPlace("home", "Home", "house"), PadPlace("today", "Today", "sun.max"), PadPlace("planner", "Planner", "calendar.day.timeline.left"),
        PadPlace("tasks", "Tasks", "checklist"), PadPlace("calendar", "Calendar", "calendar"), PadPlace("brain", "Brain", "brain"),
        PadPlace("ideas", "Roadmap", "lightbulb"), PadPlace("inbox", "Inbox", "tray"), PadPlace("recordings", "Recordings", "mic"),
        PadPlace("drop", "Drop", "paperplane"), PadPlace("mail", "Mail", "envelope"), PadPlace("messages", "Messages", "bubble.left.and.bubble.right"),
        PadPlace("time", "Time", "clock"), PadPlace("notices", "Notifications", "bell"),
    ]

    /// Tailscale's addresses (100.64.0.0/10): the only ones the remote connects to
    public static func tailnet(_ ip: String) -> Bool {
        let parts = ip.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 4 else { return false }
        var n: [Int] = []
        for p in parts {
            guard let v = Int(p), v >= 0, v <= 255 else { return false }
            n.append(v)
        }
        return n[0] == 100 && n[1] >= 64 && n[1] < 128
    }

    static func line(_ o: [String: Any]) -> String {
        guard let d = try? JSONSerialization.data(withJSONObject: o, options: [.sortedKeys]), let s = String(data: d, encoding: .utf8) else { return "" }
        return s + "\n"
    }

    public static func hello(key: String, from: String) -> String { line(["hello": key, "from": from]) }
    /// the pointer moves by this many pixels
    public static func move(_ dx: Int, _ dy: Int) -> String { line(["m": [dx, dy]]) }
    /// the wheel, in wheel units (120 a notch), down and right positive
    public static func scroll(_ dx: Int, _ dy: Int) -> String { line(["w": [dx, dy]]) }
    /// a click (0 left, 2 right), or a double click
    public static func click(_ b: Int, times: Int) -> String { times == 2 ? line(["c": b, "n": 2]) : line(["c": b]) }
    /// a button held down or let go (dragging)
    public static func button(_ b: Int, down: Bool) -> String { line(["b": b, "down": down]) }
    /// a key with modifiers: "ctrl+k", "alt+tab", "esc", "volup"
    public static func keys(_ combo: String) -> String { line(["k": combo]) }
    /// words typed there as they are
    public static func text(_ t: String) -> String { line(["t": t]) }
    /// one of round 3's presses (next, prev, play, up, down, today, home, calendar)
    public static func action(_ a: String) -> String { line(["a": a]) }
    /// open one of Nexus's places there
    public static func go(_ place: String) -> String { line(["go": place]) }
    /// ask for the open windows
    public static func windows() -> String { line(["lw": 1]) }
    /// bring a window to the front
    public static func focus(_ hwnd: Int64) -> String { line(["fw": NSNumber(value: hwnd)]) }
    /// lock the laptop
    public static func lock() -> String { line(["sys": "lock"]) }
    public static func ping(_ z: Int) -> String { line(["z": z]) }
}

/// The finger's movement on the touchpad as the pointer's: a quick stroke goes further than a slow one (as on a laptop's own
/// touchpad), and the fractions left over are kept, so a slow finger still moves the pointer a pixel at a time.
public struct PadMotion: Sendable {
    public var speed: Double
    private var restX: Double = 0
    private var restY: Double = 0

    public init(speed: Double = 1.5) { self.speed = speed }

    public mutating func step(_ dx: Double, _ dy: Double) -> (x: Int, y: Int) {
        let v: Double = (dx * dx + dy * dy).squareRoot()
        let gain: Double = speed * min(3.0, 1.0 + v / 14.0)
        restX += dx * gain
        restY += dy * gain
        let ix = Int(restX.rounded(.towardZero))
        let iy = Int(restY.rounded(.towardZero))
        restX -= Double(ix)
        restY -= Double(iy)
        return (ix, iy)
    }
}
