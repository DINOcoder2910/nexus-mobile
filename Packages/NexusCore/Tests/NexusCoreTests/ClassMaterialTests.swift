import XCTest
@testable import NexusCore

/// Class material from Schoology through the G14 (ClassMaterial.swift): the status the G14 answers, where the button shows, the words.
final class ClassMaterialTests: XCTestCase {
    func testStatusAsTheG14WritesIt() {
        let s = ClassMaterial.status("""
        {"last":"2026-11-23T08:10","signedOut":false,"error":null,"failed":[],"made":["notebooks/Chem/R3.2/R3.2.8.board"],"running":false,"ready":true,"roots":["notebooks/Chem","notebooks/Maths"]}
        """)
        XCTAssertEqual(s?.made, ["notebooks/Chem/R3.2/R3.2.8.board"])
        XCTAssertEqual(s?.roots, ["notebooks/Chem", "notebooks/Maths"])
        XCTAssertNil(s?.error)
        XCTAssertEqual(s?.last, "2026-11-23T08:10")
        XCTAssertNil(ClassMaterial.status("not json"))
    }

    func testTheButtonShowsOnTheNotebooksItFills() {
        let roots = ["notebooks/Chemistry HL/Chem HL Notes - G12"]
        XCTAssertTrue(ClassMaterial.shows(on: "notebooks/Chemistry HL/Chem HL Notes - G12", roots: roots))
        XCTAssertTrue(ClassMaterial.shows(on: "notebooks/Chemistry HL/Chem HL Notes - G12/R3.2 Redox", roots: roots))
        XCTAssertTrue(ClassMaterial.shows(on: "notebooks/Chemistry HL", roots: roots))
        XCTAssertFalse(ClassMaterial.shows(on: "notebooks/Chem", roots: roots))
        XCTAssertFalse(ClassMaterial.shows(on: "notebooks/Spanish", roots: roots))
        XCTAssertFalse(ClassMaterial.shows(on: "notebooks/Chemistry HL", roots: []))
    }

    func testWords() {
        var s = ClassMaterial.Status()
        XCTAssertEqual(ClassMaterial.words(s), "Nothing new on Schoology.")
        s.made = ["notebooks/C/R3.2/R3.2.8.board"]
        XCTAssertEqual(ClassMaterial.words(s), "New board: R3.2.8.")
        s.made = ["a/R3.2.8.board", "b/L1/Lesson 78 Limits.board", "c/x.board", "d/y.board"]
        XCTAssertEqual(ClassMaterial.words(s), "New boards: R3.2.8, Lesson 78 Limits and 2 more.")
        s.failed = ["x.pdf: 404"]
        XCTAssertTrue(ClassMaterial.words(s).hasSuffix(" One file didn't come."))
        s.running = true
        XCTAssertEqual(ClassMaterial.words(s), "Checking Schoology…")
        s = ClassMaterial.Status()
        s.signedOut = true
        XCTAssertTrue(ClassMaterial.words(s).hasPrefix("Schoology signed you out."))
        s = ClassMaterial.Status()
        s.error = "the hub is down"
        XCTAssertEqual(ClassMaterial.words(s), "Couldn't check Schoology: the hub is down")
    }

    /// A look reads the grades page too (nexus grades.rs schoologyGrades): what it changed is said after the boards.
    func testGradesFromTheStatusAndTheirWords() {
        let s = ClassMaterial.status("""
        {"made":[],"running":false,"grades":[{"file":"classes/chemistry/grades/grades.yaml","course":"Chem 12 HL-B","new":2,"changed":1},{"file":"classes/maths/grades/grades.yaml","course":"Math AA HL-12-A","new":0,"changed":0}]}
        """)
        XCTAssertEqual(s?.grades, [ClassMaterial.GradeRead(course: "Chem 12 HL-B", new: 2, changed: 1), ClassMaterial.GradeRead(course: "Math AA HL-12-A")])
        XCTAssertEqual(s.map(ClassMaterial.words), "Grades: 2 new and 1 updated in Chem 12 HL-B.")
        var t = ClassMaterial.Status()
        t.made = ["a/R3.2.8.board"]
        t.grades = [ClassMaterial.GradeRead(course: "Chem 12 HL-B", changed: 1), ClassMaterial.GradeRead(course: "Physics HL", new: 1)]
        XCTAssertEqual(ClassMaterial.words(t), "New board: R3.2.8. Grades: 1 updated in Chem 12 HL-B; 1 new in Physics HL.")
        // nothing moved: the plain line; a page that couldn't be read is said at the end
        t = ClassMaterial.Status()
        t.grades = [ClassMaterial.GradeRead(course: "Chem 12 HL-B")]
        XCTAssertEqual(ClassMaterial.words(t), "Nothing new on Schoology.")
        t.grades = [ClassMaterial.GradeRead(course: "", error: "https://x/grades/grades answered 500")]
        XCTAssertEqual(ClassMaterial.words(t), "Nothing new on Schoology. Grades couldn't be read.")
        XCTAssertNil(ClassMaterial.gradesWords([]))
    }
}
