import XCTest
@testable import NexusCore

/// The sidebar's layout in nexus.yaml (the laptop's Edit sidebar and pins, Dec 2026): the iPad reads the laptop's choices with its
/// own `ipad:` over them, writes only `ipad:` and the shared pins, and leaves the rest of the file as it was.
final class SidebarLayoutTests: XCTestCase {
    let laptop = """
    # my folder
    nexus: 2
    fields: {}
    sidebar:
      order: [calendar, home]
      hidden: [planner, "s:physics"]
      quiet: [mail]
      pins:
        - {title: "Chemistry › Bank", to: "subject/chemistry/study/banktab:questions"}
      tabs: {chemistry: [grades]}
    """ + "\n"

    func testNoSidebarKeepsTheIPadAsItWas() {
        let l = SidebarLayout.forIPad("nexus: 2\n")
        XCTAssertEqual(l.show("drop"), .shown)
        XCTAssertEqual(l.show("today"), .shown)
        XCTAssertEqual(l.ordered(["home", "today", "inbox"]), ["home", "today", "inbox"])
    }

    func testReadsTheLaptopsLayoutThenTheIPadsOwn() {
        var l = SidebarLayout.forIPad(laptop)
        XCTAssertEqual(l.ordered(["home", "today", "calendar"]), ["calendar", "home", "today"])
        XCTAssertEqual(l.show("planner"), .hidden)
        XCTAssertEqual(l.show("mail"), .quiet)
        XCTAssertEqual(l.show("drop"), .shown, "a layout he set has no default quiet rows")
        XCTAssertEqual(l.pins, [.init(title: "Chemistry › Bank", to: "subject/chemistry/study/banktab:questions")])
        XCTAssertEqual(l.tabs["chemistry"], ["grades"])
        l = SidebarLayout.forIPad(laptop.replacingOccurrences(of: "  tabs: {chemistry: [grades]}\n", with: "  tabs: {chemistry: [grades]}\n  ipad:\n    order: [today]\n"))
        // calendar, which the iPad's order doesn't name, comes right after today, the place before it; home has none before it: last
        XCTAssertEqual(l.ordered(["home", "today", "calendar"]), ["today", "calendar", "home"])
        XCTAssertEqual(l.ordered(["home", "today", "brain", "claude", "roadmap"]), ["today", "brain", "claude", "roadmap", "home"])
        XCTAssertEqual(l.show("planner"), .hidden, "what the iPad doesn't say stays the laptop's")
    }

    func testWritesOnlyTheIPadsPartAndThePins() throws {
        let pad = SidebarLayout.forIPad(laptop).setting("drop", .hidden)
        let out = try SidebarLayout.writingIPad(laptop, pad, pins: [.init(title: "Physics", to: "subject/physics/overview")])
        XCTAssertTrue(out.hasPrefix("# my folder\nnexus: 2\nfields: {}\n"), out)
        let doc = try YamlValue.document(out)
        XCTAssertEqual(SidebarLayout.words(doc["sidebar"]?["order"]), ["calendar", "home"], "the laptop's part stays")
        XCTAssertEqual(SidebarLayout.words(doc["sidebar"]?["ipad"]?["hidden"]), ["planner", "s:physics", "drop"])
        let back = SidebarLayout.forIPad(out)
        XCTAssertEqual(back.show("drop"), .hidden)
        XCTAssertEqual(back.pins.map(\.to), ["subject/physics/overview"])
        // Reset: the iPad's part goes, the laptop's stays
        let reset = try SidebarLayout.writingIPad(out, nil, pins: back.pins)
        XCTAssertNil(try YamlValue.document(reset)["sidebar"]?["ipad"])
        XCTAssertEqual(SidebarLayout.forIPad(reset).show("drop"), .shown)
    }

    func testStudyPinsAreSharedWithTheLaptop() throws {
        XCTAssertEqual(SidebarLayout.forIPad(laptop).study, [:])
        let one = try SidebarLayout.writingStudy(laptop, id: "chemistry", keys: ["bank", "cram"])
        XCTAssertEqual(SidebarLayout.forIPad(one).study, ["chemistry": ["bank", "cram"]])
        XCTAssertTrue(one.hasPrefix("# my folder"))
        // all taken off: an empty list is kept (the laptop's nav.rs keeps it too), another subject added beside
        let two = try SidebarLayout.writingStudy(try SidebarLayout.writingStudy(one, id: "chemistry", keys: []), id: "physics", keys: ["physics"])
        XCTAssertEqual(SidebarLayout.forIPad(two).study, ["chemistry": [], "physics": ["physics"]])
        XCTAssertEqual(SidebarLayout.forIPad(two).pins, SidebarLayout.forIPad(laptop).pins)
        // the iPad's own sidebar edit keeps them
        let three = try SidebarLayout.writingIPad(two, SidebarLayout(order: ["today"]), pins: [])
        XCTAssertEqual(SidebarLayout.forIPad(three).study["physics"], ["physics"])
    }

    /// the classes, projects and groups he dragged into order on the laptop (Dec 21 2026): the named first, the rest as they came
    func testSubjectsAndGroupsInHisOrder() throws {
        let yaml = laptop.replacingOccurrences(of: "  tabs: {chemistry: [grades]}\n", with: "  tabs: {chemistry: [grades]}\n  subjects: [paper_binder, abled]\n  groups: [projects, notebooks, classes]\n  ipad:\n    order: [today]\n")
        let l = SidebarLayout.forIPad(yaml)
        XCTAssertEqual(l.subjects, ["paper_binder", "abled"])
        XCTAssertEqual(l.groups, ["projects", "notebooks", "classes"])
        XCTAssertEqual(SidebarLayout.inOrder(["abled", "bed_alarm", "ftc", "paper_binder"], by: l.subjects) { $0 }, ["paper_binder", "abled", "bed_alarm", "ftc"])
        XCTAssertEqual(SidebarLayout.inOrder(["classes", "ias", "people", "projects"], by: l.groups) { $0 }, ["projects", "classes", "ias", "people"])
        XCTAssertEqual(SidebarLayout.inOrder(["b", "a"], by: []) { $0 }, ["b", "a"], "no order: as they came")
        // the iPad writing its own part keeps the laptop's order
        let out = try SidebarLayout.writingIPad(yaml, SidebarLayout(order: ["home"]), pins: l.pins)
        XCTAssertEqual(SidebarLayout.forIPad(out).subjects, ["paper_binder", "abled"])
        XCTAssertEqual(SidebarLayout.forIPad(out).groups, ["projects", "notebooks", "classes"])
    }

    func testPlacePaths() {
        XCTAssertEqual(PlacePath("place/mail"), .place("mail"))
        XCTAssertEqual(PlacePath("subject/chemistry/study/banktab:questions"), .subject("chemistry", view: "study", at: "banktab:questions"))
        XCTAssertEqual(PlacePath("subject/maths/overview"), .subject("maths", view: "overview", at: nil))
        XCTAssertEqual(PlacePath("notebook/notebooks/Chem/R3"), .notebook("notebooks/Chem/R3"))
        XCTAssertEqual(PlacePath("grapher"), .screen("grapher"))
        XCTAssertNil(PlacePath("search/x"))
    }
}
