import XCTest
@testable import NexusCore

final class PaperCiteTests: XCTestCase {
    func paper(_ extra: [(String, JSONValue)] = []) -> LibraryPaper {
        LibraryPaper(.object(extra + [
            ("id", .string("p1")), ("type", .string("article")), ("title", .string("Rates of reaction in water")),
            ("authors", .array([.string("Smith, John A."), .string("Rao, Priya")])), ("year", .string("2021")),
            ("journal", .string("Journal of Chemistry")), ("volume", .string("12")), ("issue", .string("3")), ("pages", .string("45-60")),
            ("doi", .string("10.1000/xyz")), ("tags", .array([.string("IA")])),
        ]))
    }

    func testAPA() {
        XCTAssertEqual(PaperCite.apa(paper()), "Smith, J. A., & Rao, P. (2021). Rates of reaction in water. Journal of Chemistry, 12(3), 45-60. https://doi.org/10.1000/xyz")
    }

    func testMLA() {
        XCTAssertEqual(PaperCite.mla(paper()), "Smith, John A., and Priya Rao. “Rates of reaction in water.” Journal of Chemistry, vol. 12, no. 3, 2021, pp. 45-60. https://doi.org/10.1000/xyz")
    }

    func testBookAndList() {
        let b = paper([("type", .string("book")), ("publisher", .string("Oxford"))])
        XCTAssertTrue(PaperCite.apa(b).contains("Rates of reaction in water. Oxford."), PaperCite.apa(b))
        XCTAssertEqual(paper().byline, "Smith & Rao · 2021 · Journal of Chemistry")
        XCTAssertEqual(paper().read, "to read", "no reading status = to read")
    }

    /// an IA's or the EE's page lists the papers that are for it (the laptop's PageSources.tsx sourceFor)
    func testSourceForAPage() {
        XCTAssertTrue(PaperCite.sourceFor(page: "Chemistry IA", forWhat: "Chemistry IA"))
        XCTAssertTrue(PaperCite.sourceFor(page: "Physics IA: pendulum damping", forWhat: "physics ia"))
        XCTAssertTrue(PaperCite.sourceFor(page: "Extended Essay", forWhat: "EE"), "both are the EE")
        XCTAssertTrue(PaperCite.sourceFor(page: "EE (History)", forWhat: "extended essay"))
        XCTAssertFalse(PaperCite.sourceFor(page: "Chemistry HL", forWhat: "Chemistry IA"))
        XCTAssertFalse(PaperCite.sourceFor(page: "Physics IA", forWhat: ""), "a paper for nothing is on no page")
        XCTAssertFalse(PaperCite.sourceFor(page: "Freelance", forWhat: "Free"), "whole words only")
    }
}
