import XCTest
@testable import NexusCore

/// Money › University: the backend's own answer read (spending added, changed, undone through the shared core), amounts as typed and
/// said, and the order of the schools. The counting itself is tested in nexus (core/src/unimoney.rs, desktop/backend unimoney.rs).
final class UniMoneyTests: XCTestCase {
    private var root: URL!
    private var backend: SharedBackend!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("uni-money-\(UUID().uuidString)", isDirectory: true)
        try SampleFolder.make(at: root, today: "2026-11-30")
        let school = root.appendingPathComponent("applications/northfield", isDirectory: true)
        try FileManager.default.createDirectory(at: school, withIntermediateDirectories: true)
        try "id: northfield\nname: Northfield Institute\nkind: school\nstatus: active\napplying: true\noffer: {cost: 60000, need: 20000, merit: 5000, loans: 3000}\n"
            .write(to: school.appendingPathComponent("workstream.yaml"), atomically: true, encoding: .utf8)
        try "tasks: []\n".write(to: school.appendingPathComponent("tasks.yaml"), atomically: true, encoding: .utf8)
        backend = SharedBackend()
    }
    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: root) }

    private func call(_ cmd: String, _ args: [(String, JSONValue)] = []) throws -> JSONValue { try backend.call(cmd, args, folder: root) }
    private func page() throws -> UniMoney.Page { try XCTUnwrap(UniMoney.page(try call("uniMoney"))) }

    func testSpendingInOneLineAndItsUndo() throws {
        var p = try page()
        XCTAssertEqual(p.categories.map(\.id), ["rent", "food"], "what a budget starts with")
        XCTAssertEqual(p.months.count, 1)
        XCTAssertEqual(UniMoney.headline(p.months[0], p.currency).words, "spent", "nothing is planned yet")
        _ = try call("uniBudget", [("category", .string("food")), ("amount", .number(300)), ("currency", .string("USD"))])
        let r = try call("uniSpend", [("line", .string("12.50 lunch"))])
        p = try page()
        let m = p.months[0], food = try XCTUnwrap(m.lines.first { $0.id == "food" })
        XCTAssertEqual(food.spent, 12.5)
        XCTAssertEqual(food.left, 287.5)
        XCTAssertFalse(food.over)
        XCTAssertEqual(m.list.map(\.what), ["lunch"])
        XCTAssertEqual(UniMoney.headline(m, p.currency).figure, "$287.50")
        XCTAssertTrue(UniMoney.detail(m, p.currency).hasPrefix("$12.50 spent of $300 planned."))
        // the bar's Undo is the action the answer names
        let action = try XCTUnwrap(r["action"]?["id"]?.string, "the answer has nothing to undo it by")
        _ = try call("actionUndo", [("id", .string(action))])
        XCTAssertEqual(try page().months[0].list, [])
        XCTAssertThrowsError(try call("uniSpend", [("line", .string("lunch"))]), "no amount")
    }

    func testWhatPays() throws {
        _ = try call("uniPlan", [("school", .string("northfield"))])
        _ = try call("uniPlan", [("family", .object([("amount", .number(15000)), ("currency", .string("USD"))]))])
        _ = try call("uniPlan", [("savings", .object([("amount", .number(850_000)), ("currency", .string("INR"))]))])
        var p = try page()
        XCTAssertEqual(p.pays.school?.id, "northfield")
        XCTAssertEqual(p.pays.net, 35000)
        XCTAssertEqual(p.pays.left, 20000)
        XCTAssertTrue(p.pays.uncounted.contains("₹8,50,000"))
        XCTAssertTrue(UniMoney.uncounted(p.pays.uncounted, rate: p.rate)?.contains("fill in what $1 is") ?? false)
        XCTAssertNil(p.pays.sources.first { $0.id == "work" }, "no work-study in the offer")
        XCTAssertNil(p.rupees(100))
        _ = try call("uniPlan", [("rate", .number(85))])
        p = try page()
        XCTAssertEqual(p.pays.sources.first { $0.id == "savings" }?.year, 2500, "₹8,50,000 at 85, over four years")
        XCTAssertEqual(p.rupees(100), "₹8,500")
    }

    func testAmounts() {
        XCTAssertEqual(UniMoney.money(12.5), "$12.50")
        XCTAssertEqual(UniMoney.money(0), "$0")
        XCTAssertEqual(UniMoney.money(0.05), "$0.05")
        XCTAssertEqual(UniMoney.money(-12000), "−$12,000")
        XCTAssertEqual(UniMoney.money(850_000, "INR"), "₹8,50,000")
        XCTAssertEqual(UniMoney.money(30.5, "CHF"), "30.50 CHF")
        XCTAssertEqual(UniMoney.typed("₹20,000", "USD"), .amount(20000, "INR"))
        XCTAssertEqual(UniMoney.typed("20000 rs", "USD"), .amount(20000, "INR"))
        XCTAssertEqual(UniMoney.typed("$1,200.50", "INR"), .amount(1200.5, "USD"))
        XCTAssertEqual(UniMoney.typed("900", "INR"), .amount(900, "INR"))
        XCTAssertEqual(UniMoney.typed("0", "USD"), .amount(0, "USD"))
        XCTAssertEqual(UniMoney.typed("  ", "USD"), .none)
        XCTAssertEqual(UniMoney.typed("lots", "USD"), .bad)
    }

    func testTheOrderOfTheSchools() throws {
        func school(_ id: String, _ yaml: String) throws -> School {
            var s = School(id: id, path: "", tasksPath: "", folder: "", name: id, short: id)
            s.applying = true
            s.raw = try YamlValue.document(yaml + "\nid: \(id)")
            return s
        }
        let all = [try school("dear", "offer: {cost: 60000, need: 5000}"), try school("cheap", "offer: {cost: 50000, merit: 10000}"), try school("mine", "offer: {cost: 70000}\ncommitted: true"),
                   try school("late", "results_on: 2027-03-01"), try school("soon", "results_on: 2027-02-01"), try school("no", "decision: {result: denied}")]
        let (offers, waiting) = UniMoney.schools(all)
        XCTAssertEqual(offers.map(\.id), ["mine", "cheap", "dear"])
        XCTAssertEqual(waiting.map(\.id), ["soon", "late"])
        XCTAssertEqual(UniMoney.answer(waiting[0]), "Results Mon 1 Feb")
    }
}
