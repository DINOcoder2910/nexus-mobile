import UIKit
import NexusCore

/// The UI check's set-ups for the last iPad and iPhone extras (UITests/ExtrasTests.swift), by launch argument:
/// - `-NexusTestExtras`: sample data, a board "Docs" whose block is linked to a Google Doc, opened, with its Google Docs panel;
/// - `-NexusTestExtrasTask`: sample data, then the Redox worksheet's task panel (its Activity).
/// Both make the hub's answers up (HubAsk.test), so nothing reaches a network.
extension TestHooks {
    nonisolated static var extras: Bool { ProcessInfo.processInfo.arguments.contains("-NexusTestExtras") }
    /// `-NexusTestSnipBank` (UITests/SnipStudyTests): the subjects with a question bank, for the scissors menu, whatever core is built in
    nonisolated static var snipBankDemo: [String]? {
        ProcessInfo.processInfo.arguments.contains("-NexusTestSnipBank") ? ["chemistry-hl", "physics-hl"] : nil
    }

    /// `-NexusTestLens` (UITests/SnipStudyTests): what the laptop's `lens` answers for "oxidation" (lensstudy.rs), whatever core is built in
    nonisolated static func lensDemo(_ q: String) -> JSONValue? {
        guard ProcessInfo.processInfo.arguments.contains("-NexusTestLens"), q.lowercased().hasPrefix("oxid") else { return nil }
        return try? JSONValue.parse(#"""
        {"q":"oxidation","cards":[],"lessons":[
          {"subject":{"id":"chemistry-hl","name":"Chemistry HL"},"id":"sample-redox","title":"Electron transfer reactions","unit":"R3.2","unitTitle":"Electron transfer",
           "section":"Oxidation states","at":"learn:sample-redox~at:Oxidation%20states","done":true,
           "pieces":[{"t":"The ","hit":false},{"t":"oxidation","hit":true},{"t":" state goes up when electrons are lost","hit":false}]}],
         "questions":[
          {"subject":{"id":"chemistry-hl","name":"Chemistry HL"},"paper":"classes/chemistry-hl/files/Chem Sheets/Redox test.pdf","title":"Redox test","q":"3","label":"Question 3",
           "marks":2,"mark":null,"done":false,"at":"","pieces":[{"t":"Deduce the ","hit":false},{"t":"oxidation","hit":true},{"t":" state of manganese in MnO4-","hit":false}]}]}
        """#)
    }

    /// `-NexusTestMeaning`: a made-up hub answers the G14's search by meaning (GoAnywhereUITests), nothing reaches a network
    nonisolated static var meaningDemo: Bool { ProcessInfo.processInfo.arguments.contains("-NexusTestMeaning") }
    nonisolated static var extrasTask: Bool { ProcessInfo.processInfo.arguments.contains("-NexusTestExtrasTask") }

    /// `-NexusTestMeaning`: sample data, then the two pictures the made-up G14 finds by what is in them (Dec 17 2026): a photo in
    /// Drop/ and a slide a class recording took 12:34 in (hubAnswer's `pictures`).
    static func meaningPictures(_ store: NexusStore) {
        if !store.snapshot.isDataFolder { store.makeSample() }
        func picture(_ draw: @escaping (UIGraphicsImageRendererContext) -> Void) -> Data {
            UIGraphicsImageRenderer(size: CGSize(width: 320, height: 240)).jpegData(withCompressionQuality: 0.85, actions: draw)
        }
        let flask = picture { c in
            UIColor(red: 0.91, green: 0.89, blue: 0.86, alpha: 1).setFill(); c.fill(CGRect(x: 0, y: 0, width: 320, height: 240))
            UIColor(red: 0.96, green: 0.65, blue: 0.78, alpha: 1).setFill()
            let p = UIBezierPath(); p.move(to: CGPoint(x: 130, y: 90)); p.addLine(to: CGPoint(x: 190, y: 90)); p.addLine(to: CGPoint(x: 230, y: 210)); p.addLine(to: CGPoint(x: 90, y: 210)); p.close(); p.fill()
            UIColor.gray.setFill(); c.fill(CGRect(x: 150, y: 20, width: 20, height: 70))
        }
        let curve = picture { c in
            UIColor.white.setFill(); c.fill(CGRect(x: 0, y: 0, width: 320, height: 240))
            UIColor(red: 0.14, green: 0.2, blue: 0.33, alpha: 1).setStroke()
            let p = UIBezierPath(); p.lineWidth = 4; p.move(to: CGPoint(x: 30, y: 200))
            p.addCurve(to: CGPoint(x: 290, y: 35), controlPoint1: CGPoint(x: 150, y: 195), controlPoint2: CGPoint(x: 150, y: 40)); p.stroke()
        }
        try? FolderAccess.writeData(store.folder.appendingPathComponent(meaningPhoto), flask)
        try? FolderAccess.writeData(store.folder.appendingPathComponent(meaningRecording + "/pictures/0754.jpg"), curve)
    }
    nonisolated static let meaningPhoto = "Drop/IMG_20261216_102033.jpg"
    nonisolated static let meaningRecording = "recordings/2026-12-16 1000 Titration class"

    static func runExtras(_ store: NexusStore) {
        if !store.snapshot.isDataFolder { store.makeSample() }
        if extrasTask {
            // Settings › Sync › Shipping: what the G14 and the Duo say back (shipping/g14.json, duo.json), the G14 on its battery cycle
            let now = Date(), iso = { (ago: Double) in ISO8601DateFormatter().string(from: now.addingTimeInterval(-ago)) }
            let ship = store.folder.appendingPathComponent("shipping", isDirectory: true)
            try? FileManager.default.createDirectory(at: ship, withIntermediateDirectories: true)
            try? FolderAccess.write(ship.appendingPathComponent("control.json"),
                                    #"{"format":"nexus-shipping/1","at":"\#(iso(600))","by":"laptop","g14":{"mode":"cycle","high":90,"low":20},"duo":{"mode":"on","level":2,"sleepAllIn":true}}"#)
            try? FolderAccess.write(ship.appendingPathComponent("g14.json"),
                                    #"{"at":"\#(iso(60))","mode":"cycle","phase":"full","battery":{"percent":72,"ac":true},"lanes":4,"live":{"here":3,"shared":12,"at":"\#(iso(60))"},"waits":"","running":{"names":["c8ghjr"],"title":"Show what runs on the G14","started":"\#(iso(660))"},"tries":{"mhig79":{"since":"\#(iso(27 * 3600))","fails":2,"last":"\#(iso(3600))"},"a6qrvt":{"since":"\#(iso(53 * 3600))","fails":1,"last":"\#(iso(3 * 3600))"}}}"#)
            try? FolderAccess.write(ship.appendingPathComponent("duo.json"),
                                    #"{"at":"\#(iso(120))","mode":"light","level":2,"lanes":2,"live":{"here":2,"shared":0,"at":"\#(iso(120))"},"waits":"","why":"Takes a branch when two or more wait","testing":{"name":"w9dmk1","title":"GitHub on project pages","started":"\#(iso(300))"}}"#)
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(2))
                if store.task("smp8") != nil { store.openTaskId = "smp8" }
            }
            return
        }
        let dir = "notebooks/Extras check"
        let url = store.folder.appendingPathComponent(dir, isDirectory: true)
        let rel: String
        if let b = NotebookActions.names(in: url).first(where: { $0.hasSuffix(".board") }) {
            rel = dir + "/" + b
        } else {
            try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
            guard let made = try? NotebookActions().makeBoard("Docs", in: dir, store) else { return }
            rel = made
            let board = store.folder.appendingPathComponent(made, isDirectory: true)
            guard var c = try? BoardFiles.load(board) else { return }
            c.items.append(BoardItem(id: "t1", type: "text", x: 80, y: 80))
            c.texts["t1"] = "## Redox notes\nOxidation is loss, reduction is gain.\n- Fe²⁺ → Fe³⁺ + e⁻"
            guard let saved = try? BoardFiles.save(c, to: board, write: { u, t in try FolderAccess.write(u, t) }),
                  let jsonl = saved.docsOnDisk["t1"] else { return }
            // linked as the hub's bridge leaves it once the Doc is made
            let g = #"{"doc":"1TestDocRedoxNotes00","url":"https://docs.google.com/document/d/1TestDocRedoxNotes00/edit","title":"Redox notes"}"#
            if let linked = RichWords.shared.setHeader(jsonl, key: "google", json: g) {
                try? FolderAccess.write(board.appendingPathComponent(RichWords.docFile("t1")), linked)
            }
        }
        googleTestPath = rel + "/" + RichWords.docFile("t1")
        store.openBoard = .init(path: rel, focus: nil)
        // the block's Google Docs panel, once the board is up
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(4))
            NotificationCenter.default.post(name: openGooglePanel, object: "t1")
        }
    }

    /// `-NexusTestExtras`: the open board shows this block's Google Docs panel.
    nonisolated static let openGooglePanel = Notification.Name("nexus.test.openGooglePanel")

    /// The linked block's file, as the hub's status names it.
    nonisolated(unsafe) static var googleTestPath = ""

    /// What the hub would answer, made up for the UI check.
    nonisolated static func hubAnswer(_ method: String, _ route: String, _ query: [(String, String)]) -> JSONValue {
        let now = Date()
        func iso(_ ago: Double) -> String { ISO8601DateFormatter().string(from: now.addingTimeInterval(-ago)) }
        let path = query.first { $0.0 == "path" }?.1 ?? googleTestPath
        switch route {
        case "/v1/search":
            // the G14's search by meaning: Physics HL's notes for a question none of its words are in, and one loose word hit,
            // which the app leaves out (its own search is the words' half)
            return .object([("query", .string("")), ("meaning", .bool(true)), ("reranked", .bool(false)), ("results", .array([
                .object([("path", .string("classes/physics-hl/notes.md")), ("anchor", .string("")), ("kind", .string("note")), ("title", .string("notes")),
                         ("place", .string("Physics HL")), ("snippet", .string("Do past papers on Sundays.")), ("found", .array([.string("meaning")]))]),
                // Find in this notebook (NotebookPage): a PDF on Spanish's Vocab board, found by meaning
                .object([("path", .string("notebooks/Spanish/Vocab.board/files/la-casa.pdf")), ("anchor", .string("")), ("kind", .string("pdf")), ("title", .string("la-casa")),
                         ("place", .string("Spanish › Vocab")), ("snippet", .string("la cocina, el salón, el dormitorio")), ("found", .array([.string("meaning")]))]),
                .object([("path", .string("projects/money-ideas/notes.md")), ("anchor", .string("")), ("kind", .string("note")), ("title", .string("notes")),
                         ("place", .string("Money ideas")), ("snippet", .string("")), ("found", .array([.string("words")]))]),
            ])), ("pictures", .array([
                // pictures found by what is in them (Dec 17 2026): a photo taken in Chemistry, a slide a recording took
                .object([("file", .string(meaningPhoto)), ("kind", .string("picture")), ("path", .string(meaningPhoto)), ("anchor", .string("")),
                         ("title", .string("IMG_20261216_102033")), ("place", .string("Chemistry HL · Drop")), ("taken", .string("2026-12-16T10:20")), ("class", .string("Chemistry HL"))]),
                .object([("file", .string(meaningRecording + "/pictures/0754.jpg")), ("kind", .string("moment")), ("path", .string(meaningRecording)), ("anchor", .string("754")),
                         ("title", .string("Titration class")), ("place", .string("Chemistry HL › Recordings")), ("taken", .null), ("class", .null)]),
            ]))])
        case "/v2/status":
            // what runs on the G14 (G14Section), as the hub's machine.rs says it
            func role(_ k: String, _ l: String, _ c: Double, _ mb: Double, _ ago: Double?, _ exp: Bool = false) -> JSONValue {
                .object([("key", .string(k)), ("label", .string(l)), ("count", .number(c)), ("memMB", .number(mb)), ("since", ago.map { .string(iso($0)) } ?? .null), ("expected", .bool(exp))])
            }
            return .object([("at", .string(iso(20))), ("machine", .object([
                ("at", .string(iso(20))), ("memory", .object([("totalGB", .number(15.4)), ("freeGB", .number(6.8))])), ("cpu", .object([("loadPct", .number(23)), ("cores", .number(16))])),
                ("bootAt", .string(iso(177300))), ("disks", .array([.object([("drive", .string("C:")), ("freeGB", .number(141.6)), ("sizeGB", .number(476.3))])])),
                ("roles", .array([role("hub", "Sync hub", 1, 38, 93600, true), role("helpers", "Hub helpers (iPad Claude, Google Docs, reminders)", 1, 96, 93600),
                                  role("queue", "Ship queue", 2, 71, 18000, true), role("tests", "Builds and tests", 9, 2310, 660),
                                  role("claude", "Claude app and Remote Control", 6, 820, 10800), role("syncthing", "Syncthing", 2, 64, 172800, true),
                                  role("tailscale", "Tailscale", 2, 58, 172800, true), role("windows", "Windows itself", 96, 1850, nil)])),
                ("other", .object([("count", .number(14)), ("memMB", .number(640)), ("top", .array([.object([("name", .string("MsMpEng")), ("count", .number(1)), ("memMB", .number(210))])]))])),
                ("tasks", .array([.object([("name", .string("Nexus hub watchdog")), ("state", .string("Ready")), ("lastRun", .string(iso(120))), ("lastResult", .number(0)), ("nextRun", .string(iso(-180)))])])),
                ("queue", .object([("running", .bool(true)), ("paused", .bool(false)),
                                   ("now", .object([("title", .string("Show what runs on the G14")), ("started", .string(iso(660)))])),
                                   ("waiting", .array([.string("mhig79"), .string("w9dmk1")])),
                                   ("branches", .array([
                                       .object([("name", .string("c8ghjr")), ("title", .string("Show what runs on the G14")), ("state", .string("running")), ("since", .string(iso(2400))), ("first", .bool(false))]),
                                       .object([("name", .string("mhig79")), ("title", .string("Econ examples open to full explanations")), ("state", .string("queued")), ("since", .string(iso(1500))), ("first", .bool(true))]),
                                       .object([("name", .string("w9dmk1")), ("title", .string("GitHub on project pages")), ("state", .string("queued")), ("since", .string(iso(5700))), ("first", .bool(false))]),
                                       .object([("name", .string("a6qrvt")), ("title", .string("Screens live without a restart")), ("state", .string("failed")), ("since", .string(iso(12000))), ("first", .bool(false)), ("why", .string("clash-code: desktop/src/state.ts"))]),
                                   ])), ("last", .array([.object([("name", .string("a6qrvt")), ("ok", .bool(true)), ("at", .string(iso(2100)))])])),
                                   ("release", .object([("on", .bool(true)), ("lastVersion", .string("0.20261210.855")), ("lastAt", .string(iso(18000)))])),
                                   ("lastLine", .object([("at", .string(iso(60))), ("line", .string("c8ghjr: screen cases 4 of 9 areas"))]))])),
            ]))])
        case "/v1/google/status":
            return .object([("enabled", .bool(true)), ("connected", .bool(true)), ("label", .string("your Google account")),
                            ("links", .array([.object([("path", .string(path)), ("state", .string("ok")), ("at", .string(iso(120))),
                                                       ("tabs", .number(1)), ("comments", .number(2)), ("suggestions", .number(0))])]))])
        case "/v1/google/sync":
            return .object([("path", .string(path)), ("state", .string("ok")), ("at", .string(iso(0))), ("tabs", .number(1)), ("comments", .number(2))])
        case "/v1/google/revisions":
            return .object([("versions", .array([
                .object([("id", .string("3")), ("at", .string(iso(3600))), ("by", .string("You"))]),
                .object([("id", .string("2")), ("at", .string(iso(86400 * 2))), ("by", .string("Nexus"))]),
            ]))])
        default:
            return .object([])
        }
    }

    /// The Redox worksheet's file a day and three days ago: renamed by Claude since (the Activity's lines).
    nonisolated static func activityAnswer(path: String, current: String?) -> JSONValue {
        guard let now = current else { return .object([("repo", .bool(true)), ("versions", .array([])), ("trail", .array([]))]) }
        let older = now.replacingOccurrences(of: "title: Redox worksheet\n", with: "title: Redox sheet\n")
        let f = ISO8601DateFormatter()
        let d = Date()
        return .object([("repo", .bool(true)), ("versions", .array([
            .object([("hash", .string("b2")), ("at", .string(f.string(from: d.addingTimeInterval(-86400)))), ("author", .string("Claude")), ("path", .string(path)), ("text", .string(now))]),
            .object([("hash", .string("a1")), ("at", .string(f.string(from: d.addingTimeInterval(-3 * 86400)))), ("author", .string("You")), ("path", .string(path)), ("text", .string(older))]),
        ])), ("trail", .array([]))])
    }
}
