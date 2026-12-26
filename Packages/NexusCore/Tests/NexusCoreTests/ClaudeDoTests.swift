import XCTest
@testable import NexusCore

/// What the Claude conversation does in Nexus (ClaudeDo): the do tag, what each tool asks of the backend (a stand-in here), its card and
/// Undo, the list of commands it may run, the checks on calendar events and web tabs, and what Claude is told.
final class ClaudeDoTests: XCTestCase {
    /// The backend's stand-in: what was asked, and canned answers by command.
    final class Fake {
        var asked: [(cmd: String, args: JSONValue)] = []
        var answers: [String: String] = [:]
        var files: [String: String] = [:]
        /// what brainNote leaves in the page
        var page: (path: String, text: String)?
        var hands: ClaudeDo.Hands {
            ClaudeDo.Hands(call: { cmd, args in
                self.asked.append((cmd, .object(args)))
                if cmd == "brainNote", let p = self.page { self.files[p.path] = p.text }
                return try JSONValue.parse(self.answers[cmd] ?? "{}")
            }, read: { self.files[$0] }, write: { self.files[$0] = $1 })
        }
    }

    func json(_ t: String) -> JSONValue { try! JSONValue.parse(t) }
    func act(_ tool: String, _ json: String) -> ClaudeChat.Piece { .action(.act(tool: tool, json: json)) }
    func problem(_ f: () throws -> Void) -> String {
        do { try f(); return "" } catch { return "\(error)" }
    }

    // MARK: the tag

    func testTheTagIsReadAndNeverFlashes() throws {
        let reply = "I'll tick it.\n<do action=\"task_change\">{\"action\": \"done\", \"id\": \"ab12\"}</do>\n<do action='web_tabs'/>"
        XCTAssertEqual(ClaudeChat.parse(reply), [.text("I'll tick it."), act("task_change", "{\"action\": \"done\", \"id\": \"ab12\"}"), act("web_tabs", "")])
        // while it streams, no part of the tag shows
        for n in 1..<reply.count {
            let shown = ClaudeChat.words(String(reply.prefix(n)))
            XCTAssertFalse(shown.contains("<") || shown.contains("{"), "“\(shown)” shows after \(n) characters")
        }
        // words that only look like it stay words
        XCTAssertEqual(ClaudeChat.parse("a <done> b"), [.text("a <done> b")])
        XCTAssertEqual(ClaudeChat.parse("a <do> b"), [.text("a <do> b")])
        XCTAssertFalse(ClaudeChat.Action.act(tool: "task_find", json: "{}").isLookup)
        XCTAssertEqual(ClaudeChat.Action.act(tool: "task_find", json: "{}").label, "Finding the tasks")
    }

    func testAReplyCutOffInsideATagIsToldToClaude() throws {
        let p = ClaudeChat.parse("Adding them.\n<do action=\"calendar_add\">{\"events\": [{\"title\": \"A\"}")
        XCTAssertEqual(p.count, 2)
        guard case .action(.act(let tool, let body)) = p[1] else { return XCTFail("no action") }
        XCTAssertEqual(tool, "calendar_add")
        XCTAssertTrue(problem { _ = try ClaudeDo.input(body) }.contains("not one whole JSON object"))
        XCTAssertEqual(try ClaudeDo.input("```json\n{\"q\": \"x\"}\n```")["q"]?.string, "x")
        XCTAssertEqual(try ClaudeDo.input(""), .object([]))
        XCTAssertFalse(problem { _ = try ClaudeDo.input("task ab12") }.isEmpty)
    }

    // MARK: what it may run

    func testNothingItMayRunSends() throws {
        for c in ClaudeDo.commands {
            for word in ["send", "mail", "wa", "whatsapp", "message", "invite", "reply", "post", "share", "publish"] {
                XCTAssertFalse(c.lowercased().contains(word), "\(c) looks like it sends")
            }
        }
        XCTAssertEqual(ClaudeDo.commands, ["search", "task", "duetDo", "duetUndo", "brainList", "brainItem", "brainTopics", "brainTopic", "brainCapture", "brainNote", "brainRemove"])
        let f = Fake()
        for c in ["waSend", "mailSend", "inviteSend", "settingsSet"] {
            XCTAssertTrue(problem { _ = try f.hands.call(c, []) }.contains("may not run"))
        }
        XCTAssertTrue(problem { _ = try ClaudeDo.run("mail_send", .object([]), f.hands) }.contains("no tool"))
        XCTAssertTrue(f.asked.isEmpty)
    }

    // MARK: tasks

    func testATaskChangeIsTheOneATapMakes() throws {
        func args(_ t: String) throws -> String { let a = try ClaudeDo.duetArgs(json(t)); return a.action + " " + JSONValue.object(a.args).text }
        XCTAssertEqual(try args(#"{"action":"done","id":"ab12"}"#), #"done {"id":"ab12","done":true}"#)
        XCTAssertEqual(try args(#"{"action":"undone","id":"ab12"}"#), #"done {"id":"ab12","done":false}"#)
        XCTAssertEqual(try args(#"{"action":"plan","id":"ab12","day":"2026-12-22","time":"16:00"}"#), #"plan {"id":"ab12","day":"2026-12-22","time":"16:00"}"#)
        XCTAssertEqual(try args(#"{"action":"add","title":" Email Ms K ","subject":"EE","key":true,"new":true}"#), #"add {"title":"Email Ms K","subject":"EE","key":true,"new":true}"#)
        XCTAssertEqual(try args(#"{"action":"edit","id":"a","set":{"due":null}}"#), #"edit {"id":"a","set":{"due":null}}"#)
        XCTAssertEqual(try args(#"{"action":"move","id":"a","subject":""}"#), #"move {"id":"a","subject":""}"#)
        XCTAssertEqual(try args(#"{"action":"delete","id":"x1"}"#), #"delete {"ids":["x1"]}"#)
        XCTAssertEqual(try args(#"{"action":"order","day":"2026-12-22","ids":["b","a"]}"#), #"order {"day":"2026-12-22","ids":["b","a"]}"#)
        XCTAssertTrue(problem { _ = try args(#"{"action":"done"}"#) }.contains("task_find"))
        for bad in [#"{"action":"add"}"#, #"{"action":"edit","id":"a","set":{}}"#, #"{"action":"edit","id":"a","set":{"file":"x"}}"#, #"{"action":"plan","id":"a","day":"friday"}"#,
                    #"{"action":"order","day":"2026-12-22"}"#, #"{"action":"delete"}"#, #"{"action":"fly"}"#, "{}"] {
            XCTAssertFalse(problem { _ = try args(bad) }.isEmpty, bad)
        }
    }

    func testAChangeGivesACardWithItsUndo() throws {
        let f = Fake()
        f.answers["duetDo"] = #"{"ok":true,"words":"Ticked “Redox worksheet”","change":"c7"}"#
        let d = try ClaudeDo.run("task_change", json(#"{"action":"done","id":"ab12"}"#), f.hands)
        XCTAssertEqual(d.card, ClaudeDo.Card(area: "Tasks", words: "Ticked “Redox worksheet”", undo: ClaudeDo.Undo(duet: "c7")))
        XCTAssertEqual(f.asked.last?.cmd, "duetDo")
        XCTAssertEqual(f.asked.last?.args["by"]?.string, "panel")

        f.answers["duetUndo"] = #"{"ok":true,"kept":["due (changed since)"]}"#
        XCTAssertEqual(try ClaudeDo.undo(try XCTUnwrap(d.card?.undo), device: "ipad", f.hands), "Kept what changed since: due (changed since)")
        XCTAssertEqual(f.asked.last?.args.text, #"{"id":"c7","by":"ipad"}"#)
        XCTAssertFalse(problem { _ = try ClaudeDo.undo(ClaudeDo.Undo(), device: "ipad", f.hands) }.isEmpty)

        // kept on the device with the conversation
        let u = ClaudeDo.Undo(calendar: [ClaudeDo.CalendarStep(op: "add", event: ClaudeDo.Event(title: "A", day: "2026-12-22"))])
        XCTAssertEqual(try JSONDecoder().decode(ClaudeDo.Undo.self, from: JSONEncoder().encode(u)), u)
    }

    func testATaskHeMayHaveAlreadyIsNotAdded() throws {
        let f = Fake()
        f.answers["duetDo"] = #"{"ok":false,"changed":false,"maybe":{"id":"t9","title":"Email Ms K","day":"2026-12-24"},"words":"x"}"#
        let d = try ClaudeDo.run("task_change", json(#"{"action":"add","title":"Write to Ms K"}"#), f.hands)
        XCTAssertNil(d.card)
        XCTAssertTrue(d.text.contains("Not added") && d.text.contains("t9") && d.text.contains("2026-12-24") && d.text.contains("\"new\": true"), d.text)
        f.answers["duetDo"] = #"{"ok":true,"words":"Added to it","change":"c8","linked":{"id":"t9"}}"#
        XCTAssertTrue(try ClaudeDo.run("task_change", json(#"{"action":"add","title":"Email Ms K"}"#), f.hands).text.contains("linked"))
    }

    func testTasksAreFoundAndRead() throws {
        let f = Fake()
        f.answers["search"] = #"{"items":[{"kind":"task","key":"a1","title":"Redox"},{"kind":"task","key":"a2","title":"Old redox","done":true},{"kind":"note","key":"n"}]}"#
        f.answers["task"] = #"{"id":"a1","ws":{"name":"Chemistry"},"due":"2026-12-24","plan":["2026-12-23 16:00"],"color":"red","files":[]}"#
        XCTAssertEqual(try ClaudeDo.run("task_find", json(#"{"q":"redox"}"#), f.hands).text, "a1: Redox (Chemistry, due 2026-12-24, planned 2026-12-23 16:00)")
        XCTAssertTrue(try ClaudeDo.run("task_find", json(#"{"q":"redox","done":true}"#), f.hands).text.contains("a2: Old redox [done]"))
        let one = try ClaudeDo.run("task_read", json(#"{"id":"a1"}"#), f.hands).text
        XCTAssertTrue(one.contains("Chemistry") && !one.contains("color") && !one.contains("files"))
        f.answers["search"] = #"{"items":[]}"#
        XCTAssertEqual(try ClaudeDo.run("task_find", json(#"{"q":"zz"}"#), f.hands).text, "No open task holds “zz”.")
        XCTAssertFalse(problem { _ = try ClaudeDo.run("task_find", .object([]), f.hands) }.isEmpty)
    }

    // MARK: the second brain

    func testKeepingSomethingInTheSecondBrain() throws {
        let f = Fake()
        f.answers["brainCapture"] = #"{"id":"b1","title":"Northwestern visit"}"#
        let d = try ClaudeDo.run("capture", json(#"{"text":"They liked it","topics":["Northwestern"],"file":"../x"}"#), f.hands)
        XCTAssertEqual(f.asked.last?.args.text, #"{"text":"They liked it","topics":["Northwestern"],"from":"Claude"}"#)
        XCTAssertEqual(d.card?.undo, ClaudeDo.Undo(brain: "b1"))
        XCTAssertNil(try ClaudeDo.undo(ClaudeDo.Undo(brain: "b1"), device: "iphone", f.hands))
        XCTAssertEqual(f.asked.last?.cmd, "brainRemove")
        XCTAssertFalse(problem { _ = try ClaudeDo.run("capture", json(#"{"title":"x"}"#), f.hands) }.isEmpty)
        _ = try ClaudeDo.run("brain", json(#"{"q":"visit"}"#), f.hands)
        XCTAssertEqual(f.asked.last?.cmd, "brainList")
    }

    func testAPageLineIsPutBackOnlyWhenItIsUnchanged() throws {
        let f = Fake()
        let path = "brain/topics/Ms Chen.md"
        f.answers["brainTopic"] = #"{"name":"Ms Chen"}"#
        f.answers["brainNote"] = "{\"path\":\"\(path)\"}"
        f.files[path] = "old"
        f.page = (path, "new")
        let u = try XCTUnwrap(try ClaudeDo.run("brain_note", json(#"{"topic":"Ms. Chen","line":"Wrote to her"}"#), f.hands).card?.undo)
        XCTAssertEqual(f.asked.last?.args["topic"]?.string, "Ms Chen")
        XCTAssertEqual(u, ClaudeDo.Undo(path: path, before: "old", after: "new"))
        f.files[path] = "his own words"
        XCTAssertTrue(problem { _ = try ClaudeDo.undo(u, device: "ipad", f.hands) }.contains("changed since"))
        f.files[path] = "new"
        _ = try ClaudeDo.undo(u, device: "ipad", f.hands)
        XCTAssertEqual(f.files[path], "old")
        // a page it made goes again
        f.files[path] = nil
        let made = try XCTUnwrap(try ClaudeDo.run("brain_note", json(#"{"topic":"Ms Chen","line":"Hi"}"#), f.hands).card?.undo)
        _ = try ClaudeDo.undo(made, device: "ipad", f.hands)
        XCTAssertNil(f.files[path])
        XCTAssertFalse(problem { _ = try ClaudeDo.run("brain_note", json(#"{"topic":"Ms Chen"}"#), f.hands) }.isEmpty)
    }

    // MARK: calendar events

    func testNewEventsAreCheckedAndFilledIn() throws {
        func one(_ t: String) throws -> ClaudeDo.Event { try ClaudeDo.newEvents(json("{\"events\":[\(t)]}"))[0] }
        XCTAssertEqual(ClaudeDo.when(try one(#"{"title":"A","day":"2026-05-04","start":"09:00"}"#), year: "2026"), "Mon 4 May 09:00–10:00")
        XCTAssertEqual(ClaudeDo.when(try one(#"{"title":"A","day":"2026-05-04","start":"23:30"}"#), year: "2026"), "Mon 4 May 23:30 – Tue 5 May 00:30")
        XCTAssertEqual(ClaudeDo.when(try one(#"{"title":"A","day":"2026-05-04","repeat":"weekdays"}"#), year: "2025"), "Mon 4 May 2026, all day, every weekday")
        XCTAssertEqual(ClaudeDo.eventLine(try one(#"{"title":"A","day":"2026-05-04","endDay":"2026-05-06","where":"Rome"}"#), year: "2026"), "A · Mon 4 May – Wed 6 May, all day · Rome")
        for bad in [#"{"day":"2026-05-04"}"#, #"{"title":"A","day":"4 May"}"#, #"{"title":"A","day":"2026-05-04","start":"9am"}"#,
                    #"{"title":"A","day":"2026-05-04","start":"10:00","end":"09:00"}"#, #"{"title":"A","day":"2026-05-04","endDay":"2026-05-01"}"#,
                    #"{"title":"A","day":"2026-05-04","repeat":"hourly"}"#] {
            XCTAssertFalse(problem { _ = try one(bad) }.isEmpty, bad)
        }
        XCTAssertFalse(problem { _ = try ClaudeDo.newEvents(.object([])) }.isEmpty)
    }

    func testAChangeKeepsTheEventsLength() throws {
        let old = ClaudeDo.Event(title: "A", day: "2026-05-04", start: "09:00", end: "10:30", place: "Room 1")
        func now(_ t: String, _ e: ClaudeDo.Event? = nil) throws -> String { ClaudeDo.eventLine(try ClaudeDo.changed(e ?? old, json(t)), year: "2026") }
        XCTAssertEqual(try now(#"{"start":"14:00"}"#), "A · Mon 4 May 14:00–15:30 · Room 1")
        XCTAssertEqual(try now(#"{"start":"23:00"}"#), "A · Mon 4 May 23:00 – Tue 5 May 00:30 · Room 1")
        XCTAssertEqual(try now(#"{"day":"2026-05-06","where":""}"#), "A · Wed 6 May 09:00–10:30")
        XCTAssertEqual(try now(#"{"end":"11:00"}"#), "A · Mon 4 May 09:00–11:00 · Room 1")
        XCTAssertEqual(try now(#"{"allDay":true}"#), "A · Mon 4 May, all day · Room 1")
        let days = ClaudeDo.Event(title: "Trip", day: "2026-05-04", endDay: "2026-05-06")
        XCTAssertEqual(try now(#"{"day":"2026-05-11"}"#, days), "Trip · Mon 11 May – Wed 13 May, all day")
        XCTAssertFalse(problem { _ = try now(#"{"id":"x"}"#) }.isEmpty)
        XCTAssertFalse(problem { _ = try now(#"{"end":"08:00"}"#) }.isEmpty)
        XCTAssertEqual(try ClaudeDo.range(json(#"{"from":"2026-05-04"}"#)).to, "2026-05-04")
        XCTAssertFalse(problem { _ = try ClaudeDo.range(json(#"{"from":"2026-05-04","to":"2028-01-01"}"#)) }.isEmpty)
    }

    // MARK: web tabs

    func testWebTabActions() throws {
        XCTAssertEqual(try ClaudeDo.tabAct(json(#"{"action":"open","url":"bbc.co.uk/news"}"#)), .open(URL(string: "https://bbc.co.uk/news")!))
        XCTAssertEqual(try ClaudeDo.tabAct(json(#"{"action":"show","tab":2}"#)), .show(2))
        XCTAssertEqual(try ClaudeDo.tabAct(json(#"{"action":"close","tabs":[2,3]}"#)), .close([2, 3]))
        for bad in [#"{"action":"open"}"#, #"{"action":"open","url":"file:///etc/passwd"}"#, #"{"action":"open","url":"javascript:alert(1)"}"#, #"{"action":"show"}"#, #"{"action":"close"}"#, "{}"] {
            XCTAssertFalse(problem { _ = try ClaudeDo.tabAct(json(bad)) }.isEmpty, bad)
        }
    }

    // MARK: what Claude is told

    func testThePromptOffersTheToolsExceptWhilePlanning() {
        let sys = ClaudeChat.system(rules: "# Mine", device: "iPad", acts: true, tabs: true)
        for tool in ClaudeDo.reads.union(ClaudeDo.changes).union(ClaudeDo.asks) { XCTAssertTrue(sys.contains(tool), "\(tool) isn't in the prompt") }
        XCTAssertTrue(sys.contains("<do action=\"task_change\">") && sys.contains("You can't send anything from here") && sys.contains("<edit path="))
        XCTAssertTrue(sys.hasSuffix("# Mine"))
        XCTAssertFalse(ClaudeChat.system(rules: nil, device: "iPhone", acts: true, tabs: false).contains("web_tabs_do"))
        // Plan with Claude counts what it placed from the edits, so it isn't told of them
        XCTAssertFalse(ClaudeChat.system(rules: nil, device: "iPad", acts: false).contains("<do "))
        XCTAssertTrue(ClaudeChat.decisions(accepted: [], rejected: [], failed: [], undone: ["Ticked “A”"]).contains("I undid these (don't do them again unless I ask): Ticked “A”."))
        XCTAssertEqual(ClaudeChat.maxRounds, 12)
    }
}
