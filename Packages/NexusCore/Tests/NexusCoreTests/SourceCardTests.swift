import XCTest
@testable import NexusCore

/// Cards of something to watch, hear or read (SourceCard.swift): the same answers as the laptop's desktop/src/sources.
final class SourceCardTests: XCTestCase {
    private func note(url: String? = nil, source: String? = nil, mark: String? = nil, sound: String? = nil, length: Double? = nil, at: Double? = nil, by: String? = nil) -> CardNote {
        CardNote(id: "a", path: "brain/x.md", title: "T", source: source, at: at, mark: mark, url: url, by: by, length: length, sound: sound)
    }

    func testALoneAddress() {
        XCTAssertEqual(SourceCard.linkOnly(" https://news.example/tides \n"), "https://news.example/tides")
        XCTAssertEqual(SourceCard.linkOnly("HTTP://a.b"), "HTTP://a.b")
        for no in ["see https://news.example/tides", "https://a.example https://b.example", "https://localhost/x", "news.example", ""] {
            XCTAssertNil(SourceCard.linkOnly(no), no)
        }
        XCTAssertEqual(SourceCard.siteOf("https://www.News.example:8080/a?b=c"), "news.example")
    }

    func testYouTubesIds() {
        for yes in ["https://www.youtube.com/watch?v=dQw4w9WgXcQ&t=12", "https://youtu.be/dQw4w9WgXcQ?si=x", "https://m.youtube.com/shorts/dQw4w9WgXcQ",
                    "https://www.youtube-nocookie.com/embed/dQw4w9WgXcQ", "https://youtube.com/live/dQw4w9WgXcQ/"] {
            XCTAssertEqual(SourceCard.youtubeId(yes), "dQw4w9WgXcQ", yes)
        }
        for no in ["https://www.youtube.com/@channel", "https://notyoutube.com/watch?v=dQw4w9WgXcQ", "https://youtu.be/short", "https://www.youtube.com/watch?list=PL1"] {
            XCTAssertNil(SourceCard.youtubeId(no), no)
        }
    }

    func testWhatACardIsOf() {
        XCTAssertEqual(SourceCard.what(note(url: "https://youtu.be/dQw4w9WgXcQ")), .video)
        XCTAssertEqual(SourceCard.what(note(url: "https://pod.example/1", sound: "https://pod.example/1.mp3")), .sound)
        XCTAssertEqual(SourceCard.what(note(url: "https://news.example/tides")), .page)
        XCTAssertEqual(SourceCard.what(note(source: "Books/Alice.epub")), .book)
        XCTAssertNil(SourceCard.what(note(source: "Books/Alice.epub", mark: "h1")), "a highlight's card stays a card of words")
        XCTAssertNil(SourceCard.what(note(source: "files/R.pdf")))
        XCTAssertNil(SourceCard.what(note()))
        XCTAssertTrue(SourceCard.isShow("https://podcasts.apple.com/gb/podcast/water/id123"))
        XCTAssertFalse(SourceCard.isShow("https://podcasts.apple.com/gb/podcast/water/id123?i=9"))
        XCTAssertTrue(SourceCard.isShow("https://pod.example/feed/"))
        XCTAssertFalse(SourceCard.isShow("https://pod.example/feeding"))
    }

    func testTheNotesNewFields() throws {
        let v = try JSONValue.parse(#"{"id":"a","path":"brain/x.md","title":"T","kind":"video","url":"https://youtu.be/dQw4w9WgXcQ","by":"The Chemistry Room","length":613,"where":"Chapter 3: Tea","source":"Books/Alice.epub"}"#)
        let n = try XCTUnwrap(CardNote(v))
        XCTAssertEqual(n.kind, "video")
        XCTAssertEqual(n.by, "The Chemistry Room")
        XCTAssertEqual(n.length, 613)
        XCTAssertEqual(n.sourceWords, "Alice, Chapter 3: Tea")
        XCTAssertEqual(SourceCard.picture(n), "https://i.ytimg.com/vi/dQw4w9WgXcQ/hqdefault.jpg")
        XCTAssertEqual(SourceCard.by(note(url: "https://youtu.be/dQw4w9WgXcQ")), "YouTube")
        XCTAssertEqual(SourceCard.by(note(url: "https://www.news.example/a")), "news.example")
    }

    func testMomentsInTheWords() {
        XCTAssertEqual(SourceCard.timeLink(754.8), "[12:34](#t=754)")
        XCTAssertEqual(SourceCard.timeLink(3723), "[1:02:03](#t=3723)")
        let s = "é [1:14](#t=74) Oxidation is **loss**\n[4:32](#t=272) Half"
        let m = SourceCard.moments(s)
        XCTAssertEqual(m.map(\.at), [74, 272])
        XCTAssertEqual((s as NSString).substring(with: m[0].shown), "1:14")
        XCTAssertEqual((s as NSString).substring(with: m[1].link), "[4:32](#t=272)")
        XCTAssertTrue(SourceCard.moments("[a](#t=x) [b](https://c.example)").isEmpty)
        XCTAssertEqual(SourceCard.plainTimes(s), "é 1:14 Oxidation is **loss**\n4:32 Half")
        XCTAssertEqual(BoardCards.plain("[1:14](#t=74) Oxidation is **loss**"), "1:14 Oxidation is loss")
        XCTAssertEqual(SourceCard.withLine("", "[0:05](#t=5)"), "[0:05](#t=5)")
        XCTAssertEqual(SourceCard.withLine("Words\n\n", "[0:05](#t=5)"), "Words\n\n[0:05](#t=5)")
        XCTAssertEqual(SourceCard.withLine("Words\n\n[0:02](#t=2) a\n", "[0:05](#t=5)"), "Words\n\n[0:02](#t=2) a\n[0:05](#t=5)")
    }

    func testWhereHeStopped() {
        var h = SourceCard.Heard()
        h.keep("a", 74.9, now: 1)
        XCTAssertEqual(h.to("a"), 74)
        h.keep("a", 0.4, now: 2)
        XCTAssertEqual(h.to("a"), 0)
        for i in 0..<230 { h.keep("c\(i)", 10, now: Double(i)) }
        XCTAssertEqual(h.at.count, 200)
        XCTAssertEqual(h.to("c0"), 0, "the oldest goes")
        XCTAssertEqual(h.to("c229"), 10)

        let v = note(url: "https://youtu.be/dQw4w9WgXcQ?t=1m30s", length: 600)
        XCTAssertEqual(SourceCard.start(v, heard: 74), 74)
        XCTAssertEqual(SourceCard.start(v, heard: 597), 90, "at its end: from where the link says")
        XCTAssertEqual(SourceCard.start(note(at: 12), heard: 0), 12)
        XCTAssertEqual(SourceCard.starts("https://youtu.be/dQw4w9WgXcQ?t=754"), 754)
        XCTAssertEqual(SourceCard.starts("https://youtu.be/dQw4w9WgXcQ?a=1&t=1h2m3s"), 3723)
        XCTAssertNil(SourceCard.starts("https://x.example/?t=soon"))
        XCTAssertEqual(SourceCard.nextSpeed(1), 1.25)
        XCTAssertEqual(SourceCard.nextSpeed(2), 1)
        XCTAssertEqual(SourceCard.speedWords(1.5), "1.5×")
        XCTAssertEqual(SourceCard.speedWords(2), "2×")
    }

    func testAnAddressIsReadRoundByRound() async throws {
        let first = "https://short.example/a", then = "https://news.example/tides"
        var asked: [JSONValue] = [], fetched: [String] = []
        let l = try await SourceCard.look(first, ask: { a in
            let pages = a.first { $0.0 == "pages" }?.1 ?? .null
            asked.append(pages)
            switch asked.count {
            case 1: return .object([("want", .array([.string(first)]))])
            case 2: return .object([("want", .array([.string(then), .string("https://news.example/pic")]))])
            default: return .object([("kind", .string("page")), ("url", .string(then)), ("title", .string("What pulls the tides")), ("by", .string("The News"))])
            }
        }, fetch: { want in
            fetched += want
            return [first: .to(then), then: .words("<title>")]
        })
        XCTAssertEqual(l?.title, "What pulls the tides")
        XCTAssertEqual(fetched, [first, then, "https://news.example/pic"])
        XCTAssertEqual(asked[0], .object([]))
        XCTAssertEqual(asked[2], .object([(first, .object([("to", .string(then))])), (then, .string("<title>")), ("https://news.example/pic", .null)]))
    }

    func testAnAddressThatNeverEndsAndAnOldCore() async throws {
        var n = 0
        let l = try await SourceCard.look("https://a.example", ask: { _ in n += 1; return .object([("want", .array([.string("https://a.example/\(n)")]))]) }, fetch: { _ in [:] })
        XCTAssertNil(l)
        XCTAssertEqual(n, 7, "six rounds of reading")
        // the same page wanted again: it stops
        var m = 0
        let same = try await SourceCard.look("https://a.example", ask: { _ in m += 1; return .object([("want", .array([.string("https://a.example/")]))]) }, fetch: { _ in [:] })
        XCTAssertNil(same)
        XCTAssertEqual(m, 2)
        do {
            _ = try await SourceCard.look("https://a.example", ask: { _ in throw SharedBackend.Failure(description: "unknown command: sourceLook") }, fetch: { _ in [:] })
            XCTFail("an old core's words are thrown")
        } catch {}
    }

    func testWhatIsFilledIn() throws {
        let l = try XCTUnwrap(SourceCard.Look(JSONValue.parse(#"{"kind":"video","url":"u","title":"Redox in ten minutes","by":"Room","length":613,"pic":"https://p.example/a.jpg"}"#)))
        var n = note(url: "https://youtu.be/dQw4w9WgXcQ")
        n.title = "YouTube video"
        XCTAssertEqual(SourceCard.filling(n, l, guess: "YouTube video").map(\.0), ["by", "pic", "length", "title"])
        n.title = "My own title"; n.by = "Me"
        XCTAssertEqual(SourceCard.filling(n, l, guess: "YouTube video").map(\.0), ["pic", "length"])
        let show = try XCTUnwrap(SourceCard.Look(JSONValue.parse(#"{"kind":"show","url":"https://pod.example/feed","title":"Water","episodes":[{"title":"Rivers","sound":"https://pod.example/1.mp3","length":60,"url":"https://pod.example/feed"},{"title":"No sound"}]}"#)))
        XCTAssertEqual(show.episodes.count, 1)
        XCTAssertEqual(JSONValue.object(SourceCard.picking(show.episodes[0])), .object([("title", .string("Rivers")), ("url", .string("https://pod.example/1.mp3")), ("length", .number(60)), ("sound", .string("https://pod.example/1.mp3"))]))
        XCTAssertEqual(SourceCard.guess("https://youtu.be/dQw4w9WgXcQ"), "YouTube video")
        XCTAssertEqual(SourceCard.guess("https://www.news.example/a"), "news.example")
    }
}
