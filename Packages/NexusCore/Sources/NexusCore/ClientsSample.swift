import Foundation

/// An invented client for the UI tests, as the laptop would have written it: Northgate and its app Northgate Orders, with Asha and Ravi.
/// The test hook writes `files` into its throwaway data folder and draws a picture at each of `pictures`.
public enum ClientsSample {
    public static let client = "northgate"
    public static let asha = "asha"
    public static let ravi = "ravi"
    /// Tomas and Lena signed in with an account; her access has ended. Meera asks to come in.
    public static let tomas = "p-7d01", lena = "p-7d02", meera = "p-7d03"
    /// Claude's first draft for Asha.
    public static let draftText = "Thank you, I can see it. I'm fixing the total now. And yes to Excel: which columns do you want in it?"
    /// Its second, a long one he has changed: the words now, and what it suggested.
    public static let editedText = "The total on Orders counts every branch because it adds up the whole list before your branch is picked. I'm changing it so it adds only what you see, and it will say which branch it is. You don't have to do anything: it comes with the next update. Until then the number at the foot of each branch's own page is right."
    public static let editedOriginal = "The total on Orders counts every branch because it adds up the whole list. I'm changing it so it adds only what you see. It comes with the next update."
    /// His own.
    public static let ownText = "Are you in on Thursday? I could show you the new Orders screen."

    /// The files as [path in the data folder: text], their times counted back from `now`. Asha has one unread message, feedback on a
    /// screen with a picture and three drafts, two of Claude's (one he has changed) and one of his; her Mac is a version behind. Ravi's Windows computer couldn't install the newest.
    /// The requests: one each ready, stuck, working, asked and sent.
    public static func files(now: Date) -> [String: String] { made(now).files }

    /// The pictures the talk refers to, as paths in the data folder, for the app to draw.
    public static func pictures(now: Date) -> [String] { made(now).pictures }

    private static func made(_ now: Date) -> (files: [String: String], pictures: [String]) {
        let base = "\(Clients.folder)/\(client)"
        func at(_ minutes: Double) -> String { Clients.stamp(now.addingTimeInterval(-minutes * 60), TimeZone(secondsFromGMT: 0) ?? .current) }
        func id(_ minutes: Double, _ end: String) -> String { String(format: "%013lld-", Int64((now.timeIntervalSince1970 - minutes * 60) * 1000)) + end }
        func o(_ pairs: (String, JSONValue)...) -> JSONValue { .object(pairs) }
        func s(_ t: String) -> JSONValue { .string(t) }
        func lines(_ l: [JSONValue]) -> String { l.map { $0.text + "\n" }.joined() }
        let day = 1440.0

        let hello = id(2 * day, "a10001"), total = id(180, "a10003"), excel = id(12, "a10005")
        let slow = id(day + 60, "b20001"), stores = id(9 * day, "b20000")
        let picture = "\(base)/\(asha)/files/\(total)-0.png"
        let colours = "\(base)/\(asha)/files/\(total)-1.txt"

        func said(_ id: String, _ minutes: Double, _ text: String, _ more: (String, JSONValue)...) -> JSONValue {
            .object([("id", s(id)), ("from", s("them")), ("at", s(at(minutes))), ("kind", s("message")), ("text", s(text))] + more)
        }
        func wrote(_ end: String, _ minutes: Double, _ text: String, _ state: String) -> JSONValue {
            o(("id", s(id(minutes, end))), ("from", s("me")), ("at", s(at(minutes))), ("kind", s("message")), ("text", s(text)), ("state", s(state)))
        }
        func draft(_ text: String, _ why: String, _ by: String, _ minutes: Double, original: String? = nil) -> String {
            var d: [(String, JSONValue)] = [("text", s(text))]
            if let original { d.append(("original", s(original))) }
            d += [("why", s(why)), ("by", s(by)), ("at", s(at(minutes)))]
            return JSONValue.object(d).text + "\n"
        }
        let ashaTalk = [
            said(hello, 2 * day, "Good morning. The new search is much faster, thank you."),
            wrote("a10002", 2 * day - 20, "Good to hear. Tell me if anything looks off.", "got"),
            said(total, 180, "The total here counts every branch, not only mine.", ("version", s("1.2.0"))).setting("kind", s("feedback"))
                .setting("screen", s("Orders")).setting("part", s("Total")).setting("files", .array([o(("name", s("orders.png")), ("path", s(picture))), o(("name", s("colours.txt")), ("path", s(colours)))])),
            wrote("a10004", 170, "I see it, looking now.", "sent"),
            said(excel, 12, "Could the orders also go out to Excel?"),
        ]
        let raviTalk = [
            said(stores, 9 * day, "Please put my stores first in the list."),
            said(slow, day + 60, "It takes long to open in the morning. Also, can the text be bigger?"),
            wrote("b20002", day, "Thanks Ravi, I'm on both.", "got"),
        ]

        func work(_ item: String, _ person: String, _ minutes: Double, _ kind: String, _ title: String, _ what: String, _ state: String, _ more: [(String, JSONValue)] = [], end: String = "") -> JSONValue {
            .object([("id", s("w-\(item)\(end)")), ("at", s(at(minutes))), ("kind", s(kind)), ("title", s(title)), ("what", s(what)), ("needsFix", .bool(true)),
                     ("items", .array([o(("person", s(person)), ("id", s(item)))])), ("state", s(state)), ("changedAt", s(at(max(1, minutes - 30))))] + more)
        }
        let requests = [
            work(stores, ravi, 9 * day - 5, "change", "His stores first", "The list of stores starts with the ones he looks after.", "sent", [
                ("version", s("1.3.0")),
                ("fix", o(("commit", s("1a2b3c4")), ("title", s("Your stores come first")), ("summary", s("The list starts with a person's own stores.")), ("reply", s("Your stores are first now.")),
                          ("files", .array([s("src/stores/List.tsx")])), ("checks", s("The app's checks passed")))),
            ]),
            work(slow, ravi, day + 50, "problem", "Slow to open in the morning", "The first opening of the day takes over five seconds.", "stuck", [("why", s("It needs a change in how the app signs in, which only you can make."))]),
            work(slow, ravi, day + 50, "change", "Bigger text", "A setting for larger text on every screen.", "working", [("fix", o(("startedAt", s(at(6))), ("step", s("Changing the settings screen"))))], end: "-2"),
            work(total, asha, 175, "problem", "The total counts every branch", "On Orders, the total adds up all branches instead of the one picked.", "ready", [
                ("fix", o(("commit", s("5d6e7f8")), ("title", s("The total follows the branch")), ("summary", s("The total now adds up only the branch that is picked, and says which one it is.")),
                          ("reply", s("The total now counts only your branch.")), ("files", .array([s("src/orders/Total.tsx"), s("src/orders/sum.ts")])),
                          ("checks", .array([o(("name", s("types")), ("ok", .bool(true))), o(("name", s("screens")), ("ok", .bool(true)))])), ("readyAt", s(at(140))))),
            ]),
            work(excel, asha, 10, "change", "Orders to Excel", "A button on Orders that saves the list as an Excel file.", "asked"),
        ]

        func update(_ version: String, _ os: String, _ title: String, _ note: String, _ minutes: Double) -> JSONValue {
            o(("version", s(version)), ("os", s(os)), ("title", s(title)), ("note", s(note)), ("for", .array([s("*")])), ("at", s(at(minutes))), ("size", .number(48_234_496)),
              ("how", s("link")), ("state", s("sent")), ("sentAt", s(at(minutes - 1))))
        }
        func computer(_ os: String, _ osVersion: String, _ version: String, _ seen: Double, _ startMs: Double, _ errors: Double, _ update: JSONValue) -> JSONValue {
            o(("version", s(version)), ("os", s(os)), ("osVersion", s(osVersion)), ("seen", s(at(seen))), ("startMs", .number(startMs)), ("errors", .number(errors)), ("updateState", update), ("statusAt", s(at(seen))))
        }
        func person(_ id: String, _ name: String, _ role: String) -> JSONValue { o(("id", s(id)), ("name", s(name)), ("role", s(role)), ("added", s(at(30 * day))), ("off", .bool(false))) }
        func num(_ i: Int) -> JSONValue { .number(Double(i)) }
        let head = o(("id", s(client)), ("name", s("Northgate")), ("app", s("northgate-orders")), ("appName", s("Northgate Orders")), ("look", o(("main", s("#1F5FBF")), ("second", s("#F2A33A")))),
                     ("people", .array([person(asha, "Asha", "Sales"), person(ravi, "Ravi", "Stores"), person(tomas, "Tomas", ""), person(lena, "Lena", "")])),
                     ("signIn", .array([s("microsoft"), s("code")])), ("loop", o(("read", .bool(true)), ("fix", s("ask")))))

        // who gets what: two versions, a code of Asha's that is used and one of Ravi's that isn't, Tomas's invitation with a change since that the G14 hasn't got yet
        func seconds(_ minutes: Double) -> JSONValue { .number((now.timeIntervalSince1970 - minutes * 60).rounded(.down)) }
        func version(_ id: String, _ name: String, _ about: String, _ features: [(String, JSONValue)]) -> JSONValue {
            o(("id", s(id)), ("name", s(name)), ("about", s(about)), ("rev", num(1)), ("features", .object(features)), ("needs", .object([])), ("at", s(at(30 * day))))
        }
        func invite(_ id: String, _ name: String, _ version: String, _ days: Double, person: String? = nil, uses: Int?, until: String? = nil, off: Bool = false) -> JSONValue {
            o(("id", s(id)), ("name", s(name)), ("rev", num(1)), ("version", s(version)), ("changes", .object([])), ("needs", .object([])), ("person", person.map(s) ?? .null),
              ("uses", uses.map(num) ?? .null), ("until", until.map(s) ?? .null), ("off", .bool(off)), ("at", s(at(days * day))))
        }
        func has(_ version: String, _ rev: Int, _ state: String, _ changes: [(String, JSONValue)]) -> JSONValue {
            o(("rev", num(rev)), ("version", s(version)), ("changes", .object(changes)), ("needs", .object([])), ("state", s(state)), ("at", s(at(40))))
        }
        func came(_ id: String, _ name: String, _ mail: String?, _ state: String, _ by: String?, _ joined: Double, _ seen: Double, note: String? = nil) -> JSONValue {
            let account = mail.map { m in o(("provider", s("microsoft")), ("email", s(m)), ("emailSure", .bool(false))) }
            let asked = note.map { n in o(("at", seconds(seen)), ("note", s(n))) }
            return o(("person", s(id)), ("name", s(name)), ("email", mail.map(s) ?? .null), ("username", mail == nil ? .null : s(name.lowercased())), ("state", s(state)), ("invite", by.map(s) ?? .null),
                     ("asked", asked ?? .null), ("at", seconds(joined)), ("seen", seconds(seen)), ("accounts", .array(account.map { [$0] } ?? [])))
        }
        func rev(_ id: String, _ n: Int, _ used: [String]? = nil) -> JSONValue {
            .object([("id", s(id)), ("rev", num(n))] + (used.map { [("used", .array($0.map(s)))] } ?? []))
        }
        func feature(_ id: String, _ name: String, _ about: String, needs: String? = nil) -> JSONValue {
            .object([("id", s(id)), ("name", s(name)), ("about", s(about))] + (needs.map { [("needs", s($0))] } ?? []))
        }
        let access = o(("default", .null),
                       ("versions", .array([version("everyday", "Everyday", "Orders, stores and customers", []),
                                            version("office", "Office", "", [("charts", s("on")), ("export", s("on")), ("stock", s("offer"))])])),
                       ("invites", .array([invite("i-1", "Asha", "office", 30, person: asha, uses: 2), invite("i-2", "Ravi", "everyday", 8, person: ravi, uses: 1), invite("i-3", "Tomas", "office", 6, uses: 1),
                                           invite("i-4", "Lena", "everyday", 20, uses: 1), invite("i-5", "The store managers", "everyday", 3, uses: 5, until: "2099-12-31"), invite("i-6", "Spring fair", "everyday", 25, uses: nil, off: true)])),
                       ("people", o((tomas, has("office", 2, "in", [("stock", s("on"))])), (lena, has("everyday", 2, "ended", [])))))
        let there = o(("mark", s("1")), ("left", .array([])),
                      ("people", .array([came(asha, "Asha", nil, "in", "i-1", 29 * day, 12), came(tomas, "Tomas", "tomas@northgate.example", "in", "i-3", 5 * day, 90), came(lena, "Lena", "lena@northgate.example", "ended", "i-4", 19 * day, 4 * day),
                                         came(meera, "Meera", "meera@northgate.example", "asked", nil, 45, 45, note: "I look after the west stores with Ravi.")])),
                      ("invites", .array([rev("i-1", 1, ["mac-1"]), rev("i-2", 1, []), rev("i-3", 1, [tomas]), rev("i-4", 1, [lena]), rev("i-5", 1, []), rev("i-6", 1, [])])),
                      ("versions", .array([rev("everyday", 1), rev("office", 1)])), ("grants", .array([rev(tomas, 1), rev(lena, 2)])))
        let features = o(("groups", .array([o(("name", s("Extras")), ("items", .array([
            feature("charts", "Charts", "Sales by month and by store"), feature("export", "Excel export", "Any list as an Excel file"), feature("stock", "Stock levels", "What each store has left"),
            feature("forecast", "Forecast", "Next month from the last twelve", needs: "charts")]))),
            o(("name", s("Everyone has these")), ("items", .array([
                feature("in:Orders", "Orders", "Every order, by branch").setting("always", .bool(true)), feature("in:Stores", "Stores", "Who runs each one").setting("always", .bool(true)).setting("also", s("shops")),
            ])))])))

        return ([
            "\(base)/client.json": head.pretty + "\n",
            "\(base)/access.json": access.pretty + "\n",
            "\(base)/came.json": there.text + "\n",
            "\(base)/features.json": features.pretty + "\n",
            "\(base)/updates.jsonl": lines([update("1.3.0", "macos", "Your stores first", "The stores you look after are at the top.", 3 * day),
                                            update("1.3.0", "windows", "Your stores first", "The stores you look after are at the top.", 3 * day)]),
            "\(base)/work.jsonl": lines(requests),
            "\(base)/\(asha)/talk.jsonl": lines(ashaTalk),
            colours: "Colours tried on the light look. Nothing in the app was changed.\n\nMain buttons  --go  #0f6690  #1f8a4c\n+  --go-h  #0b5377  #19713e\nPage  --bg  #ffffff  #fbf7ef\n",
            "\(base)/\(asha)/seen.json": o(("last", s(total)), ("at", s(at(175)))).text,
            "\(base)/\(asha)/drafts/\(id(11, "d10001")).json": draft(draftText, "Asha reported the total and asked for Excel. It promises no day.", "loop", 11),
            "\(base)/\(asha)/drafts/\(id(10, "d10002")).json": draft(editedText, "She may still be reading the wrong total.", "loop", 10, original: editedOriginal),
            "\(base)/\(asha)/drafts/\(id(5, "d10003")).json": draft(ownText, "", "me", 5),
            "\(base)/\(asha)/status.json": o(("devices", o(("mac-1", computer("macos", "macOS 15.3", "1.2.0", 12, 1100, 0, o(("version", s("1.3.0")), ("state", s("offered")))))))).text + "\n",
            "\(base)/\(asha)/progress.json": o(("physics10", course(now: now))).text + "\n",
            "\(base)/\(ravi)/talk.jsonl": lines(raviTalk),
            "\(base)/\(ravi)/seen.json": o(("last", s(slow)), ("at", s(at(day + 10)))).text,
            "\(base)/\(ravi)/status.json": o(("devices", o(("win-1", computer("windows", "Windows 11", "1.2.0", 55, 5400, 3, o(("version", s("1.3.0")), ("state", s("failed")), ("why", s("The disk is full."))))))))
                .text + "\n",
        ], [picture])
    }

    // MARK: changes out to try, and the map

    /// Beside `files`, in their place where both have one (`-NexusTestClientsTry`): Northgate with a try-out in each state (getting ready,
    /// opened and liked, not right with words, unopened for 4 days, ended, couldn't go out) and the map of its app: six screens, two shared parts.
    public static func tryoutFiles(now: Date) -> [String: String] {
        let base = "\(Clients.folder)/\(client)"
        let day = 1440.0
        let was = files(now: now)
        func at(_ minutes: Double) -> JSONValue { .string(Clients.stamp(now.addingTimeInterval(-minutes * 60), TimeZone(secondsFromGMT: 0) ?? .current)) }
        func id(_ minutes: Double, _ end: String) -> String { String(format: "%013lld-", Int64((now.timeIntervalSince1970 - minutes * 60) * 1000)) + end }
        func o(_ pairs: (String, JSONValue)...) -> JSONValue { .object(pairs) }
        func s(_ t: String) -> JSONValue { .string(t) }
        func all(_ t: [String]) -> JSONValue { .array(t.map { .string($0) }) }
        func adding(_ rel: String, _ more: [JSONValue]) -> String { (was["\(base)/\(rel)"] ?? "") + more.map { $0.text + "\n" }.joined() }

        // out to try
        func said(_ say: String, _ minutes: Double, _ text: String? = nil) -> JSONValue {
            let v = o(("say", s(say)), ("at", at(minutes)))
            return text.map { v.setting("text", s($0)) } ?? v
        }
        func tryout(_ id: String, _ state: String, _ title: String, _ note: String, _ people: [String], _ minutes: Double, _ said: [(String, JSONValue)] = []) -> JSONValue {
            o(("id", s(id)), ("state", s(state)), ("title", s(title)), ("note", s(note)), ("for", all(people)), ("at", at(minutes)), ("round", num(1)), ("said", .object(said)))
        }
        func work(_ id: String, _ items: [(String, String)], _ minutes: Double, _ title: String, _ what: String, _ tryout: JSONValue, state: String = "ready") -> JSONValue {
            let fix = o(("commit", s("9c8b7a6")), ("title", s(title)), ("summary", s(what)), ("reply", s("")), ("files", all(["src/orders/List.tsx"])), ("checks", s("The app's checks passed")))
            return o(("id", s(id)), ("at", at(minutes + 60)), ("kind", s("change")), ("title", s(title)), ("what", s(what)), ("needsFix", .bool(true)),
                     ("items", .array(items.map { o(("person", s($0.0)), ("id", s($0.1))) })), ("state", s(state)), ("changedAt", at(minutes)), ("fix", fix), ("tryout", tryout))
        }
        func sent(_ id: String, _ minutes: Double, _ title: String, _ note: String, _ work: String) -> JSONValue {
            o(("id", s(id)), ("from", s("me")), ("at", at(minutes)), ("kind", s("tryout")), ("text", s("\(title)\n\n\(note)")), ("state", s("got")), ("tryout", o(("id", s(id)), ("title", s(title)), ("work", s(work)))))
        }
        func answer(_ id: String, _ minutes: Double, _ of: String, _ title: String, _ work: String, _ say: String, _ text: String? = nil) -> JSONValue {
            let v = o(("id", s(id)), ("from", s("them")), ("at", at(minutes)), ("kind", s("tryout")), ("version", s("1.2.0")), ("tryout", o(("id", s(of)), ("title", s(title)), ("work", s(work)), ("say", s(say)))))
            return text.map { v.setting("text", s($0)) } ?? v
        }
        let wide = id(9, "c10001"), print = id(8, "c10002"), quiet = id(4 * day, "c10003"), old = id(5 * day, "c10004"), broken = id(20, "c10005"), making = id(2, "c10006")
        let good = id(4, "c20001"), wrong = id(3, "c20002"), low = id(40, "c20003")
        let wideTitle = "Wider names in the list", printTitle = "Print one branch"
        let printNote = "The printed page now has only the branch you picked."
        let requests = [
            work("w-making", [(asha, "gone")], 2, "Dates the short way", "Dates in the list read 5 Dec.", tryout(making, "making", "Dates the short way", "", [asha], 2)),
            work("w-good", [(asha, "gone"), (ravi, "gone")], 9, wideTitle, "Long store names fit on one line.",
                 tryout(wide, "sent", wideTitle, "The names have more room now.", [asha, ravi], 9, [(asha, said("good", 4)), (ravi, said("opened", 5))])),
            work("w-wrong", [(asha, wrong)], 8, printTitle, "Printing takes the branch that is picked.",
                 tryout(print, "sent", printTitle, printNote, [asha], 8, [(asha, said("wrong", 3, tryoutWords))])),
            work("w-quiet", [(ravi, low)], 4 * day, "Low stock in red", "A store that runs low stands out.", tryout(quiet, "sent", "Low stock in red", "", [ravi], 4 * day)),
            work("w-failed", [(ravi, "gone")], 20, "Phone numbers to press", "A store's number starts a call.",
                 tryout(broken, "failed", "Phone numbers to press", "", [ravi], 20).setting("why", s("The pages couldn't be made from this change."))),
            work("w-ended", [(asha, "gone")], 5 * day, "Totals with two decimals", "Every total shows two decimals.",
                 tryout(old, "ended", "Totals with two decimals", "", [asha], 5 * day, [(asha, said("good", 5 * day - 90))]), state: "shipped"),
        ]
        let ashaMore = [
            sent(wide, 9, wideTitle, "The names have more room now.", "w-good"), sent(print, 8, printTitle, printNote, "w-wrong"),
            answer(good, 4, wide, wideTitle, "w-good", "good"), answer(wrong, 3, print, printTitle, "w-wrong", "wrong", tryoutWords),
        ]
        let raviMore = [
            o(("id", s(low)), ("from", s("them")), ("at", at(40)), ("kind", s("feedback")), ("text", s("Which stores are running low?")), ("screen", s("stock-levels")), ("version", s("1.2.0"))),
            sent(wide, 9, wideTitle, "The names have more room now.", "w-good"),
        ]

        // the map
        func screen(_ id: String, _ name: String, _ what: String, _ parts: [String], _ opens: [String], feature: Bool = false, asked: JSONValue? = nil) -> JSONValue {
            let v = o(("id", s(id)), ("name", s(name)), ("for", s(what)), ("from", s(feature ? "feature" : "basics")), ("files", all(["web/\(id).js"])), ("parts", all(parts)), ("opens", all(opens)))
            return asked.map { v.setting("asked", $0) } ?? v
        }
        func asked(_ who: String, _ when: String, _ words: String) -> JSONValue { o(("who", s(who)), ("when", s(when)), ("words", s(words))) }
        func part(_ id: String, _ name: String, _ what: String, _ screens: [String], _ more: (String, JSONValue)...) -> JSONValue {
            .object([("id", s(id)), ("name", s(name)), ("for", s(what)), ("files", all(["web/\(id).js"])), ("screens", all(screens))] + more)
        }
        let map = o(("format", num(1)), ("client", s(client)), ("app", s("Northgate Orders")), ("screens", .array([
            screen("orders", "Orders", "Every order, by branch, with its total", ["table", "total", "export"], ["stores", "customers"], asked: asked("Asha", "2026-10-06", "I want to open one page in the morning and see what came in.")),
            screen("stores", "Stores", "Who runs each store and how to reach them", ["table"], ["orders"], asked: asked("Ravi", "2026-10-20", "")),
            screen("customers", "Customers", "What each customer ordered before", ["table", "chart"], ["orders"]),
            screen("charts", "Charts", "Sales by month and by store", ["chart"], ["stores"], feature: true, asked: asked("Asha", "2026-11-12", "Can I see the months next to each other?")),
            screen("stock-levels", "Stock levels", "What each store has left", ["table"], [], feature: true),
            screen("settings", "Settings", "Text size, language and backups", [], []),
        ])), ("parts", .array([
            part("table", "Table", "A list to sort, filter and search", ["orders", "stores", "customers", "stock-levels"], ("shared", s("table"))),
            part("total", "Total", "Adds up the branch that is picked", ["orders"]),
            part("export", "Excel export", "Saves the list as an Excel file", ["orders"]),
            part("chart", "Chart", "Bars and lines, with the numbers under your finger", ["customers", "charts"], ("shared", s("chart"))),
            part("search", "Search", "Finds an order, a store or a customer from anywhere", [], ("everywhere", .bool(true))),
        ])))
        func shared(_ id: String, _ name: String, _ what: String, _ uses: JSONValue, _ newest: Int, _ news: String) -> JSONValue {
            o(("id", s(id)), ("name", s(name)), ("for", s(what)), ("from", s(client)), ("uses", uses), ("newest", num(newest)), ("what", s(news)))
        }
        let kept = o(("map", map), ("parts", .array([
            shared("chart", "Chart", "Bars and lines, with the numbers under your finger", o((client, num(1))), 1, "The first one"),
            shared("table", "Table", "A list to sort, filter and search", o((community, num(2)), (client, num(1))), 2, "Long lists open faster"),
        ])), ("at", at(30)))

        return ["\(base)/work.jsonl": adding("work.jsonl", requests), "\(base)/\(asha)/talk.jsonl": adding("\(asha)/talk.jsonl", ashaMore),
                "\(base)/\(ravi)/talk.jsonl": adding("\(ravi)/talk.jsonl", raviMore), "\(base)/map.json": kept.pretty + "\n"]
    }

    /// What Asha says isn't right.
    public static let tryoutWords = "It still prints the page of all branches first."

    // MARK: a client with a board

    public static let community = Clients.community
    /// What Claude drafted as news there.
    public static let newsTitle = "Flashcards from a photo are in beta"
    public static let newsText = "Take a picture of a page and Nexus makes flashcards from it. Turn on beta updates in Settings to try it before everyone else."

    /// Nexus Community as the laptop would have written it, beside `files` (`-NexusTestClientsBoard`): four invented people, a request each, all
    /// on the board but one, the news so far and a draft of Claude's. Ines has beta updates.
    public static func boardFiles(now: Date) -> [String: String] {
        let base = "\(Clients.folder)/\(community)"
        let day = 1440.0
        func at(_ minutes: Double) -> JSONValue { .string(Clients.stamp(now.addingTimeInterval(-minutes * 60), TimeZone(secondsFromGMT: 0) ?? .current)) }
        func o(_ pairs: (String, JSONValue)...) -> JSONValue { .object(pairs) }
        func s(_ t: String) -> JSONValue { .string(t) }
        func n(_ i: Int) -> JSONValue { .number(Double(i)) }
        func person(_ id: String, _ name: String) -> JSONValue { o(("id", s(id)), ("name", s(name)), ("role", s("")), ("added", at(20 * day)), ("off", .bool(false)), ("username", s(id))) }
        func work(_ id: String, _ person: String, _ days: Double, _ kind: String, _ title: String, _ what: String, _ state: String, _ version: String? = nil) -> JSONValue {
            let w = o(("id", s(id)), ("at", at(days * day)), ("kind", s(kind)), ("title", s(title)), ("what", s(what)), ("needsFix", .bool(true)),
                      ("items", .array([o(("person", s(person)), ("id", s("item-" + id)))])), ("state", s(state)), ("changedAt", at(days * day - 60)))
            return version.map { w.setting("version", s($0)) } ?? w
        }
        func ask(_ id: String, _ work: String, _ title: String, _ text: String, _ note: String?, _ days: Double, _ state: String, _ votes: Int, _ by: [String], version: String? = nil, how: String = "sent") -> JSONValue {
            o(("id", s(id)), ("work", s(work)), ("title", s(title)), ("text", s(text)), ("note", note.map(s) ?? .null), ("at", at(days * day)), ("state", s(state)),
              ("votes", n(votes)), ("version", version.map(s) ?? .null), ("by", .array(by.map(s))), ("how", s(how)))
        }
        func status(_ id: String, _ os: String, _ osVersion: String, _ version: String, beta: Bool, _ minutes: Double = 25) -> String {
            let one = o(("version", s(version)), ("os", s(os)), ("osVersion", s(osVersion)), ("seen", at(minutes)), ("startMs", n(1200)), ("errors", n(0)), ("statusAt", at(minutes)), ("beta", .bool(beta)), ("showName", .bool(true)))
            return o(("devices", o((id, one)))).text + "\n"
        }
        let head = o(("id", s(community)), ("name", s("Nexus Community")), ("app", s("nexus-community")), ("appName", s("Nexus")), ("look", o(("main", s("#1F8A5F")))),
                     ("people", .array([person("mila", "Mila Hart"), person("tomas", "Tomas Berg"), person("ines", "Ines Duarte"), person("noah", "Noah Lindqvist")])),
                     ("signIn", .array([s("microsoft")])), ("loop", o(("read", .bool(true)), ("fix", s("ask")))))
        let requests = [
            work("w-calendar", "mila", 6, "change", "Send the calendar to Google", "Her Nexus calendar in Google Calendar too.", "asked"),
            work("w-drag", "tomas", 4, "problem", "A task dragged to next week disappears", "Dragging a task from this week into the next one loses it.", "working"),
            work("w-cards", "ines", 9, "change", "Flashcards from a photo", "A picture of a page made into flashcards.", "sent", "1.4.0"),
            work("w-text", "noah", 15, "change", "Bigger text in notes", "A size for the text in notes.", "sent", "1.3.0"),
            work("w-dark", "noah", 1, "change", "A darker sidebar at night", "In dark mode the sidebar as dark as the page.", "asked"),
            work("w-print", "tomas", 2, "change", "Print a week", "The week on one page of paper.", "asked"),
        ]
        let asks = [
            ask("a-print", "w-print", "Print a week", "The whole week on one page, to put on the wall.", nil, 0.02, "asked", 1, [], how: "waiting"),
            ask("a-text", "w-text", "Bigger text in notes", "A size for the text in notes, kept for every note.", nil, 12, "live", 9, [], version: "1.3.0"),
            ask("a-cards", "w-cards", "Flashcards from a photo", "Take a picture of a page and get flashcards from it.", nil, 8, "beta", 5, ["ines"], version: "1.4.0"),
            ask("a-drag", "w-drag", "A task dragged to next week disappears", "Dragging a task from this week into the next one should move it there.", nil, 3, "building", 7, []),
            ask("a-calendar", "w-calendar", "Send the calendar to Google", "See what is in your Nexus calendar in Google Calendar too, on your phone for example.", "Planned for January", 5, "asked", 12, ["mila", "tomas"]),
        ]
        let news = [
            o(("id", s("n-text")), ("title", s("Bigger text in notes is here")), ("text", s("Pick a size in Settings and every note keeps it. Thank you to everyone who voted for it.")), ("at", at(2 * day)), ("how", s("sent"))),
            o(("id", s("n-board")), ("title", s("You can vote now")), ("text", s("The board shows what people ask for. Vote for what you want most, and I start with that.")), ("at", at(11 * day)), ("how", s("sent"))),
        ]
        let votes = o(("a-calendar", o(("tomas", .bool(true)), ("ines", .bool(true)))), ("a-drag", o(("mila", .bool(true)))), ("a-cards", o(("mila", .bool(true)))), ("a-text", o(("ines", .bool(true)), ("noah", .bool(false)))))
        return [
            "\(base)/client.json": head.pretty + "\n",
            "\(base)/work.jsonl": requests.map { $0.text + "\n" }.joined(),
            "\(base)/board.json": o(("asks", .array(asks)), ("news", .array(news))).text + "\n",
            "\(base)/votes.json": votes.text + "\n",
            "\(base)/news-draft.json": o(("title", s(newsTitle)), ("text", s(newsText)), ("why", s("1.4.0 went out as a beta, and five people asked for it.")), ("by", s("loop")), ("at", at(40))).text + "\n",
            "\(base)/mila/progress.json": o(("physics10", course(now: now))).text + "\n",
            "\(base)/mila/status.json": status("mac-1", "macos", "macOS 15.3", "1.3.0", beta: false),
            // (his app is from before it told the days: the line for what isn't known)
            "\(base)/tomas/progress.json": o(("physics10", course(now: now, old: true))).text + "\n",
            "\(base)/tomas/status.json": status("win-2", "windows", "Windows 11", "0.20261223.900", beta: false, day),
            "\(base)/ines/status.json": status("win-1", "windows", "Windows 11", "1.4.0", beta: true),
        ]
    }

    // MARK: what they do

    private static func num(_ i: Int) -> JSONValue { .number(Double(i)) }
    private static func texts(_ t: [String]) -> JSONValue { .array(t.map { .string($0) }) }
    private static func spans(_ t: [(String, String)]) -> JSONValue { .array(t.map { texts([$0.0, $0.1]) }) }

    /// Two topics of a course done, with a test and four days of it: yesterday, three days ago, four days ago (without its times) and nine days ago.
    /// `old`: as an app from before Dec 25 2026 told it, without a when.
    static func course(now: Date, old: Bool = false) -> JSONValue {
        let at = Clients.stamp(now.addingTimeInterval(-(old ? 1440 : 12) * 60), TimeZone(secondsFromGMT: 0) ?? .current)
        /// "2026-12-23T16:05" on their clock
        func moment(_ back: Int, _ time: String) -> JSONValue { .string("\(ClientsSample.day(now, back))T\(time)") }
        func lesson(_ title: String, _ topic: Int?, _ done: Bool, _ minutes: Int, _ right: Int, _ tried: Int, _ hints: Int, _ when: [JSONValue] = []) -> JSONValue {
            var l: [(String, JSONValue)] = [("title", .string(title)), ("topic", topic.map(num) ?? .null), ("done", .bool(done)), ("seconds", num(minutes * 60)), ("right", num(right)), ("tried", num(tried)), ("hints", num(hints))]
            if !old { for (i, k) in ["from", "to", "doneAt"].enumerated() { l.append((k, i < when.count ? when[i] : .null)) } }
            return .object(l)
        }
        func day(_ back: Int, _ minutes: Int, _ right: Int, _ tried: Int, _ hints: Int, _ videos: Int, _ times: [(String, String)], _ lesson: String) -> JSONValue {
            var d: [(String, JSONValue)] = [("day", .string(ClientsSample.day(now, back))), ("seconds", num(minutes * 60)), ("tried", num(tried)), ("right", num(right)), ("hints", num(hints)), ("videos", num(videos)), ("lessons", texts([lesson]))]
            if !times.isEmpty {
                d.append(("times", spans(times)))
                d.append(("parts", .array([.object([("lesson", .string(lesson)), ("seconds", num(minutes * 60)), ("times", spans(times)), ("tried", num(tried)), ("right", num(right))])])))
            }
            return .object(d)
        }
        let motion = "Describing motion", graphs = "Motion as graphs", falling = "Constant acceleration and falling"
        let lessons = [lesson(motion, 1, true, 58, 8, 10, 1, [moment(9, "17:10"), moment(9, "18:08"), moment(9, "18:08")]),
                       lesson(graphs, 2, true, 64, 7, 11, 3, [moment(4, "18:12"), moment(3, "20:27"), moment(3, "20:27")]),
                       lesson(falling, 3, false, 21, 3, 4, 0, [moment(1, "17:00"), moment(1, "17:21")]),
                       lesson("Projectiles", 4, false, 0, 0, 0, 0), lesson("Springs", nil, false, 0, 0, 0, 0)]
        let days = [day(9, 58, 8, 10, 1, 2, [("17:10", "18:08")], motion), day(4, 33, 3, 5, 2, 2, [], graphs),
                    day(3, 31, 4, 6, 1, 1, [("16:05", "16:20"), ("20:14", "20:30")], graphs), day(1, 21, 3, 4, 0, 1, [("17:00", "17:21")], falling)]
        let test: JSONValue = .object([("title", .string("Test 1: how things move")), ("got", num(9)), ("of", num(12)), ("at", moment(3, "20:28"))])
        var all: [(String, JSONValue)] = [("course", .string("physics10")), ("at", .string(at)), ("topicsDone", num(2)), ("topicsTotal", num(10)), ("seconds", num(143 * 60)), ("right", num(18)), ("tried", num(25)), ("hints", num(4)),
                                          ("videos", num(6)), ("tests", .array(old ? [] : [test])), ("lessons", .array(lessons))]
        if !old { all.append(("days", .array(days))) }
        return .object(all)
    }

    private static func day(_ now: Date, _ back: Int) -> String { ClientActivity.iso(now.addingTimeInterval(-Double(back) * 86_400), .current) }

    /// The hub's answers about the Community (`GET /v2/community`, `/v2/community/person`), so no test asks a real one: Mila's days, one of them
    /// from before their app kept the times, the newest with what was open when, and nobody else's.
    public static func hub(_ route: String, now: Date) -> JSONValue {
        func o(_ pairs: (String, JSONValue)...) -> JSONValue { .object(pairs) }
        func screen(_ opens: Int, _ mins: Double) -> JSONValue { o(("opens", num(opens)), ("mins", .number(mins))) }
        guard route == "/v2/community/person" else {
            return o(("people", .array([o(("install", .string("k3j9x2ab")), ("name", .string("Mila")), ("email", .null), ("lastActive", .number(now.timeIntervalSince1970.rounded(.down))))])))
        }
        func one(_ mins: Double, _ times: [(String, String)], _ screens: [(String, JSONValue)], _ actions: [(String, JSONValue)]) -> JSONValue {
            var d: [(String, JSONValue)] = [("mins", .number(mins)), ("screens", .object(screens)), ("actions", .object(actions))]
            if !times.isEmpty { d.append(("times", spans(times))) }
            return .object(d)
        }
        let old = one(34.4, [], [("planner", screen(4, 20.4)), ("subject/study/learn", screen(1, 14))], [("taskAdd", num(3))])
        let two = one(66, [("08:40", "09:02"), ("18:30", "19:14")], [("planner", screen(3, 22)), ("calendar", screen(2, 44))], [("tick", num(5))])
        let board = one(25, [("16:05", "16:30")], [("board", screen(2, 25))], [])
        func visit(_ from: String, _ to: String, _ screen: String, _ did: (String, JSONValue)...) -> JSONValue {
            var v: [(String, JSONValue)] = [("from", .string(from)), ("to", .string(to)), ("screen", .string(screen))]
            if !did.isEmpty { v.append(("did", .object(did))) }
            return .object(v)
        }
        let visits: [JSONValue] = [
            visit("09:15", "09:27", "planner", ("tick", num(4)), ("taskAdd", num(3))), visit("09:27", "09:40", "subject/study/learn", ("cardGrade", num(18))),
            visit("16:38", "16:50", "today", ("capture", num(1))), visit("16:50", "16:50", "inbox"), visit("16:50", "16:50", "search"), visit("16:50", "16:50", "calendar"),
            visit("16:51", "16:59", "planner", ("tick", num(2)), ("taskAdd", num(1))), visit("17:00", "17:21", "physics10", ("claudeTurn", num(1))),
        ]
        let last = one(68, [("09:15", "09:40"), ("16:38", "17:21")],
                       [("planner", screen(2, 20)), ("subject/study/learn", screen(1, 13)), ("today", screen(1, 12)), ("physics10", screen(1, 21)), ("inbox", screen(1, 0)), ("search", screen(1, 0)), ("calendar", screen(1, 0))],
                       [("taskAdd", num(4)), ("tick", num(6)), ("cardGrade", num(18)), ("capture", num(1)), ("claudeTurn", num(1))]).setting("visits", .array(visits))
        let days = o((day(now, 20), one(18, [("17:30", "17:48")], [("today", screen(2, 18))], [])), (day(now, 8), old), (day(now, 5), two), (day(now, 2), board), (day(now, 1), last))
        return o(("profile", o(("tz", .string(TimeZone.current.identifier)))), ("days", days))
    }
}
