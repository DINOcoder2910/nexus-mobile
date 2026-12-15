import XCTest
@testable import NexusCore

final class LensCardsTests: XCTestCase {
    func testReadsTheLaptopsLensCards() throws {
        let v = try JSONValue.parse(#"""
        {"q":"oxidation","found":[],"pdfs":[],"counts":{"card":3},"cards":[
          {"subject":{"id":"chemistry","name":"Chemistry HL","color":"#0a7"},"deck":"redox","deckTitle":"Redox","id":"oilrig",
           "front":"Oxidation (OIL RIG)","back":"Oxidation Is Loss of electrons, Reduction Is Gain"},
          {"subject":{"id":"chemistry","name":"Chemistry HL"},"deck":"redox","deckTitle":"Redox","id":"blank","front":"","back":"x"},
          {"subject":{"id":"chemistry","name":"Chemistry HL"},"deck":"redox","deckTitle":"Redox","id":"agent","front":"Oxidising agent","back":""}
        ]}
        """#)
        let cards = LensCard.read(v)
        XCTAssertEqual(cards.map(\.id), ["redox:oilrig", "redox:agent"], "a card without a front is left out")
        XCTAssertEqual(cards[0].subjectId, "chemistry")
        XCTAssertEqual(cards[0].sub, "Oxidation Is Loss of electrons, Reduction Is Gain · Chemistry HL › Redox")
        XCTAssertEqual(cards[1].sub, "Chemistry HL › Redox", "no back: only where it lives")
    }

    func testNothingFoundOrAnOlderBackend() throws {
        XCTAssertEqual(LensCard.read(try JSONValue.parse(#"{"cards":[]}"#)), [])
        XCTAssertEqual(LensCard.read(try JSONValue.parse(#"{"items":[]}"#)), [], "a backend before Lens has no cards")
    }
}
