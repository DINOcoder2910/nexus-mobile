import XCTest
@testable import NexusCore

/// The card library as data (CardLibrary.swift, CardNames.swift), against what the laptop's columns.ts, ids.ts and names.ts answer.
final class CardLibraryTests: XCTestCase {
    func testFirstLinesOfACard() {
        let text = "# Redox\n\n## Why\n- [x] Electrons move\n> 1. quoted\n---\n![p](a.png)\n| - | - |\nLast **one**\nsix\nseven"
        XCTAssertEqual(CardNames.firstLines(text, title: "Redox"), ["Why", "• Electrons move", "• quoted", "Last **one**", "six"])
        XCTAssertEqual(CardNames.firstLines("", title: "x"), [])
    }

    static let answer = #"""
    {"cards":[
      {"id":"a1","path":"brain/2026-12-01 Dune.md","title":"Dune","kind":"note","added":"2026-12-01 10:00","topics":["Novels"],"tags":["Book"],
       "props":{"Status":"Read","Pages":412,"Finished":"2026-12-20","Seen by":["Ann","Ben"],"Liked":true,"Next":["b2"]},"source":"Uni/Lit/Dune.pdf","page":3,"excerpt":"Sand","mentions":2},
      {"id":"b2","path":"brain/2026-12-02 Emma.md","title":"Emma","kind":"link","url":"https://www.x.org/e","added":"2026-12-02","topics":["Novels","Austen"],"tags":["book","Old"],
       "props":{"status":"Lent","Pages":"about 300","Finished":"in spring","Liked":"rather"},"excerpt":"","mentions":0},
      {"id":"brain/topics/Tea.md","path":"brain/topics/Tea.md","title":"Tea","kind":"topic","added":"","topics":[],"tags":["Drink"],"props":{},"excerpt":"Leaves","mentions":0,"topicPage":true}],
     "tags":[{"name":"Book","color":"blue","saved":true,"cards":2,"views":[{"id":"v1","name":"Mine","cols":["@title","Status"]}],
       "props":[{"name":"Status","kind":"choice","options":[{"name":"To read","color":"grey"},{"name":"Read","color":"green"}]},{"name":"Pages","kind":"number"},{"name":"Finished","kind":"date"},
                {"name":"Seen by","kind":"many"},{"name":"Liked","kind":"yesno"},{"name":"Next","kind":"card"},{"name":"Later","kind":"hologram"}]},
      {"name":"Drink","color":"grey","props":[],"views":[],"cards":1,"saved":false}],
     "views":[],"reading":true}
    """#
    var lib: CardLibrary!
    override func setUpWithError() throws { lib = CardLibrary(try JSONValue.parse(Self.answer)) }
    var book: CardTag { lib.tag("BOOK")! }
    func columns(_ tag: CardTag? = nil, full: [String: String] = [:]) -> [DataColumn<LibraryCard>] {
        CardLibraryColumns.columns(cards: lib.cards, tags: lib.tags, tag: tag, titles: { id in self.lib.card(id)?.title ?? "A card that is gone" }, full: full)
    }
    func ready(_ c: [DataColumn<LibraryCard>]) -> TableContext<LibraryCard> { TableRules.ready(c, lib.cards, today: "2026-12-26") { $0 } }
    func said(_ card: Int, _ prop: String, _ ctx: TableContext<LibraryCard>) -> String { TableRules.text(lib.cards[card], ctx.by[CardLibraryColumns.colId(prop)]!, ctx) }

    func testTheAnswerIsRead() {
        XCTAssertEqual(lib.cards.map(\.id), ["a1", "b2", "brain/topics/Tea.md"])
        XCTAssertTrue(lib.reading)
        XCTAssertTrue(lib.cards[1].has(tag: "Book"))
        XCTAssertEqual(lib.cards[1].value("Status")?.string, "Lent", "a property's name in any case")
        XCTAssertEqual(lib.cards[0].sourceWords, "Dune, page 3")
        XCTAssertEqual(lib.cards[1].sourceWords, "", "a link's own top says where it is from")
        XCTAssertTrue(lib.cards[2].topicPage)
        XCTAssertEqual(book.props.last?.kind, .text, "a kind this version doesn't know reads as words")
        XCTAssertFalse(lib.tags[1].saved)
    }

    func testAValueIsReadByItsKindAndAMisfitIsSaidInWords() {
        let ctx = ready(columns(book))
        XCTAssertEqual(ctx.by[CardLibraryColumns.colId("Pages")]!.col.get(lib.cards[0]), .number(412))
        XCTAssertEqual(ctx.by[CardLibraryColumns.colId("Pages")]!.col.get(lib.cards[1]), .none)
        XCTAssertEqual([said(0, "Pages", ctx), said(1, "Pages", ctx), said(1, "Finished", ctx), said(1, "Liked", ctx), said(0, "Liked", ctx)],
                       ["412", "about 300", "in spring", "rather", "Yes"])
        XCTAssertEqual(said(0, "Seen by", ctx), "Ann, Ben")
        XCTAssertEqual(said(0, "Next", ctx), "Emma", "a card by its title now")
        XCTAssertEqual(said(1, "Status", ctx), "Lent")
        XCTAssertEqual(CardLibraryColumns.fitted(.choice, .array([.string("a"), .string("b")])).words, "a, b")
        XCTAssertEqual(CardLibraryColumns.fitted(.choice, .array([.string("a")])).value, .text("a"))
        XCTAssertEqual(CardLibraryColumns.fitted(.yesno, .bool(false)).value, .bool(false))
        XCTAssertEqual(CardLibraryColumns.fitted(.text, .number(3)).value, .text("3"))
    }

    func testColumnsOfTheLibraryAndOfATag() {
        XCTAssertEqual(columns().map(\.id), ["title", "tags", "topics", "kind", "added", "from", "mentions", "words"])
        XCTAssertEqual(columns().filter(\.hide).map(\.id), ["from", "words"])
        let c = columns(book)
        XCTAssertEqual(c.filter { !$0.hide }.map(\.name), ["Title"] + book.props.map(\.name))
        XCTAssertEqual(c[1].options?.map(\.id), ["To read", "Read", "Lent"], "his choices in their order, then one a card has")
        XCTAssertEqual(c[1].options?.map(\.mark), ["grey", "green", "grey"])
        XCTAssertEqual(columns()[2].options?.map(\.id), ["Novels", "Austen"], "the most used first")
        XCTAssertEqual(CardLibraryColumns.prop(c[2].id, of: book)?.name, "Pages")
        XCTAssertNil(CardLibraryColumns.prop("title", of: book))
        for x in c { XCTAssertTrue(TableRules.idOK(x.id), x.id) }
    }

    func testFindReadsAllOfACardsWords() {
        let ctx = ready(columns(full: ["a1": "Sand and the spice of Arrakis"]))
        let look = TableLook(cols: ["title"])
        XCTAssertEqual(TableRules.look(lib.cards, look, ctx, q: "arrakis").rows.map(\.id), ["a1"])
        XCTAssertEqual(TableRules.text(lib.cards[0], ctx.by["words"]!, ctx), "Sand")
        XCTAssertEqual(TableRules.look(lib.cards, look, ctx, q: "austen").rows.map(\.id), ["b2"])
    }

    func testPlaces() throws {
        for (p, ids) in [(CardsPlace.all, 3), (.tag("BOOK"), 2), (.untagged, 0)] {
            XCTAssertEqual(lib.cards.filter(p.holds).count, ids)
            XCTAssertEqual(try JSONDecoder().decode(CardsPlace.self, from: JSONEncoder().encode(p)), p)
        }
        XCTAssertEqual(CardsPlace.tag("Book").page, CardsPlace.tag("BOOK").page)
    }

    func testFirstViews() {
        XCTAssertEqual(CardLibraryColumns.firstViews().map(\.id), ["all", "recent"])
        let v = CardLibraryColumns.firstViews(book)
        XCTAssertEqual(v.map(\.name), ["Table", "By status"])
        XCTAssertEqual(v[1].look.by, CardLibraryColumns.colId("Status"))
        XCTAssertEqual(CardLibraryColumns.firstViews(lib.tags[1]).count, 1)
        let got = TableRules.look(lib.cards, CardLibraryColumns.firstViews()[1].look, ready(columns()))
        XCTAssertEqual(got.groups?.map(\.name), ["Week of 2026-11-30", "No day"])
    }

    func testANewCardStartsWithItsPlace() {
        let got = CardLibraryColumns.startsWith([("tags", .array([.string("book"), .string("Old")])), ("topics", .array([.string("Novels")])), (CardLibraryColumns.colId("Status"), .string("Read")),
                                          (CardLibraryColumns.colId("Pages"), .null), ("kind", .string("note"))], tag: book)
        XCTAssertEqual(got.tags, ["Book", "Old"])
        XCTAssertEqual(got.topics, ["Novels"])
        XCTAssertEqual(got.props.map(\.0), ["Status"])
    }

    // MARK: ids and views

    /// ids.ts run in node (Dec 26 2026)
    func testAColumnsIdIsTheLaptops() {
        for (name, id) in [
            ("Status", "p-status-nrcbxny9wa"), ("STATUS", "p-status-nrcbxny9wa"), ("  status ", "p-status-nrcbxny9wa"), ("Año leído", "p-ano-leido-1kuuwljt2d2"),
            ("Pages 📚", "p-pages-26zgntuehnr"), ("📚", "p-lu9np8wg2v"), ("日本", "p-3ym9nowx05"), ("@title", "title"),
            ("A very long property name that goes on", "p-a-very-long-property-n-1umeekfli7p"), ("Ångström", "p-angstrom-1agqfd59par"), ("a-b_c", "p-a-b-c-hznyx2xkjs"),
            ("İstanbul", "p-istanbul-243ufwitcna"), ("Straße", "p-stra-e-2g3xcs4iil6"), ("x", "p-x-49fp6jq86t"), ("ﬁne", "p-ne-1xjt5qpf1jm"), ("ΟΔΟΣ", "p-29sjbmdwd5j"),
            ("½ price", "p-price-1iupy0cr4ox"), ("e\u{301}t\u{e9}", "p-ete-1bw9hroh1bq"),
        ] { XCTAssertEqual(CardLibraryColumns.colId(name), id, name) }
    }

    func testAViewGoesAcrossAndBack() throws {
        let file = try JSONValue.parse(#"{"id":"v1","name":"V","layout":"board","by":"Status","keep":{"a":1},"filter":{"join":"all","rules":[{"col":"Status","op":"any","v":["Read"]},{"join":"any","rules":[{"col":"@tags","op":"any","v":["Book"]},{"col":"Pages 📚","op":"gt","v":3}]}]},"sort":[{"col":"@added","dir":"desc"}],"group":[{"col":"@added","dir":"desc","by":"week"}],"cols":["@title","Status","Año leído"],"calc":{"Pages 📚":"sum"}}"#)
        let table = try JSONValue.parse(#"{"id":"v1","name":"V","layout":"board","by":"p-status-nrcbxny9wa","keep":{"a":1},"filter":{"join":"all","rules":[{"col":"p-status-nrcbxny9wa","op":"any","v":["Read"]},{"join":"any","rules":[{"col":"tags","op":"any","v":["Book"]},{"col":"p-pages-26zgntuehnr","op":"gt","v":3}]}]},"sort":[{"col":"added","dir":"desc"}],"group":[{"col":"added","dir":"desc","by":"week"}],"cols":["title","p-status-nrcbxny9wa","p-ano-leido-1kuuwljt2d2"],"calc":{"p-pages-26zgntuehnr":"sum"}}"#)
        let back = try JSONValue.parse(#"{"id":"v1","name":"V","layout":"board","by":"STATUS","keep":{"a":1},"filter":{"join":"all","rules":[{"col":"STATUS","op":"any","v":["Read"]},{"join":"any","rules":[{"col":"@tags","op":"any","v":["Book"]}]}]},"sort":[{"col":"@added","dir":"desc"}],"group":[{"col":"@added","dir":"desc","by":"week"}],"cols":["@title","STATUS","Año leído"],"calc":{}}"#)
        XCTAssertEqual(CardLibraryColumns.toTable(file), table)
        XCTAssertEqual(CardLibraryColumns.toFile(table, props: ["STATUS", "Año leído"]), back)
        XCTAssertEqual(CardLibraryColumns.toFile(table, props: ["Status", "Año leído", "Pages 📚"]), file)
    }

    /// the table's saved views as text, changed by TableViews, told to the backend one by one
    func testChangedViewsAreTold() throws {
        let file = try JSONValue.parse(#"[{"id":"v1","name":"Mine","cols":["@title","Status","Gone"],"colour":"blue"},{"id":"v2","name":"Two"}]"#).array!
        let known = Dictionary(uniqueKeysWithValues: columns(book).map { ($0.id, $0.kind) })
        let text = JSONValue.object([("views", .array(file.map(CardLibraryColumns.toTable)))]).text
        func after(_ t: String) throws -> [JSONValue] { try JSONValue.parse(t)["views"]!.array! }
        XCTAssertEqual(CardLibraryColumns.viewCommands(before: file, after: try after(text), tag: book), [])
        let renamed = CardLibraryColumns.viewCommands(before: file, after: try after(TableViews.rename(text, id: "v1", name: "Yours")), tag: book)
        XCTAssertEqual(renamed.map(\.cmd), ["viewSave"])
        let said = JSONValue.object(renamed[0].args)
        XCTAssertEqual(said["tag"]?.string, "Book")
        XCTAssertEqual(said["view"], file[0].setting("name", .string("Yours")), "what this app doesn't know stays, also a property that is gone")
        let (more, v) = try TableViews.save(text, id: nil, name: "Read ones", look: TableLook(filter: .init(rules: [.one(.init(col: CardLibraryColumns.colId("Status"), op: "any", v: .list([.text("Read")])))])), known: known)
        let added = CardLibraryColumns.viewCommands(before: file, after: try after(more), tag: book)
        XCTAssertEqual(added.count, 1)
        XCTAssertEqual(added[0].args.last?.1["filter"]?["rules"]?.array?.first?["col"]?.string, "Status")
        XCTAssertEqual(v.id, "my-read-ones")
        XCTAssertEqual(CardLibraryColumns.viewCommands(before: file, after: try after(TableViews.drop(text, id: "v2"))), [CardCommand("viewRemove", [("id", .string("v2"))])])
    }

    // MARK: a change shown at once, and its Undo

    func testAChangeShowsBeforeItIsWritten() {
        lib.show(.set(["a1", "b2"], addTags: ["Old"], removeTags: ["BOOK"], props: [("STATUS", .string("To read")), ("Pages", .null), ("New", .number(1))]))
        XCTAssertEqual(lib.cards.map(\.tags), [["Old"], ["Old"], ["Drink"]])
        XCTAssertEqual(lib.cards[1].value("status")?.string, "To read")
        XCTAssertNil(lib.cards[0].value("Pages"))
        XCTAssertEqual(lib.cards[0].value("new"), .number(1))
        let v = JSONValue.object([("id", .string("v1")), ("name", .string("Other"))])
        lib.show(CardCommand("viewSave", [("tag", .string("Book")), ("view", v)]))
        XCTAssertEqual(book.views, [v])
        lib.show(CardCommand("viewSave", [("view", v)]))
        XCTAssertEqual(lib.views, [v])
        lib.show(CardCommand("viewRemove", [("tag", .string("Book")), ("id", .string("v1"))]))
        XCTAssertEqual(book.views, [])
        lib.show(CardCommand("tagSave", [("name", .string("Book")), ("color", .string("pink"))]))
        XCTAssertEqual(book.color, "pink")
        XCTAssertEqual(book.props.count, 7)
    }

    func testSeveralUndosAreOne() throws {
        func undo(_ t: String) throws -> [CardUndoStep] { CardUndoStep.read(try JSONValue.parse(#"{"undo":\#(t)}"#)) }
        let one = try undo(#"[{"path":"brain/a.md","text":"first","now":"1"},{"path":"brain/n.md","text":null,"now":"2"}]"#), two = try undo(#"[{"path":"brain/a.md","text":"second","now":"3"}]"#)
        let c = CardUndoStep.command(CardUndoStep.join([one, two]))
        XCTAssertEqual(JSONValue.object(c.args), try JSONValue.parse(#"{"undo":[{"path":"brain/a.md","text":"first","now":"3"},{"path":"brain/n.md","text":null,"now":"2"}]}"#))
    }

    // MARK: @ and links

    func testFindingACardForAt() {
        let l = [CardName(id: "1", title: "Leaching", at: 9), CardName(id: "2", title: "Le Chatelier", at: 1), CardName(id: "3", title: "Átomo", at: 5), CardName(id: "4", title: "The atomic model", at: 2),
                 CardName(id: "5", title: "Tea", at: 99, page: true), CardName(id: "6", title: "Green tea", tags: ["Drink"], at: 3, page: true)]
        func ids(_ q: String, _ m: [String: Double] = [:]) -> [String] { CardNames.find(q, in: l, mentioned: m).map(\.id) }
        XCTAssertEqual(ids("le"), ["2", "1"], "a word of its own before the start of one")
        XCTAssertEqual(ids("ATOMO"), ["3"])
        XCTAssertEqual(ids("ato"), ["3", "4"])
        XCTAssertEqual(ids("model the"), ["4"])
        XCTAssertEqual(ids("tea"), ["6"], "a topic's page counts once it carries a tag")
        XCTAssertEqual(ids(""), ["1", "3", "6", "4"])
        XCTAssertEqual(ids("", ["2": 50]).first, "2")
        XCTAssertEqual(ids("zz"), [])
        XCTAssertEqual([("a", "a"), ("a b", "b"), ("ab", "a"), ("x-y ab", "a"), ("kg ab", "a k"), ("xaby", "ab"), ("xa", "a")].map { CardNames.fits($0, $1) }, [6, 5, 4, 3, 2, 1, 0])
    }

    func testWhatCanBeANewCard() {
        for t in ["Le Chatelier", "v2.0 plan", "El niño", "日本"] { XCTAssertTrue(CardNames.newCardOk(t), t) }
        for t in ["a", " ", "5pm", "5:30 p.m.", "123", "Tea, then more", "Done."] { XCTAssertFalse(CardNames.newCardOk(t), t) }
    }

    func testLinksToCards() {
        XCTAssertEqual(CardLink.make("A [b] \\c", id: "a1"), #"[A \[b\] \\c](nexus-card:a1)"#)
        let path = "brain/2026-12-01 Año (1).md", made = CardLink.make("Año", id: path)
        XCTAssertEqual(made, "[Año](nexus-card:brain/2026-12-01%20A%C3%B1o%20%281%29.md)")
        let words = "See \(made), [Emma](nexus-card:b2) and [x](nexus-card:\(path)); [no](https://a.b) [A \\[b\\]](<nexus-card:c3> \"t\") [50%](nexus-card:50%zz)"
        XCTAssertEqual(CardLink.all(in: words).map(\.id), [path, "b2", path, "c3", "50%zz"])
        XCTAssertEqual(CardLink.all(in: words).map(\.title), ["Año", "Emma", "x", "A [b]", "50%"])
        XCTAssertEqual(CardLink.rewrite("a [Emma](nexus-card:b2) b [T](nexus-card:t)") { $0.id == "b2" ? $0.title : nil }, "a Emma b [T](nexus-card:t)")
        XCTAssertEqual(CardLink.retitled("[Emma](nexus-card:b2) [T](nexus-card:t)") { $0 == "b2" ? "Emma, again" : nil }, "[Emma, again](nexus-card:b2) [T](nexus-card:t)")
    }
}
