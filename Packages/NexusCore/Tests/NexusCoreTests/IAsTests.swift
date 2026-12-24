import XCTest
@testable import NexusCore

/// ia.yaml's edits (NexusCore IAs.swift): each changes its own lines only, whatever else the file holds. What the page shows from
/// the two files is SharedCasesTests.testIAs.
final class IAsTests: XCTestCase {
    /// A file with comments, blank lines, keys Nexus doesn't know and an item in another order.
    let kept = """
    # my physics IA
    question: "How does the length change the period?"   # agreed with Ms Rivera
    limit: 3000
    docs:
      - url: https://docs.google.com/document/d/draft00001/edit
        label: Draft
        main: true
    ticks:
      # the ones from October
      c1: 2026-12-20
      AAAB-x_1: 2026-12-21

    feedback:
      - id: f1
        who: Ms Rivera
        from: in person
        at: 2026-12-01
        text: |
          Say what the gradient means
          - and its unit
        colour: red   # mine

      # the call
      - who: Mr Lopez
        id: f2
        text: Shorten the theory
        done: 2026-12-02

    # below here is mine
    later: [a, b]

    """

    func ia(_ t: String) -> IA { IA(kind: .science, yaml: t, docs: nil) }

    func without(_ text: String, _ lines: [String]) -> String {
        var all = text.components(separatedBy: "\n")
        for l in lines { if let i = all.firstIndex(of: l) { all.remove(at: i) } else { XCTFail("no line \(l)") } }
        return all.joined(separator: "\n")
    }

    func testReads() {
        let a = ia(kept)
        XCTAssertNil(a.problem)
        XCTAssertEqual(a.question, "How does the length change the period?")
        XCTAssertEqual(a.mainDraft?.id, "draft00001")
        XCTAssertEqual(a.ticks, ["c1": "2026-12-20", "AAAB-x_1": "2026-12-21"])
        XCTAssertEqual(a.feedback.map(\.id), ["f1", "f2"])
        XCTAssertEqual(a.feedback[0].text, "Say what the gradient means\n- and its unit\n")
        XCTAssertEqual(a.counts, IA.Counts(todo: 1, answered: 0, settled: 1, notes: 0))
        XCTAssertNil(a.syncedAt)
        XCTAssertEqual(IA(kind: .maths, yaml: nil, docs: nil).limit, nil)
        XCTAssertEqual(IA(kind: .economics, yaml: nil, docs: nil).limit, 800)
        XCTAssertNotNil(ia("question: [").problem)
    }

    /// A draft in LaTeX (the core reads the files; nexus ialatex.rs tests that): its parts place the feedback, unless a Google Doc is linked.
    func testLatexDraft() throws {
        let v = try JSONValue.parse(#"{"latex": {"overleaf": true, "parts": [{"name": "1 The cone"}, {"name": "2 Evaluation"}], "sourcesList": ["A Book. 2001."]}}"#)
        let id = "0123456789abcdef01234567"
        let l = IA.latex(v["latex"], yaml: "main: main.tex\noverleaf:\n  project: \(id)\n", pages: 14)
        XCTAssertEqual(l, IA.Latex(overleaf: URL(string: "https://www.overleaf.com/project/" + id), pages: 14, parts: ["1 The cone", "2 Evaluation"], sources: ["A Book. 2001."]))
        XCTAssertEqual(l?.name, "Overleaf draft")
        XCTAssertNil(IA.latex(.null, yaml: nil, pages: nil))
        let plain = IA.latex(v["latex"], yaml: "overleaf: {project: ../x}", pages: 0)
        XCTAssertNil(plain?.overleaf)
        XCTAssertNil(plain?.pages)
        var a = IA(kind: .maths, yaml: "feedback:\n  - id: f1\n    part: the cone\n    text: Say how thick\n", docs: nil)
        XCTAssertEqual(a.groups().map(\.part), ["the cone"])
        a.latex = l
        XCTAssertEqual(a.groups().map(\.part), ["1 The cone"])
        XCTAssertEqual(a.sources, ["A Book. 2001."])
        var b = ia(kept)
        b.latex = l
        XCTAssertNil(b.latexDraft)
        XCTAssertEqual(b.partNames, [])
    }

    func testTickAndUntick() throws {
        let on = try IAEdit.tick(kept, comment: "c9", day: "2026-12-23")
        XCTAssertEqual(on, kept.replacingOccurrences(of: "  AAAB-x_1: 2026-12-21\n", with: "  AAAB-x_1: 2026-12-21\n  c9: 2026-12-23\n"))
        XCTAssertEqual(try IAEdit.tick(on, comment: "c9", day: nil), kept)
        XCTAssertEqual(try IAEdit.tick(kept, comment: "c1", day: nil), without(kept, ["  c1: 2026-12-20"]))
        XCTAssertEqual(try IAEdit.tick(kept, comment: "nope", day: nil), kept)
        // no file yet, and the last tick gone
        let first = try IAEdit.tick("", comment: "c1", day: "2026-12-23")
        XCTAssertEqual(first, "ticks:\n  c1: 2026-12-23\n")
        XCTAssertEqual(ia(try IAEdit.tick(first, comment: "c1", day: nil)).ticks, [:])
        // written in one line
        let flow = "ticks: {c1: 2026-12-20}\nlimit: 2000\n"
        XCTAssertEqual(ia(try IAEdit.tick(flow, comment: "c2", day: "2026-12-23")).ticks, ["c1": "2026-12-20", "c2": "2026-12-23"])
        XCTAssertEqual(try IAEdit.tick("ticks: {}\nlimit: 2000\n", comment: "c2", day: "2026-12-23"), "ticks:\n  c2: 2026-12-23\nlimit: 2000\n")
    }

    func testAddFeedback() throws {
        let f = IA.Feedback(who: "Ms Rivera", from: "WhatsApp", at: "2026-12-23", part: "Conclusion", text: "Units: say which\nand why #2")
        let (out, id) = try IAEdit.add(kept, f)
        XCTAssertTrue(id.hasPrefix("f"))
        let new = "  - id: \(id)\n    who: Ms Rivera\n    from: WhatsApp\n    at: 2026-12-23\n    part: Conclusion\n    text: \"Units: say which\\nand why #2\"\n"
        XCTAssertEqual(out, kept.replacingOccurrences(of: "    done: 2026-12-02\n", with: "    done: 2026-12-02\n" + new))
        XCTAssertEqual(ia(out).feedback.last?.text, f.text)
        XCTAssertEqual(try IAEdit.remove(out, feedback: id), kept)
        // the first one, in a new file
        let (one, oneId) = try IAEdit.add("", f)
        XCTAssertEqual(ia(one).feedback.map(\.id), [oneId])
        XCTAssertEqual(ia(try IAEdit.remove(one, feedback: oneId)).feedback, [])
        XCTAssertEqual(ia(try IAEdit.add("feedback: []\nlimit: 900\n", f).text).limit, 900)
    }

    func testEditFeedback() throws {
        let done = try IAEdit.done(kept, feedback: "f1", day: "2026-12-23")
        XCTAssertEqual(done, kept.replacingOccurrences(of: "    colour: red   # mine\n", with: "    colour: red   # mine\n    done: 2026-12-23\n"))
        XCTAssertEqual(try IAEdit.done(done, feedback: "f1", day: nil), kept)
        XCTAssertEqual(try IAEdit.done(kept, feedback: "f2", day: nil), without(kept, ["    done: 2026-12-02"]))
        // the key on the dash's own line, and a text of several lines
        let who = try IAEdit.change(kept, feedback: "f2", [("who", "Ms Rivera")])
        XCTAssertEqual(who, kept.replacingOccurrences(of: "  - who: Mr Lopez", with: "  - who: Ms Rivera"))
        let text = try IAEdit.change(kept, feedback: "f1", [("text", "Say what it means"), ("part", "")])
        XCTAssertEqual(text, kept.replacingOccurrences(of: "text: |\n      Say what the gradient means\n      - and its unit\n", with: "text: Say what it means\n"))
        XCTAssertEqual(try IAEdit.remove(kept, feedback: "f1").components(separatedBy: "\n").filter { $0.contains("f1") || $0.contains("colour") }, [])
        XCTAssertTrue(try IAEdit.remove(kept, feedback: "f1").contains("  # the call\n  - who: Mr Lopez"))
        XCTAssertThrowsError(try IAEdit.done(kept, feedback: "f9", day: nil))
        // a list at the left edge, items in one line
        let left = "feedback:\n- {id: f1, text: One}\n- id: f2\n  text: Two\nlimit: 2000\n"
        XCTAssertEqual(ia(try IAEdit.done(left, feedback: "f1", day: "2026-12-23")).feedback.map(\.done), ["2026-12-23", nil])
        XCTAssertEqual(try IAEdit.done(left, feedback: "f2", day: "2026-12-23"), "feedback:\n- {id: f1, text: One}\n- id: f2\n  text: Two\n  done: 2026-12-23\nlimit: 2000\n")
    }

    func testQuestion() throws {
        let q = try IAEdit.question(kept, "What is it: a law?")
        XCTAssertEqual(ia(q).question, "What is it: a law?")
        XCTAssertEqual(q.components(separatedBy: "\n").dropFirst(2), kept.components(separatedBy: "\n").dropFirst(2))
        XCTAssertEqual(try IAEdit.question("", "Why?"), "question: Why?\n")
        XCTAssertThrowsError(try IAEdit.question("question: [", "Why?"), "a file that doesn't parse is never written over")
    }

    func testGroupsAndLinks() throws {
        let yaml = """
        docs:
          - {url: "https://docs.google.com/document/d/draft00001/edit", label: Draft, main: true}
          - {url: "https://docs.google.com/document/d/school0001/edit", label: "School's copy"}
        feedback:
          - {id: f1, who: Mr Lopez, at: 2026-12-02, part: Abstract, text: Cut it}
          - {id: f2, who: Mr Lopez, at: 2026-12-03, part: research DESIGN, text: Say why}
          - {id: f3, who: Mr Lopez, at: 2026-12-03, text: Good start}
        """
        func comment(_ id: String, _ part: String, _ placed: Bool, _ at: String) -> String {
            #"{"id":"\#(id)","who":"Ms Rivera","mine":false,"at":"\#(at)","text":"t","quote":"q","part":"\#(part)","placed":\#(placed),"resolved":false,"replies":[]}"#
        }
        let docs = #"{"syncedAt":1766000000000,"docs":[{"id":"school0001","name":"x","words":5,"parts":[],"comments":[\#(comment("s1", "", false, "2026-12-01T08:00:00Z"))]},"#
            + #"{"id":"draft00001","name":"y","modified":"2026-12-04T09:37:25.123Z","words":2229,"parts":[{"name":"1 Research design","words":9},{"name":"2 Data","words":9}],"#
            + #""comments":[\#(comment("c1", "1 Research design", true, "2026-12-01T08:00:00Z")),\#(comment("c2", "", false, "2026-12-01T08:00:00Z"))]}]}"#
        let a = IA(kind: .science, yaml: yaml, docs: docs)
        XCTAssertEqual(a.groups().map { $0.part + " " + $0.items.map(\.itemId).joined(separator: ",") },
                       ["1 Research design f2,c1", "Abstract f1", "On School's copy s1", "The whole IA f3", "Its words have changed since c2"])
        XCTAssertEqual(a.mainDoc?.words, 2229)
        XCTAssertNotNil(a.mainDoc?.editedDay)
        XCTAssertEqual(a.items.first { $0.itemId == "c1" }?.url?.absoluteString, "https://docs.google.com/document/d/draft00001/edit?disco=c1")
        XCTAssertNil(a.items.first { $0.itemId == "f1" }?.url)
        XCTAssertEqual(a.people, ["Mr Lopez", "Ms Rivera"])
        let c = IA.Kind.science.criteria
        XCTAssertEqual(c.map { a.standing($0) }, ["2 to do", "nothing open", nil, nil])
        XCTAssertEqual(IA.Kind.maths.criteria.reduce(0) { $0 + $1.marks }, 20)
    }
}
