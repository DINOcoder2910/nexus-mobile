import Foundation
import NexusCore

/// The pretend relay's rooms (hub/src/rooms.rs) for the UI tests: a deck of three pages Kyra shares, sealed with a room key that is
/// wrapped for this device alone, as her laptop would, so the real page opens real seals. She opens what is sent to her: after the
/// first change she changes the line under the title, and she answers the first comment. `-NexusTestSharedFilm`: a film of hers in the
/// list too, which he may comment on. `-NexusTestRelayOffline`: nobody answers.
@MainActor
final class MsgRoomsFake {
    static let room = "5d0c0ffee0ddba11"
    static let link = StudioRooms.Link(room: "5d0c0ffee0ddba11", secret: "kyrasharedthisdeckwithyou_-01234")
    private static let offline = ProcessInfo.processInfo.arguments.contains("-NexusTestRelayOffline")
    static let deck = """
    <!doctype html><html data-nx="1"><head data-nx="2"><style data-nx="3">.page{position:relative;width:1920px;height:1080px;overflow:hidden}\
    h1{position:absolute;left:120px;top:340px;margin:0;font:700 150px sans-serif}p{position:absolute;left:124px;top:560px;margin:0;font:400 64px sans-serif}</style></head><body data-nx="4">
    <section class="page" data-nx="5" data-name="Opening" data-w="1920" data-h="1080" data-secs="4" style="background:#0a6640"><h1 data-nx="6" data-name="Title" style="color:#fff">Winter show</h1><p data-nx="7" data-name="When" style="color:#d9efe4">Doors at seven</p></section>
    <section class="page" data-nx="8" data-name="The plan" data-w="1920" data-h="1080" data-secs="4" style="background:#e8b020"><h1 data-nx="9">The plan</h1><p data-nx="10">Two halves and a break</p></section>
    <section class="page" data-nx="11" data-name="Thanks" data-w="1920" data-h="1080" data-secs="4" style="background:#1d2650"><h1 data-nx="12" style="color:#fff">Thank you</h1><p data-nx="13" style="color:#fff">See you there</p></section>
    </body></html>
    """

    private let kyra: Data
    private let key = Data(repeating: 11, count: 32)
    private var seq = 0
    private var gen = 1
    private var hereN = 1
    private var ops: [JSONValue] = []
    private var ids: [String: Int] = [:]
    private var files: [String: Data] = [:]
    private var grant: JSONValue?
    private var filmGrant: JSONValue?
    private var changed = false
    private var answered = false
    /// what she opened, for the tests: "edit …", "note …"
    private(set) var heard: [String] = []

    init(kyra: Data) { self.kyra = kyra }

    private func shut(_ rest: String, _ v: JSONValue) -> JSONValue { .string(StudioRooms.shut(key, Self.room, rest, v) ?? "") }
    private func out(_ v: JSONValue) -> Data { Data(v.text.utf8) }
    private func no(_ status: Int, _ words: String) -> MessagesService.Failure {
        MessagesService.Failure(words: words, status: status, body: out(.object([("error", .string(words))])))
    }
    private func add(_ id: String, _ kind: String, account: String, device: String, _ body: JSONValue) {
        seq += 1
        ids[id] = seq
        ops.append(.object([("seq", .number(Double(seq))), ("id", .string(id)), ("dev", .string(device)), ("acct", .string(account)), ("kind", .string(kind)),
                            ("at", .number(Date().timeIntervalSince1970 * 1000)), ("body", body)]))
    }
    private func kyraDoes(_ kind: String, _ body: JSONValue) {
        let id = "kop\(seq + 1)"
        add(id, kind, account: "kyra", device: "kdev", shut("\(id)|kdev|\(kind)", body))
    }

    private func about(me: String, device: String, pub: String) -> JSONValue {
        if grant == nil, let g = StudioRooms.grant(room: Self.room, key: key, secret: kyra, device: "kdev", to: [(device, pub)]) {
            grant = g.setting("dev", .string("kdev")).setting("key", g["keys"]?[device]).setting("keys", nil)
        }
        let head: JSONValue = .object([("title", .string("Winter show")), ("kind", .string("slides")), ("by", .string("Kyra"))])
        let now: Double = Date().timeIntervalSince1970 * 1000
        let used: Double = now - 1_200_000
        let mine: JSONValue = grant ?? .null
        let members: JSONValue = .object([("kyra", .string("edit")), (me, .string("edit"))])
        var fields: [(String, JSONValue)] = [("id", .string(Self.room)), ("by", .string("kyra")), ("made", .number(used)), ("used", .number(used))]
        fields.append(("members", members))
        fields.append(("role", .string("edit")))
        fields.append(("head", shut("head", head)))
        fields.append(("grant", mine))
        fields.append(("seq", .number(Double(seq))))
        fields.append(("gen", .number(Double(gen))))
        fields.append(("missing", .array([])))
        fields.append(("guest", .bool(false)))
        fields.append(("guests", .array([])))
        fields.append(("link", .null))
        fields.append(("named", .null))
        fields.append(("here", .array([.string("kyra")])))
        return .object(fields)
    }

    private static let film = "f1100ffee0ddba11"
    private func aboutFilm(me: String, device: String, pub: String) -> JSONValue {
        let id: String = Self.film
        if filmGrant == nil, let g = StudioRooms.grant(room: id, key: key, secret: kyra, device: "kdev", to: [(device, pub)]) {
            filmGrant = g.setting("dev", .string("kdev")).setting("key", g["keys"]?[device]).setting("keys", nil)
        }
        let head: JSONValue = .object([("title", .string("Our summer film")), ("kind", .string("film")), ("by", .string("Kyra"))])
        let members: JSONValue = .object([("kyra", .string("edit")), (me, .string("suggest"))])
        return about(me: me, device: device, pub: pub).setting("id", .string(id)).setting("role", .string("suggest")).setting("members", members)
            .setting("head", .string(StudioRooms.shut(key, id, "head", head) ?? "")).setting("grant", filmGrant ?? .null).setting("here", .array([]))
    }

    private func number(_ path: String, _ name: String) -> Double {
        let items: [URLQueryItem] = URLComponents(string: "x:/" + path)?.queryItems ?? []
        return Double(items.first { $0.name == name }?.value ?? "") ?? 0
    }

    func handle(_ method: String, _ path: String, me: String, device: String, pub: String, body: Data?) async throws -> Data {
        if Self.offline { throw MessagesService.Failure(words: "The Messages server can't be reached (is the G14 on?).") }
        let route: String = path.split(separator: "?").first.map(String.init) ?? path
        if route.hasPrefix("room_file/") {
            let name: String = route.split(separator: "/").last.map(String.init) ?? ""
            if method == "POST" { files[name] = body ?? Data(); return out(.object([("ok", .bool(true))])) }
            guard let d = files[name] else { throw no(404, "not found") }
            return d
        }
        let b: JSONValue = body.flatMap { try? JSONValue.parse(String(decoding: $0, as: UTF8.self)) } ?? .null
        switch route {
        case "rooms":
            var all: [JSONValue] = [about(me: me, device: device, pub: pub)]
            if ProcessInfo.processInfo.arguments.contains("-NexusTestSharedFilm") { all.append(aboutFilm(me: me, device: device, pub: pub)) }
            return out(.object([("rooms", .array(all))]))
        case "room_open":
            guard b["room"]?.string == Self.room, b["auth"]?.string == Self.link.auth else {
                throw no(410, "This link doesn't open anything any more. Ask whoever sent it for a new one.")
            }
            return out(.object([("room", about(me: me, device: device, pub: pub)), ("wrap", .string(StudioRooms.wrap(link: Self.link, key: key) ?? ""))]))
        case "room_sync":
            return try await sync(path, me: me, device: device, pub: pub)
        case "room_send":
            return send(b, me: me, device: device)
        case "room_here", "room_snap", "room_grant":
            return out(.object([("ok", .bool(true))]))
        case "room_set":
            return out(about(me: me, device: device, pub: pub))
        default:
            throw no(404, "not found")
        }
    }

    private func sync(_ path: String, me: String, device: String, pub: String) async throws -> Data {
        let after: Double = number(path, "after")
        let until = Date().addingTimeInterval(number(path, "wait") / 1000)
        let whole: Bool = after > Double(seq)
        let p: Double = number(path, "p")
        while !whole && after >= Double(seq) && number(path, "gen") == Double(gen) && p >= Double(hereN) && Date() < until {
            try await Task.sleep(for: .milliseconds(100))
        }
        let from: Double = whole ? 0 : after
        var fresh: [JSONValue] = []
        for o in ops {
            let n: Double = o["seq"]?.number ?? 0
            if n > from { fresh.append(o) }
        }
        var fields: [(String, JSONValue)] = [("seq", .number(Double(seq))), ("gen", .number(Double(gen))), ("p", .number(Double(hereN)))]
        fields.append(("ops", .array(fresh)))
        if whole {
            let copy: JSONValue = .object([("html", .string(Self.deck)), ("notes", .array([])), ("suggests", .array([])), ("files", .object([]))])
            fields.append(("snap", .object([("seq", .number(0)), ("body", shut("snap|0", copy))])))
        }
        if number(path, "gen") != Double(gen) { fields.append(("room", about(me: me, device: device, pub: pub))) }
        if p < Double(hereN) {
            let spot: JSONValue = .object([("page", .string("5")), ("at", .array([.number(1300), .number(700)])), ("sel", .array([])), ("typing", .null), ("claude", .bool(false)), ("moving", .null)])
            fields.append(("here", .array([.object([("dev", .string("kdev")), ("acct", .string("kyra")), ("body", shut("here|kdev", spot))])])))
        }
        return out(.object(fields))
    }

    private func send(_ b: JSONValue, me: String, device: String) -> Data {
        var said: [(String, JSONValue)] = []
        for o in b["ops"]?.array ?? [] {
            let id = o["id"]?.string ?? ""
            let kind = o["kind"]?.string ?? ""
            if ids[id] == nil {
                add(id, kind, account: me, device: device, o["body"] ?? .null)
                // she opens it with the room's key: only what was sealed for this room, by this device, as this kind
                let words = StudioRooms.opened(key, Self.room, "\(id)|\(device)|\(kind)", o["body"]?.string ?? "")
                heard.append(kind + " " + String((words?.text ?? "doesn't open").prefix(600)))
                if let words { answer(kind, words) }
            }
            said.append((id, .number(Double(ids[id] ?? seq))))
        }
        return out(.object([("seqs", .object(said)), ("seq", .number(Double(seq))), ("since", .number(Double(seq))), ("size", .number(100))]))
    }

    private func answer(_ kind: String, _ body: JSONValue) {
        if kind == "edit", body["bits"] != nil, !changed {
            changed = true
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(900))
                let bit: JSONValue = .object([("k", .string("html")), ("id", .string("7")), ("was", .string("Doors at seven")), ("to", .string("Doors at eight"))])
                self.kyraDoes("edit", .object([("bits", .array([bit]))]))
            }
        }
        if kind == "note", body["note"]?.string == "add", let to = body["id"]?.string, !answered {
            answered = true
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(900))
                self.kyraDoes("note", .object([("note", .string("reply")), ("id", .string("kreply1")), ("to", .string(to)), ("text", .string("Yes, much better"))]))
            }
        }
    }
}
