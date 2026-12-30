import XCTest
@testable import NexusCore

/// "Add to wallet" in Capture: what asks for it, and what a thing is. The cases are wallet-catch.json's (nexus dev/shared), with made-up data only.
final class WalletCatchTests: XCTestCase {
    private func shared() throws -> JSONValue {
        let url: URL = try XCTUnwrap(Bundle.module.resourceURL).appendingPathComponent("Fixtures/shared/wallet-catch.json")
        return try JSONValue.parse(String(contentsOf: url, encoding: .utf8))
    }
    private func guesses() throws -> [(said: String, form: WalletForm, want: JSONValue)] {
        let all = try shared()
        let today = try XCTUnwrap(all["today"]?.string)
        return (all["guess"]?.array ?? []).map { c in
            let said = c["said"]?.string ?? "", seen = (c["seen"]?.array ?? []).compactMap(\.string)
            return (said + (seen.isEmpty ? "" : " + " + seen.joined(separator: " / ")), WalletGuess.form(said: said, seen: seen, today: today), c)
        }
    }

    func testWhatAsksForTheWallet() throws {
        let all = try shared()["catch"]?.array ?? []
        XCTAssertGreaterThan(all.count, 60)
        for c in all {
            let text = c["text"]?.string ?? ""
            let want: WalletCatch.Says = c["says"]?.string == "yes" ? .yes(c["words"]?.string ?? "?") : c["says"]?.string == "maybe" ? .maybe : .no
            XCTAssertEqual(WalletCatch.read(text), want, text)
        }
    }

    func testWhatAThingIs() throws {
        let all = try guesses()
        XCTAssertGreaterThan(all.count, 35)
        for (said, form, c) in all {
            XCTAssertEqual(form.kind, c["kind"]?.string, said)
            var want: [String: String] = [:]
            for (n, v) in c["fields"]?.object ?? [] { want[n] = v.string }
            XCTAssertEqual(form.fields, want, said)
        }
    }

    /// The rule before all others
    func testNoSecretStandsInAnOpenField() throws {
        // (not the core's table, so that a field that changes sides there is noticed here)
        let secret: Set<String> = ["number", "cvv", "pin", "born", "password", "otp", "key", "secret", "hidden"]
        for (said, form, c) in try guesses() {
            for s in (c["secret"]?.array ?? []).compactMap(\.string) {
                for (n, v) in form.values.merging(form.fields, uniquingKeysWith: { $1 }) where !secret.contains(n) {
                    XCTAssertFalse(v.lowercased().contains(s.lowercased()), "\(n) of: \(said)")
                }
            }
        }
    }

    /// Whatever stands around it, a word that looks made up is never shown.
    func testAStrayTokenIsHidden() {
        for s in ["Hunter2!", "4821", "p@ssword", "xkcdqz", "tR7", "aBcDe", "48-21", "$$secret$$"] {
            for t in ["my hdfc card pin 0000 \(s)", "\(s) hdfc card 4111 1111 1111 1111 pin 0000 exp 03/31", "passport N1234567 \(s)", "netflix a@example.com password Q9q9 \(s)", "\(s) netflix password Q9q9",
                      "openai api key sk-test0000madeup1111 \(s)", "library \(s) membership", "flight NX 412 from Delhi to Tokyo on 2 jan \(s)", "\(s) is my gym locker", "gym \(s) password", "\(s)", "door \(s)"] {
                let f = WalletGuess.form(said: t, today: "2026-12-29")
                for (n, v) in f.values where !["number", "cvv", "pin", "born", "password", "otp", "key", "secret", "hidden"].contains(n) {
                    XCTAssertFalse(v.lowercased().contains(s.lowercased()), "\(n) of: \(t)")
                }
            }
        }
    }

    func testALongTextIsReadAtOnce() {
        func ms(_ text: String, _ want: WalletCatch.Says) -> Double {
            let start = Date()
            XCTAssertEqual(WalletCatch.read(text), want)
            return Date().timeIntervalSince(start) * 1000
        }
        _ = WalletCatch.read("add to wallet")
        // (a debug build on a busy machine: the app's own is far quicker)
        XCTAssertLessThan(ms(String(repeating: "We walk past the value. ", count: 8400), .no), 50)
        XCTAssertLessThan(ms(String(repeating: "my wallet and words ", count: 10000), .no), 2000)
        XCTAssertLessThan(ms("password is Hunter2! " + String(repeating: "word ", count: 40000) + "\nadd to wallet", .yes("password is Hunter2! " + String(repeating: "word ", count: 40000).trimmed)), 2000)
    }
}
