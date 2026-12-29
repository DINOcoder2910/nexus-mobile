import XCTest
@testable import NexusCore

/// What runs where (Engines.swift): the picks, the engine a part gets, the hub's requests to Ollama and its answers.
final class EnginesTests: XCTestCase {
    func testAPartWithNoPickFollowsTheSwitch() {
        for part in ["ask", "explain", "dictation", "live", nil] {
            XCTAssertEqual(Engines.engine(for: part, picks: [:], mode: .api), .api(model: nil))
            XCTAssertEqual(Engines.engine(for: part, picks: [:], mode: .plan), .plan(model: nil))
        }
        // another part's pick says nothing about this one, nor about a question with no part
        let picks = ["ask": EnginePick(on: .g14, model: "qwen3.5:4b")]
        XCTAssertEqual(Engines.engine(for: "explain", picks: picks, mode: .plan), .plan(model: nil))
        XCTAssertEqual(Engines.engine(for: nil, picks: picks, mode: .api), .api(model: nil))
    }

    func testAPickWinsOverTheSwitch() {
        let picks = ["ask": EnginePick(on: .g14, model: "qwen3.5:4b"), "explain": EnginePick(on: .api, model: "opus"), "live": EnginePick(on: .plan)]
        XCTAssertEqual(Engines.engine(for: "ask", picks: picks, mode: .api), .g14(model: "qwen3.5:4b"))
        XCTAssertEqual(Engines.engine(for: "explain", picks: picks, mode: .plan), .api(model: "opus"))
        XCTAssertEqual(Engines.engine(for: "live", picks: picks, mode: .api), .plan(model: nil))
        // a G14 pick without its model stays on the G14 (and says so), never the API
        XCTAssertEqual(Engines.engine(for: "ask", picks: ["ask": EnginePick(on: .g14)], mode: .api), .g14(model: ""))
    }

    func testThePicksAreKeptAsTheLaptopHasThem() {
        let picks = ["dictation": EnginePick(on: .g14, model: "qwen3.5:4b"), "ask": EnginePick(on: .plan)]
        let text = Engines.write(picks)
        XCTAssertEqual(try? JSONValue.parse(text), try? JSONValue.parse(#"{"ask": {"on": "plan"}, "dictation": {"on": "g14", "model": "qwen3.5:4b"}}"#))
        XCTAssertEqual(Engines.read(text), picks)
        XCTAssertEqual(Engines.read(nil), [:])
        XCTAssertEqual(Engines.read("not json"), [:])
        XCTAssertEqual(Engines.read(#"{"ask": {"on": "duo", "model": "x"}, "explain": null}"#), [:], "the laptop's own models aren't here")
        XCTAssertEqual(Engines.words(nil), "Same as above")
        XCTAssertEqual(Engines.words(picks["dictation"]), "G14 · qwen3.5:4b")
    }

    func testTheModelsOnTheG14() {
        let body = #"{"models": [{"name": "qwen3.5:4b", "size": 3389983735, "details": {"family": "qwen35"}}, {"name": "nomic-embed-text:latest", "size": 274302450, "details": {"family": "nomic-bert"}}, {"name": "gpt-oss:20b", "size": 13793441244}]}"#
        let models = HubModels.parse(body)
        XCTAssertEqual(models?.map(\.name), ["qwen3.5:4b", "gpt-oss:20b"])
        XCTAssertEqual(models?.map(\.size), ["3.4 GB", "14 GB"])
        XCTAssertEqual(HubModels.parse(#"{"models": []}"#), [])
        XCTAssertNil(HubModels.parse(#"{"error": "x"}"#))
        XCTAssertNil(HubModels.parse("<html>"))
    }

    func testWhyTheHubRefused() {
        XCTAssertEqual(HubModels.problem(status: 404, body: #"{"error": "unknown request"}"#), HubModels.update)
        XCTAssertEqual(HubModels.problem(status: 403, body: ""), HubModels.update)
        XCTAssertEqual(HubModels.problem(status: 404, body: #"{"error": "unknown request"}"#, model: "qwen3.5:4b"), HubModels.update)
        XCTAssertEqual(HubModels.problem(status: 404, body: #"{"error": "model 'qwen3.5:4b' not found"}"#, model: "qwen3.5:4b"), "qwen3.5:4b isn't on the G14. Pick another in Settings › Claude.")
        XCTAssertEqual(HubModels.problem(status: 503, body: #"{"error": "Ollama isn't running on g14."}"#), "Ollama isn't running on g14.")
        XCTAssertEqual(HubModels.problem(status: 500, body: ""), "The G14 answered with an error (500).")
    }

    func testTheQuestionToOllama() throws {
        let r = ClaudeRequest(model: "haiku", system: "Tidy.", messages: [.user("<said>um hi</said>")])
        let b = try HubModels.chatBody(r, model: "qwen3.5:4b", stream: false, think: false)
        XCTAssertEqual(b["model"]?.string, "qwen3.5:4b")
        XCTAssertEqual(b["stream"]?.bool, false)
        XCTAssertEqual(b["think"]?.bool, false)
        XCTAssertEqual(b["messages"]?.array?.map { $0["role"]?.string }, ["system", "user"])
        XCTAssertEqual(b["messages"]?.array?.last?["content"]?.string, "<said>um hi</said>")
        XCTAssertNil(b["messages"]?.array?.last?["images"])

        let seen = ClaudeRequest(model: "sonnet", system: "", messages: [ClaudeMessage(role: "user", content: [.image(mediaType: "image/jpeg", base64: "QUJD"), .text("this step?")])])
        let c = try HubModels.chatBody(seen, model: "gemma3:12b", stream: true)
        XCTAssertEqual(c["stream"]?.bool, true)
        XCTAssertNil(c["think"])
        XCTAssertEqual(c["messages"]?.array?.count, 1)
        XCTAssertEqual(c["messages"]?.array?.first?["images"], .array([.string("QUJD")]))

        XCTAssertThrowsError(try HubModels.chatBody(r, model: "", stream: true))
        let pdf = ClaudeRequest(model: "sonnet", system: "", messages: [ClaudeMessage(role: "user", content: [.document(mediaType: "application/pdf", base64: "QUJD")])])
        XCTAssertThrowsError(try HubModels.chatBody(pdf, model: "gemma3:12b", stream: true))
    }

    func testTheRoomAQuestionGets() {
        XCTAssertEqual(HubModels.context(characters: 900, pictures: 0, answer: 2048), 8192)
        XCTAssertEqual(HubModels.context(characters: 30_000, pictures: 1, answer: 2048), 16_384)
        XCTAssertEqual(HubModels.context(characters: 900_000, pictures: 0, answer: 2048), 65_536)
    }

    func testOllamasAnswer() {
        XCTAssertEqual(HubModels.event(#"{"model": "m", "message": {"role": "assistant", "content": "Hel"}, "done": false}"#), .text("Hel"))
        XCTAssertEqual(HubModels.event(#"{"model": "m", "message": {"role": "assistant", "content": ""}, "done": true}"#), .done(text: "", model: "m"))
        XCTAssertEqual(HubModels.event(#"{"error": "out of memory"}"#), .error("out of memory"))
        XCTAssertEqual(HubModels.event(#"{"message": {"content": "", "thinking": "so"}, "done": false}"#), .other)
        XCTAssertEqual(HubModels.event(""), .other)
        XCTAssertEqual(HubModels.withoutThinking("<think>so the</think>\nAt 4."), "At 4.")
        XCTAssertEqual(HubModels.withoutThinking("so the</think> At 4."), "At 4.")
        XCTAssertEqual(HubModels.withoutThinking("At 4. <think>was it"), "At 4.")
        XCTAssertEqual(HubModels.withoutThinking("At 4."), "At 4.")
    }

    func testWordsWithoutAModel() {
        XCTAssertEqual(DictatedWords.rules("Um, so I think the the call is at at 4, uh, tomorrow"), "So I think the call is at 4, tomorrow")
        XCTAssertEqual(DictatedWords.rules("It was very very good, I know that that works"), "It was very very good, I know that that works")
        XCTAssertEqual(DictatedWords.rules("Finish the essay um. Then send it"), "Finish the essay. Then send it")
        XCTAssertEqual(DictatedWords.rules("um"), "um")
        XCTAssertEqual(DictatedWords.rules("Wir treffen uns um acht"), "Wir treffen uns um acht")
        XCTAssertEqual(DictatedWords.rules(""), "")
    }

    func testTheBackendsTidyIsDictations() {
        XCTAssertEqual(Engines.part(ofSystem: "You tidy dictated speech. Between <said> and </said> are words someone spoke"), "dictation")
        XCTAssertNil(Engines.part(ofSystem: "You mark essays."))
        XCTAssertTrue(Engines.parts.contains { $0.id == "dictation" })
    }
}
