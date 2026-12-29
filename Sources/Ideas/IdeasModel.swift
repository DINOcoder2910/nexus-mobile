import SwiftUI
import NexusCore

/// Ideas on the iPad and iPhone: the data folder's nexus-ideas.yaml (NexusCore Ideas, the laptop's Customize › Ideas), read when the
/// screen shows and whenever the file changes underneath (sync, the laptop), written whole after each edit with Undo on the bar.
/// Claude (Haiku) sorts the new ones in a batch (5 waiting, one from an earlier day, or 10 minutes after the last one, while the screen is
/// open; the laptop does the same in the background while Nexus runs; Sort now any time), through ClaudeClient (the app-wide Plan / API switch). "Claude" on an idea: a change to Nexus is marked for Claude and waits for the laptop's
/// change door; anything else Claude works on once, and its reply is kept with the idea.
@MainActor
@Observable
final class IdeasModel {
    private(set) var items: [Idea] = []
    private(set) var error: String?
    private(set) var loaded = false
    private(set) var sorting = false
    private(set) var working: Set<String> = []
    /// What the last batch did, or why it couldn't.
    private(set) var last: String?
    @ObservationIgnored private var stamp: Date?
    @ObservationIgnored private var written: String?
    @ObservationIgnored private var failedBatch: String?
    @ObservationIgnored private weak var store: NexusStore?

    static let testSeed = ProcessInfo.processInfo.arguments.contains("-NexusTestIdeas")
    /// The UI check's ideas are written afresh once per launch, so one test's added idea doesn't change the next test's counts.
    static var seededThisLaunch = false

    private func url(_ name: String) -> URL? { store?.folder.appendingPathComponent(name) }
    private var today: String { Days.today() }

    func attach(_ s: NexusStore) { store = s; load() }

    /// Reads the file (or, with none yet, the To-do list's items) and folds in any conflict copy.
    func load() {
        guard let file = url(Ideas.file) else { return }
        if Self.testSeed && !Self.seededThisLaunch { Self.seededThisLaunch = true; try? FolderAccess.write(file, Self.seed(today)) }
        let text = try? FolderAccess.read(file)
        stamp = Self.modified(file)
        if text == nil, let t = url(Ideas.todoFile) {
            let todo = try? FolderAccess.read(t)
            apply(Ideas.parse(nil, todo: todo), text: nil)
        } else {
            apply(Ideas.parse(text), text: text)
        }
        loaded = true
        foldCopies()
    }
    private func apply(_ p: Ideas.Parsed, text: String?) {
        written = text
        if let e = p.error { error = Ideas.file + " " + e + ", so Ideas is read-only until it is fixed on the laptop or in Files."; return }
        error = nil; items = p.items
    }
    func reloadIfChanged() {
        guard let file = url(Ideas.file) else { return }
        if Self.modified(file) != stamp { load() }
    }
    static func modified(_ u: URL) -> Date? { (try? FileManager.default.attributesOfItem(atPath: u.path))?[.modificationDate] as? Date }

    private func foldCopies() {
        guard let root = store?.folder, let names = try? FileManager.default.contentsOfDirectory(atPath: root.path) else { return }
        for n in names where Ideas.isConflict(n) {
            let u = root.appendingPathComponent(n)
            guard let t = try? FolderAccess.read(u) else { continue }
            let p = Ideas.parse(t); if p.error != nil { continue }
            let f = Ideas.fold(items, p.items)
            if f.changed { save(f.items, message: nil) }
            try? FileManager.default.removeItem(at: u)
            store?.didWrite()
        }
    }

    /// Writes the list; with a message, the bar offers Undo.
    @discardableResult
    func save(_ next: [Idea], message: String?) -> Bool {
        guard loaded, let store, let file = url(Ideas.file) else { return false }
        if let error { store.problem = error; return false }
        guard next != items || written == nil else { return false }
        let text = Ideas.serialize(next)
        let before = written ?? Ideas.serialize(items) // (no file yet: Undo goes back to the carried-over list, written out)
        do {
            try FolderAccess.write(file, text)
            items = next; written = text; stamp = Self.modified(file)
            store.didWrite(touched: [Ideas.file])
            if let message { store.toast = NexusStore.Toast(message: message, change: Change(file: Ideas.file, before: before, after: text, message: message)) }
            return true
        } catch {
            store.problem = "Couldn't save \(Ideas.file): \(error.localizedDescription)"
            return false
        }
    }

    // MARK: the edits

    var now: String { Ideas.stamp() }
    /// one line on the end of the file through the shared backend (Added.swift: never the list written whole, so a Roadmap change
    /// from another device can't clash with it), then where it went with Undo; the whole write only when there is no file yet
    /// (the old To-do list carried over) or the backend here can't add it
    func add(_ text: String) -> Bool {
        guard loaded, let store else { return false }
        if let error { store.problem = error; return false }
        if written != nil, let x = try? Added.line(text, store: store) {
            load()
            Added.idea(store, id: x.id, text: x.text) { [weak self] in self?.load() }
            autoSort()
            return true
        }
        let next = Ideas.add(items, text, today: today, now: now, from: Device.name)
        guard next != items else { return false }
        save(next, message: nil)
        autoSort()
        return true
    }
    func rename(_ x: Idea, _ title: String) { save(Ideas.rename(items, x.id, title, now: now), message: "Renamed") }
    func me(_ x: Idea) { save(Ideas.setWho(items, x.id, "me", now: now), message: x.who == "me" ? "Undecided: \(x.shownTitle)" : "Yours: \(x.shownTitle)") }
    func unclear(_ x: Idea) { save(Ideas.setWho(items, x.id, "unclear", now: now), message: x.who == "unclear" ? "Undecided: \(x.shownTitle)" : "Owner unclear: \(x.shownTitle)") }
    func tick(_ x: Idea) { save(Ideas.tick(items, x.id, today: today, now: now), message: x.done == nil ? "Done: \(x.shownTitle)" : "Not done: \(x.shownTitle)") }
    func remove(_ x: Idea) { save(Ideas.remove(items, x.id), message: "Removed “\(x.shownTitle)”") }
    func unmerge(_ x: Idea) { save(Ideas.unmerge(items, x.id, now: now), message: "On its own again") }

    // MARK: Roadmap (the asks: NexusCore Roadmap, the laptop's roadmap.ts)

    /// an ask's keys changed by hand (where it stands, the day a later comes back), with Undo on the bar
    func setAsk(_ x: Idea, _ values: [String: String?], message: String) {
        reloadIfChanged() // (a thread's update_idea that arrived meanwhile stays)
        save(Roadmap.set(items, x.id, values, today: today, now: now), message: message)
    }
    /// an ask that went quiet, still wanted: touched today, nothing else changed
    func keep(_ x: Idea) {
        reloadIfChanged()
        save(Roadmap.keep(items, x.id, now: now), message: "Kept: \(x.shownTitle)")
    }
    /// his answer to the question waiting on him: kept on the ask, where the thread on it reads it
    @discardableResult
    func answer(_ x: Idea, _ text: String) -> Bool {
        reloadIfChanged()
        let next = Roadmap.answer(items, x.id, text, today: today, now: now)
        guard next != items else { return false }
        return save(next, message: "Answered: \(x.shownTitle)")
    }

    /// Claude on one idea. Already sent: undecided again. A change to Nexus: marked for Claude (the laptop's Ideas puts it in its change
    /// door's ask box). Anything else: Claude works on it now.
    func claude(_ x: Idea) {
        if working.contains(x.id) { return }
        if x.who == "claude" && x.sent != nil { save(Ideas.setWho(items, x.id, nil, now: now), message: "Undecided: \(x.shownTitle)"); return }
        // an ask on Roadmap (its owner unclear, say): the Claudes that build it take it, nothing starts here
        if Roadmap.status(x) != nil { save(Ideas.setWho(items, x.id, "claude", now: now), message: x.who == "claude" ? "Undecided: \(x.shownTitle)" : "For Claude: \(x.shownTitle)"); return }
        if Ideas.goesToDoor(x) {
            save(Ideas.setWho(items, x.id, "claude", now: now), message: "For Claude: send it from Ideas on the laptop, where changes to Nexus are made")
            return
        }
        working.insert(x.id)
        save(x.who == "claude" ? items : Ideas.setWho(items, x.id, "claude", now: now), message: nil)
        let repeats = items.filter { $0.sameAs == x.id }
        let req = ClaudeRequest(model: Ideas.workModel, system: Ideas.workSystem, messages: [.user(Ideas.workPrompt(x, repeats: repeats))], maxTokens: 1200)
        Task {
            do {
                let r = try await ClaudeClient.shared.stream(req) { _ in }
                let text = r.text.trimmingCharacters(in: .whitespacesAndNewlines)
                if text.isEmpty { throw ClaudeError("Claude sent back nothing.") }
                reloadIfChanged()
                save(Ideas.markSent(items, x.id, today: today, reply: text, now: now), message: "Claude worked on “\(x.shownTitle)”")
            } catch {
                store?.problem = "Claude could not work on “\(x.shownTitle)”: " + ((error as? ClaudeError)?.message ?? error.localizedDescription)
            }
            working.remove(x.id)
        }
    }

    // MARK: sorting

    func autoSort() {
        guard loaded, error == nil, !sorting, Ideas.due(items, today: today, now: Date()) else { return }
        let key = Ideas.organisePrompt(items).batch.joined(separator: ",")
        if key == failedBatch { return }
        sort(auto: true)
    }
    func sort(auto: Bool = false) {
        guard !sorting, error == nil else { return }
        let (batch, prompt) = Ideas.organisePrompt(items)
        guard !batch.isEmpty else { if !auto { last = "Nothing new to sort." }; return }
        sorting = true; last = nil
        let req = ClaudeRequest(model: Ideas.sortModel, system: Ideas.organiseSystemPlain, messages: [.user(prompt)], maxTokens: 4096)
        Task {
            defer { sorting = false }
            do {
                let r = try await ClaudeClient.shared.stream(req) { _ in }
                guard let reply = Ideas.readReply(r.text) else { throw ClaudeError("Claude's answer could not be read.") }
                reloadIfChanged() // (an edit that arrived meanwhile)
                let out = Ideas.applyOrganise(items, reply, batch: batch, today: today, now: now)
                failedBatch = nil
                guard out.sorted > 0 else { last = "Claude didn't sort any of them; they wait for the next try."; return }
                save(out.items, message: Ideas.sortedLine(out.sorted, out.topics))
                last = Ideas.sortedLine(out.sorted, out.topics)
            } catch {
                failedBatch = batch.joined(separator: ",")
                last = "Could not sort the new ideas: " + ((error as? ClaudeError)?.message ?? error.localizedDescription) + " They wait for the next try."
            }
        }
    }

    var statusLine: String {
        let w = Ideas.group(items).waiting.count
        if sorting { return w == 1 ? "Claude is sorting the new idea…" : "Claude is sorting the \(min(w, Ideas.batchMax)) new ideas…" }
        if let last { return last }
        if w == 0 { return "Everything is sorted." }
        return Ideas.waitLine(w)
    }

    /// The UI check's ideas (-NexusTestIdeas): sorted ones in topics, one Claude worked on, a repeat, two new.
    static func seed(_ today: String) -> String {
        var a = Idea(id: "t0n3l1qx", text: "Make board text better. Typed text on boards is good for now; polish it later."); a.title = "Make board text better"; a.note = "Typed text on boards is good for now; polish it later."; a.topic = "Nexus"; a.kind = "nexus"; a.added = "2026-11-11"; a.organised = "2026-11-11"; a.who = "claude"
        var b = Idea(id: "i8wq2k1m", text: "um so a week view in the planner where i can drag stuff between days"); b.title = "A week view in the Planner"; b.note = "Drag tasks between days."; b.topic = "Nexus"; b.kind = "nexus"; b.added = today; b.from = "iPhone"; b.organised = today
        var c = Idea(id: "i3b7v0dd", text: "planner week view with drag"); c.topic = "Nexus"; c.kind = "nexus"; c.added = today; c.organised = today; c.sameAs = "i8wq2k1m"
        var d = Idea(id: "i5k9m2aa", text: "an app that reminds me to stretch every hour when im at the desk"); d.title = "An app that reminds me to stretch every hour at my desk"; d.topic = "App ideas"; d.kind = "app"; d.added = today; d.organised = today
        var e = Idea(id: "i2p4r6tt", text: "run a 10k before summer"); e.title = "Run a 10k before summer"; e.topic = "Health"; e.kind = "life"; e.added = today; e.organised = today; e.who = "claude"; e.sent = today
        e.reply = "Here is a start on \"Run a 10k before summer\":\n- Pick a race date in May and count back 10 weeks\n- Weeks 1 to 3: three easy 20-minute runs a week\nOne question: can you run in the mornings?"
        var f = Idea(id: "i7h1c8zz", text: "call grandma on sunday"); f.title = "Call grandma on Sunday"; f.topic = "Family"; f.kind = "life"; f.added = today; f.organised = today; f.who = "me"
        var g = Idea(id: "i9x0c3de", text: "build a little weather station with the raspberry pi"); g.added = today; g.from = "iPhone"
        var h = Idea(id: "i4f6g8hh", text: "learn the basics of watercolour"); h.added = today
        var all = [a, b, c, d, e, f, g, h]
        if roadmapSeed { all += roadmapAsks(today) }
        return Ideas.serialize(all)
    }

    /// -NexusTestRoadmap: Roadmap's asks as the laptop and the threads write them (one waiting on him, one built, one nobody has,
    /// one being built, a later whose day came, a later still to come, one shipped; with -NexusTestSuggest also two suggestions from the daily run)
    static let roadmapSeed = ProcessInfo.processInfo.arguments.contains("-NexusTestRoadmap")
    static let suggestSeed = ProcessInfo.processInfo.arguments.contains("-NexusTestSuggest")
    static func roadmapAsks(_ today: String) -> [Idea] {
        if ProcessInfo.processInfo.arguments.contains("-NexusTestRoadmapMany") { return manyAsks(today) }
        func ask(_ id: String, _ title: String, _ keys: [(String, String)], done: String? = nil) -> Idea {
            var x = Idea(id: id, text: title); x.title = title; x.topic = "Nexus"; x.kind = "nexus"; x.added = "2026-12-05"; x.from = "Claude Duet"; x.done = done
            x.extra = keys.map { .init(key: $0.0, yaml: Ideas.scalar($0.1)) }
            return x
        }
        return [
            ask("rq1", "Homework radar on the iPad", [("status", "waiting"), ("owner", "Perfect Mail and WhatsApp in Nexus"), ("waits", "Should WhatsApp sheets go in the subject's Sheets too?")]),
            ask("rq2", "Phone as a remote for the laptop", [("status", "asked"), ("next", "Pick it up in the next round")]),
            ask("rq3", "Wake word and talking over the answer", [("status", "built"), ("owner", "Add Talk to Claude extras"), ("next", "In the ship queue: run 1 of 2, lands about today 6:20 PM if its tests pass"), ("branch", "claude/project-thread-8nxob0")]),
            ask("rq4", "Roadmap on iPad and iPhone", [("status", "building"), ("owner", "Build the unstarted Roadmap asks"), ("next", "Screenshots from the iPad train")]),
            ask("rq5", "University bridge courses", [("status", "later"), ("due", "2000-01-01")]),
            ask("rq6", "CAD app to replace Fusion 360", [("status", "later"), ("due", "2999-01-01")]),
            ask("rq7", "Project messages become asks", [("status", "shipped")], done: today),
        ] + (suggestSeed ? [
            ask("sg1", "Build the iPad half in the same thread", [("status", "suggested"), ("why", "Dec 9-10: two iPad halves were missed until he asked"), ("rule", "memory")]),
            ask("sg2", "Open Today from what it showed last", [("status", "suggested"), ("why", "Performance: Today's p95 was 900 ms against a 300 ms budget")]),
        ] : []) + (TidyView.seed ? [ask("rq8", "A phone as a remote for the laptop", [("status", "asked")])] : [])
    }

    /// -NexusTestRoadmapMany: a full list for the pictures, some in every group (made up, as in the laptop's own pictures)
    private static func manyAsks(_ today: String) -> [Idea] {
        func ask(_ id: String, _ title: String, _ area: String, _ ago: Int, _ keys: [(String, String)], _ more: (inout Idea) -> Void = { _ in }) -> Idea {
            var x = Idea(id: id, text: title)
            x.title = title; x.topic = area; x.kind = "nexus"; x.from = "iPhone"
            x.added = Days.add(today, -ago - 1); x.organised = x.added; x.edited = Days.add(today, -ago) + "T09:00:00Z"
            more(&x)
            x.extra = keys.map { .init(key: $0.0, yaml: Ideas.scalar($0.1)) }
            return x
        }
        let asked = [("status", "asked")], built = [("status", "built"), ("owner", "Small fixes")]
        func building(_ thread: String) -> [(String, String)] { [("status", "building"), ("owner", thread)] }
        return [
            ask("m1", "Play music when a study timer starts", "Time and focus", 4,
                [("status", "waiting"), ("owner", "Focus and timers"), ("next", "Starting and stopping with the timer works. Ships by itself once you answer."),
                 ("waits", "Should it always play the same playlist, or a different one for each class?"), ("branch", "claude/project-thread-timer-music")]) {
                $0.text = "when i start a timer for studying can it just start playing something by itself, like the one i always use, and then stop when the timer stops. and it shouldnt start if im already playing something"
                $0.who = "claude"
            },
            ask("m2", "Lights come on before my alarm", "Smart home", 6, [("status", "waiting"), ("owner", "Smart home"), ("waits", "Which lights come on first?")]),
            ask("m3", "Mark a whole paper from photos of my working", "Question bank", 1, [("status", "waiting"), ("owner", "Question bank"), ("waits", "Is this layout right, or should the marks sit under each answer?")]),
            ask("m4", "Hide a class once its exam is over", "Classes", 22, [("status", "later"), ("due", Days.add(today, -1))]),
            ask("m5", "Search inside handwriting on boards", "Boards", 2, building("Boards")),
            ask("m6", "Weekly review should say what slipped and why", "Planning", 3, building("Planner")),
            ask("m7", "Drag an email onto the calendar to make time for it", "Calendar", 3, building("Calendar")),
            ask("m8", "Spanish verbs: ask only the tenses I get wrong", "Flashcards", 5, building("Flashcards")),
            ask("m9", "Undo for every action, not only tasks", "Everywhere", 6, built),
            ask("m10", "Shorter Settings, with the rare ones folded", "Settings", 4, built),
            ask("m11", "Recordings: jump to where a task was said", "Recordings", 2, built),
            ask("m12", "Boards are too bright at night", "Boards", 0, asked) { $0.note = "Dark paper, ink turned light" },
            ask("m13", "Show travel time before events that have a place", "Calendar", 0, asked),
            ask("m14", "Turn a photo of the whiteboard into notes", "Capture", 1, asked),
            ask("m15", "English A: keep quotes by theme, with the act and scene", "Notes", 2, asked),
            ask("m16", "Tell me when two deadlines fall on one day", "Planning", 3, asked),
            ask("m17", "A quieter sound when a timer ends", "Time and focus", 4, asked),
            ask("m18", "Print a week on one page", "Calendar", 5, asked),
            ask("m19", "Remember where I stopped in a long PDF", "Files", 6, asked),
            ask("m20", "A map of the places in my history notes", "Notes", 3, [("status", "later"), ("due", Days.add(today, 12))]),
            ask("m21", "Change the app's icon with the seasons", "Look", 12, [("status", "parked")]),
            ask("m22", "Exam countdown on Home", "Home", 0, [("status", "shipped")]) { $0.done = today },
            ask("m23", "Search answers as you type", "Search", 3, [("status", "shipped")]) { $0.done = Days.add(today, -3) },
            ask("m24", "Six pen colours of my own", "Boards", 6, [("status", "shipped")]) { $0.done = Days.add(today, -6) },
        ]
    }
}
