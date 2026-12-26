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

    func testReadsLessonsAndBankQuestions() throws {
        let v = try JSONValue.parse(#"""
        {"q":"oxidation","cards":[],"counts":{"lesson":2,"question":2},"indexing":false,"lessons":[
          {"subject":{"id":"chemistry-hl","name":"Chemistry HL","color":"#0a7"},"id":"r3-2-redox","title":"Redox","unit":"R3.2","unitTitle":"Electron transfer",
           "section":"Oxidation states","at":"learn:r3-2-redox~at:Oxidation%20states","done":true,
           "pieces":[{"t":"The ","hit":false},{"t":"oxidation","hit":true},{"t":"\n state goes up","hit":false}]},
          {"subject":{"id":"chemistry-hl","name":"Chemistry HL"},"id":"r3-1","title":"Acids","unit":"","unitTitle":"","section":null,"at":"learn:r3-1","done":false,"pieces":[]},
          {"subject":{"id":"chemistry-hl"},"id":"","title":"No id"}
        ],"questions":[
          {"subject":{"id":"chemistry-hl","name":"Chemistry HL"},"paper":"classes/chemistry-hl/files/Mole.pdf","title":"Mole test","q":"2:3","label":"Part 2, question 3",
           "marks":2,"mark":"done","done":true,"at":"bankq:x:y","pieces":[{"t":"State the oxidation","hit":true}]},
          {"subject":{"id":"chemistry-hl","name":"Chemistry HL"},"paper":"p.pdf","title":"","q":"1","label":"Question 1","marks":null,"mark":null,"done":false,"pieces":[]},
          {"subject":{"id":"chemistry-hl"},"paper":"","q":"1"}
        ]}
        """#)
        let a = LensAnswer(v)
        XCTAssertEqual(a.lessons.map(\.place), ["r3-2-redox~at:Oxidation%20states", "r3-1"])
        XCTAssertEqual(a.lessons[0].line, "Redox · Oxidation states")
        XCTAssertEqual(a.lessons[0].sub, "Done · The oxidation state goes up · Chemistry HL › Unit R3.2 Electron transfer")
        XCTAssertEqual([a.lessons[1].line, a.lessons[1].sub], ["Acids", "Chemistry HL › Learn"])
        XCTAssertEqual(a.questions.map(\.q), ["2:3", "1"])
        XCTAssertEqual(a.questions[0].line, "Part 2, question 3 · 2 marks · Mole test")
        XCTAssertEqual(a.questions[0].sub, "Done · State the oxidation · Chemistry HL")
        XCTAssertEqual([a.questions[1].line, a.questions[1].sub], ["Question 1", "Chemistry HL"])
        XCTAssertEqual(LensAnswer(try JSONValue.parse(#"{"q":"x","cards":[],"found":[]}"#)), LensAnswer(), "a core from before them")
    }
}
