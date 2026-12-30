import XCTest
@testable import NexusCore

/// What I pay for: the shared backend's own answer (made-up services in a temporary folder) as the page's rows and words, what the form
/// sends to `payingSet`, and the notices before a charge.
final class PayingTests: XCTestCase {
    private var dir: URL!
    private var backend: SharedBackend!

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("paying-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir.appendingPathComponent("income"), withIntermediateDirectories: true)
        try "vault: x\n".write(to: dir.appendingPathComponent("nexus.yaml"), atomically: true, encoding: .utf8)
        backend = SharedBackend()
    }
    override func tearDown() { try? FileManager.default.removeItem(at: dir) }

    private func answer(_ rows: [String]) throws -> JSONValue {
        try ("subscriptions:\n" + rows.map { "  - { \($0) }\n" }.joined()).write(to: dir.appendingPathComponent(Paying.file), atomically: true, encoding: .utf8)
        backend.changed(nil)
        return try backend.call("paying", [], folder: dir)
    }

    func testTheBackendsAnswerBecomesThePage() throws {
        let today = Days.today()
        func d(_ n: Int) -> String { Days.add(today, n) }
        let mail = "from: mail, first: \(d(-90)), seen: \(d(-4))T09:00"
        let v = try answer([
            "id: sketchly, name: Sketchly, plan: Pro, amount: 499, currency: INR, every: month, trial: \(d(2)), by: sketchly.example.com, mail: t3, \(mail)",
            "id: cloudbox, name: Cloudbox, amount: 210, currency: INR, every: month, next: \(d(6)), was: {amount: 200, day: \(d(-9))}, \(mail)",
            "id: mapmaker, name: Mapmaker, amount: 120000, currency: INR, every: year, next: \(d(5)), remind: 3, \(mail)",
            "id: readerly, name: Readerly, every: month, next: \(d(20)), remind: off, \(mail)",
            "id: filmhouse, name: Filmhouse, amount: 649, currency: INR, every: month, to: sam@example.com, \(mail)",
            "id: puzzler, name: Puzzler, amount: 99, currency: INR, every: month, from: mail, first: \(d(-300)), seen: \(d(-100))T09:00",
            "id: gridfit, name: Gridfit, state: stopped, ended: \(d(-20)), \(mail)",
            "id: digest, name: Digest, state: hidden, \(mail)",
        ])
        let p = try XCTUnwrap(Paying.page(v))
        XCTAssertEqual(p.trials.map(\.id), ["sketchly"])
        XCTAssertEqual(p.on.map(\.id), ["mapmaker", "cloudbox", "readerly"])
        XCTAssertEqual(p.others.map(\.to), ["sam@example.com"])
        XCTAssertEqual(p.quiet.map(\.id), ["puzzler"])
        XCTAssertEqual(p.stopped.map(\.ended), [d(-20)])
        XCTAssertEqual(p.hidden, [.init(id: "digest", name: "Digest")])
        XCTAssertEqual(p.total, "₹1,22,520 a year · about ₹10,210 a month · 3 subscriptions")
        XCTAssertEqual(p.notCounted, "Not in the total: Readerly (no price yet)")
        XCTAssertEqual(p.soon.first?.id, "sketchly \(d(2))")
        XCTAssertEqual(p.soon.first?.trial, true)
        XCTAssertTrue(p.soonSum.hasPrefix("₹"))
        let trial = try XCTUnwrap(p.row("sketchly")), cloud = try XCTUnwrap(p.row("cloudbox"))
        XCTAssertEqual(Paying.trial(trial), "Free until \(Days.label(d(2))), then ₹499 a month")
        XCTAssertEqual(trial.manage, "https://sketchly.example.com")
        XCTAssertEqual(Paying.price(cloud), "₹210 a month")
        XCTAssertEqual(cloud.was, 200)
        XCTAssertEqual(p.row("mapmaker")?.remind, .days(3))
        XCTAssertEqual(p.row("readerly")?.remind, .off)
        XCTAssertEqual(Paying.missing(try XCTUnwrap(p.row("readerly"))), "Add the price")
        // the backend's reminders: the trial two days before, the yearly one the 3 he asked for; nothing for the others
        let list = Paying.notices(v, today: today, nowMinute: 0, minute: 510, told: [])
        XCTAssertEqual(list.map(\.id), ["pay:sketchly:\(d(2))", "pay:mapmaker:\(d(5))"])
        XCTAssertEqual(list.map(\.day), [today, d(2)])
    }

    func testTheFormsChangesAreKept() throws {
        let today = Days.today()
        var new = Paying.Form()
        XCTAssertEqual(new.problem, "It needs a name.")
        new.name = " Swim club "
        new.amount = "1,500"
        new.every = "quarter"
        new.day = Days.add(today, 10)
        XCTAssertNil(new.problem)
        _ = try backend.call("payingSet", new.adding, folder: dir)
        var row = try XCTUnwrap(Paying.page(try backend.call("paying", [], folder: dir))?.on.first)
        XCTAssertEqual(row.name, "Swim club")
        XCTAssertEqual(row.year, 6000)
        XCTAssertFalse(row.fromMail)

        // nothing changed sends nothing; a change sends only itself
        var form = Paying.Form(row, today: today)
        XCTAssertTrue(form.changes(row, today: today).isEmpty)
        form.amount = "1600"
        form.remind = .days(3)
        XCTAssertEqual(form.changes(row, today: today).map(\.0), ["amount", "remind"])
        _ = try backend.call("payingSet", [("id", .string(row.id))] + form.changes(row, today: today), folder: dir)
        row = try XCTUnwrap(Paying.page(try backend.call("paying", [], folder: dir))?.on.first)
        XCTAssertEqual(row.amount, 1600)
        XCTAssertEqual(row.tells, 3)

        form = Paying.Form(row, today: today)
        form.amount = "a lot"
        XCTAssertEqual(form.problem, "The price isn’t a number.")
        form.amount = ""
        XCTAssertEqual(form.changes(row, today: today).map(\.1), [.null])
        // a trial's day is the trial's own
        form = Paying.Form(row, today: today)
        form.isTrial = true
        XCTAssertEqual(form.changes(row, today: today).map(\.0), ["trial"])
    }

    func testNotices() {
        func one(_ key: String, _ fire: String, _ charge: String) -> JSONValue {
            .object([("key", .string(key)), ("fire", .string(fire)), ("charge", .string(charge)), ("title", .string("T")), ("words", .string("W"))])
        }
        let v = JSONValue.object([("reminders", .array([
            one("pay:a:1", "2030-01-05", "2030-01-10"), one("pay:b:1", "2030-01-07", "2030-01-08"),
            one("pay:c:1", "2030-01-20", "2030-01-27"), one("pay:d:1", "2030-06-01", "2030-06-08"),
        ]))])
        func plan(_ now: Int, told: Set<String> = []) -> [String] {
            Paying.notices(v, today: "2030-01-07", nowMinute: now, minute: 510, told: told).map { "\($0.id) \($0.day) \($0.minute)" }
        }
        // before the daily time: today's and the one missed two days ago wait for it; June is too far off to hand to iOS yet
        XCTAssertEqual(plan(480), ["pay:a:1 2030-01-07 510", "pay:b:1 2030-01-07 510", "pay:c:1 2030-01-20 510"])
        // after it: in a minute, never again once told
        XCTAssertEqual(plan(600, told: ["pay:b:1"]), ["pay:a:1 2030-01-07 601", "pay:c:1 2030-01-20 510"])
        // the day's last minute: tomorrow, but not on the day it charges
        XCTAssertEqual(plan(1439), ["pay:a:1 2030-01-08 510", "pay:c:1 2030-01-20 510"])
    }

    func testWords() {
        XCTAssertEqual(Paying.money(120_000, "INR"), "₹1,20,000")
        XCTAssertEqual(Paying.money(9.99, "USD"), "$9.99")
        XCTAssertEqual(Paying.money(20, "AED"), "AED 20")
        XCTAssertEqual(Paying.usual(trial: false, every: "year"), "Usual (7 days before)")
        XCTAssertEqual(Paying.usual(trial: false, every: "month"), "Usual (not told)")
        XCTAssertEqual(Paying.usual(trial: true, every: "month"), "Usual (2 days before)")
        XCTAssertEqual(Paying.cycles("2 weeks").last, "2 weeks")
        XCTAssertNil(Paying.page(.object([("error", .string("unknown command"))])))
    }
}
