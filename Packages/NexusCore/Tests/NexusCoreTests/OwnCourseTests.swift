import XCTest
@testable import NexusCore

/// A course from its syllabus: the backend's own answers read (marks added, changed, taken off and put back, a what-if, the GPA), and
/// the review form's words and flags. The sums themselves are tested in nexus (core/src/study/standing.rs, desktop/backend
/// syllabus.rs, coursemarks.rs). Everything is made up.
final class OwnCourseTests: XCTestCase {
    private var root: URL!
    private var backend: SharedBackend!
    private let today = "2027-09-20"

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("own-course-\(UUID().uuidString)", isDirectory: true)
        try SampleFolder.make(at: root, today: today)
        backend = SharedBackend()
    }
    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: root) }

    private func call(_ cmd: String, _ args: [(String, JSONValue)] = []) throws -> JSONValue { try backend.call(cmd, args, folder: root) }

    private static let said = """
        {"name": {"v": "Calculus II", "page": 1}, "code": {"v": "MATH 221", "page": 1}, "term": {"v": "Fall 2027", "page": null}, "credits": {"v": 4, "page": 1},
         "teachers": [{"name": "Dr Lena Hart", "role": "Instructor", "email": "lhart@example.edu", "page": 1}],
         "hours": [{"when": "Tue 14:00-15:30", "place": "Alder Hall 210", "page": 1}],
         "classes": [{"kind": "Lecture", "days": [1, 3], "start": "09:30", "end": "10:20", "place": "Birch 101", "page": 1}],
         "categories": [{"name": "Homework", "weight": 20, "drop": 1, "page": 2}, {"name": "Midterm", "weight": 45, "page": 2}, {"name": "Final exam", "weight": 30, "final": true, "page": 2}, {"name": "Bonus", "weight": 3, "extra": true, "page": 2}],
         "scale": [{"letter": "A", "from": 90, "page": 2}, {"letter": "B", "from": 80, "page": 2}, {"letter": "F", "from": 0, "page": 2}],
         "units": [{"code": "1", "title": "Series", "when": "Week 1", "page": 3}],
         "deadlines": [{"title": "Homework 1", "date": "2027-10-03", "said": "Oct 3", "noYear": true, "time": "23:59", "category": "Homework", "page": 3}, {"title": "Project", "date": "", "said": "week 10", "page": 3}, {"title": "Homework 0", "date": "2026-09-03", "page": 3}],
         "exams": [{"title": "Midterm 1", "date": "2027-10-06", "start": "18:00", "place": "Main Hall", "page": 4}],
         "policies": [{"title": "Late work", "text": "A day late costs 10%.", "page": 2}]}
        """
    private func form() throws -> SyllabusForm { SyllabusForm(try JSONValue.parse(Self.said)) }

    func testTheReviewSaysWhatToLookAt() throws {
        var f = try form()
        XCTAssertEqual(f.name, "Calculus II")
        XCTAssertEqual(f.fact("credits"), "4")
        XCTAssertEqual(f.weightSum, 95, "extra credit isn't counted")
        let dates = f["deadlines"]
        XCTAssertEqual(f.flag("deadlines", dates[0], today: today), "The syllabus gives no year (“Oct 3”). Check it.")
        XCTAssertEqual(f.flag("deadlines", dates[1], today: today), "The syllabus says “week 10”. Give it a day to get a task for it.")
        XCTAssertEqual(f.flag("deadlines", dates[2], today: today), "This day has gone by. Check the year.")
        XCTAssertEqual(f.flagged(today: today), 4)
        XCTAssertEqual(SyllabusForm.words("categories", f["categories"][0]).rest, "20% · lowest dropped")
        XCTAssertEqual(SyllabusForm.words("classes", f["classes"][0]).main, "Mon, Wed 09:30–10:20")
        XCTAssertEqual(SyllabusForm.words("exams", f["exams"][0]).rest, "Wed 6 Oct 2027 · 18:00 · Main Hall")

        // a weight mended, one unticked, one added
        f.change("categories", f["categories"][1].id) { $0.set("weight", .number(50)) }
        XCTAssertEqual(f.weightSum, 100)
        f.change("deadlines", dates[1].id) { $0.on = false }
        XCTAssertEqual(f.flagged(today: today), 2)
        let part = try XCTUnwrap(SyllabusForm.parts.first { $0.key == "units" })
        let id = f.add(part)
        f.change("units", id) { $0.set("title", .string("Power series")) }
        let made = f.toMake
        XCTAssertEqual(made["deadlines"]?.array?.count, 2)
        XCTAssertEqual(made["units"]?.array?.last?["title"]?.string, "Power series")
        XCTAssertEqual(SyllabusForm.made("Calculus II", tasks: 1, exams: 2), "Made Calculus II: 1 deadline and 2 exams in your tasks")
        XCTAssertEqual(SyllabusForm.made("Calculus II", tasks: 0, exams: 0), "Made Calculus II")
    }

    func testACourseMadeMarkedAndCounted() throws {
        let made = try call("syllabusMake", [("form", try form().toMake)])
        let id = try XCTUnwrap(made["id"]?.string)
        let facts = try XCTUnwrap(CourseSaid(try call("syllabusFacts", [("id", .string(id))])))
        XCTAssertEqual(facts.head, "MATH 221 · Fall 2027 · 4 credits")
        XCTAssertEqual(facts.lines.map(\.kind), ["Class", "Teacher", "Office"])
        XCTAssertEqual(facts.lines[1].rest, "Instructor · lhart@example.edu")
        XCTAssertEqual(facts.rules.map(\.title), ["Late work"])
        XCTAssertNil(CourseSaid(try call("syllabusFacts", [("id", .string("chemistry-hl"))])), "a class with no syllabus")

        func course() throws -> CourseMarks.Course { try XCTUnwrap(CourseMarks.course(try call("grades", [("id", .string(id))]))) }
        XCTAssertNil(try course().soFar)
        XCTAssertEqual(try course().parts.map(\.name), ["Homework", "Midterm", "Final exam", "Bonus"])
        let at: [(String, JSONValue)] = [("id", .string(id)), ("course", .string(try course().id))]
        func mark(_ title: String, _ part: String, _ score: String, _ max: String) -> JSONValue {
            .object([("title", .string(title)), ("category", .string(part)), ("score", .string(score)), ("max", .string(max)), ("due", .string("2027-09-19")), ("task", .string(""))])
        }
        _ = try call("gradeMark", at + [("mark", mark("Homework 1", "Homework", "18", "20"))])
        let r = try call("gradeMark", at + [("mark", mark("Midterm 1", "Midterm", "80", "100"))])
        var c = try course()
        XCTAssertEqual(c.marks.map(\.title), ["Midterm 1", "Homework 1"], "newest first")
        XCTAssertEqual(c.marks[1].percent, 90)
        XCTAssertEqual(c.letter, "B")
        XCTAssertEqual(c.needsTitle, "What you need on the final")
        XCTAssertEqual(c.needs.map(\.letter), ["A", "B"], "F needs nothing said")
        XCTAssertTrue(c.needs[1].said.hasSuffix("% on the final"), c.needs[1].said)
        XCTAssertThrowsError(try call("gradeMark", at + [("mark", mark("Quiz", "Homework", "good", ""))]), "a score that is no number")

        // a what-if is never saved
        let then = try call("gradeWhatIf", at + [("marks", .array([.object([("category", .string("Final exam")), ("score", .string("100"))])]))])
        XCTAssertTrue(CourseMarks.whatIf(then).hasPrefix("B 8"), CourseMarks.whatIf(then))
        XCTAssertEqual(try course(), c)

        // taken off, and back in its place with the answer's own words
        let item = try XCTUnwrap(r["item"])
        let off = try call("gradeMark", at + [("item", item), ("mark", .null)])
        XCTAssertEqual(try course().marks.count, 1)
        let was = try XCTUnwrap(off["was"])
        _ = try call("gradeMark", at + [("item", off["item"] ?? .null), ("mark", was["mark"] ?? .null), ("at", was["at"] ?? .null), ("period", was["period"] ?? .null)])
        c = try course()
        XCTAssertEqual(c.marks.map(\.title), ["Midterm 1", "Homework 1"])

        // the GPA, with a term typed and an A's points changed
        var g = try XCTUnwrap(CourseMarks.gpa(try call("gpa")))
        XCTAssertEqual(CourseMarks.gpaText(g.gpa), "3.00")
        XCTAssertEqual(g.terms.first?.courses.first?.credits, "4")
        _ = try call("gpaSet", [("earlier", g.earlier(at: nil, ("Spring 2027", "3.8", "12")))])
        g = try XCTUnwrap(CourseMarks.gpa(try call("gpa")))
        XCTAssertEqual(CourseMarks.gpaText(g.gpa), "3.60")
        XCTAssertEqual(g.terms.map(\.name), ["Spring 2027", "Fall 2027"])
        let set = try call("gpaSet", [("points", g.points("B", "3.5"))])
        g = try XCTUnwrap(CourseMarks.gpa(try call("gpa")))
        XCTAssertEqual(g.letters.first { $0.letter == "B" }?.points, 3.5)
        XCTAssertEqual(g.points("B", ""), .object([]), "emptied, it is the usual again")
        _ = try call("gpaSet", set["was"]?.object ?? [])
        g = try XCTUnwrap(CourseMarks.gpa(try call("gpa")))
        XCTAssertEqual(g.letters.first { $0.letter == "B" }?.points, 3)
    }

    func testAnotherClassKeepsItsOwnPage() throws {
        XCTAssertNil(CourseMarks.course(try JSONValue.parse(#"{"courses": [{"id": 71, "name": "Chemistry", "periods": []}]}"#)))
        XCTAssertNil(CourseMarks.gpa(try JSONValue.parse(#"{"gpa": null, "credits": 0, "terms": [], "points": [], "earlier": []}"#)))
        XCTAssertEqual(CourseMarks.percent(88.6400001), "88.6%")
        XCTAssertEqual(CourseMarks.percent(nil), "–")
        XCTAssertEqual(CourseMarks.gpaText(3.725), "3.73")
    }
}
