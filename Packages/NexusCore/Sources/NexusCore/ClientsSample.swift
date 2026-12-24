import Foundation

/// An invented client for the UI tests, as the laptop would have written it: Northgate and its app Northgate Orders, with Asha and Ravi,
/// and two co-developers, Sam and Mina.
/// The test hook writes `files` into its throwaway data folder and draws a picture at each of `pictures`.
public enum ClientsSample {
    public static let client = "northgate"
    public static let asha = "asha"
    public static let ravi = "ravi"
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
                .setting("screen", s("Orders")).setting("part", s("Total")).setting("files", .array([o(("name", s("orders.png")), ("path", s(picture)))])),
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
        func lesson(_ title: String, _ topic: Int?, _ done: Bool, _ minutes: Int, _ right: Int, _ tried: Int, _ hints: Int) -> JSONValue {
            o(("title", s(title)), ("topic", topic.map(num) ?? .null), ("done", .bool(done)), ("seconds", num(minutes * 60)), ("right", num(right)), ("tried", num(tried)), ("hints", num(hints)))
        }
        let lessons = [lesson("Describing motion", 1, true, 58, 8, 10, 1), lesson("Motion as graphs", 2, true, 64, 7, 11, 3), lesson("Constant acceleration and falling", 3, false, 21, 3, 4, 0),
                       lesson("Projectiles", 4, false, 0, 0, 0, 0), lesson("Springs", nil, false, 0, 0, 0, 0)]
        let course = o(("course", s("physics10")), ("at", s(at(12))), ("topicsDone", num(2)), ("topicsTotal", num(10)), ("seconds", num(143 * 60)), ("right", num(18)), ("tried", num(25)), ("hints", num(4)),
                       ("videos", num(6)), ("tests", .array([o(("title", s("Test 1: how things move")), ("got", num(9)), ("of", num(12)))])), ("lessons", .array(lessons)))
        let head = o(("id", s(client)), ("name", s("Northgate")), ("app", s("northgate-orders")), ("appName", s("Northgate Orders")), ("look", o(("main", s("#1F5FBF")), ("second", s("#F2A33A")))),
                     ("people", .array([person(asha, "Asha", "Sales"), person(ravi, "Ravi", "Stores"), person(sam, "Sam", "Builds"), person(mina, "Mina", "Builds")])), ("loop", o(("read", .bool(true)), ("fix", s("ask")))))

        let made = builds(now)
        let files: [String: String] = [
            "\(base)/client.json": head.pretty + "\n",
            "\(base)/updates.jsonl": lines([update("1.3.0", "macos", "Your stores first", "The stores you look after are at the top.", 3 * day),
                                            update("1.3.0", "windows", "Your stores first", "The stores you look after are at the top.", 3 * day)]),
            "\(base)/work.jsonl": lines(requests),
            "\(base)/\(asha)/talk.jsonl": lines(ashaTalk),
            "\(base)/\(asha)/seen.json": o(("last", s(total)), ("at", s(at(175)))).text,
            "\(base)/\(asha)/drafts/\(id(11, "d10001")).json": draft(draftText, "Asha reported the total and asked for Excel. It promises no day.", "loop", 11),
            "\(base)/\(asha)/drafts/\(id(10, "d10002")).json": draft(editedText, "She may still be reading the wrong total.", "loop", 10, original: editedOriginal),
            "\(base)/\(asha)/drafts/\(id(5, "d10003")).json": draft(ownText, "", "me", 5),
            "\(base)/\(asha)/status.json": o(("devices", o(("mac-1", computer("macos", "macOS 15.3", "1.2.0", 12, 1100, 0, o(("version", s("1.3.0")), ("state", s("offered")))))))).text + "\n",
            "\(base)/\(asha)/progress.json": o(("physics10", course)).text + "\n",
            "\(base)/\(ravi)/talk.jsonl": lines(raviTalk),
            "\(base)/\(ravi)/seen.json": o(("last", s(slow)), ("at", s(at(day + 10)))).text,
            "\(base)/\(ravi)/status.json": o(("devices", o(("win-1", computer("windows", "Windows 11", "1.2.0", 55, 5400, 3, o(("version", s("1.3.0")), ("state", s("failed")), ("why", s("The disk is full."))))))))
                .text + "\n",
            "\(base)/\(sam)/status.json": o(("devices", o(("win-2", computer("windows", "Windows 11", "1.3.0", 40, 900, 0, .null))))).text + "\n",
            "\(base)/\(mina)/status.json": o(("devices", o(("mac-2", computer("macos", "macOS 15.3", "1.3.0", 90, 800, 0, .null))))).text + "\n",
        ]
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

        func access(_ level: String?) -> JSONValue { .object([("state", s("in")), ("version", s("everyday"))] + (level.map { [("build", s($0))] } ?? [])) }
        let people: JSONValue = .object([(asha, access(nil)), (sam, access("kit")), (mina, access("all"))])
        files["\(base)/access.json"] = JSONValue.object([("people", people)]).text + "\n"
        return (files, pictures)
    }
}
