import XCTest
@testable import NexusCore

/// The browser's files as the laptop writes them (nexus desktop/backend/src/webfiles.rs tests).
final class WebListsTests: XCTestCase {
    func testBookmarksRoundTripByteForByte() {
        // as the laptop's bookmarks_text writes them (serde_json, preserve_order)
        let laptop = WebLists.head
            + "- {\"url\":\"https://chem.example/b\",\"title\":\"B\",\"subject\":\"chemistry-hl\",\"at\":2}\n"
            + "- {\"url\":\"https://example.com/a?x=1/2\",\"title\":\"A \\\"quoted\\\" page — é\",\"folder\":\"School\",\"from\":\"Chrome\",\"at\":1}\n"
        let items = WebLists.parseBookmarks(laptop)
        XCTAssertEqual(items.count, 2)
        XCTAssertEqual(items[0].subject, "chemistry-hl")
        XCTAssertEqual(items[1].title, "A \"quoted\" page — é")
        XCTAssertEqual(items[1].from, "Chrome")
        XCTAssertEqual(WebLists.bookmarksText(items), laptop)
        let off = WebLists.toggled(items, url: "https://example.com/a?x=1/2", title: "", on: false, now: 9)
        XCTAssertEqual(off.map(\.url), ["https://chem.example/b"])
        let pin = WebLists.pinned(off, url: "https://new.example/", title: "New", subject: "physics-hl", now: 9)
        XCTAssertEqual(pin.first?.subject, "physics-hl")
        XCTAssertEqual(WebLists.json("a\u{01}\tb"), "\"a\\u0001\\tb\"")
    }

    /// (Dec 15 2026) the laptop's top icons (`top`, `spaces`) and an icon taken off the top (`top: false`) survive the iPad
    /// saving the file: a bookmark starred or pinned here used to drop them, and his top icons went
    func testTopIconsSurviveTheIPadSaving() {
        let laptop = WebLists.head
            + "- {\"url\":\"https://www.desmos.com/\",\"title\":\"Desmos\",\"at\":3,\"top\":true,\"spaces\":[\"maths-aa-hl\",\"physics-hl\"]}\n"
            + "- {\"url\":\"https://www.wikipedia.org/\",\"title\":\"Wikipedia\",\"at\":2,\"top\":false}\n"
            + "- {\"url\":\"https://ibo.org/\",\"title\":\"IBO\",\"subject\":\"maths-aa-hl\",\"at\":1}\n"
        let items = WebLists.parseBookmarks(laptop)
        XCTAssertEqual(items[0].top, true)
        XCTAssertEqual(items[0].spaces, ["maths-aa-hl", "physics-hl"])
        XCTAssertEqual(items[1].top, false)
        XCTAssertNil(items[2].top)
        XCTAssertEqual(WebLists.bookmarksText(items), laptop)
        let pin = WebLists.pinned(items, url: "https://new.example/", title: "New", subject: "physics-hl", now: 9)
        XCTAssertTrue(WebLists.bookmarksText(pin).contains("\"top\":true,\"spaces\":[\"maths-aa-hl\",\"physics-hl\"]"))
        XCTAssertTrue(WebLists.bookmarksText(pin).contains("\"top\":false"))
    }

    /// (Dec 16 2026) his place in a Read later page rides on its line, written as the laptop writes it, and goes when done
    func testReadLaterPlaceOnTheLine() {
        let laptop = WebLists.head
            + "- {\"url\":\"https://a.org/\",\"title\":\"A\",\"folder\":\"Read later\",\"at\":3,\"read\":0.43,\"left\":6}\n"
        let items = WebLists.parseBookmarks(laptop)
        XCTAssertEqual(items[0].read, 0.43)
        XCTAssertEqual(items[0].placeWords, "6 min left")
        XCTAssertEqual(WebLists.bookmarksText(items), laptop)
        let half = WebLists.placed(items, url: "https://a.org/", read: 0.5, left: 3)
        XCTAssertTrue(WebLists.bookmarksText(half).contains("\"read\":0.5,\"left\":3"))
        XCTAssertNil(WebLists.placed(items, url: "https://a.org/", read: 1, left: 0)[0].read)
        let blocks = ReaderText.blocks("One two three four.\n\nFive six seven eight.")
        XCTAssertEqual(ReaderText.block(at: 0.5, blocks), 1)
        XCTAssertEqual(ReaderText.place(blocks, top: 1, atEnd: false).read, 0.5)
    }

    func testReadLaterAndHighlights() {
        let t = WebLists.keptText(url: "https://example.com/a", title: "A page", at: 5, text: "Its words.\n\n")
        XCTAssertEqual(t, "---\nurl: https://example.com/a\ntitle: A page\nat: 5\n---\nIts words.\n")
        let k = WebLists.parseKept(t, file: "Read later/A page.md")
        XCTAssertEqual(k?.text, "Its words.")
        XCTAssertEqual(k?.at, 5)
        let md = "---\nurl: https://en.wikipedia.org/wiki/Le_Chatelier\ntitle: Le Chatelier\nsubject: chemistry-hl\n---\n# Le Chatelier\n\nFrom [en.wikipedia.org](https://en.wikipedia.org/wiki/Le_Chatelier)\n\n- the position of equilibrium shifts <!-- h-1 1700 -->\n- a catalyst changes the rate only\n"
        let h = WebLists.parseHighlights(md, file: "Web highlights/Le Chatelier.md")
        XCTAssertEqual(h.map(\.text), ["the position of equilibrium shifts", "a catalyst changes the rate only"])
        XCTAssertEqual(h[0].at, 1700)
        XCTAssertEqual(WebLists.freeName(folder: "Read later", title: "What? A: page.", url: "", taken: { $0 == "Read later/What A page.md" }), "Read later/What A page (2).md")
    }

    func testAddressesAndSpaces() {
        XCTAssertEqual(WebLists.site("https://www.Example.com:8080/x?y"), "example.com")
        XCTAssertEqual(WebLists.target("example.com/a")?.absoluteString, "https://example.com/a")
        XCTAssertEqual(WebLists.target("le chatelier")?.host, "www.google.com")
        let subs: [(id: String, name: String, isClass: Bool)] = [("physics-hl", "Physics HL", true), ("chemistry-hl", "Chemistry HL", true), ("college", "College", false)]
        let tt = Timetable(slots: [.init(days: [1], start: "08:00", end: "09:00", title: "Chemistry"), .init(days: [1], start: "09:00", end: "10:00", title: "Form time")])
        XCTAssertEqual(WebLists.spaces(tt, subs), ["chemistry-hl"])
        XCTAssertEqual(WebLists.spaces(nil, subs), ["physics-hl", "chemistry-hl"])
    }

    func testTranslateInPlace() {
        let t = WebLists.translateURL("https://www.my-site.es/a/b?q=1#top", to: "en")
        XCTAssertEqual(t, "https://www-my--site-es.translate.goog/a/b?q=1&_x_tr_sl=auto&_x_tr_tl=en&_x_tr_hl=en#top")
        XCTAssertTrue(WebLists.isTranslated(t))
        XCTAssertEqual(WebLists.originalURL(t), "https://www.my-site.es/a/b?q=1#top")
        XCTAssertEqual(WebLists.translateURL(t, to: "es"), "https://www-my--site-es.translate.goog/a/b?q=1&_x_tr_sl=auto&_x_tr_tl=es&_x_tr_hl=es#top", "a translated page turns into another language")
        XCTAssertEqual(WebLists.originalURL("https://example.com/"), "https://example.com/")
        XCTAssertEqual(WebLists.translateURL("about:blank"), "about:blank")
    }

    func testSpacesAsHeArrangedThem() {
        let text = """
        # Nexus Browser spaces in his order
        format: nexus-spaces/1
        items:
        - {"id":"money-ideas","name":"Money ideas"}
        - {"id":"chemistry-hl","name":"Chem"}
        - {"id":"own-reading","name":"Reading"}
        - {"id":"own-x"}
        - {"id":"physics-hl","hidden":true}
        - {"id":"gone-project"}
        - {"id":"chemistry-hl","name":"twice"}
        """
        let prefs = WebLists.parseSpaces(text)
        XCTAssertEqual(prefs.map(\.id), ["money-ideas", "chemistry-hl", "own-reading", "physics-hl", "gone-project"], "own-x has no name; an id twice is kept once")
        let out = WebLists.arrange(["physics-hl", "chemistry-hl", "maths-aa"], prefs, subjects: ["money-ideas", "chemistry-hl", "physics-hl", "maths-aa"])
        XCTAssertEqual(out.map(\.id), ["money-ideas", "chemistry-hl", "own-reading", "maths-aa"], "his order, hidden and unknown left out, unlisted classes after")
        XCTAssertEqual(out.map(\.name), ["Money ideas", "Chem", "Reading", ""])
        XCTAssertEqual(WebLists.parseSpaces(nil), [])
        // (Dec 16 2026) a space's icon and new tab background, as Edit spaces writes them; an unknown background is dropped
        let iw = WebLists.parseSpaces("- {\"id\":\"maths\",\"icon\":\"📐\",\"wall\":\"sea\"}\n- {\"id\":\"econ\",\"wall\":\"url(x)\"}")
        XCTAssertEqual(iw.map(\.icon), ["📐", ""])
        XCTAssertEqual(iw.map(\.wall), ["sea", ""])
    }
    // (Dec 16 2026) Copy link takes trackers off, Markdown links, unread counts from a page's title (the laptop's tabbits.ts)
    func testCleanLinksAndUnread() {
        XCTAssertEqual(WebLists.cleanURL("https://example.com/?id=7&utm_source=x&fbclid=y"), "https://example.com/?id=7")
        XCTAssertEqual(WebLists.cleanURL("https://youtu.be/abc?si=zz"), "https://youtu.be/abc")
        XCTAssertEqual(WebLists.cleanURL("https://example.com/?si=keep"), "https://example.com/?si=keep", "si means something elsewhere")
        XCTAssertEqual(WebLists.cleanURL("https://example.com/a#b"), "https://example.com/a#b")
        XCTAssertEqual(WebLists.markdownLink(title: "Example Domain", url: "https://example.com/?id=7&gclid=1"), "[Example Domain](https://example.com/?id=7)")
        XCTAssertEqual(WebLists.unread("(3) Inbox"), "3")
        XCTAssertEqual(WebLists.unread("Inbox (12) - me - Gmail"), "12")
        XCTAssertEqual(WebLists.unread("(12345) WhatsApp"), "999+")
        XCTAssertEqual(WebLists.unread("Plain page"), "")
    }
    // (Dec 14 2026) the laptop's folders of pinned sites: Dia's Not School folders, nested ones together
    func testPinFolders() {
        // (a closure: the init gained top and spaces, so its six-argument reference no longer names it)
        let B = { (u: String, t: String, f: String, s: String, fr: String, at: Int64) in WebLists.Bookmark(url: u, title: t, folder: f, subject: s, from: fr, at: at) }
        let pins = [B("https://a.test/", "Coursera", "other › Projects › Coursera", "s", "", 0),
                    B("https://deepl.com/", "DeepL", "", "s", "", 0),
                    B("https://b.test/", "Audio", "other › Projects › AudioProject", "s", "", 0),
                    B("https://c.test/", "Notes", "other", "s", "", 0),
                    B("https://cam.test/", "Cambridge", "College Stuff › Cambridge Engineering", "s", "", 0),
                    B("https://d.test/", "Arduino", "other › Projects › Coursera", "s", "", 0),
                    B("https://later.test/", "Later", "Read later", "s", "", 0)]
        let r = WebLists.pinFolders(pins)
        XCTAssertEqual(r.loose.map(\.title), ["DeepL", "Later"], "loose ones, Read later among them")
        XCTAssertEqual(r.folders.map(\.name), ["other", "College Stuff"], "top folders in the order their first site comes")
        XCTAssertEqual(r.folders[0].items.map(\.path), ["", "Projects › Coursera", "Projects › Coursera", "Projects › AudioProject"], "its own sites first, then each inner folder together")
        XCTAssertEqual(r.folders[0].items.map(\.bookmark.title), ["Notes", "Coursera", "Arduino", "Audio"])
        XCTAssertEqual(r.folders[1].items.map(\.path), ["Cambridge Engineering"])
    }
}
