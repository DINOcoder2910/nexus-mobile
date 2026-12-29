import Foundation

/// The words of a find, each of which has to be in `hay` (lowercased already).
private func holds(_ hay: String, _ find: String) -> Bool {
    find.lowercased().split(whereSeparator: \.isWhitespace).allSatisfy { hay.contains($0) }
}
private func strings(_ v: JSONValue?) -> [String] { (v?.array ?? []).compactMap(\.string) }

/// The devices in the maps' words.
public enum MapDevice {
    public static let names: [String: String] = ["laptop": "Laptop", "ipad": "iPad", "iphone": "iPhone"]
    public static let order = ["laptop", "ipad", "iphone"]
    public static func words(_ devices: [String]) -> String { order.filter(devices.contains).compactMap { names[$0] }.joined(separator: ", ") }
}

/// How Nexus works › Flow map (the laptop's desktop/src/screens/FlowMap.tsx, the same rules): every way something new gets in, what it
/// makes, where it lands, and what could merge or go. The data is the laptop's docs/flowmap.json.
public struct FlowMap: Sendable {
    public struct Way: Identifiable, Sendable {
        public let id: String, group: String, devices: [String], name: String, reach: String, makes: String, lands: String, ai: String
        public let undo: Bool
        let inbox: String
        let hay: String

        public var alwaysInbox: Bool { inbox.hasPrefix("always") }
        /// a task from it can end in the Inbox: always, or when its words place it nowhere
        public var reachesInbox: Bool { alwaysInbox || inbox.hasPrefix("fallback") }
        public var inboxWords: String {
            if alwaysInbox { return inbox == "always" ? "Always to the Inbox" : "Inbox: \(inbox)" }
            return reachesInbox ? "Inbox if unplaced" : "Never"
        }
    }
    public struct Idea: Identifiable, Sendable {
        public let id: String, n: Int, kind: String, title: String, now: String, change: String, why: String, status: String
        public let ways: [String]
        public let roadmap: String?
        public let small: Bool

        public var kindWords: String { ["merge": "Merge", "remove": "Remove", "rework": "Rework", "fix": "Fix", "keep": "Keep as is"][kind] ?? kind }
        /// "a bigger change, 12 ways"
        public var sizeWords: String { "\(small ? "small" : "a bigger change"), \(ways.count) \(ways.count == 1 ? "way" : "ways")" }
    }
    public enum Show: String, CaseIterable, Sendable {
        case all, inbox, ai, noUndo
        public var name: String {
            switch self {
            case .all: return "Everything"
            case .inbox: return "Can end in the Inbox"
            case .ai: return "Claude decides"
            case .noUndo: return "No Undo"
            }
        }
        func keeps(_ w: Way) -> Bool {
            switch self {
            case .all: return true
            case .inbox: return w.reachesInbox
            case .ai: return !w.ai.isEmpty
            case .noUndo: return !w.undo
            }
        }
    }
    public struct Group: Identifiable, Sendable {
        public let name: String
        public let ways: [Way]
        public var id: String { name }
    }

    public let groups: [String]
    public let ways: [Way]
    public let ideas: [Idea]
    /// Is the Inbox dead: the answer, what always lands there, and what does when nothing places it
    public let verdict: String, always: String, fallback: String

    public init(_ text: String) {
        let v = try? JSONValue.parse(text)
        groups = strings(v?["groups"])
        ways = (v?["ways"]?.array ?? []).compactMap { w in
            guard let id = w["id"]?.string, let name = w["name"]?.string else { return nil }
            let said = { (k: String) in w[k]?.string ?? "" }
            let hay = [name, said("reach"), said("makes"), said("lands"), said("ai"), said("group")].joined(separator: " ").lowercased()
            return Way(id: id, group: said("group"), devices: strings(w["devices"]), name: name, reach: said("reach"), makes: said("makes"),
                       lands: said("lands"), ai: said("ai"), undo: w["undo"]?.bool == true, inbox: w["inbox"]?.string ?? "never", hay: hay)
        }
        ideas = (v?["proposals"]?.array ?? []).compactMap { p in
            guard let id = p["id"]?.string, let title = p["title"]?.string else { return nil }
            let said = { (k: String) in p[k]?.string ?? "" }
            return Idea(id: id, n: Int(p["n"]?.number ?? 0), kind: said("kind"), title: title, now: said("now"), change: said("change"),
                        why: said("why"), status: p["status"]?.string ?? "proposed", ways: strings(p["ways"]), roadmap: p["roadmap"]?.string,
                        small: p["size"]?.string == "small")
        }
        verdict = v?["inbox"]?["verdict"]?.string ?? ""
        always = v?["inbox"]?["always"]?.string ?? ""
        fallback = v?["inbox"]?["fallback"]?.string ?? ""
    }

    /// The ways he asked for, under their kind's name; `device` "" is every one. A kind with none is left out.
    public func shown(device: String = "", show: Show = .all, find: String = "") -> [Group] {
        let kept = ways.filter { (device.isEmpty || $0.devices.contains(device)) && show.keeps($0) && holds($0.hay, find) }
        return groups.compactMap { g in
            let list = kept.filter { $0.group == g }
            return list.isEmpty ? nil : Group(name: g, ways: list)
        }
    }
    public func count(device: String = "", show: Show = .all) -> Int { shown(device: device, show: show).reduce(0) { $0 + $1.ways.count } }

    /// a suggestion's status (MapStatus.live) as he reads it
    public static func statusWords(_ s: String) -> String {
        ["proposed": "Waiting on your pick", "approved": "OK’d", "doing": "Being built", "done": "Done", "declined": "Not doing"][s] ?? s.capitalized
    }
}

/// How Nexus works › View map (the laptop's desktop/src/screens/ViewMap.tsx, the same rules): every screen on each device with the
/// presses to it, where its buttons lead, and where things could move. The iPad's and iPhone's half is tools/viewmap/gen.mjs's
/// viewmap.json, the laptop's and the suggestions viewmap-laptop.json.
public struct ViewMap: Sendable {
    public struct Link: Sendable, Equatable {
        public let to: String
        /// the button's words, "" when it has none he would see
        public let label: String
    }
    public struct Screen: Identifiable, Sendable {
        public let id: String, label: String, group: String
        /// the way in from the sidebar or tab bar, a press each; empty when no button leads to it
        public let how: [String]
        public let presses: Int?
        /// found by its name (Go anywhere, Ctrl K)
        public let quick: Bool
        public let cards: [String], settings: [String], tabs: [String]
        public let links: [Link]
        public let from: [String]
        let hay: String

        public var deep: Bool { (presses ?? 0) >= 3 }
        public var pressWords: String {
            guard let presses else { return "no button" }
            return presses == 0 ? "always there" : presses == 1 ? "1 press" : "\(presses) presses"
        }
    }
    public struct Idea: Identifiable, Sendable {
        public let id: String, title: String, now: String, move: String, why: String, status: String
        public let devices: [String]
        public let screens: [String]
        public let roadmap: String?
        public let small: Bool
        /// where its move is in already: the laptop's as its build read it, the iPad's and iPhone's from this build's own maps
        public let on: [String: Bool]
    }
    public enum Show: String, CaseIterable, Sendable {
        case all, deep, settings, noButton
        public var name: String {
            switch self {
            case .all: return "Everything"
            case .deep: return "3 presses or more"
            case .settings: return "In Settings"
            case .noButton: return "No button to it"
            }
        }
        func keeps(_ s: Screen) -> Bool {
            switch self {
            case .all: return true
            case .deep: return s.deep
            case .settings: return s.group == "Settings"
            case .noButton: return s.presses == nil
            }
        }
    }
    public struct Group: Identifiable, Sendable {
        public let id: String
        public let screens: [Screen]
        public var name: String { id == "Sidebar, bottom" ? "Sidebar, at the bottom" : id }
    }

    static let order = ["Everywhere", "Sidebar", "Tab bar", "Go", "Inbox", "More", "Sidebar, under More", "Sidebar foot", "Sidebar, bottom", "A class",
                        "Study tools", "Settings", "No sidebar row", "Opened from a page", "Opened over a page", "Your files"]

    private let screens: [String: [Screen]]
    public let ideas: [Idea]

    /// `mobile`: viewmap.json, `laptop`: viewmap-laptop.json
    public init(mobile: String, laptop: String) {
        let m = try? JSONValue.parse(mobile), l = try? JSONValue.parse(laptop)
        let all = ["ipad": Self.read(m?["ipad"]), "iphone": Self.read(m?["iphone"]), "laptop": Self.read(l?["laptop"])]
        screens = all
        ideas = (l?["proposals"]?.array ?? []).compactMap { p in
            guard let id = p["id"]?.string, let title = p["title"]?.string else { return nil }
            let said = { (k: String) in p[k]?.string ?? "" }
            var on: [String: Bool] = [:]
            if let b = p["on"]?["laptop"]?.bool { on["laptop"] = b }
            for d in ["ipad", "iphone"] {
                guard let proof = p["landed"]?[d] else { continue }
                let screen = proof["screen"]?.string, how = proof["how"]?.string
                on[d] = all[d]?.contains { (screen == nil || $0.id == screen) && (how == nil || $0.how.joined(separator: " › ") == how) } == true
            }
            return Idea(id: id, title: title, now: said("now"), move: said("move"), why: said("why"), status: p["status"]?.string ?? "proposed",
                        devices: strings(p["devices"]), screens: strings(p["screens"]), roadmap: p["roadmap"]?.string,
                        small: p["size"]?.string == "small", on: on)
        }
    }

    private static func read(_ v: JSONValue?) -> [Screen] {
        (v?["screens"]?.array ?? []).compactMap { s in
            guard let id = s["id"]?.string, let label = s["label"]?.string else { return nil }
            let how = strings(s["how"]), cards = strings(s["cards"]), settings = strings(s["settings"]), tabs = strings(s["tabs"])
            let links = shownLinks((s["links"]?.array ?? []).compactMap { l in l["to"]?.string.map { Link(to: $0, label: l["label"]?.string ?? "") } })
            let hay = ([label] + how + tabs + cards + settings + links.map(\.label)).joined(separator: " ").lowercased()
            return Screen(id: id, label: label, group: s["group"]?.string ?? "", how: how, presses: s["presses"]?.number.map { Int($0) },
                          quick: s["ctrlK"]?.bool == true || s["goAnywhere"]?.bool == true, cards: cards, settings: settings, tabs: tabs,
                          links: links, from: strings(s["from"]), hay: hay)
        }
    }

    /// A test id isn't words he would see ("(home-pin)"): dropped, and a link with no words to a screen that is listed already goes.
    static func shownLinks(_ links: [Link]) -> [Link] {
        let named = links.map { Link(to: $0.to, label: $0.label.hasPrefix("(") ? "" : $0.label) }
        return named.enumerated().filter { i, l in
            !l.label.isEmpty || !named.enumerated().contains { j, m in m.to == l.to && (!m.label.isEmpty || j < i) }
        }.map(\.element)
    }

    public func screens(_ device: String) -> [Screen] { screens[device] ?? [] }
    public func screen(_ id: String, _ device: String) -> Screen? { screens(device).first { $0.id == id } }
    /// the devices whose map has it
    public func devices(of id: String) -> [String] { MapDevice.order.filter { screen(id, $0) != nil } }
    /// the first device whose map has one of a suggestion's screens, this one before the others, and that screen
    public func place(of idea: Idea, from device: String) -> (device: String, screen: String)? {
        for d in [device] + MapDevice.order.filter({ $0 != device }) where idea.devices.contains(d) {
            if let id = idea.screens.first(where: { screen($0, d) != nil }) { return (d, id) }
        }
        return nil
    }

    public func shown(_ device: String, show: Show = .all, find: String = "") -> [Group] {
        let kept = screens(device).filter { show.keeps($0) && holds($0.hay, find) }
        let rank = { (g: String) in Self.order.firstIndex(of: g) ?? Self.order.count }
        return Dictionary(grouping: kept, by: \.group).map { Group(id: $0.key, screens: $0.value) }
            .sorted { (rank($0.id), $0.id) < (rank($1.id), $1.id) }
    }
    public func count(_ device: String, _ show: Show) -> Int { screens(device).reduce(0) { $0 + (show.keeps($1) ? 1 : 0) } }

    /// "1 always there · 24 one press · 61 two · 44 three or more · 12 with no button", what there is none of left out
    public func summary(_ device: String) -> String {
        let list = screens(device)
        let of = { (f: (Screen) -> Bool) in list.reduce(0) { $0 + (f($1) ? 1 : 0) } }
        let counts: [(Int, String)] = [(of { $0.presses == 0 }, "always there"), (of { $0.presses == 1 }, "one press"), (of { $0.presses == 2 }, "two"),
                                       (of { $0.deep }, "three or more"), (of { $0.presses == nil }, "with no button")]
        return counts.filter { $0.0 > 0 }.map { "\($0.0) \($0.1)" }.joined(separator: " · ")
    }

    /// Where a suggestion stands: `status` is its Roadmap row's (MapStatus.live), and while that says on the way, the code's own word:
    /// Done, or "On the Laptop · iPad in the next update".
    public static func statusWords(_ p: Idea, status: String) -> String {
        if status == "doing" || status == "approved" {
            let known = p.devices.filter { p.on[$0] != nil }
            let names = { (there: Bool) in known.filter { p.on[$0] == there }.map { MapDevice.names[$0] ?? $0 }.joined(separator: " and ") }
            if !known.isEmpty && names(false).isEmpty { return "Done" }
            if !names(true).isEmpty { return "On the \(names(true)) · \(names(false)) in the next update" }
        }
        return ["proposed": "Waiting on your OK", "approved": "OK’d", "doing": "Being built", "done": "Done", "declined": "Not doing"][status] ?? status
    }
}
