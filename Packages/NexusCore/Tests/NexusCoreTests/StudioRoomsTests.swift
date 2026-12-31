import XCTest
@testable import NexusCore

/// A shared design's room, against what the laptop's own code sealed (the vectors are from nexus core/src/msgcrypto.rs `seal` and
/// `seal_in`, with desktop/backend/src/msg/room.rs's words around them): devices a1 (key 7s) and b1 (9s), the room's key 5s.
final class StudioRoomsTests: XCTestCase {
    private let room = "00aa11bb22cc33dd"
    private let secret = "abcdefghijklmnopqrstuvwxyz-_0123"
    private let a = Data(repeating: 7, count: 32)
    private let b = Data(repeating: 9, count: 32)
    private let k = Data(repeating: 5, count: 32)
    private let head = "0OB9tUiYV7P/CKzVje8rE6rXpcbngXmsCLS9XUbYwDP80cHYEJlsrSLtlVk8Bv1o4QDKVRbHPDaaSGcgwZgaRCQ5nYG7spgnrYc0MhW2"
    private let kept = "HM2kHI11PgkYt3cKByM+FcQ71QVzy/Hfb331372ZzXQDvdNDtPSoTDwVDDyKhvycGllXkcFxp14zb2RhD/Y="
    private let wrap = "o2THE3EpY5f+T7zPQ5izZWa34HIDoMfVJL1sPmmN9xMknAPkgvPMJc4nhyMwGwHzdk2lo8fD3MziWAjtdEtTqhPpBcHEEuyIzZo="

    private func grant() -> JSONValue {
        .object([("dev", .string("a1")), ("id", .string("g1")), ("body", .string("83BE6Da0XLXaDHMr0zsku+i6Z3yPMdka8l66IceSBuObe0oUhEjLox8eahhayoPc2DXCw+qSi7tWTuUc")),
                 ("key", .string("kP+u31fVi/4+Qh9IOrjhp5EDrNPiIjwq9Y5XAg6IMjAonUtmIO5G6JHDsBZUDi48D7DrkMuKITbgXuk9"))])
    }

    func testTheKeyTheLaptopGaveOpensHereAndOnlyHere() throws {
        let pub = try MsgCrypto.publicOf(a)
        XCTAssertEqual(StudioRooms.key(room: room, grant: grant(), secret: b, device: "b1", pub: { $0 == "a1" ? pub : nil }), k)
        // another device, another room, a sender this device doesn't know or knows by another key
        XCTAssertNil(StudioRooms.key(room: room, grant: grant(), secret: a, device: "b1", pub: { _ in pub }))
        XCTAssertNil(StudioRooms.key(room: "00aa11bb22cc33de", grant: grant(), secret: b, device: "b1", pub: { _ in pub }))
        XCTAssertNil(StudioRooms.key(room: room, grant: grant(), secret: b, device: "b1", pub: { _ in nil }))
        let other = try MsgCrypto.publicOf(b)
        XCTAssertNil(StudioRooms.key(room: room, grant: grant(), secret: b, device: "b1", pub: { _ in other }))
        XCTAssertNil(StudioRooms.key(room: room, grant: .null, secret: b, device: "b1", pub: { _ in pub }))
    }

    func testTheKeyIsGivenOnToADeviceWithoutOne() throws {
        let made = StudioRooms.grant(room: room, key: k, secret: b, device: "b1", to: [("c1", try MsgCrypto.publicOf(a))])
        let g = try XCTUnwrap(made)
        // (the relay hands a device its own wrap as `key`, and says who gave it)
        let one = g.setting("dev", .string("b1")).setting("key", g["keys"]?["c1"])
        let pub = try MsgCrypto.publicOf(b)
        XCTAssertEqual(StudioRooms.key(room: room, grant: one, secret: a, device: "c1", pub: { _ in pub }), k)
        XCTAssertNil(StudioRooms.grant(room: room, key: k, secret: b, device: "b1", to: []))
    }

    func testALinkIsTakenApartAndOpensTheKey() throws {
        let url = "https://nexus.halfsoldered.com/design#\(room).\(secret)"
        let l = try XCTUnwrap(StudioRooms.link(url))
        XCTAssertEqual(l.room, room)
        XCTAssertEqual(l.url, url)
        XCTAssertEqual(l.auth, "e24f4e7e2d3235cd5abe5035ff92492e85ef7a6e77a2a39958cc867d0fd27e23")
        XCTAssertEqual(StudioRooms.key(link: l, wrap: wrap), k)
        XCTAssertNil(StudioRooms.key(link: l, wrap: kept), "sealed with another key")
        XCTAssertEqual(StudioRooms.link("nexus://design#\(room).\(secret)"), l)
        XCTAssertEqual(StudioRooms.link("https://nexus.halfsoldered.com/design/#\(room).\(secret)"), l)
        for no in ["https://nexus.halfsoldered.com/design", "https://nexus.halfsoldered.com/guide#\(room).\(secret)", "https://nexus.halfsoldered.com.evil.com/design#\(room).\(secret)",
                   "https://evil.com/design#\(room).\(secret)", "http://nexus.halfsoldered.com/design#\(room).\(secret)", url + "x", "https://nexus.halfsoldered.com/design#\(room.uppercased()).\(secret)"] {
            XCTAssertNil(StudioRooms.link(no), no)
        }
        XCTAssertEqual(StudioRooms.pasted("  \(room).\(secret)\n"), l)
        XCTAssertEqual(StudioRooms.pasted("Have a look: \(url). It is nearly done"), l)
        XCTAssertNil(StudioRooms.pasted("https://evil.com/design#\(room).\(secret)"))
        XCTAssertEqual(StudioRooms.found(in: "not https://evil.com/design#\(room).\(secret) but\n\(url)"), l)
        XCTAssertNil(StudioRooms.found(in: "no link here /design#"))
        // a task's From, and nexus:// from outside
        XCTAssertEqual(NexusLinkTarget.read("nexus://design#\(room).\(secret)"), .design(link: "\(room).\(secret)"))
        XCTAssertNil(NexusLinkTarget.read("nexus://design#nothing"))
    }

    func testARoomIsReadInWords() {
        let v: JSONValue = .object([("rooms", .array([
            .object([("id", .string(room)), ("by", .string("ali")), ("used", .number(1000)), ("role", .string("edit")), ("members", .object([("ali", .string("edit")), ("me", .string("edit"))])),
                     ("head", .string(head)), ("grant", grant()), ("missing", .array([.string("z9")])), ("here", .array([.string("me"), .string("ali")])), ("link", .null)]),
            .object([("id", .string("not a room"))]),
        ]))])
        let l = StudioRooms.rooms(v, keys: [room: k], me: "me", name: { _ in nil })
        XCTAssertEqual(l.count, 1)
        XCTAssertEqual(l[0].title, "Winter show")
        XCTAssertEqual(l[0].kind, .deck)
        XCTAssertEqual(l[0].may, "you can edit")
        XCTAssertEqual(l[0].byName, "Ali", "someone who isn't in his Messages is called what the design says")
        XCTAssertEqual(l[0].here, ["Someone"], "not himself")
        XCTAssertEqual(l[0].missing, ["z9"])
        XCTAssertEqual(l[0].members, ["ali", "me"])
        XCTAssertFalse(l[0].mine)
        XCTAssertNil(l[0].link)
        // no key yet: it is there, without its title
        let blind = StudioRooms.rooms(v, keys: [:], me: "me", name: { $0 == "ali" ? "Ali K" : nil })
        XCTAssertNil(blind[0].title)
        XCTAssertFalse(blind[0].hasKey)
        XCTAssertEqual(blind[0].byName, "Ali K")
        // his own has its link
        let own = v["rooms"]?.array?[0].setting("link", .object([("access", .string("people")), ("kept", .string(kept))])) ?? .null
        let r = StudioRooms.room(own, key: k, me: "ali", name: { _ in nil })
        XCTAssertTrue(r.mine)
        XCTAssertEqual(r.link, "https://nexus.halfsoldered.com/design#\(room).\(secret)")
    }

    func testAFilmsRoomSaysSo() {
        func read(_ kind: String?, _ role: String) -> StudioRooms.Room {
            var h: [(String, JSONValue)] = [("title", .string("Summer"))]
            if let kind { h.append(("kind", .string(kind))) }
            let v: JSONValue = .object([("id", .string(room)), ("role", .string(role)), ("head", .string(StudioRooms.shut(k, room, "head", .object(h)) ?? ""))])
            return StudioRooms.room(v, key: k, me: "me", name: { _ in nil })
        }
        let film = read("film", "suggest")
        XCTAssertEqual(film.kind, .film)
        XCTAssertEqual(film.title, "Summer")
        XCTAssertEqual(film.may, "you can comment")
        XCTAssertEqual(read("film", "view").may, "you can watch")
        XCTAssertEqual(read("design", "suggest").may, "you can suggest")
        XCTAssertEqual(read("slides", "view").kind, .deck)
        XCTAssertEqual(read("hologram", "view").kind, .design, "a kind this app doesn't know is as it was")
        XCTAssertEqual(read(nil, "view").kind, .design)
        // from the relay's answer to a link, and with another key
        let head: String = StudioRooms.shut(k, room, "head", .object([("kind", .string("film"))])) ?? ""
        XCTAssertEqual(StudioRooms.kind(room: room, head: head, key: k), .film)
        XCTAssertNil(StudioRooms.kind(room: room, head: head, key: Data(repeating: 1, count: 32)))
    }

    func testThePageAsksOnlyForItsOwnRoom() {
        let h = String(repeating: "ab", count: 32)
        func may(_ m: String, _ p: String, _ body: String? = nil, signed: Bool = true) -> Bool { StudioRooms.mayAsk(m, p, room: room, bodyRoom: body, signed: signed) }
        XCTAssertTrue(may("GET", "room_sync?room=\(room)&after=9007199254740991&gen=0&p=3&wait=25000"))
        XCTAssertTrue(may("POST", "room_send", room))
        XCTAssertTrue(may("POST", "room_here", room))
        XCTAssertTrue(may("POST", "room_snap", room))
        XCTAssertTrue(may("POST", "room_set", room))
        XCTAssertTrue(may("POST", "room_open", room))
        XCTAssertTrue(may("GET", "room_file/\(room)/\(h)"))
        XCTAssertTrue(may("POST", "room_file/\(room)/\(h)"))
        XCTAssertTrue(may("POST", "room_leave", nil, signed: false))
        XCTAssertFalse(may("POST", "room_leave", nil), "that would be this device's own sign-in")
        XCTAssertTrue(may("POST", "room_end", room))
        XCTAssertFalse(may("POST", "room_end", "00aa11bb22cc33de"))
        XCTAssertFalse(may("POST", "room_end", room, signed: false))
        XCTAssertTrue(may("GET", "people"))
        XCTAssertFalse(may("POST", "people", room))
        XCTAssertFalse(may("GET", "people", signed: false))
        // another room, the rest of Messages, and ways round
        let other = "00aa11bb22cc33de"
        XCTAssertFalse(may("GET", "room_sync?room=\(other)&after=0"))
        XCTAssertFalse(may("GET", "room_sync?room=\(room)&room=\(other)"))
        XCTAssertFalse(may("GET", "room_sync?after=0"))
        XCTAssertFalse(may("POST", "room_send", other))
        XCTAssertFalse(may("POST", "room_send"))
        XCTAssertFalse(may("GET", "room_file/\(other)/\(h)"))
        XCTAssertFalse(may("GET", "room_file/\(room)/../people"))
        XCTAssertFalse(may("GET", "room_file/\(room)/%2e%2e"))
        for p in ["convs", "sync?after=0", "send", "invite", "room_grant", "rooms", "room", "../room_send", "room_send?x=1", "room_send#", "//evil.com/room_send"] {
            XCTAssertFalse(may("POST", p, room), p)
            XCTAssertFalse(may("GET", p, room), p)
        }
    }

    func testPatienceAndFileNames() {
        XCTAssertEqual(StudioRooms.patience(ms: 40_000), 40)
        XCTAssertEqual(StudioRooms.patience(ms: 9e9), 900)
        XCTAssertEqual(StudioRooms.patience(ms: nil), 20)
        XCTAssertEqual(StudioRooms.fileName("exports/Winter show.pdf"), "Winter show.pdf")
        XCTAssertEqual(StudioRooms.fileName("../..\\.hidden"), "hidden")
        XCTAssertEqual(StudioRooms.fileName("  "), "Design")
    }
}
