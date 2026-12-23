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
        XCTAssertEqual(seen.count, 3)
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
