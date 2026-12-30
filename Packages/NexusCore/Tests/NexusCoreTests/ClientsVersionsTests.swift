import Foundation
import XCTest
@testable import NexusCore

/// What a version is called and what it says: the cases of nexus clients/versions_tests.rs and desktop/tests/clients-versions.mjs.
final class ClientsVersionsTests: XCTestCase {
    private let clock = ["0.20261223.1703", "0.20261223.2229", "0.20261226.1158", "0.20261227.42", "0.20261228.18", "0.20261228.357"]

    private func file(_ s: String) throws -> JSONValue { try JSONValue.parse(s) }

    func testNamesWithoutTheFile() {
        let v = ClientVersions(file: nil, versions: (clock + ["1.0.0", "1.2.0", "1.2.1"]).reversed() + clock)
        XCTAssertEqual(clock.map(v.name), ["0.1", "0.2", "0.3", "0.4", "0.5", "0.6"])
        XCTAssertEqual(["1.0.0", "1.2.0", "1.2.1"].map(v.name), ["1.0", "1.2", "1.2.1"])
        XCTAssertEqual(v.name("1.10.0"), "1.10", "one nobody was sent")
        XCTAssertEqual(v.name("0.20261225.900"), "25 Dec", "and one of the clock's by its day")
        XCTAssertEqual(ClientVersions.short("0.20261227.42"), "27 Dec")
        XCTAssertEqual(["0.20261327.42", "0.20260230.42", "0.20261227.2460", "2.0", ""].map(ClientVersions.short), ["0.20261327.42", "0.20260230.42", "0.20261227.2460", "2.0", ""])
        XCTAssertTrue(v.built(clock[5]).isEmpty)
    }

    func testTheFilesNamesStay() throws {
        let f = try file(#"{"format":1,"versions":{"0.20261228.357":{"name":"0.6","from":"0.20261228.18","built":[{"title":"Tabs in windows","at":"2026-12-28T04:54:28+05:30"},{"title":"","at":""}]},"0.20261228.18":{"name":"0.5","from":null}}}"#)
        let v = ClientVersions(file: f, versions: [clock[4], clock[5]])
        XCTAssertEqual([clock[4], clock[5]].map(v.name), ["0.5", "0.6"], "one thrown away never renames the rest")
        XCTAssertEqual(v.built(clock[5]), [.init(title: "Tabs in windows", at: "2026-12-28T04:54:28+05:30")])
        XCTAssertTrue(v.built(clock[4]).isEmpty, "built may be missing")
        let more = ClientVersions(file: f, versions: [clock[4], clock[5], "0.20261228.900"])
        XCTAssertEqual(more.name("0.20261228.900"), "0.3", "the next that is free, as the laptop counts")
    }

    func testANote() {
        let n = ClientNote("Fixed\r\n• Search is quick again: Typing never holds Nexus up.\r\nNew\r\n• Lab tables fit curves: Pick one: the table draws it.\r\n- Drag a tab into its own window\r\n\r\nremoved:\r\n* The old page")
        XCTAssertEqual(n.before, "")
        XCTAssertEqual(n.groups.map(\.kind), [.new, .fixed, .removed], "always in this order")
        XCTAssertEqual(n.groups[0].items, [.init(title: "Lab tables fit curves", text: "Pick one: the table draws it."), .init(title: "Drag a tab into its own window", text: "")])
        XCTAssertEqual(n.groups[2].items.map(\.title), ["The old page"])
    }

    func testANoteWithoutGroups() {
        let plain = ClientNote("  The total follows the branch.\nNew: statements open faster. ")
        XCTAssertEqual(plain.before, "The total follows the branch.\nNew: statements open faster.")
        XCTAssertTrue(plain.groups.isEmpty)
        XCTAssertEqual(ClientNote("Hello.\n\nChanged\n• One").before, "Hello.")
        XCTAssertEqual(ClientNote("Changed\n• One\nFixed\n• Two\n• Three").counts, "1 changed, 2 fixed")
        XCTAssertEqual(plain.counts, "What is new")
        XCTAssertEqual(ClientNote("New\n\n").before, "New", "a heading with nothing under it is words")
        XCTAssertTrue(ClientNote("").isEmpty)
        let long = String(repeating: "a", count: 91)
        XCTAssertEqual(ClientNote("New\n• \(long): b").groups.first?.items.first?.title, "\(long): b", "a title that long is a sentence")
    }

    // MARK: read from the folder

    private var data = FileManager.default.temporaryDirectory
    override func setUp() { data = FileManager.default.temporaryDirectory.appendingPathComponent("versions-\(UUID().uuidString)") }
    override func tearDown() { try? FileManager.default.removeItem(at: data) }

    private func put(_ path: String, _ text: String) throws {
        let url = data.appendingPathComponent("clients/northgate/\(path)")
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)
    }

    func testEveryPlaceSaysTheShortName() throws {
        try put("client.json", #"{"id":"northgate","name":"Northgate","app":"northgate-orders","appName":"Northgate Orders","people":[{"id":"asha","name":"Asha"}]}"#)
        let lines = clock.map { #"{"version":"\#($0)","os":"macos","title":"T \#($0)","note":"New\n• A thing: words","for":["*"],"at":"2026-12-27T10:00:00Z","sentAt":"2026-12-28T10:00:00Z","state":"sent"}"# }
        try put("updates.jsonl", lines.joined(separator: "\n") + "\n")
        try put("asha/status.json", #"{"devices":{"mac-1":{"os":"macos","version":"\#(clock[4])","seen":"2026-12-28T11:00:00Z","updateState":{"version":"\#(clock[5])","state":"offered"}}}}"#)
        try put("work.jsonl", #"{"id":"w1","at":"2026-12-27T10:00:00Z","state":"sent","version":"\#(clock[5])","title":"T","items":[]}"# + "\n")
        try put("ready.json", #"{"format":1,"builds":[{"version":"1.0.0","builtAt":"2026-12-28T11:00:00Z","title":"Ready","note":"N","files":[{"os":"macos","sha256":"\#(String(repeating: "a", count: 64))","size":5}]}]}"#)
        let c = try XCTUnwrap(Clients.all(in: data)["northgate"])
        let asha = try XCTUnwrap(c.people.first)
        XCTAssertEqual(asha.computers.map(\.updateWords.text), ["Has version 0.5, 0.6 is offered"])
        XCTAssertEqual(asha.computers.first?.versionsNamed, [clock[4], clock[5]], "the numbers stay under the names")
        XCTAssertEqual(c.standing(of: asha).words, "has 0.5, behind")
        XCTAssertEqual(c.fact, "version 0.6")
        XCTAssertEqual(c.lastVersions.map(\.name), ["0.6", "0.5", "0.4"])
        XCTAssertEqual(Clients.requests(of: "northgate", in: data)?.all.map(\.status), ["Went out in 0.6"])

        let day: (Date) -> String = { ISO8601DateFormatter().string(from: $0) }
        let about = c.versionAbout(clock[5])
        XCTAssertEqual([about.name, about.title, about.when(day)], ["0.6", "T \(clock[5])", "Sent 2026-12-28T10:00:00Z"])
        XCTAssertEqual(about.note.groups.first?.items.map(\.title), ["A thing"])
        XCTAssertTrue(about.hasNumber)
        XCTAssertFalse(about.first)
        XCTAssertTrue(c.versionAbout(clock[0]).first)
        XCTAssertEqual([c.versionAbout("1.0.0").title, c.versionAbout("1.0.0").when(day)], ["Ready", "Not sent yet"])
        XCTAssertEqual([c.versionAbout("0.9.0").when(day), c.versionAbout("0.9.0").nothing], ["Not sent from here", "Nothing is known of what it says."])
    }
}
