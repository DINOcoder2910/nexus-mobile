import XCTest
@testable import NexusCore

/// The live lane's Learn page (LivePage): a test key and a signature the laptop's way (node crypto.sign, ed25519), never the real key.
final class LivePageTests: XCTestCase {
    let key = "7JDs1pQz5AB1KycKq+LXf+11dbhSlIZKmFI8EtYaUJ8="
    let sig = "isrMscM+MuI2pMzZ4z12UMpreKPZHZrF3PDjncp4eZTJIej0Cv5AoPmW1h5QOIZOz3jn9sFlTucPmGUhSFHJDQ=="
    let page = Data("<!doctype html><html data-tool=\"learn\" data-built=\"1765170000\"><body>test</body></html>".utf8)

    func testTheLaptopsSignatureHolds() throws {
        #if canImport(CryptoKit)
        XCTAssertTrue(LivePage.verify(page, signature: sig + "\n", keys: [key]))
        XCTAssertFalse(LivePage.verify(Data("<!doctype html>changed".utf8), signature: sig, keys: [key]), "another page")
        XCTAssertFalse(LivePage.verify(page, signature: sig, keys: LivePage.keys), "another key")
        XCTAssertFalse(LivePage.verify(page, signature: "not base64", keys: [key]))
        #else
        throw XCTSkip("no CryptoKit here")
        #endif
    }

    func testBuiltTime() {
        XCTAssertEqual(LivePage.built(page), 1_765_170_000)
        XCTAssertEqual(LivePage.built(Data("<!doctype html><html><head>".utf8)), 0)
    }

    func testPickTakesTheSignedNewerPage() throws {
        #if canImport(CryptoKit)
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("livepage-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("learn.html")
        let older = Data("<!doctype html><html data-tool=\"learn\" data-built=\"1700000000\">own".utf8)
        let newer = Data("<!doctype html><html data-tool=\"learn\" data-built=\"1800000000\">own".utf8)
        XCTAssertEqual(LivePage.pick(file: file, own: older, keys: [key]), older, "no copy in the folder")
        try page.write(to: file)
        XCTAssertEqual(LivePage.pick(file: file, own: older, keys: [key]), older, "no signature")
        try "AAAA".write(to: file.appendingPathExtension("sig"), atomically: true, encoding: .utf8)
        XCTAssertEqual(LivePage.pick(file: file, own: older, keys: [key]), older, "a wrong signature")
        try sig.write(to: file.appendingPathExtension("sig"), atomically: true, encoding: .utf8)
        XCTAssertEqual(LivePage.pick(file: file, own: older, keys: [key]), page, "signed and newer")
        XCTAssertEqual(LivePage.pick(file: file, own: newer, keys: [key]), newer, "the app's own is newer")
        XCTAssertEqual(LivePage.pick(file: file, own: nil, keys: [key]), page)
        #else
        throw XCTSkip("no CryptoKit here")
        #endif
    }
}
