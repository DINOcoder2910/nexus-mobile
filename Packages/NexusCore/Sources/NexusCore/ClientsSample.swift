import Foundation

/// An invented client for the UI tests, as the laptop would have written it: Northgate and its app Northgate Orders, with Asha and Ravi,
/// and two co-developers, Sam and Mina.
/// The test hook writes `files` into its throwaway data folder and draws a picture at each of `pictures`.
public enum ClientsSample {
    public static let client = "northgate"
    public static let asha = "asha"
    public static let ravi = "ravi"
    /// Tomas and Lena signed in with an account; her access has ended. Meera asks to come in.
    public static let tomas = "p-7d01", lena = "p-7d02", meera = "p-7d03"
    /// The co-developers: Sam with the building kit, Mina with all the code.
    public static let sam = "sam"
    public static let mina = "mina"
    /// Sam's Habits (two rounds, the second new) and the Mood log he is starting (new); Mina's Habits (one change taken, one left, one asked
    /// about) and her Tide times, a new feature.
    public static let samHabits = "habits-3f2a9c"
    public static let samMoods = "mood-log-9e8f7a"
    public static let minaHabits = "habits-7b1d4e"
    public static let minaTides = "tide-times-5c6d7e"
    /// Claude's first draft for Asha.
    public static let draftText = "Thank you, I can see it. I'm fixing the total now. And yes to Excel: which columns do you want in it?"
    /// Its second, a long one he has changed: the words now, and what it suggested.
    public static let editedText = "The total on Orders counts every branch because it adds up the whole list before your branch is picked. I'm changing it so it adds only what you see, and it will say which branch it is. You don't have to do anything: it comes with the next update. Until then the number at the foot of each branch's own page is right."
    public static let editedOriginal = "The total on Orders counts every branch because it adds up the whole list. I'm changing it so it adds only what you see. It comes with the next update."
    /// His own.
    public static let ownText = "Are you in on Thursday? I could show you the new Orders screen."

    /// The files as [path in the data folder: text], their times counted back from `now`. Asha has one unread message, feedback on a
    /// screen with a picture and three drafts, two of Claude's (one he has changed) and one of his; her Mac is a version behind. Ravi's Windows computer couldn't install the newest.
    /// The requests: one each ready, stuck, working, asked and sent. Sam and Mina have no unread message and no draft; two builds of Sam's are new.
    /// `builds`: two co-developers too, and what they built (`-NexusTestClientsBuilds`).
    public static func files(now: Date, builds: Bool = false) -> [String: String] { made(now, builds).files }

    /// The pictures the talk refers to, as paths in the data folder, for the app to draw.
    public static func pictures(now: Date, builds: Bool = false) -> [String] { made(now, builds).pictures }

    /// Northgate's own project, as the laptop would have it (`client: northgate`): where it stands, three tasks, two log entries, its
    /// brief and a decision. Nothing in it is due or planned near `today`, so no other page of the sample changes.
    public static func project(today: String) -> [String: String] {
        let folder = "projects/\(client)", ago = { (n: Int) in Days.add(today, -n) }
        return [
            "\(folder)/workstream.yaml": "id: \(client)\nname: Northgate\nkind: project\ncolor: blue\nclient: \(client)\nstatus: active\nstage: building\ngoal: Every branch orders from one app\nnext: Orders to Excel\nnext_due: \(Days.add(today, 20))\n",
            "\(folder)/tasks.yaml": """
                tasks:
                  - id: ngt1
                    title: Ask which columns the Excel file needs
                    due: \(Days.add(today, 16))
                    status: todo
                  - id: ngt2
                    title: Show Ravi the bigger text
                    due: \(Days.add(today, 18))
                    status: todo
                  - id: ngt3
                    title: Write the price for the second app
                    status: todo

                """,
            "\(folder)/notes.md": "# Northgate\n\n## What it is\n\nOne app for the branches' orders, on Mac and Windows.\n\n## Still open\n\n- Who may see every branch\n\n## Decisions\n\n- \(ago(6)) The branch's own total comes first, because each branch only checks its own.\n",
            "\(folder)/\(ago(2)) Call with Asha.md": "*progress · you*\n\nShe wants the orders in Excel once a week.\n",
            "\(folder)/\(ago(9)) First version sent.md": "*progress · Northgate Claude*\n\nMac and Windows, to both of them.\n",
        ]
    }

    private static func made(_ now: Date, _ coDevelopers: Bool) -> (files: [String: String], pictures: [String]) {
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
              ("sha256", s(String(repeating: os == "macos" ? "1a" : "2b", count: 32))), ("how", s("link")), ("state", s("sent")), ("sentAt", s(at(minutes - 1))))
        }
        let sentNote = "New\n• Your stores: the ones you look after are at the top.\n• Find: a customer shows by name or by town.\n\nChanged\n• The order page: the branch is asked first.\n\nFixed\n• Printing: a long order no longer loses its last line."
        let built: [JSONValue] = ["Your stores at the top", "Find a customer by town", "The branch comes first on an order", "Long orders print whole", "Bigger buttons on a small screen",
                                  "Orders are kept while there is no network", "The app opens faster", "A clearer word when a price is missing"].map { o(("title", s($0)), ("at", s(at(3 * day)))) }
        func computer(_ os: String, _ osVersion: String, _ version: String, _ seen: Double, _ startMs: Double, _ errors: Double, _ update: JSONValue) -> JSONValue {
            o(("version", s(version)), ("os", s(os)), ("osVersion", s(osVersion)), ("seen", s(at(seen))), ("startMs", .number(startMs)), ("errors", .number(errors)), ("updateState", update), ("statusAt", s(at(seen))))
        }
        func person(_ id: String, _ name: String, _ role: String) -> JSONValue { o(("id", s(id)), ("name", s(name)), ("role", s(role)), ("added", s(at(30 * day))), ("off", .bool(false))) }
        func num(_ i: Int) -> JSONValue { .number(Double(i)) }
        let head = o(("id", s(client)), ("name", s("Northgate")), ("app", s("northgate-orders")), ("appName", s("Northgate Orders")), ("look", o(("main", s("#1F5FBF")), ("second", s("#F2A33A")))),
                     ("people", .array([person(asha, "Asha", "Sales"), person(ravi, "Ravi", "Stores"), person(tomas, "Tomas", ""), person(lena, "Lena", "")]
                                       + (coDevelopers ? [person(sam, "Sam", "Builds"), person(mina, "Mina", "Builds")] : []))),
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
        func coDeveloper(_ level: String) -> JSONValue { o(("state", s("in")), ("version", s("everyday")), ("build", s(level))) }
        func feature(_ id: String, _ name: String, _ about: String, needs: String? = nil) -> JSONValue {
            .object([("id", s(id)), ("name", s(name)), ("about", s(about))] + (needs.map { [("needs", s($0))] } ?? []))
        }
        let access = o(("default", .null),
                       ("versions", .array([version("everyday", "Everyday", "Orders, stores and customers", []),
                                            version("office", "Office", "", [("charts", s("on")), ("export", s("on")), ("stock", s("offer"))])])),
                       ("invites", .array([invite("i-1", "Asha", "office", 30, person: asha, uses: 2), invite("i-2", "Ravi", "everyday", 8, person: ravi, uses: 1), invite("i-3", "Tomas", "office", 6, uses: 1),
                                           invite("i-4", "Lena", "everyday", 20, uses: 1), invite("i-5", "The store managers", "everyday", 3, uses: 5, until: "2099-12-31"), invite("i-6", "Spring fair", "everyday", 25, uses: nil, off: true)])),
                       ("people", .object([(tomas, has("office", 2, "in", [("stock", s("on"))])), (lena, has("everyday", 2, "ended", []))]
                                               + (coDevelopers ? [(sam, coDeveloper("kit")), (mina, coDeveloper("all"))] : []))))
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

        var files: [String: String] = [
            "\(base)/client.json": head.pretty + "\n",
            "\(base)/access.json": access.pretty + "\n",
            "\(base)/came.json": there.text + "\n",
            "\(base)/features.json": features.pretty + "\n",
            "\(base)/updates.jsonl": lines([update("1.3.0", "macos", "Your stores first", sentNote, 3 * day),
                                            update("1.3.0", "windows", "Your stores first", sentNote, 3 * day)]),
            "\(base)/versions.json": o(("format", num(1)), ("versions", o(("1.3.0", o(("name", s("1.3")), ("from", s("1.2.0")), ("built", .array(built))))))).text + "\n",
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
        ]
        guard coDevelopers else { return (files, [picture]) }
        files["\(base)/\(sam)/status.json"] = o(("devices", o(("win-2", computer("windows", "Windows 11", "1.3.0", 40, 900, 0, .null))))).text + "\n"
        files["\(base)/\(mina)/status.json"] = o(("devices", o(("mac-2", computer("macos", "macOS 15.3", "1.3.0", 90, 800, 0, .null))))).text + "\n"
        let made = builds(now)
        return (files.merging(made.files) { a, _ in a }, [picture] + made.pictures)
    }

    // MARK: what Sam and Mina built

    private struct Sent {
        var id: String
        var title: String
        var why: String
        var patch: String
    }

    private static func builds(_ now: Date) -> (files: [String: String], pictures: [String]) {
        let base = "\(Clients.folder)/\(client)"
        func s(_ t: String) -> JSONValue { .string(t) }
        func at(_ minutes: Double) -> String { Clients.stamp(now.addingTimeInterval(-minutes * 60), TimeZone(secondsFromGMT: 0) ?? .current) }
        func id(_ minutes: Double, _ end: String) -> String { String(format: "%013lld-", Int64((now.timeIntervalSince1970 - minutes * 60) * 1000)) + end }
        var files: [String: String] = [:]
        var pictures: [String] = []
        var talk: [String: [JSONValue]] = [:]

        /// one round, as its file, its picture and its line of the talk
        func send(_ person: String, _ who: String, _ key: String, _ round: Int, _ minutes: Double, _ end: String, feature: String?, own: String, _ name: String,
                  _ about: String, note: String = "", _ level: String, _ changes: [Sent], picture: Bool = false, left: [JSONValue] = []) {
            let starting: Bool = round == 0
            let dir = "\(base)/builds/\(person)/\(key)"
            var shown: [JSONValue] = []
            if picture {
                let path = "\(dir)/\(round)-picture-1.png"
                pictures.append(path)
                shown.append(.object([("name", s("picture-1.png")), ("path", s(path))]))
            }
            let sent: [JSONValue] = changes.map { c in
                .object([("id", s(c.id)), ("title", s(c.title)), ("why", s(c.why)), ("at", s(at(minutes + 30))), ("patch", s(c.patch))])
            }
            var build: [(String, JSONValue)] = [("key", s(key)), ("feature", feature.map(s) ?? .null), ("own", s(own)), ("name", s(name)), ("about", s(about)), ("starting", .bool(starting)),
                                                ("round", .number(Double(round))), ("level", s(level)), ("changes", .array(sent))]
            if !starting {
                build.append(("note", s(note)))
                build.append(("base", .object([("version", s("1.3.0"))])))
                build.append(("left", .array(left)))
            }
            let letter = id(minutes, end)
            let kept: [(String, JSONValue)] = [("id", s(letter)), ("at", s(at(minutes))), ("person", s(person)), ("who", s(who)), ("files", .array(shown)), ("build", .object(build))]
            files["\(dir)/\(round).json"] = JSONValue.object(kept).text + "\n"
            let words = starting ? "is starting \(name)" : "sent you \(name), \(changes.count) \(changes.count == 1 ? "change" : "changes")"
            let about: JSONValue = .object([("key", s(key)), ("round", .number(Double(round))), ("changes", .number(Double(changes.count))), ("starting", .bool(starting))])
            talk[person, default: []].append(.object([("id", s(letter)), ("from", s("them")), ("at", s(at(minutes))), ("kind", s("build")), ("text", s(words)), ("build", about)]))
        }
        func file(_ path: String, _ hunks: String, new: Bool = false) -> String {
            let old = new ? "/dev/null" : "a/\(path)"
            return "diff --git a/\(path) b/\(path)\n\(new ? "new file mode 100644\n" : "")--- \(old)\n+++ b/\(path)\n\(hunks)"
        }
        let row = "desktop/src/habits/Row.tsx"
        let streak = "@@ -12,5 +12,6 @@ export function Row({ habit }: Props) {\n   return (\n     <div className=\"habit-row\">\n       <span>{habit.name}</span>\n"
        let rest = "       <Ticks days={habit.days} />\n     </div>\n"
        let longest = "The longest streak beside the one you are on"
        let pause = Sent(id: "c-1b2c3d", title: "A habit can be paused", why: "A week away doesn't break a streak.",
                         patch: file("desktop/src/habits/pause.ts", "@@ -0,0 +1,3 @@\n+export function paused(habit: Habit, day: string) {\n+  return habit.pauses.some((p) => p.from <= day && day <= p.to);\n+}\n", new: true))
        let calm = Sent(id: "c-2c3d4e", title: "The note is gone from the row", why: "The row is calmer; the note is still inside the habit.",
                        patch: file("desktop/src/habits/habits.css", "@@ -20,4 +20,3 @@ .habit-row\n .habit-row { display: flex; gap: 8px; }\n-.habit-note { color: var(--muted); }\n .habit-days { margin-left: auto; }\n .habit-day { width: 20px; }\n"))
        let about = "Show my longest streak on each habit"
        send(sam, "Sam", samHabits, 1, 1500, "c30001", feature: "habits", own: "habits", "Habits", about, note: "The first one is a bit rough.", "kit",
             [Sent(id: "c-0a1b2c", title: longest, why: "You see your best run beside the one you are on.", patch: file(row, streak + "+      <span>{longest(habit)}</span>\n" + rest)), pause, calm], picture: true)
        send(sam, "Sam", samHabits, 2, 45, "c30002", feature: "habits", own: "habits", "Habits", about, note: "The streak has a small flame now, and the note is back in the row.", "kit",
             [Sent(id: "c-0a1b2c", title: longest, why: "You see your best run beside the one you are on, with a flame when they are the same.",
                   patch: file(row, streak + "+      <span className=\"habit-best\">{longest(habit)}{isBest(habit) && <Icon name=\"flame\" />}</span>\n" + rest)), pause], picture: true,
             left: [.object([("id", s("c-3d4e5f")), ("title", s("Confetti at ten days")), ("why", s("undone"))])])
        send(sam, "Sam", samMoods, 0, 30, "c30003", feature: nil, own: "my-mood-log", "Mood log", "One tap a day for how it went, and a year of it on one page", "kit", [])

        send(mina, "Mina", minaTides, 1, 4320, "d40001", feature: nil, own: "my-tide-times", "Tide times", "High and low water for the beaches I pick", note: "It works for one beach so far.", "all",
             [Sent(id: "c-7a8b9c", title: "A page with today's tides", why: "Four times and how high each is.",
                   patch: file("desktop/src/tide-times/Tides.tsx", "@@ -0,0 +1,4 @@\n+export function Tides({ beach }: { beach: string }) {\n+  const day = useTides(beach);\n+  return <ul>{day.map((t) => <li key={t.at}>{t.at} {t.height} m</li>)}</ul>;\n+}\n", new: true))])
        send(mina, "Mina", minaHabits, 1, 2880, "d40002", feature: "habits", own: "habits", "Habits", "Make the week easier to read", note: "Tell me if the colours are too much.", "all",
             [Sent(id: "c-a1b2c3", title: "The week starts on the day you pick", why: "Some weeks start on Sunday.",
                   patch: file("desktop/src/habits/week.ts", "@@ -3,3 +3,3 @@ export function week(day: string) {\n-  const start = monday(day);\n+  const start = weekStart(day, settings.firstDay);\n   return days(start, 7);\n }\n")),
              Sent(id: "c-b2c3d4", title: "Brighter ticks", why: "They are easier to see from across the room.",
                   patch: file("desktop/src/habits/habits.css", "@@ -40,2 +40,2 @@ .habit-tick\n-.habit-tick { opacity: .7; }\n+.habit-tick { opacity: 1; filter: saturate(1.6); }\n .habit-tick.off { opacity: .2; }\n")),
              Sent(id: "c-c3d4e5", title: "How many days this week, on the row", why: "You see 4 of 7 without counting.",
                   patch: file(row, streak + "+      <span>{thisWeek(habit)} of 7</span>\n" + rest))], picture: true)

        func decided(_ state: String, _ text: String, _ more: [(String, JSONValue)] = []) -> JSONValue {
            .object([("state", s(state)), ("at", s(at(2800))), ("file", s("1")), ("text", s(text))] + more)
        }
        let ask = "Could it say it in words when the week is full?"
        let decisions: JSONValue = .object([("c-a1b2c3", decided("taken", "", [("commit", s("9f8e7d6"))])), ("c-b2c3d4", decided("left", "")), ("c-c3d4e5", decided("asked", ask))])
        let read: [(String, String, String, JSONValue)] = [(sam, samHabits, id(1500, "c30001"), .object([])), (mina, minaTides, id(4320, "d40001"), .object([])), (mina, minaHabits, id(2880, "d40002"), decisions)]
        for (person, key, last, changes) in read {
            files["\(base)/builds/\(person)/\(key)/state.json"] = JSONValue.object([("read", s(last)), ("changes", changes)]).text + "\n"
        }
        let answer: JSONValue = .object([("key", s(minaHabits)), ("round", .number(1)), ("changes", .object([("c-a1b2c3", s("taken")), ("c-b2c3d4", s("left")), ("c-c3d4e5", s("asked"))]))])
        let told = "Asked about: How many days this week, on the row\nLeft for now: Brighter ticks\n\(ask)"
        talk[mina, default: []].append(.object([("id", s(id(2800, "d40003"))), ("from", s("me")), ("at", s(at(2800))), ("kind", s("build")), ("text", s(told)), ("build", answer), ("state", s("got"))]))
        for (person, lines) in talk { files["\(base)/\(person)/talk.jsonl"] = lines.map { $0.text + "\n" }.joined() }

        return (files, pictures)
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
    /// from before their app kept the times, the newest with what was open when.
    /// Everyone else, and what the person's card shows: ClientsSampleGoing.
    public static func hub(_ route: String, who: String? = nil, now: Date) -> JSONValue {
        func o(_ pairs: (String, JSONValue)...) -> JSONValue { .object(pairs) }
        func screen(_ opens: Int, _ mins: Double) -> JSONValue { o(("opens", num(opens)), ("mins", .number(mins))) }
        guard route == "/v2/community/person" else {
            return everyone(now: now)
        }
        if let who, who != mila { return other(who, now: now) }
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
        return o(("profile", profile(mila, now: now)), ("days", days))
    }
}

// MARK: an app with a version that is ready, its project, and one with many people

extension ClientsSample {
    public static let harbour = "harbour"
    /// The version that waits at Northgate.
    public static let readyVersion = "1.4.0"

    /// Beside `files` (`-NexusTestClientsApp`): a version of Northgate's app that is ready, its project with two tasks, and Harbour Club,
    /// eight people with one who wrote. `today` and `tomorrow` are the days the tasks are planned on.
    public static func appFiles(now: Date, today: String, tomorrow: String) -> [String: String] {
        func at(_ minutes: Double) -> JSONValue { .string(Clients.stamp(now.addingTimeInterval(-minutes * 60), TimeZone(secondsFromGMT: 0) ?? .current)) }
        func id(_ minutes: Double) -> String { String(format: "%013lld-ab12cd", Int64((now.timeIntervalSince1970 - minutes * 60) * 1000)) }
        func s(_ t: String) -> JSONValue { .string(t) }
        func o(_ pairs: (String, JSONValue)...) -> JSONValue { .object(pairs) }
        let day = 1440.0
        let file: (String) -> JSONValue = { os in o(("os", s(os)), ("size", .number(49_102_848)), ("sha256", s(String(repeating: os == "macos" ? "3c" : "4d", count: 32)))) }
        let build = o(("version", s(readyVersion)), ("builtAt", at(20)), ("commit", s("1a2b3c4")), ("title", s("The branch total is right")),
                      ("note", s("Changed\n• Statements: they open faster.\n\nFixed\n• The branch total: it follows the branch you pick.")), ("files", .array([file("macos"), file("windows")])))
        var files: [String: String] = [
            "\(Clients.folder)/\(client)/ready.json": o(("format", .number(1)), ("at", at(20)), ("builds", .array([build])), ("making", .null), ("problem", .null)).text + "\n",
            "projects/\(client)/workstream.yaml": "id: \(client)\nname: Northgate\nstatus: active\nclient: \(client)\ngoal: Orders and customers for every branch in one app\n",
            "projects/\(client)/tasks.yaml": """
            tasks:
              - id: t-ng-excel
                title: Add the Excel button
                planned: \(today)
              - id: t-ng-columns
                title: Send Asha the columns
                planned: \(tomorrow)

            """,
        ]
        // (who wrote last, and how long ago: Omar's is not read)
        let people: [(id: String, name: String, minutes: Double)] = [("omar", "Omar Said", 9 * day), ("zara", "Zara Noor", 1 * day), ("hamid", "Hamid Rao", 2 * day), ("mila-h", "Mila Hart", 3 * day),
                                                                     ("tomas-b", "Tomas Berg", 4 * day), ("ines-d", "Ines Duarte", 5 * day), ("noah-l", "Noah Lind", 6 * day), ("lena-f", "Lena Fox", 8 * day)]
        let base = "\(Clients.folder)/\(harbour)"
        let list = people.map { p in o(("id", s(p.id)), ("name", s(p.name)), ("role", s("")), ("added", at(40 * day)), ("off", .bool(false))) }
        files["\(base)/client.json"] = o(("id", s(harbour)), ("name", s("Harbour Club")), ("app", s("harbour-club")), ("appName", s("Harbour Club")), ("look", o(("main", s("#8A5A1F")))),
                                         ("people", .array(list)), ("signIn", .array([s("code")])), ("loop", o(("read", .bool(true)), ("fix", s("ask"))))).text + "\n"
        for (i, p) in people.enumerated() {
            let said = i == 0 ? "Where is the statement of last month?" : "Thank you for trying it."
            files["\(base)/\(p.id)/talk.jsonl"] = o(("id", s(id(p.minutes))), ("from", s(i == 0 ? "them" : "me")), ("at", at(p.minutes)), ("kind", s("message")), ("text", s(said)), ("state", s("got"))).text + "\n"
        }
        return files
    }
}
