import XCTest
@testable import NexusCore

/// Reader's column as the laptop's Reader shows it (nexus desktop/src/web/Reader.tsx readerBlocks; desktop/tests/web.mjs's page).
final class ReaderTextTests: XCTestCase {
    let page = "## Statement\nLe Chatelier's principle predicts the effect of a change.[1]\n> If a system at equilibrium is disturbed, it adjusts.\n• Concentration\n• Pressure\n![The position of equilibrium shifts to the right](https://upload.example/eq.png)\n## Effect of pressure\nRaising the pressure shifts the equilibrium.[citation needed]\n[cut: the page goes on]"

    func testBlocksAsTheLaptopShowsThem() {
        let b = ReaderText.blocks(page)
        XCTAssertEqual(b.map(\.kind), [.heading, .paragraph, .quote, .item, .item, .picture, .heading, .paragraph])
        XCTAssertEqual(b[1].text, "Le Chatelier's principle predicts the effect of a change.")
        XCTAssertEqual(b[5].text, "The position of equilibrium shifts to the right")
        XCTAssertEqual(b[5].src, "https://upload.example/eq.png")
        XCTAssertEqual(b[7].text, "Raising the pressure shifts the equilibrium.")
        XCTAssertEqual(b.map(\.id), Array(0..<8))
        // a kept copy from the iPad's own Read later (paragraphs a blank line apart) reads as paragraphs
        XCTAssertEqual(ReaderText.blocks("One.\n\nTwo.").map(\.kind), [.paragraph, .paragraph])
    }

    func testMinutesAndWhatIsLeft() {
        let b = ReaderText.blocks(Array(repeating: "word", count: 460).joined(separator: " ") + "\n![a picture](https://x.example/p.png)")
        XCTAssertEqual(ReaderText.words(b), 460)
        XCTAssertEqual(ReaderText.minutes(words: 460), 2)
        XCTAssertEqual(ReaderText.left(b, top: 0, atEnd: false), "0% · 2 min left")
        XCTAssertEqual(ReaderText.left(b, top: 1, atEnd: false), "100% · 0 min left")
        XCTAssertEqual(ReaderText.left(b, top: 0, atEnd: true), "Done")
    }

    func testBareTitle() {
        XCTAssertEqual(ReaderText.bareTitle("Le Chatelier's principle - Wikipedia", site: "en.wikipedia.org"), "Le Chatelier's principle")
        XCTAssertEqual(ReaderText.bareTitle("Chemguide", site: "chemguide.co.uk"), "Chemguide")
    }
}
