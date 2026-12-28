import CryptoKit
import Foundation
import XCTest
@testable import NexusCore

/// A press on a paired iPad (nexus docs/access.md) against Fixtures/shared/press.json, which a third implementation wrote: what this device
/// makes is the same bytes, and only the paired laptop's own answer counts. The keys there are throwaway ones.
final class ClientsPressTests: XCTestCase {
    private var c: JSONValue = .null
    private func key(_ k: String) -> Data { Data(base64Encoded: c["keys"]?[k]?.string ?? "") ?? Data() }
    private var laptop: ClientPress.Laptop { .init(boxPub: key("boxPub"), signPub: key("signPub")) }
    private let zone = TimeZone(secondsFromGMT: 19_800)!
    private let now = Clients.date("2026-12-24T10:05:00+05:30")!

    override func setUpWithError() throws {
        let url = try XCTUnwrap(Bundle.module.url(forResource: "Fixtures", withExtension: nil)).appendingPathComponent("shared/press.json")
        c = try JSONValue.parse(String(contentsOf: url, encoding: .utf8))
    }

    /// What the laptop reads in an ask.
    private func open(_ text: String, id: String) throws -> (payload: String, sig: Data) {
        let f = try JSONValue.parse(text), epk = Data(base64Encoded: f["epk"]!.string!)!, box = Data(base64Encoded: f["box"]!.string!)!
        let mine = try Curve25519.KeyAgreement.PrivateKey(rawRepresentation: key("box"))
        let k = try mine.sharedSecretFromKeyAgreement(with: .init(rawRepresentation: epk))
            .hkdfDerivedSymmetricKey(using: SHA256.self, salt: epk + key("boxPub"), sharedInfo: Data("nexus-press/ask".utf8), outputByteCount: 32)
        let sealed = try ChaChaPoly.SealedBox(nonce: .init(data: Data(count: 12)), ciphertext: box.dropLast(16), tag: box.suffix(16))
        let inside = try ChaChaPoly.open(sealed, using: k, authenticating: Data("\(f["laptop"]!.string!)\n\(f["device"]!.string!)\n\(id)".utf8))
        let v = try JSONValue.parse(String(decoding: inside, as: UTF8.self))
        return (v["payload"]!.string!, Data(base64Encoded: v["sig"]!.string!)!)
    }

    func testTheLaptopsQrAndTheNamesMadeOfKeys() throws {
        let s = try ClientPress.scan(c["qr"]!.string! + "\n")
        XCTAssertEqual(s.laptop, laptop)
        XCTAssertEqual(s.secret, key("secret"))
        XCTAssertEqual(s.laptop.id, c["laptop"]?.string)
        XCTAssertEqual(ClientPress.device(key("devicePub")), c["device"]?.string)
        XCTAssertThrowsError(try ClientPress.scan("https://example.com"))
        XCTAssertThrowsError(try ClientPress.scan(String(c["qr"]!.string!.dropLast(4))))
        XCTAssertThrowsError(try ClientPress.scan(c["qr"]!.string!.replacingOccurrences(of: ":1:", with: ":2:"))) { XCTAssertTrue($0.localizedDescription.contains("newer")) }
    }

    func testPairingIsTheSameFile() throws {
        let want = try XCTUnwrap(c["pairs"]?.array?.first)
        let w = ClientPress.pair(try ClientPress.scan(c["qr"]!.string!), key: key("devicePub"), name: " Asha's iPad ", phone: false, now: Clients.date("2026-12-24T10:00:00+05:30")!, zone: zone)
        XCTAssertEqual(w.path, "clients/_press/pair/\(c["device"]!.string!).json")
        XCTAssertEqual(try JSONValue.parse(w.text), want["file"])
    }

    func testEveryAskTheLaptopTakesIsMadeTheSame() throws {
        var seen: [String] = []
        let work = "w-1766540000000-aabbcc", commit = String(repeating: "3f", count: 20)
        for x in c["asks"]?.array ?? [] where x["ephemeral"]?.string != nil {
            let name = x["name"]!.string!, id = x["id"]!.string!, payload = x["payload"]!.string!
            let args = try XCTUnwrap(try JSONValue.parse(payload)["args"])
            let act: ClientPress.Act
            switch name {
            case "end someone's access": act = .end(person: "ravi", rev: 2)
            case "let someone in": act = .set(person: "p-0b", version: "everyday", changes: [:], needs: ["charts": "files"], rev: 0)
            case "make a code":
                var i = ClientPress.NewInvite(name: "Ravi", version: "full", changes: ["charts": .hide], needs: ["files": "notes"], uses: 1, until: nil, person: "ravi")
                (i.id, i.token, i.code) = (args["id"]!.string!, args["token"]!.string!, args["code"]!.string!)
                act = .invite(i)
            case "send a reply": act = .send(person: "ravi", text: "It is in the next version.\nThank you!", draft: "1766550000000-0a1b2c")
            case "ship a fix as it was seen": act = .work(id: work, .ship, text: nil, state: .ready, commit: commit)
            case "ask for a change to a fix": act = .work(id: work, .more, text: "Make the title bigger", state: .ready, commit: commit)
            case "start one nobody has begun": act = .work(id: work, .fix, text: "only a change has words", state: .asked, commit: nil)
            case "send a fix to try": act = .tryout(id: work, commit: commit, who: ["ravi"], title: "Bigger charts", note: "")
            case "end a try-out": act = .tryoutEnd(id: work)
            case "send a ready version": act = .update(version: "1.4.0", files: [.windows: String(repeating: "b", count: 64), .macos: String(repeating: "a", count: 64)], who: ["*"], title: "Charts", note: "Charts open faster.")
            case "offer a sent version to more people": act = .offer(version: "1.4.0", .macos, sha256: String(repeating: "a", count: 64), who: ["ravi"])
            case "stop offering a version": act = .stop(version: "1.4.0", .macos)
            case "put a request on the board": act = .post(work: work, post: nil, title: "Bigger charts", text: "Charts that fill the page.", note: "Planned for January")
            case "take a post off the board": act = .drop(post: "1766550000000-0a1b2c")
            case "post news": act = .news(title: "Charts are here", text: "Open any table and press Chart.", draft: true)
            default: XCTFail("no such ask here: \(name)"); continue
            }
            // the words are the same but for the id, which each ask makes itself
            let made = ClientPress.Ask(act, client: "northgate", laptop: laptop, device: c["device"]!.string!, now: now, zone: zone)
            XCTAssertEqual(made.payload.replacingOccurrences(of: made.id, with: id), payload, name)
            // and with the same signature and one-time key, so is the sealed file
            let was = try open(x["file"]!.text, id: id)
            XCTAssertEqual(was.payload, payload)
            let ask = ClientPress.Ask(id: id, laptop: laptop, device: c["device"]!.string!, payload: payload)
            let once = try Curve25519.KeyAgreement.PrivateKey(rawRepresentation: Data(base64Encoded: x["ephemeral"]!.string!)!)
            let w = try ask.sealed(was.sig, by: once)
            XCTAssertEqual(try JSONValue.parse(w.text), x["file"], name)
            XCTAssertEqual(w.path, "clients/_press/ask/\(id).json")
            let pub = try P256.Signing.PublicKey(x963Representation: key("devicePub"))
            XCTAssertTrue(pub.isValidSignature(try P256.Signing.ECDSASignature(rawRepresentation: was.sig), for: ask.toSign), name)
            seen.append(name)
        }
        XCTAssertEqual(seen.count, 15)
    }

    /// Two asks this code made once, which the laptop's tests open too.
    func testTheAsksMadeHereOpenOnTheLaptop() throws {
        let mine = (c["asks"]?.array ?? []).filter { $0["by"]?.string == "ipad" }
        XCTAssertEqual(mine.count, 2)
        let pub = try P256.Signing.PublicKey(x963Representation: key("devicePub"))
        for x in mine {
            let id = x["id"]!.string!, got = try open(x["file"]!.text, id: id)
            XCTAssertEqual(got.payload, x["payload"]?.string)
            let ask = ClientPress.Ask(id: id, laptop: laptop, device: c["device"]!.string!, payload: got.payload)
            XCTAssertTrue(pub.isValidSignature(try .init(rawRepresentation: got.sig), for: ask.toSign), id)
        }
    }

    func testAnAskNobodyElseReads() throws {
        let mine = P256.Signing.PrivateKey(), device = ClientPress.device(mine.publicKey.x963Representation)
        let i = ClientPress.NewInvite(name: "Ravi", version: "full", changes: [:], needs: [:], uses: nil, until: "2026-12-31", person: nil)
        let ask = ClientPress.Ask(.invite(i), client: "northgate", laptop: laptop, device: device, now: now)
        let a = try ask.sealed(mine.signature(for: ask.toSign).rawRepresentation), b = try ask.sealed(mine.signature(for: ask.toSign).rawRepresentation)
        XCTAssertNotEqual(a.text, b.text, "a new key each time")
        for part in [i.code, i.token, i.id, "Ravi", "northgate"] { XCTAssertFalse(a.text.contains(part), part) }
        let got = try open(a.text, id: ask.id)
        XCTAssertEqual(got.payload, ask.payload)
        XCTAssertTrue(mine.publicKey.isValidSignature(try .init(rawRepresentation: got.sig), for: ask.toSign))
        XCTAssertThrowsError(try open(a.text, id: String(repeating: "0", count: 32)), "it is for this id only")
        XCTAssertThrowsError(try ask.sealed(Data(count: 70)))
    }

    func testNewCodesKeepTheLaptopsRules() {
        var codes: Set<String> = []
        for _ in 0..<200 {
            let i = ClientPress.NewInvite(name: "A", version: "full", changes: [:], needs: [:], uses: 1, until: nil, person: nil)
            XCTAssertNotNil(i.id.range(of: "^i-[0-9a-f]{10}$", options: .regularExpression), i.id)
            XCTAssertNotNil(i.token.range(of: "^[A-Za-z0-9_-]{22}$", options: .regularExpression), i.token)
            XCTAssertNotNil(i.code.range(of: "^[0-9A-HJKMNP-TV-Z]{4}-[0-9A-HJKMNP-TV-Z]{4}$", options: .regularExpression), i.code)
            codes.insert(i.code)
        }
        XCTAssertEqual(codes.count, 200)
        XCTAssertEqual(Set(ClientPress.letters).count, 32)
    }

    func testOnlyTheLaptopsOwnAnswerCounts() throws {
        let ask = "d00e715bb8832eb36c95636f0c846ad0", device = c["device"]!.string!
        var states: [String: ClientPress.Answer?] = [:]
        for x in c["done"]?.array ?? [] {
            let name = x["name"]!.string!, text = x["file"]!.text
            states[name] = ClientPress.answer(text, from: laptop, to: name == "let in" ? device : ask)
            XCTAssertEqual(states[name]! != nil, x["gives"]?.string == "ok", name)
            XCTAssertNil(ClientPress.answer(text, from: laptop, to: "0" + ask.dropFirst()), "\(name): for another ask")
            XCTAssertNil(ClientPress.answer(text, from: .init(boxPub: key("signPub"), signPub: key("signPub")), to: ask), "\(name): another laptop")
        }
        XCTAssertEqual(states["carried out"]??.state, .done)
        XCTAssertEqual(states["said no"]??.why, "Changed on the laptop since.")
        XCTAssertEqual(states["let in"]??.state, .paired)
        XCTAssertEqual(states["carried out"]??.at, Clients.date("2026-12-24T10:06:00+05:30"))
    }

    func testAPressWaitsForItsAnswerAndThenForWhatItChanged() throws {
        let files = ClientsSample.files(now: now)
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("press-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        for (path, text) in files {
            let url = dir.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(text.utf8).write(to: url)
        }
        let a = try XCTUnwrap(Clients.all(in: dir)["northgate"]?.access)
        let i = try XCTUnwrap(a.invites.first)
        func pressed(_ act: ClientPress.Act) -> ClientPressed {
            ClientPressed(ClientPress.Ask(act, client: "northgate", laptop: laptop, device: "d-x", now: now), act, client: "northgate", words: "w", now: now)
        }
        let off = pressed(.turn(invite: i.id, off: true, rev: i.rev))
        XCTAssertEqual(off.kind, .off)
        XCTAssertTrue(off.holds(a))
        let done = off.taking(.init(state: .done, at: now), now: now)
        XCTAssertEqual(done.state, .done)
        XCTAssertTrue(done.holds(a), "the laptop's file isn't here yet")
        var later = a
        later.invites[0].rev += 1
        XCTAssertFalse(done.holds(later))
        let no = off.taking(.init(state: .refused, why: "Changed on the laptop since.", at: now), now: now)
        XCTAssertFalse(no.holds(a))
        XCTAssertEqual(no.why, "Changed on the laptop since.")
        XCTAssertEqual(off.taking(nil, now: now.addingTimeInterval(6 * 86_400)).state, .waiting)
        let late = off.taking(nil, now: now.addingTimeInterval(8 * 86_400))
        XCTAssertEqual(late.state, .late)
        XCTAssertEqual(late.taking(.init(state: .done, at: now), now: now).state, .done, "an answer that was slow to come here still counts")
        let new = pressed(.invite(.init(name: "Ravi", version: "full", changes: [:], needs: [:], uses: 1, until: nil, person: nil)))
        XCTAssertTrue(new.taking(.init(state: .done, at: now), now: now).holds(a))
    }

    /// The sample in a folder of its own, with `extra` written over it.
    private func sample(_ extra: [String: String] = [:]) throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("press-\(UUID().uuidString)")
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        for (path, text) in ClientsSample.files(now: now).merging(extra, uniquingKeysWith: { $1 }) {
            let url = dir.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(text.utf8).write(to: url)
        }
        return dir
    }
    private func press(_ act: ClientPress.Act, seen: [String]? = nil, at: Date? = nil) -> ClientPressed {
        let at = at ?? now
        return ClientPressed(ClientPress.Ask(act, client: "northgate", laptop: laptop, device: "d-x", now: at), act, client: "northgate", words: "w", seen: seen, now: at)
    }

    func testARequestWaitsUntilTheLaptopMovedIt() throws {
        let data = try sample(), c = try XCTUnwrap(Clients.all(in: data)["northgate"])
        var r = try XCTUnwrap(Clients.requests(of: "northgate", in: data, now: now)?.all.first { $0.state == .ready })
        let p = press(.work(id: r.id, .ship, text: nil, state: r.state, commit: r.fix?.commit), seen: ClientPressed.seen(.work, r.id, c, r))
        XCTAssertEqual(p.about, r.id)
        XCTAssertTrue(p.holds(c, request: r, now: now))
        XCTAssertFalse(p.holds(c.access), "it is no press on an invitation")
        let done = p.taking(.init(state: .done, at: now), now: now)
        XCTAssertTrue(done.holds(c, request: r, now: now), "the laptop's file isn't here yet")
        XCTAssertFalse(done.holds(c, request: r, now: now.addingTimeInterval(2 * 3600)), "it doesn't wait for ever")
        XCTAssertFalse(p.taking(.init(state: .refused, why: "Changed on the laptop since.", at: now), now: now).holds(c, request: r, now: now))
        r.state = .shipping
        XCTAssertFalse(done.holds(c, request: r, now: now))
    }

    func testAMessageShowsOnceAndIsNeverLost() throws {
        let page = try XCTUnwrap(Clients.person("ravi", of: "northgate", in: sample()))
        var talk = page.talk
        let was = try XCTUnwrap(talk.last { $0.from == .me && $0.kind == .message })
        // the same words as one that is there already, twice
        let seen = ClientPressed.seen(talk)
        let a = press(.send(person: "ravi", text: was.text, draft: nil), seen: seen), b = press(.send(person: "ravi", text: was.text, draft: nil), seen: seen, at: now.addingTimeInterval(5))
        func left(_ all: [ClientPressed], _ at: Date? = nil) -> [String] { ClientPressed.unsent(all, talk, client: "northgate", person: "ravi", now: at ?? now).map(\.id) }
        XCTAssertEqual(left([b, a]), [a.id, b.id])
        var one = was
        one.id = "1800000000000-aaaaaa"
        talk.append(one)
        XCTAssertEqual(left([b, a]), [b.id])
        one.id = "1800000000001-aaaaaa"
        talk.append(one)
        XCTAssertEqual(left([b, a]), [])
        // refused: not in the talk, and its words are kept with it, on this device too
        let no = press(.send(person: "ravi", text: "New words", draft: "1766550000000-0a1b2c"), seen: seen).taking(.init(state: .refused, why: "No.", at: now), now: now)
        XCTAssertEqual(left([no]), [])
        let kept = try JSONDecoder().decode(ClientPressed.self, from: JSONEncoder().encode(no))
        XCTAssertEqual(kept, no)
        XCTAssertEqual(kept.text, "New words")
        XCTAssertEqual(kept.draft, "1766550000000-0a1b2c")
        XCTAssertEqual(ClientPressed.unsent([a], [], client: "northgate", person: "asha", now: now), [])
    }

    func testAPressKeptByAnOlderAppIsStillRead() throws {
        let old = #"[{"id":"a","client":"northgate","kind":"end","about":"ravi","rev":2,"words":"End it","at":0,"state":"waiting","read":false}]"#
        XCTAssertEqual(try JSONDecoder().decode([ClientPressed].self, from: Data(old.utf8)).first?.kind, .end)
    }

    func testAnUpdateWaitsForItsLine() throws {
        let app = ClientsSample.appFiles(now: now, today: "2026-03-04", tomorrow: "2026-03-05")
        let data = try sample(app), path = "clients/northgate/updates.jsonl"
        let c = try XCTUnwrap(Clients.all(in: data)["northgate"]), b = try XCTUnwrap(c.ready?.waiting(at: c)?.left)
        let files = Dictionary(uniqueKeysWithValues: b.files.map { ($0.os, $0.sha256) })
        let send = press(.update(version: b.version, files: files, who: ["*"], title: b.title, note: b.note), seen: ClientPressed.seen(.update, b.version, c)).taking(.init(state: .done, at: now), now: now)
        XCTAssertEqual(send.systems, ["macos", "windows"])
        XCTAssertTrue(send.holds(c, now: now))
        let u = try XCTUnwrap(c.updates.first), os = try XCTUnwrap(u.os)
        XCTAssertTrue(ClientReady.isSha(u.sha256 ?? ""))
        let stop = press(.stop(version: u.version, os), seen: ClientPressed.seen(.stop, u.id, c)).taking(.init(state: .done, at: now), now: now)
        XCTAssertEqual(stop.about, u.id)
        XCTAssertTrue(stop.holds(c, now: now))
        let text = try String(contentsOf: data.appendingPathComponent(path), encoding: .utf8)
        let lines = try text.split(separator: "\n").map { try JSONValue.parse(String($0)) }
        let next = lines.map { $0.setting("withdrawn", .bool(true)).text } + [lines[0].setting("version", .string(b.version)).text]
        let after = try XCTUnwrap(Clients.all(in: sample([path: next.joined(separator: "\n") + "\n"]))["northgate"])
        XCTAssertFalse(send.holds(after, now: now))
        XCTAssertFalse(stop.holds(after, now: now))
    }

    /// A new version is offered first to whom the last one went.
    func testWhoANewVersionIsFor() throws {
        func people(_ lines: [String]) throws -> [String] {
            let data = try sample(["clients/northgate/updates.jsonl": lines.joined(separator: "\n") + "\n"])
            return try XCTUnwrap(Clients.all(in: data)["northgate"]).lastPeople
        }
        func line(_ v: String, _ who: String, _ more: String = "") -> String { #"{"version":"\#(v)","os":"macos","for":[\#(who)],"title":"T","at":"2026-02-01T08:00:00Z"\#(more)}"# }
        XCTAssertEqual(try people([]), ["*"])
        XCTAssertEqual(try people([line("1.1.0", #""*""#), line("1.2.0", #""asha""#)]), ["asha"])
        XCTAssertEqual(try people([line("1.1.0", #""*""#), line("1.2.0", #""asha""#, #","withdrawn":true"#)]), ["*"])
        XCTAssertEqual(try people([line("1.1.0", #""asha""#), line("1.2.0", #""+beta""#)]), ["asha"])
        XCTAssertEqual(try people([line("1.2.0", #""someone-gone""#)]), [])
    }

    func testWhatIsReadyToSend() throws {
        let sha = String(repeating: "a", count: 64)
        func read(_ t: String) -> ClientReady? { ClientReady(try? JSONValue.parse(t)) }
        func file(_ os: String, _ sha: String) -> String { #"{"os":"\#(os)","size":5,"sha256":"\#(sha)"}"# }
        func build(_ v: String, _ files: String) -> String { #"{"version":"\#(v)","builtAt":"2026-12-24T09:00:00+05:30","commit":"3f3f","title":"Charts","note":"Faster.","files":[\#(files)]}"# }
        let good = try XCTUnwrap(read(#"{"format":1,"at":"","builds":[\#(build("1.9.0", file("windows", sha))),\#(build("1.10.0", file("windows", sha) + "," + file("macos", sha)))],"making":{"since":"2026-12-24T09:30:00+05:30","os":["macos"],"version":"1.11.0"},"problem":"The disk is full."}"#))
        XCTAssertEqual(good.builds.map(\.version), ["1.10.0", "1.9.0"])
        XCTAssertEqual(ClientReady.words(good.builds[0].systems), "Mac and Windows")
        XCTAssertEqual(good.makingFor, [.macos])
        XCTAssertNotNil(good.makingSince)
        XCTAssertEqual(good.problem, "The disk is full.")
        // nothing from a broken or a newer file, and no version he couldn't be shown whole
        XCTAssertNil(read("{\"format\":1,"))
        XCTAssertNil(read(#"{"format":2,"builds":[]}"#))
        XCTAssertNil(ClientReady(nil))
        let bad = try XCTUnwrap(read(#"{"format":1,"builds":[\#(build("1.4.0", file("macos", "abc"))),\#(build("1.5.0", file("linux", sha) + "," + file("macos", sha))),\#(build("", file("macos", sha))),\#(build("1.6.0", ""))],"making":null,"problem":null}"#))
        XCTAssertTrue(bad.builds.isEmpty)
        let none = try sample(["clients/northgate/ready.json": "{"])
        XCTAssertNil(Clients.all(in: none)["northgate"]?.ready)
    }

    func testAPressOnAFeatureBringsWhatItNeeds() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("press-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        for (path, text) in ClientsSample.files(now: now) {
            let url = dir.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(text.utf8).write(to: url)
        }
        let a = try XCTUnwrap(Clients.all(in: dir)["northgate"]?.access)
        let plain = a.version("everyday"), office = a.version("office")
        // Forecast needs Charts, which Everyday hides
        XCTAssertEqual(a.changing("forecast", to: .on, in: plain, changes: [:]), ["forecast": .on, "charts": .on])
        XCTAssertEqual(a.changing("forecast", to: .offer, in: plain, changes: [:]), ["forecast": .offer, "charts": .offer])
        // Office has Charts already, and a change back is no change
        XCTAssertEqual(a.changing("forecast", to: .on, in: office, changes: [:]), ["forecast": .on])
        XCTAssertEqual(a.changing("stock", to: .offer, in: office, changes: ["stock": .on]), [:])
    }
}
