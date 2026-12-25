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

    /// (Dec 17 2026, the browser polish pass) a pin renamed keeps everything else; one moved to another space is that space's pin
    func testPinRenamedAndMoved() {
        let items = [WebLists.Bookmark(url: "https://www.desmos.com/", title: "Desmos", at: 1)]
        let pinned = WebLists.pinned(items, url: "https://www.desmos.com/", title: "Desmos", subject: "maths", now: 2)
        let named = WebLists.renamed(pinned, url: "https://www.desmos.com/", title: "  Graphs \n")
        XCTAssertEqual(named.first?.title, "Graphs")
        XCTAssertEqual(named.first?.subject, "maths")
        XCTAssertEqual(WebLists.renamed(named, url: "https://www.desmos.com/", title: "  "), named)
        let moved = WebLists.pinned(named, url: "https://www.desmos.com/", title: "Graphs", subject: "chemistry", now: 3)
        XCTAssertEqual(moved.map(\.subject), ["chemistry"])
        XCTAssertEqual(moved.count, 1)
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

    func testASignInPageMayOpenItsApp() {
        for s in ["claude://login?code=1", "adskidmgr:/login?code=1", "Slack://open"] { XCTAssertTrue(WebLists.opensApp(URL(string: s)!), s) }
        for s in ["https://claude.ai", "about:blank", "javascript:void(0)", "file:///a", "mailto:a@b.org", "nexus://mail"] { XCTAssertFalse(WebLists.opensApp(URL(string: s)!), s) }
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

    /// (Dec 17 2026) pin folders move as a whole: before another, inside another, out to the top; and come off the pins
    func testPinFolderMoves() {
        let S = "physics"
        let pins = [WebLists.Bookmark(url: "d", title: "DeepL", subject: S),
                    WebLists.Bookmark(url: "u1", title: "CNNs", folder: "Uni", subject: S),
                    WebLists.Bookmark(url: "u2", title: "Arduino", folder: "Uni › Labs", subject: S),
                    WebLists.Bookmark(url: "x", title: "Other space", folder: "Uni", subject: "chemistry"),
                    WebLists.Bookmark(url: "p", title: "PhET", folder: "Sims", subject: S)]
        // Sims before Uni
        let a = WebLists.movedFolder(pins, subject: S, folder: "Sims", to: "", before: "u1")
        XCTAssertEqual(a.map(\.url), ["d", "p", "u1", "u2", "x"])
        XCTAssertEqual(WebLists.pinFolders(a.filter { $0.subject == S }).folders.map(\.name), ["Sims", "Uni"])
        // Uni inside Sims, its own inner folder with it; another space's Uni untouched
        let b = WebLists.movedFolder(pins, subject: S, folder: "Uni", to: "Sims", before: nil)
        XCTAssertEqual(b.first { $0.url == "u2" }?.folder, "Sims › Uni › Labs")
        XCTAssertEqual(b.first { $0.url == "x" }?.folder, "Uni")
        XCTAssertEqual(b.map(\.url), ["d", "x", "p", "u1", "u2"])
        // Labs out to the top
        XCTAssertEqual(WebLists.movedFolder(pins, subject: S, folder: "Uni › Labs", to: "", before: nil).first { $0.url == "u2" }?.folder, "Labs")
        // never into itself
        XCTAssertEqual(WebLists.movedFolder(pins, subject: S, folder: "Uni", to: "Uni › Labs", before: nil), pins)
        // off the pins: still bookmarks in their folder, not put at the top
        let c = WebLists.unpinnedFolder(pins, subject: S, folder: "Uni")
        XCTAssertEqual(c.filter { $0.subject == S }.map(\.url), ["d", "p"])
        XCTAssertEqual(c.first { $0.url == "u2" }?.folder, "Uni › Labs")
        XCTAssertEqual(c.first { $0.url == "u1" }?.top, false)
    }

    /// (Dec 17 2026) repeat tabs: the same page with a #part, a last slash or trackers is a repeat; the first one stays
    /// (Dec 21 2026) notes on tabs and pins, as the laptop's tab_notes_text writes them (serde_json, preserve_order)
    func testTabNotesRoundTripByteForByte() {
        let laptop = WebLists.tabNotesHead
            + "- {\"url\":\"https://www.uci.edu/\",\"note\":\"There's the social security number sign-in issue\",\"title\":\"UC Irvine\",\"at\":2}\n"
            + "- {\"url\":\"https://example.com/\",\"note\":\"Read \\\"section 3\\\"\",\"at\":1}\n"
            + "- {\"url\":\"https://empty.example/\",\"note\":\" \",\"at\":0}\n"
        let items = WebLists.parseTabNotes(laptop)
        XCTAssertEqual(items.map(\.url), ["https://www.uci.edu/", "https://example.com/"], "a note with no words is skipped")
        XCTAssertEqual(items[1].note, "Read \"section 3\"")
        XCTAssertEqual(WebLists.tabNotesText(items), laptop.replacingOccurrences(of: "- {\"url\":\"https://empty.example/\",\"note\":\" \",\"at\":0}\n", with: ""))
        let changed = WebLists.noted(items, url: "https://www.uci.edu/", note: "Called them,\nfixed", title: "", now: 9)
        XCTAssertEqual(changed.first, WebLists.TabNote(url: "https://www.uci.edu/", note: "Called them, fixed", title: "UC Irvine", at: 9), "newest first, the title kept")
        XCTAssertEqual(WebLists.noted(changed, url: "https://www.uci.edu/", note: "  ", title: "", now: 10).map(\.url), ["https://example.com/"], "empty takes it away")
        XCTAssertEqual(WebLists.parseTabNotes(WebLists.tabNotesText([WebLists.TabNote(url: "https://a.org/", note: String(repeating: "x", count: 900))])).first?.note.count, WebLists.tabNoteMax)
    }

    func testRepeatTabs() {
        XCTAssertEqual(WebLists.repeats(["https://example.com/", "https://example.com/#top", "https://example.com/?utm_source=x", "https://www.wikipedia.org/", "https://Example.com"]), [1, 2, 4])
        XCTAssertEqual(WebLists.repeats(["https://a.org/x", "https://a.org/y"]), [])
    }
}
