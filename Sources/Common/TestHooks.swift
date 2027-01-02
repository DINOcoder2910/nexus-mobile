import UIKit
import NexusCore

/// What the app did, in its log of a UI test run (ui-results' StandardOutputAndStandardError-app…, tools/ci/simlog); nothing otherwise.
enum TestTrace {
    private static let on = ProcessInfo.processInfo.arguments.contains { $0.hasPrefix("-NexusTest") }
    static func note(_ words: @autoclosure () -> String) { if on { print(words()) } }
}

/// Set-ups only the UI check asks for (UITests/, ui-check.yml), by a launch argument; a normal launch never has one.
@MainActor
enum TestHooks {
    /// `-NexusTestPdfBoard`: sample data, then a notebook "PDF zoom" with a board made from a 3-page PDF of fine print, opened
    /// (UITests/PdfZoomTests: zoomed-in pages must stay drawn).
    static func run(_ store: NexusStore) {
        // `-NexusTestLivePaper`: a paper's clock running (as Sit it sets it), 45 minutes left (LiveActivityPhoneTests.testLivePaper)
        if ProcessInfo.processInfo.arguments.contains("-NexusTestLivePaper") {
            LiveActivities.paper = .init(key: "test", name: "Chemistry paper 2", end: Date().addingTimeInterval(45 * 60))
            LiveActivities.refresh()
        }
        // `-NexusTestMailFirstTime`: no tab of Mail's chosen yet (MailTests.testMailImportantFirst)
        if ProcessInfo.processInfo.arguments.contains("-NexusTestMailFirstTime") { UserDefaults.standard.removeObject(forKey: "nexus-mail-tab-2") }
        wallet(store)
        if ProcessInfo.processInfo.arguments.contains("-NexusTestDayOld") { dayOld(store) }
        if ProcessInfo.processInfo.arguments.contains("-NexusTestSchoolWeek") { schoolWeek(store) }
        if ProcessInfo.processInfo.arguments.contains("-NexusTestCallEvent") { callEvent() }
        if ProcessInfo.processInfo.arguments.contains("-NexusTestFullDays") { fullDays(store) }
        if MailFakeInvites.on { mailInvite(store) }
        if ProcessInfo.processInfo.arguments.contains("-NexusTestHomeDay") { homeDay(store) }
        if ProcessInfo.processInfo.arguments.contains("-NexusTestSeason") { season(store) }
        if ProcessInfo.processInfo.arguments.contains("-NexusTestMoney") { money(store) }
        if ProcessInfo.processInfo.arguments.contains("-NexusTestPaying") { paying(store) }
        if ProcessInfo.processInfo.arguments.contains("-NexusTestUniversity") { university(store) }
        if ProcessInfo.processInfo.arguments.contains("-NexusTestSpending") { spending(store) }
        if SyllabusDemo.active { ownCourses(store) }
        if ProcessInfo.processInfo.arguments.contains("-NexusTestTaught") { taughtCourses(store) }
        if billsSample { bills(store) }
        if ProcessInfo.processInfo.arguments.contains("-NexusTestEvening") { evening(store) }
        if ProcessInfo.processInfo.arguments.contains("-NexusTestAway") { away(store) }
        if ProcessInfo.processInfo.arguments.contains("-NexusTestStretches") { stretches(store) }
        if ProcessInfo.processInfo.arguments.contains("-NexusTestMissedRepeat") { missedRepeat(store) }
        if ProcessInfo.processInfo.arguments.contains("-NexusTestPlanWeek") { planWeek(store, there: true) }
        if ProcessInfo.processInfo.arguments.contains("-NexusTestEvenWeek") { evenWeek(store) }
        if ProcessInfo.processInfo.arguments.contains("-NexusTestNoPlanWeek") { planWeek(store, there: false) }
        #if targetEnvironment(simulator)
        if ProcessInfo.processInfo.arguments.contains("-NexusTestWalletShare") { WindowRouter.shared.shareIn = WalletTest.shared() }
        if let i = ProcessInfo.processInfo.arguments.firstIndex(of: "-NexusTestWalletLeak") { store.problem = WalletTest.leaks(ProcessInfo.processInfo.arguments[i + 1]) }
        #endif
        if ProcessInfo.processInfo.arguments.contains("-NexusTestShareIn") { WindowRouter.shared.shareIn = shareInSample() }
        if translateCheck { translateSample() }
        if travelCheck { travelSample() }
        if ProcessInfo.processInfo.arguments.contains("-NexusTestNoBankCheck") { noBankCheck(store) }
        if ProcessInfo.processInfo.arguments.contains("-NexusTestInboxSlip") { inboxSlip(store) }
        if ProcessInfo.processInfo.arguments.contains("-NexusTestClients") { clients(store) }
        if meaningDemo { meaningPictures(store) }
        if ProcessInfo.processInfo.arguments.contains("-NexusTestExpiryDays") { installExpiry(store) }
        NoticeSeed.run(store)
        nestedNotebooks(store)
        if ProcessInfo.processInfo.arguments.contains("-NexusTestStudioDesigns") { StudioDesignTest.start() }
        manyNotebooks(store)
        if extras || extrasTask { runExtras(store); return }
        if ProcessInfo.processInfo.arguments.contains("-NexusTestBrainLinks") { brainLinks(store); return }
        if ProcessInfo.processInfo.arguments.contains("-NexusTestClaudeAsks") { claudeAsks(store); return }
        if ProcessInfo.processInfo.arguments.contains("-NexusTestClaudeAsksOff") { claudeAsksOff(store); return }
        if ProcessInfo.processInfo.arguments.contains("-NexusTestPerson") { person(store) }
        // Habits as on the first day (UITests/HabitsTests): what an earlier test or try left goes
        if ProcessInfo.processInfo.arguments.contains("-NexusTestNoHabits"), store.snapshot.isDataFolder {
            try? FileManager.default.removeItem(at: store.folder.appendingPathComponent("habits", isDirectory: true))
            SharedBackend.shared.changed(["habits/"])
        }
        if ProcessInfo.processInfo.arguments.contains("-NexusTestClaudeDay") { ClaudeDaySeed.run(store) }
        if ProcessInfo.processInfo.arguments.contains("-NexusTestNoClaudeDay") { ClaudeDaySeed.none(store) }
        if ProcessInfo.processInfo.arguments.contains("-NexusTestHabits") {
            HabitsSeed.run(store, many: ProcessInfo.processInfo.arguments.contains("-NexusTestManyHabits"))
        }
        // the 10-hour intro to physics as sync brings it (its folder), or gone again (UITests/IntroCourseTests)
        if ProcessInfo.processInfo.arguments.contains("-NexusTestIntro") { introCourse(store, there: true) }
        if ProcessInfo.processInfo.arguments.contains("-NexusTestNoIntro") { introCourse(store, there: false) }
        if ProcessInfo.processInfo.arguments.contains("-NexusTestSchoolMail") { schoolMailTask(store) }
        if ProcessInfo.processInfo.arguments.contains("-NexusTestGmailFrom") { gmailTask(store) }
        if ProcessInfo.processInfo.arguments.contains("-NexusTestAskNext") { askNext(store) }
        if ProcessInfo.processInfo.arguments.contains("-NexusTestEventLink") { eventLinkedTask(store) }
        if ProcessInfo.processInfo.arguments.contains("-NexusTestDueFromOthers") { dueFromOthers(store) }
        if ProcessInfo.processInfo.arguments.contains("-NexusTestSecond") { secondScreen(store) }
        if ProcessInfo.processInfo.arguments.contains("-NexusTestBigBoard") { bigBoard(store); return }
        if ProcessInfo.processInfo.arguments.contains("-NexusTestHandIn") { handInBoard(store); return }
        if ProcessInfo.processInfo.arguments.contains("-NexusTestLinksBoard") { linksBoard(store); return }
        if ProcessInfo.processInfo.arguments.contains("-NexusTestTime") { timeSessions(store); return }
        // (a session joined in the test before still runs, and the study room would count this device in)
        if ProcessInfo.processInfo.arguments.contains("-NexusTestMessages"), store.snapshot.isDataFolder, TimeTracker.shared.current != nil {
            TimeTracker.shared.stop(store: store)
        }
        if ProcessInfo.processInfo.arguments.contains("-NexusTestStudyWatch") { studyWatch(store, minutes: 160); return }
        if ProcessInfo.processInfo.arguments.contains("-NexusTestStudyWatchDone") { studyWatch(store, minutes: 360); return }
        if ProcessInfo.processInfo.arguments.contains("-NexusTestTimeWeeks") { timeWeeks(store); return }
        if ProcessInfo.processInfo.arguments.contains("-NexusTestDayOrder") { dayOrder(store); return }
        if ProcessInfo.processInfo.arguments.contains("-NexusTestDayEdges") { dayEdges(store); return }
        if ProcessInfo.processInfo.arguments.contains("-NexusTestMaths") { mathsPrep(store); return }
        if ProcessInfo.processInfo.arguments.contains("-NexusTestFelt") { feltHard(store) }
        if ProcessInfo.processInfo.arguments.contains("-NexusTestExams") { exams(store, set: true); return }
        if ProcessInfo.processInfo.arguments.contains("-NexusTestNoExams") { exams(store, set: false); return }
        if ProcessInfo.processInfo.arguments.contains("-NexusTestBank") { questionBank(store); redPenSeed(store); return }
        if ProcessInfo.processInfo.arguments.contains("-NexusTestBankDemo") { bankDemo(store); return }
        if ProcessInfo.processInfo.arguments.contains("-NexusTestPhysics") { physicsPaper1(store); return }
        if ProcessInfo.processInfo.arguments.contains("-NexusTestEcon") { economics(store); return }
        if ProcessInfo.processInfo.arguments.contains("-NexusTestPaper1") { paper1(store); return }
        if ProcessInfo.processInfo.arguments.contains("-NexusTestCanvas") { canvas(store, on: true); return }
        if ProcessInfo.processInfo.arguments.contains("-NexusTestNoCanvas") { canvas(store, on: false); return }
        if ProcessInfo.processInfo.arguments.contains("-NexusTestDrop") { dropFiles(store); return }
        if pdfAppCheck { pdfApp(store); return }
        if pdfCardsCheck { pdfCards(store); return }
        if ProcessInfo.processInfo.arguments.contains("-NexusTestWorkshop") { workshopBuild(store); return }
        if ProcessInfo.processInfo.arguments.contains("-NexusTestDryRun") { dryRunBuild(store); return }
        if ProcessInfo.processInfo.arguments.contains("-NexusTestPrinter") { printerFiles(store); return }
        if myToolsDemo { myTools(store); return }
        if ProcessInfo.processInfo.arguments.contains("-NexusTestStudio") { studioFilms(store); return }
        if ProcessInfo.processInfo.arguments.contains("-NexusTestProjectTimer") { projectTimer(store); return }
        if ProcessInfo.processInfo.arguments.contains("-NexusTestTrials") { trials(store); return }
        if ProcessInfo.processInfo.arguments.contains("-NexusTestProject") { sideProject(store); return }
        if ProcessInfo.processInfo.arguments.contains("-NexusTestYourDay") { yourDay(store); return }
        if ProcessInfo.processInfo.arguments.contains("-NexusTestFourViews") { fourViews(store); return }
        if ProcessInfo.processInfo.arguments.contains("-NexusTestSchoolDay") { schoolDay(store); return }
        if ProcessInfo.processInfo.arguments.contains("-NexusTestTimetable") { timetable(store); return }
        if ProcessInfo.processInfo.arguments.contains("-NexusTestCoursera") { courseraCourse(store); return }
        if ProcessInfo.processInfo.arguments.contains("-NexusTestBrowser") { browserFiles(store); return }
        if ProcessInfo.processInfo.arguments.contains("-NexusTestLongPdf") { longPdf(store); return }
        if ProcessInfo.processInfo.arguments.contains("-NexusTestLibrary") { library(store); return }
        if ProcessInfo.processInfo.arguments.contains("-NexusTestIAs") { ias(store); return }
        if ProcessInfo.processInfo.arguments.contains("-NexusTestBooks") { books(store); return }
        if ProcessInfo.processInfo.arguments.contains("-NexusTestSnip") { snip(store); return }
        if ProcessInfo.processInfo.arguments.contains("-NexusTestDayPage") { dayPage(store); return }
        if ProcessInfo.processInfo.arguments.contains("-NexusTestCardLibrary") { cardLibrary(store); return }
        if ProcessInfo.processInfo.arguments.contains("-NexusTestCardMentions") { cardMentions(store); return }
        if ProcessInfo.processInfo.arguments.contains("-NexusTestCards") { cardBoards(store); return }
        if ProcessInfo.processInfo.arguments.contains("-NexusTestDecks") { CardDemo.write(store); return }
        if ProcessInfo.processInfo.arguments.contains("-NexusTestMaps") { mapBoard(store); return }
        if ProcessInfo.processInfo.arguments.contains("-NexusTestBoardOnBoard") { boardOnBoard(store); return }
        if SourceTest.on { sourceBoard(store); return }
        guard ProcessInfo.processInfo.arguments.contains("-NexusTestPdfBoard") else { return }
        if !store.snapshot.isDataFolder { store.makeSample() }
        sharedPens(store)
        // `-NexusTestPictureDeck`: an empty Chemistry deck "Pictures" for picture cards (UITests/PictureCardsTests)
        if ProcessInfo.processInfo.arguments.contains("-NexusTestPictureDeck") {
            try? FolderAccess.write(store.folder.appendingPathComponent("classes/chemistry-hl/study/decks/pictures.yaml"), "id: pictures\ntitle: Pictures\ncards: []\n")
            store.didWrite(touched: ["classes/chemistry-hl/study/decks/pictures.yaml"])
        }
        let dir = "notebooks/PDF zoom"
        let url = store.folder.appendingPathComponent(dir, isDirectory: true)
        // (by its name: a page added in that notebook leaves a board of its own beside it, "Tue 22 Dec", which can come first)
        // made by an earlier test on this simulator: open it again (UITests/PenOptionsTests runs after PdfZoomTests)
        if let made = NotebookActions.names(in: url).first(where: { $0.hasPrefix("Zoom test") && $0.hasSuffix(".board") }) {
            store.openBoard = .init(path: dir + "/" + made, focus: nil)
            return
        }
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        try? NotebookActions().newBoard(pdfData: finePrint(), named: "Zoom test", in: dir, store)
    }

    /// The 10-hour intro to physics with nothing done yet, or not in the folder.
    @MainActor
    private static func introCourse(_ store: NexusStore, there: Bool) {
        if !store.snapshot.isDataFolder { store.makeSample() }
        let dir = store.folder.appendingPathComponent(IntroCourse.folder, isDirectory: true)
        try? FileManager.default.removeItem(at: dir)
        if there { try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true) }
        SharedBackend.shared.changed([IntroCourse.folder + "/"])
        store.reload()
    }

    /// With `-NexusTestPdfBoard`: `-NexusTestSharedPens` puts a pens file in the data folder as the laptop writes it (the pen red at
    /// Bold, Bold set wider on the laptop, the highlighter at Fine, the eraser on part of a stroke, a part only the laptop knows;
    /// UITests/SharedPensTests); without it, a pens file an earlier test left is taken away, so every other test starts with none.
    static func sharedPens(_ store: NexusStore) {
        let url = store.folder.appendingPathComponent(Pens.file)
        guard BoardTools.testShared else { try? FileManager.default.removeItem(at: url); return }
        let text = """
        {
          "format": "nexus-pens/1",
          "pen": {
            "color": "#D93025FF",
            "step": 4
          },
          "marker": {
            "color": "#9BE7A0FF",
            "step": 1
          },
          "widths": {
            "pen": [1.0, 1.5, 3.0, 4.5, 8.0, 10.0]
          },
          "eraser": "part",
          "ring": {
            "tools": ["pen"]
          }
        }

        """
        try? FolderAccess.write(url, text)
    }

    /// `-NexusTestNestedNotebooks`: sample data, then notebooks nested three deep with boards at each level and notebook.json
    /// orders that are not by name, as the laptop's OneNote import writes them, and a Tutor notebook whose first two levels each
    /// hold one notebook only; every notebook closed in the sidebar, no Recent
    /// boards, nothing pinned and no recent Move to places (UITests/SidebarTreeTests, NotebookFindTests). `-NexusTestDark` puts the
    /// window in dark mode.
    static func nestedNotebooks(_ store: NexusStore) {
        let args = ProcessInfo.processInfo.arguments
        if args.contains("-NexusTestDark") {
            for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
                scene.windows.forEach { $0.overrideUserInterfaceStyle = .dark }
            }
        }
        guard args.contains("-NexusTestNestedNotebooks") else { return }
        if !store.snapshot.isDataFolder { store.makeSample() }
        // the speed test's 1,440 boards (SidebarSpeedTests, same simulator) would push this tree out of reach
        var removed = false
        for name in NotebookActions.names(in: store.folder.appendingPathComponent(BoardFormat.notebooks)) where name.hasPrefix("G12 Notebook ") {
            try? FileManager.default.removeItem(at: store.folder.appendingPathComponent(BoardFormat.notebooks).appendingPathComponent(name))
            removed = true
        }
        if removed { store.boardsChanged(listChanged: true) }
        UserDefaults.standard.removeObject(forKey: "openNotebooks")
        UserDefaults.standard.removeObject(forKey: "openSubjects") // every subject closed too (NewLookTests opens one)
        UserDefaults.standard.removeObject(forKey: RecentBoards.key)
        UserDefaults.standard.removeObject(forKey: NotebookPins.key)
        UserDefaults.standard.removeObject(forKey: MovePlaces.key)
        UserDefaults.standard.removeObject(forKey: "closedGroups") // the Notebooks section unfolded too
        UserDefaults.standard.removeObject(forKey: "notebookPlaces") // no Where you were yet (NotebookPlaceTests)
        let root = store.folder
        // made again at every launch: NotebookFindTests moves boards between them
        for nb in ["notebooks/School", "notebooks/Spanish", "notebooks/Tutor"] { try? FileManager.default.removeItem(at: root.appendingPathComponent(nb)) }
        let boards = [
            "notebooks/School/Chemistry/R3 Energetics/Week 2/Lattice enthalpy.board",
            "notebooks/School/Chemistry/R3 Energetics/Week 2/Born-Haber cycles.board",
            "notebooks/School/Chemistry/R3 Energetics/Week 1/Calorimetry.board",
            "notebooks/School/Chemistry/R3 Energetics/Week 1/Enthalpy of combustion.board",
            "notebooks/School/Chemistry/R3 Energetics/Hess's law.board",
            "notebooks/School/Chemistry/R3 Energetics/Bond enthalpy.board",
            "notebooks/School/Chemistry/R1 Structure/Ions.board",
            "notebooks/School/Chemistry/Syllabus.board",
            "notebooks/School/Biology/Cells.board",
            "notebooks/Spanish/Verbs.board",
            "notebooks/Spanish/Vocab.board",
            // a OneNote import's lone section groups: Tutor holds only Mechanics, Mechanics only Textbook (stepping inside goes
            // straight through to Textbook)
            "notebooks/Tutor/Mechanics/Textbook/A Kinematics/Velocity.board",
            "notebooks/Tutor/Mechanics/Textbook/A Kinematics/Projectiles.board",
            "notebooks/Tutor/Mechanics/Textbook/B Forces/Newton's laws.board",
        ]
        let metas = [
            "notebooks/School": ##"{"format": "nexus-notebook/1", "color": "#007F43", "order": ["Chemistry", "Biology"]}"##,
            "notebooks/School/Chemistry": #"{"order": ["R3 Energetics", "R1 Structure", "Syllabus.board"]}"#,
            "notebooks/School/Chemistry/R3 Energetics": #"{"order": ["Week 2", "Week 1", "Hess's law.board", "Bond enthalpy.board"]}"#,
            "notebooks/School/Chemistry/R3 Energetics/Week 2": #"{"order": ["Lattice enthalpy.board", "Born-Haber cycles.board"]}"#,
            "notebooks/Spanish": ##"{"format": "nexus-notebook/1", "color": "#A14174"}"##,
        ]
        for b in boards {
            try? FolderAccess.write(root.appendingPathComponent(b).appendingPathComponent("board.json"), BoardFormat.boardJSON())
        }
        for (dir, json) in metas {
            try? FolderAccess.write(root.appendingPathComponent(dir).appendingPathComponent(NotebookMeta.file), json + "\n")
        }
        store.boardsChanged(listChanged: true)
    }

    /// `-NexusTestManyNotebooks`: sample data, then a folder the size of the OneNote import (12 notebooks of 10 sections, 12 boards
    /// in each: 1,440 boards, each with a PDF beside it in its section as the import leaves them), every notebook closed
    /// (UITests/SidebarSpeedTests: the sidebar must stay quick).
    static func manyNotebooks(_ store: NexusStore) {
        guard ProcessInfo.processInfo.arguments.contains("-NexusTestManyNotebooks") else { return }
        if !store.snapshot.isDataFolder { store.makeSample() }
        UserDefaults.standard.removeObject(forKey: "openNotebooks")
        UserDefaults.standard.removeObject(forKey: RecentBoards.key)
        UserDefaults.standard.removeObject(forKey: NotebookPins.key)
        let root = store.folder
        guard !FileManager.default.fileExists(atPath: root.appendingPathComponent("notebooks/G12 Notebook 01").path) else { return }
        let board = Data(BoardFormat.boardJSON().utf8), fm = FileManager.default
        for n in 1...12 {
            let nb = String(format: "notebooks/G12 Notebook %02d", n)
            for s in 1...10 {
                let sec = nb + String(format: "/Section %02d", s)
                for b in 1...12 {
                    let dir = root.appendingPathComponent(sec + String(format: "/Page %02d.board", b))
                    try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
                    try? board.write(to: dir.appendingPathComponent("board.json"))
                }
                try? Data("%PDF-1.4\n".utf8).write(to: root.appendingPathComponent(sec + "/Handout.pdf"))
            }
        }
        store.boardsChanged(listChanged: true)
    }

    /// `-NexusTestBigBoard`: sample data, then a board as full as a long lesson's (4000 handwritten strokes of 60 points over a page
    /// of PDF), opened; the board times its saves (BoardController.saveBench) and UITests/BoardSpeedTests prints the times.
    static var isBigBoardRun: Bool { ProcessInfo.processInfo.arguments.contains("-NexusTestBigBoard") }
    /// `-NexusTestSpaceDrag` (with the big board): Insert space is dragged on it, slowly, held for pictures and timed
    /// (BoardController+Bench.swift, UITests/SpaceLiveTests), instead of the save bench.
    static var isSpaceDragRun: Bool { ProcessInfo.processInfo.arguments.contains("-NexusTestSpaceDrag") }
    /// `-NexusTestPenProbe`: each stroke drawn shows its ink and width in a label (BoardController+Bench.swift penProbe,
    /// UITests/PenOptionsTests), so the check reads the width written instead of guessing it from a picture.
    static var isPenProbeRun: Bool { ProcessInfo.processInfo.arguments.contains("-NexusTestPenProbe") }
    /// `-NexusTestLassoBox`: XCUITest can only drag in straight lines, so with the Select tool a straight drag picks the strokes in
    /// the box it spans, as a lasso round them would (BoardController+PenExtras.swift; UITests/PenExtrasTests). PencilKit's own
    /// lasso holds nothing then, so the pick is the board's own, as after a restyle.
    static var isLassoBoxRun: Bool { ProcessInfo.processInfo.arguments.contains("-NexusTestLassoBox") }

    static func bigBoard(_ store: NexusStore) {
        if !store.snapshot.isDataFolder { store.makeSample() }
        let dir = "notebooks/Speed"
        let url = store.folder.appendingPathComponent(dir, isDirectory: true)
        if !NotebookActions.names(in: url).contains(where: { $0.hasSuffix(".board") }) {
            try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
            var items: [BoardItem] = []
            let pdf = "Lesson handout.pdf"
            if (try? finePrint().write(to: url.appendingPathComponent(pdf))) != nil {
                items.append(BoardItem(id: "pdf1", type: "pdf", x: 60, y: 60, fields: [
                    ("src", .string("../" + pdf)), ("w", .number(BoardFormat.pdfWidth)), ("gap", .number(BoardFormat.pdfGap)),
                ]))
            }
            guard let rel = try? NotebookActions().makeBoard("Long lesson", in: dir, store, items: items) else { return }
            let board = store.folder.appendingPathComponent(rel, isDirectory: true)
            // as if it had been left at its top, zoomed in: it opens with the ink there first, then the rest (BoardController+Open)
            if !isSpaceDragRun { UserDefaults.standard.set([0.0, 0.0, 1.5], forKey: "board.place." + rel) }
            // written away from the main thread (seconds in the debug build), so the UI test can read the screen meanwhile
            DispatchQueue.global(qos: .userInitiated).async {
            if var c = try? BoardFiles.load(board) {
                for i in 0..<4000 {
                    // short wavy strokes in lines down the page, like writing
                    let x0 = 80 + Double((i % 40) * 18), y0 = 80 + Double(i / 40) * 26
                    var pts: [[Double]] = []
                    for k in 0..<60 {
                        let t = Double(k) / 59
                        pts.append([x0 + t * 14, y0 + sin(t * 9) * 6, 0.6, 1.2, 1.1, t * 0.4, 2.4, 2.4, 1])
                    }
                    c.strokes.append(BoardStroke(id: String(format: "s%05d", i), ink: "com.apple.ink.pen", color: "#1A1A1AFF", points: pts))
                }
                _ = try? BoardFiles.save(c, to: board, write: { u, t in try FolderAccess.write(u, t) })
            }
            Task { @MainActor in store.openBoard = .init(path: rel, focus: nil) }
            }
        } else if let b = NotebookActions.names(in: url).first(where: { $0.hasSuffix(".board") }) {
            store.openBoard = .init(path: dir + "/" + b, focus: nil)
        }
    }

    /// `-NexusTestLinksBoard`: sample data, then a board "Redox" with three typed blocks and two links, opened
    /// (UITests/LinksTests: the links' look, light and dark, and the Links list).
    /// `-NexusTestSnip` (UITests/SnipTests): a snip as the laptop's Ctrl+Alt+S makes it (notebooks/Snips, a picture of a question on
    /// a board of its own, made now), then its files "come in" from the hub: SnipArrival opens it by itself.
    static func snip(_ store: NexusStore) {
        if !store.snapshot.isDataFolder { store.makeSample() }
        UserDefaults.standard.removeObject(forKey: SnipArrival.key)
        let rel = Snips.folder + "/Snip 2026-12-15 19.24.board"
        let board = store.folder.appendingPathComponent(rel, isDirectory: true)
        try? FileManager.default.removeItem(at: board)
        try? FileManager.default.createDirectory(at: board.appendingPathComponent("assets"), withIntermediateDirectories: true)
        let pic = UIGraphicsImageRenderer(size: CGSize(width: 600, height: 300)).pngData { c in
            UIColor.white.setFill()
            c.fill(CGRect(x: 0, y: 0, width: 600, height: 300))
            let a: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 26), .foregroundColor: UIColor.black]
            ("3. Find the pH of 0.010 mol dm⁻³ HCl." as NSString).draw(at: CGPoint(x: 24, y: 60), withAttributes: a)
            ("[2 marks]" as NSString).draw(at: CGPoint(x: 460, y: 240), withAttributes: a)
        }
        try? FolderAccess.writeData(board.appendingPathComponent("assets/snip.png"), translateCheck ? noticePicture() : pic)
        try? FolderAccess.write(board.appendingPathComponent("board.json"), BoardFormat.boardJSON())
        guard var c = try? BoardFiles.load(board) else { return }
        c.items.append(BoardItem(id: "snip1i", type: "image", x: 0, y: 0, fields: [("src", .string("assets/snip.png")), ("w", .number(400)), ("h", .number(200))]))
        _ = try? BoardFiles.save(c, to: board, write: { u, t in try FolderAccess.write(u, t) })
        SnipArrival.handle([rel + "/board.json", rel + "/assets/snip.png"], store)
    }

    static func linksBoard(_ store: NexusStore) {
        if !store.snapshot.isDataFolder { store.makeSample() }
        let dir = "notebooks/Bridge check" // not a name another UI test looks for (SidebarTreeTests expects no top-level Chemistry)
        let url = store.folder.appendingPathComponent(dir, isDirectory: true)
        if let b = NotebookActions.names(in: url).first(where: { $0.hasSuffix(".board") }) { store.openBoard = .init(path: dir + "/" + b, focus: nil); return }
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        guard let rel = try? NotebookActions().makeBoard("Redox", in: dir, store) else { return }
        let board = store.folder.appendingPathComponent(rel, isDirectory: true)
        guard var c = try? BoardFiles.load(board) else { return }
        let texts = [("t1", 80.0, 80.0, "## Oxidation\nLoss of electrons. The oxidation state goes **up**."),
                     ("t2", 80.0, 420.0, "## Reduction\nGain of electrons. The oxidation state goes **down**."),
                     ("t3", 640.0, 600.0, "OIL RIG: Oxidation Is Loss, Reduction Is Gain")]
        for (id, x, y, md) in texts { c.items.append(BoardItem(id: id, type: "text", x: x, y: y)); c.texts[id] = md }
        if let k1 = BoardLinks.make(id: "k1", a: .object([("on", .string("t1"))]), b: .object([("on", .string("t2"))]), x: 80, y: 80) { c.items.append(k1) }
        if let k2 = BoardLinks.make(id: "k2", a: .object([("on", .string("t2"))]), b: .object([("on", .string("t3"))]), color: BoardLinks.colors[1], x: 80, y: 420) { c.items.append(k2) }
        if let meta = c.meta ?? (try? JSONValue.parse(BoardFormat.boardJSON())) { c.meta = BoardFormat.withFeature(meta, BoardLinks.feature) }
        _ = try? BoardFiles.save(c, to: board, write: { u, t in try FolderAccess.write(u, t) })
        store.openBoard = .init(path: rel, focus: nil)
    }

    /// `-NexusTestPaper1` (UITests/Paper1Tests): the bank's sample, then Chemistry HL's Paper 1 papers sorted, made fresh at each
    /// launch: a 1A paper of 5 (R3.2, R3.2, R1.1, R1.3 not taught yet, R2.1) with its markscheme's answer key, a 1B paper whose
    /// question 1 has two parts, and a 3-question multiple choice quiz with no markscheme. Nothing answered yet (no paper1.yaml).
    static func paper1(_ store: NexusStore) {
        questionBank(store)
        let chem = "classes/chemistry-hl", dir = chem + "/files/Sheets/09 Multi-Topic Papers"
        let a = dir + "/Paper 1 — HL, May 2024 [2025]/Chem paper 1 May 2024.pdf"
        let b = dir + "/Paper 1B — HL, Nov 2024 [2025]/Chem paper 1B Nov 2024.pdf"
        let n = dir + "/Mixed MCQ — quiz, 3 Q, no MS [2025]/Mixed MCQ.pdf"
        func put(_ rel: String, _ lines: [String]) { try? FolderAccess.writeData(store.folder.appendingPathComponent(rel), SampleFolder.pdf(lines)) }
        put(a, ["Chemistry HL paper 1A", "1. Which is oxidised? A. Cu B. Zn C. Fe D. Ag", "2. What is the oxidation state of Mn in MnO4-?",
                "3. Which change is exothermic?", "4. Which fuel releases the most energy?", "5. Which sample has the most moles?"])
        put(a.replacingOccurrences(of: ".pdf", with: " MS.pdf"), ["Markscheme", "Question Answer Question Answer", "1. B 4. D", "2. C 5. A", "3. A"])
        put(b, ["Chemistry HL paper 1B", "1. (a) Plot the data. [2]", "(b) Deduce the rate expression. [3]"])
        put(b.replacingOccurrences(of: ".pdf", with: " MS.pdf"), ["Markscheme", "1. (a) axes labelled; points plotted", "(b) rate = k[A][B]"])
        put(n, ["Mixed multiple choice", "1. Which is a strong acid?", "2. Which is a lattice enthalpy?", "3. Which bond is the most polar?"])
        func j(_ s: String) -> String { JSONValue.string(s).text }
        // line k of SampleFolder.pdf (an 18 pt title at 770, then a line every 26 pt on an 842 pt page) as a fraction of the page
        func at(_ k: Int) -> String { String(format: "%.4f", Double(63 + 26 * k) / 842) }
        func q(_ topic: String, _ type: String, _ paper: String, _ line: Int, _ extra: String = "") -> String {
            #"{"topics":["\#(topic)"],"type":"\#(type)","paper":"\#(paper)","sure":0.95,"by":"decider","from":{"page":0,"y":\#(at(line))},"to":{"page":0,"y":\#(at(line + 1))}\#(extra)}"#
        }
        let mcqs = [("R3.2", 1), ("R3.2", 2), ("R1.1", 3), ("R1.3", 4), ("R2.1", 5)].map { "      \"\($0.1)\": \(q($0.0, "mcq", "1A", $0.1))\n" }.joined()
        let quiz = [1, 2, 3].map { "      \"\($0)\": \(q("R1.2", "mcq", "1A", $0))\n" }.joined()
        let questions = "papers:\n"
            + "  \(j(a)):\n    facts: {\"paper\":\"1A\",\"level\":\"HL\",\"year\":2024,\"session\":\"May\"}\n    questions:\n" + mcqs
            + "  \(j(b)):\n    facts: {\"paper\":\"1B\",\"level\":\"HL\",\"year\":2024,\"session\":\"Nov\"}\n    questions:\n"
            + "      \"1a\": \(q("R3.1", "data", "1B", 1, #","marks":2"#))\n      \"1b\": \(q("R3.1", "data", "1B", 2, #","marks":3"#))\n"
            + "  \(j(n)):\n    facts: {}\n    questions:\n" + quiz
        try? FolderAccess.write(store.folder.appendingPathComponent(chem + "/study/questions.yaml"), questions)
        try? FileManager.default.removeItem(at: store.folder.appendingPathComponent(chem + "/study/chem"))
        store.didWrite(listChanged: true)
    }

    /// `-NexusTestTime`: sample data with time tracked this week on this device and on the laptop, and a timer running on
    /// "Redox worksheet" (UITests/TimeTrackingTests: the running timer, the Time screen, the task panel's Time section).
    /// `-NexusTestDrop` (UITests/DropTests): sample data, then Drop/ as a sync would leave it: a photo and a PDF from the laptop,
    /// notes from the iPhone (or the iPad on an iPhone), a sheet put in the G14's Drop by hand, and a photo sent from here, with
    /// this device's record of who sent what; Drop never looked at, so the sidebar counts the arrivals. Made again at every launch.
    /// `-NexusTestTimetable`: sample data, then a timetable in the data folder as the laptop's Settings › Timetable saves it (nexus
    /// cal/timetable.rs): one period every day, so it shows today (UITests/PlannerLookTests).
    /// `-NexusTestWebHistory` (UITests/BrowserLookTests): pages he was on, today and yesterday, in place of this device's history
    static func webHistory() -> [WebHistory.Visit] {
        let now = Int64(Date().timeIntervalSince1970 * 1000), minute: Int64 = 60_000, day: Int64 = 86_400_000
        let made: [(String, String, Int64)] = [
            ("https://www.rsc.org/periodic-table/element/26/iron", "Iron · RSC", 1 * minute),
            ("https://www.rsc.org/periodic-table/element/29/copper", "Copper · RSC", 2 * minute),
            ("https://docs.google.com/document/d/essay", "Othello essay, draft 2 - Google Docs", 3 * minute),
            ("https://www.desmos.com/calculator", "Desmos | Graphing Calculator", day),
            ("https://en.wikipedia.org/wiki/Entropy", "Entropy - Wikipedia", day + 1 * minute),
            ("https://en.wikipedia.org/wiki/Gibbs_free_energy", "Gibbs free energy - Wikipedia", day + 2 * minute),
            ("https://en.wikipedia.org/wiki/Enthalpy", "Enthalpy - Wikipedia", day + 3 * minute),
            ("https://en.wikipedia.org/wiki/Hess%27s_law", "Hess's law - Wikipedia", day + 4 * minute),
            ("https://en.wikipedia.org/wiki/Redox", "Redox - Wikipedia", day + 5 * minute),
            ("https://www.khanacademy.org/science/chemistry", "Chemistry | Khan Academy", day + 6 * minute),
        ]
        return made.map { WebHistory.Visit(url: $0.0, title: $0.1, at: now - $0.2) }
    }

    /// `-NexusTestBrowser` (UITests/BrowserTests): sample data, then the laptop's Nexus Browser files as it writes them (nexus
    /// webfiles.rs): a timetable with Physics then Chemistry on all day (Chemistry is on now), bookmarks pinned to each class and
    /// in a folder, a page kept to read later and a highlight. Pages open as a small local page (BrowserModel.test).
    static func browserFiles(_ store: NexusStore) {
        if !store.snapshot.isDataFolder { store.makeSample() }
        let root = store.folder
        // `-NexusTestWatch` (UITests/WatchingTests): two shows he is part way through, one on the made-up site (WatchTestSite)
        if WatchTestSite.on {
            try? FolderAccess.write(root.appendingPathComponent(Watching.file), Watching.text(WatchTestSite.shows))
        } else {
            try? FileManager.default.removeItem(at: root.appendingPathComponent(Watching.file))
        }
        try? FolderAccess.write(root.appendingPathComponent(Timetable.file),
            "{\n  \"slots\": [{\"days\": [1, 2, 3, 4, 5, 6, 7], \"start\": \"00:00\", \"end\": \"00:01\", \"title\": \"Physics HL\"}, {\"days\": [1, 2, 3, 4, 5, 6, 7], \"start\": \"00:01\", \"end\": \"23:59\", \"title\": \"Chemistry\"}]\n}\n")
        let marks: [WebLists.Bookmark] = [
            .init(url: "https://www.rsc.org/periodic-table", title: "Periodic table · RSC", subject: "chemistry-hl", at: 5),
            .init(url: "https://www.chemguide.co.uk/", title: "Chemguide", subject: "chemistry-hl", at: 4),
            // (a folder of pinned sites, inside another: the laptop's Dec 14 folders)
            .init(url: "https://chemcollective.org/vlabs", title: "Virtual labs", folder: "Lab work › Practicals", subject: "chemistry-hl", at: 4),
            // (a second folder: folders move, nest and come off the pins, Dec 17 2026)
            .init(url: "https://www.savemyexams.com/", title: "Save My Exams", folder: "Revision", subject: "chemistry-hl", at: 4),
            .init(url: "https://www.physicsclassroom.com/", title: "The Physics Classroom", subject: "physics-hl", at: 3),
            .init(url: "https://www.wikipedia.org/", title: "Wikipedia", at: 2),
            .init(url: "https://www.ibo.org/", title: "International Baccalaureate", folder: "School", from: "Chrome", at: 1),
        ]
        try? FolderAccess.write(root.appendingPathComponent(WebLists.bookmarksFile), WebLists.bookmarksText(marks))
        // (Dec 21 2026) a note he put on a pin on the laptop
        try? FolderAccess.write(root.appendingPathComponent(WebLists.tabNotesFile), WebLists.tabNotesText([.init(url: "https://www.rsc.org/periodic-table", note: "Bring the data booklet", title: "Periodic table · RSC", at: 1)]))
        // the spaces as he arranged them on the laptop: a space of his own, after the timetable's classes
        try? FolderAccess.write(root.appendingPathComponent(WebLists.spacesFile),
            "format: nexus-spaces/1\nitems:\n- {\"id\":\"physics-hl\"}\n- {\"id\":\"chemistry-hl\"}\n- {\"id\":\"own-reading\",\"name\":\"Reading\"}\n")
        try? FolderAccess.write(root.appendingPathComponent("Read later/Le Chatelier's principle.md"), WebLists.keptText(url: "https://en.wikipedia.org/wiki/Le_Chatelier%27s_principle", title: "Le Chatelier's principle", at: 1_765_000_000_000,
            text: "In chemistry, Le Chatelier's principle is a principle used to predict the effect of a change in conditions on chemical equilibria.\n\nWhen a system at equilibrium is disturbed, the position of equilibrium shifts to counteract the change."))
        try? FolderAccess.write(root.appendingPathComponent("Web highlights/Le Chatelier's principle.md"),
            "---\nurl: https://en.wikipedia.org/wiki/Le_Chatelier%27s_principle\ntitle: Le Chatelier's principle\nsubject: chemistry-hl\n---\n# Le Chatelier's principle\n\n- the position of equilibrium shifts to counteract the change <!-- h-1 1765000000000 -->\n")
        // the coursebook's chapter PDFs in the class on now, with an Economics study (the Browser's Textbook; EconBooks)
        try? FolderAccess.write(root.appendingPathComponent("classes/chemistry-hl/study/econ/questions.yaml"), "questions: []\n")
        try? FolderAccess.write(root.appendingPathComponent("classes/chemistry-hl/files/Coursebook/Ch 08-09 Market failure, 246-296 - Cambridge IB Econ HL Textbook.pdf"), "%PDF-1.4\n%%EOF\n")
        // the laptop "Duo" as sync brings it (browser round 9): four tabs open there, and a page it sent to every device an hour
        // ago (listed, past the ten minutes in which it would open by itself). Written fresh each launch (LaptopLinkTests writes
        // its own Duo when its clip isn't there).
        let hourAgo = DropFolder.stamp(Date().addingTimeInterval(-3600))
        let duo: [String: Any] = [
            "version": 1, "device": "Duo", "app": DeviceLink.laptopApp, "at": hourAgo,
            "tabs": ["at": hourAgo, "items": [
                ["url": "https://en.wikipedia.org/wiki/Entropy", "title": "Entropy - Wikipedia"],
                ["url": "https://www.khanacademy.org/science/chemistry", "title": "Chemistry | Khan Academy"],
                ["url": "https://www.desmos.com/calculator", "title": "Desmos | Graphing Calculator"],
                ["url": "https://www.physicsclassroom.com/", "title": "The Physics Classroom"],
            ]],
            "send": ["id": "s1", "at": hourAgo, "to": NSNull(), "url": "https://www.chemguide.co.uk/physical/equilibria/lechatelier.html", "title": "Le Chatelier's principle"],
        ]
        if let d = try? JSONSerialization.data(withJSONObject: duo, options: [.prettyPrinted, .sortedKeys]) {
            try? FolderAccess.writeData(root.appendingPathComponent(DeviceLink.filePath("Duo")), d)
        }
        if PageAlertTest.on { PageAlertTest.seed(root) } else { try? FileManager.default.removeItem(at: root.appendingPathComponent("page-alerts")) }
        store.reload()
    }

    static func timetable(_ store: NexusStore) {
        if !store.snapshot.isDataFolder { store.makeSample() }
        try? FolderAccess.write(store.folder.appendingPathComponent(Timetable.file),
            "{\n  \"slots\": [{\"days\": [1, 2, 3, 4, 5, 6, 7], \"start\": \"07:30\", \"end\": \"08:20\", \"title\": \"Form time\", \"place\": \"Room 12\"}]\n}\n")
        store.reload()
    }

    /// `-NexusTestSchoolWeek`: sample data, then a school week as he has one: five or six periods a day, Monday to Friday, two free
    /// afternoons. For every picture of a day or a week: the timetable BrowserTests leaves behind has one class on all day, which
    /// made the Calendar's and Today's pictures look broken (Dec 22 2026).
    static func schoolWeek(_ store: NexusStore) {
        if !store.snapshot.isDataFolder { store.makeSample() }
        let week: [(String, [Int], String, String)] = [
            ("Physics HL", [1, 3, 4], "08:30", "09:45"), ("Chemistry HL", [2, 5], "08:30", "09:45"),
            ("Chemistry HL", [1, 4], "10:00", "11:15"), ("Physics HL", [2, 5], "10:00", "11:15"),
            ("Maths AA HL", [1, 2, 3, 5], "11:30", "12:45"), ("English", [3], "10:00", "11:15"),
            ("Economics", [1, 2, 4], "13:30", "14:45"), ("Spanish", [3, 4], "15:00", "15:50"),
        ]
        let slots = week.map { t, d, a, b in "{\"days\": \(d), \"start\": \"\(a)\", \"end\": \"\(b)\", \"title\": \"\(t)\", \"place\": \"Room 204\"}" }
        try? FolderAccess.write(store.folder.appendingPathComponent(Timetable.file), "{\n  \"slots\": [\(slots.joined(separator: ", "))]\n}\n")
        store.reload()
    }

    /// `-NexusTestHomeDay`: sample data, then a day for Home's sky (HomeSky.swift): seven tasks today with no time and, but with
    /// `-NexusTestHomeOpen`, three at a time, two of them at once. Every other task of today loses its time, so the pictures and the
    /// first card are the same each run. `-NexusTestHomeNow 21:15` holds the sky's clock (HomeClock).
    static func homeDay(_ store: NexusStore) {
        if !store.snapshot.isDataFolder { store.makeSample() }
        let day = store.today
        let timed = !ProcessInfo.processInfo.arguments.contains("-NexusTestHomeOpen")
        let rows: [(title: String, est: String, time: String?)] = [
            ("Redox problem set 6", "1h30m", "10:30"), ("Mark the vectors sheet", "1h", "11:00"), ("Robotics club kit list", "1h", "17:30"),
            ("Integration worksheet", "1h", nil), ("Titration lab write-up", "2h", nil), ("Flashcards on organic reactions", "30m", nil),
            ("Read 4.2 of the study guide", "30m", nil), ("Conjugation drill", "25m", nil),
        ]
        let editor = TaskEditor(root: store.folder)
        for t in store.planning.dayPlan(on: day) where t.time(on: day) != nil && store.canEdit(t) {
            _ = try? editor.setPlan(t, t.plan.map { PlanEntry(day: $0.day, time: $0.day == day ? nil : $0.time) }, in: store.snapshot)
            store.reload()
        }
        for r in rows {
            let at: String? = timed ? r.time : nil
            if let t = store.snapshot.tasks.values.first(where: { $0.title == r.title && !$0.done }) {
                _ = try? editor.setPlan(t, [PlanEntry(day: day, time: at)], in: store.snapshot)
                store.reload()
            } else {
                store.add(title: r.title, workstream: "chemistry-hl", plan: [PlanEntry(day: day, time: at)], est: r.est)
            }
        }
        store.toast = nil
        SharedBackend.shared.changed(nil)
    }

    /// `-NexusTestEvening`: sample data, then a day to close (ShutdownSheet.swift), its sheet open: six things done today, two on each
    /// earlier day of this week, two tasks still open today and one of them due today. With `-NexusTestEveningNone` nothing was done today,
    /// with `-NexusTestEveningSlip` one more task was planned yesterday and not done, and with `-NexusTestWeekSlips` three more were, for
    /// the Weekly review (WeekReviewTests).
    static func evening(_ store: NexusStore) {
        if !store.snapshot.isDataFolder { store.makeSample() }
        UserDefaults.standard.removeObject(forKey: DayLibrary.closedKey)
        let day = store.today
        let none = ProcessInfo.processInfo.arguments.contains("-NexusTestEveningNone")
        let editor = TaskEditor(root: store.folder)
        for t in store.snapshot.tasks.values where t.done && (t.doneOn ?? "").hasPrefix(day) {
            _ = try? editor.untick(t, in: store.snapshot, today: day)
            store.reload()
        }
        let open: [(title: String, due: String?)] = [("Integration worksheet", day), ("Conjugation drill", nil)]
        for r in open { store.add(title: r.title, workstream: "chemistry-hl", due: r.due, plan: [PlanEntry(day: day)], est: "1h") }
        if ProcessInfo.processInfo.arguments.contains("-NexusTestEveningSlip") {
            store.add(title: "Titration lab write-up", workstream: "chemistry-hl", plan: [PlanEntry(day: Days.add(day, -1))], est: "30m")
        }
        if ProcessInfo.processInfo.arguments.contains("-NexusTestWeekSlips") {
            for t in ["Comparative essay outline", "Hand back the calculator", "Spanish vocab list 3"] {
                store.add(title: t, workstream: "chemistry-hl", plan: [PlanEntry(day: Days.add(day, -1))], est: "45m")
            }
        }
        var did: [(title: String, day: String)] = []
        if !none {
            for t in ["Water the plants", "Annotate the poem", "Balance the half-equations", "Chemistry flashcards", "Pack the lab coat", "Vectors past paper Q3"] { did.append((t, day)) }
        }
        let monday: String = Days.add(day, -((Days.weekday(day) + 6) % 7))
        for i in 0..<max(0, Days.between(monday, day)) {
            did.append(("Lab pre-read \(i + 1)", Days.add(monday, i)))
            did.append(("Vocabulary quiz \(i + 1)", Days.add(monday, i)))
        }
        for d in did {
            guard let id = store.add(title: d.title, workstream: "chemistry-hl", plan: [PlanEntry(day: d.day)]), let t = store.task(id) else { continue }
            _ = try? editor.tick(t, in: store.snapshot, today: d.day)
            store.reload()
        }
        store.toast = nil
        SharedBackend.shared.changed(nil)
        store.shutDown = true
    }

    /// `-NexusTestAway`: sample data, then something new since he last looked (WhatChanged.swift): a task that came from a mail, an
    /// ask shipped and one Claude is building; what this device had seen is forgotten.
    static func away(_ store: NexusStore) {
        if !store.snapshot.isDataFolder { store.makeSample() }
        UserDefaults.standard.removeObject(forKey: WhatChangedModel.seenKey)
        UserDefaults.standard.removeObject(forKey: WhatChangedModel.idsKey)
        gmailTask(store)
        let b = SharedBackend.shared, root = store.folder
        for (text, status) in [("Home as a sky", "shipped"), ("The Time page as a journey", "building")] {
            let made = try? b.call("ideaAdd", [("text", .string(text)), ("title", .string(text))], folder: root)
            guard let id = made?["id"]?.string else { continue }
            _ = try? b.call("ideaSet", [("id", .string(id)), ("status", .string(status))], folder: root)
        }
        store.reload()
        store.toast = nil
    }

    /// `-NexusTestMailInvite`: the task Mail's first pretend invitation clashes with (MailFakeInvites)
    static func mailInvite(_ store: NexusStore) {
        if !store.snapshot.isDataFolder { store.makeSample() }
        let day = MailFakeInvites.day
        let there = store.snapshot.tasks.values.contains { $0.title == MailFakeInvites.clash && !$0.done && $0.plannedDays.contains(day) }
        if !there { _ = store.add(title: MailFakeInvites.clash, workstream: "physics-hl", plan: [PlanEntry(day: day, time: "16:30")], est: "1h") }
        store.reload()
        store.toast = nil
    }

    /// `-NexusTestFullDays` (with `-NexusTestSchoolWeek`): today and the six days after it with planned work. Every day has a long
    /// evening task at 16:00 and another that starts at 17:30 over it (an hour later today, where the sample has Q1–5 at 16:00); today and the day after tomorrow have more than fits; two
    /// tasks come back every day. For the heads that say how full a day is, and the blocks that lie over each other (UITests/DayLoadTests).
    static func fullDays(_ store: NexusStore) {
        if !store.snapshot.isDataFolder { store.makeSample() }
        func has(_ title: String, _ day: String) -> Bool {
            store.snapshot.tasks.values.contains { $0.title == title && !$0.done && $0.plannedDays.contains(day) }
        }
        let long = ["Past paper 2, timed", "Titration lab write-up", "Circular motion problem set", "Organic synthesis routes", "Past paper 1, timed", "Unit test on bonding", "Fields and orbits notes"]
        let over = ["Reaction rates questions", "Mark the past paper", "Equilibrium worksheet", "Momentum questions", "Buffer calculations", "Capacitor questions", "Redox half-equations"]
        let subjects = ["physics-hl", "chemistry-hl"]
        for n in 0..<7 {
            let day: String = Days.add(store.today, n)
            if !has(long[n], day) { store.add(title: long[n], workstream: subjects[n % 2], plan: [PlanEntry(day: day, time: n == 0 ? "17:00" : "16:00")], est: "3h") }
            if !has(over[n], day) { store.add(title: over[n], workstream: subjects[(n + 1) % 2], plan: [PlanEntry(day: day, time: n == 0 ? "18:30" : "17:30")], est: "1h") }
            if n % 2 == 0 && n < 4 && !has("Revise the whole of unit \(n + 3)", day) {
                store.add(title: "Revise the whole of unit \(n + 3)", workstream: subjects[(n / 2) % 2], plan: [PlanEntry(day: day, time: nil)], est: "4h")
            }
        }
        for (title, est) in [("Organic flashcards", "15m"), ("Call Grandma", "10m")] where !store.snapshot.tasks.values.contains(where: { $0.title == title }) {
            guard let id = store.add(title: title, workstream: "chemistry-hl", est: est), let t = store.task(id) else { continue }
            store.setRepeat(t, NexusCore.Repeat(freq: "day"))
        }
        store.reload()
        store.toast = nil
    }

    /// `-NexusTestMissedRepeat`: a monthly repeat whose day was three days ago, not ticked (UITests/TaskRepeatTests): it stays on Today.
    private static func missedRepeat(_ store: NexusStore) {
        // (set up before he taps Try with sample data, the task went into a folder that was no data folder yet, and its repeat nowhere)
        if !store.snapshot.isDataFolder { store.makeSample() }
        let title = "Pay the hall rent"
        guard !store.snapshot.tasks.values.contains(where: { $0.title == title }) else { return }
        let day: String = Days.add(store.today, -3)
        guard let id = store.add(title: title, workstream: nil) else { return }
        store.reload()
        guard let t = store.task(id) else { return }
        store.setRepeat(t, NexusCore.Repeat(freq: "month", on: [String(Int(day.suffix(2)) ?? 1)], from: day))
        store.reload()
        store.toast = nil
    }

    /// `-NexusTestPlanWeek`: sample data, then a full week for the Planner (UITests/PlannerLookTests): two more subjects with work on
    /// most days, tomorrow far over its free time, two tasks that come back every day and more deadlines tomorrow than a band holds.
    /// `-NexusTestNoPlanWeek` takes the two subjects away again.
    static func planWeek(_ store: NexusStore, there: Bool) {
        if !store.snapshot.isDataFolder { store.makeSample() }
        let files = FileManager.default
        let maths = store.folder.appendingPathComponent("classes/maths-aa-hl", isDirectory: true)
        let bio = store.folder.appendingPathComponent("classes/biology-sl", isDirectory: true)
        guard there else {
            for f in [maths, bio] { try? files.removeItem(at: f) }
            store.reload()
            return
        }
        for f in [maths, bio] { try? files.createDirectory(at: f, withIntermediateDirectories: true) }
        let d = { (n: Int) in Days.add(store.today, n) }
        try? FolderAccess.write(maths.appendingPathComponent("workstream.yaml"), "id: maths-aa-hl\nname: Maths AA HL\ncolor: blue\nstatus: active\n")
        try? FolderAccess.write(maths.appendingPathComponent("tasks.yaml"), """
            tasks:
              - id: pwk1
                title: Integration worksheet
                plan: [\(d(0))]
                est: 1h
              - id: pwk2
                title: Past paper 2 (timed)
                plan: [\(d(1)), \(d(4))]
                est: 6h
              - id: pwk3
                title: Ten minutes of vectors
                est: 10m
                every: {freq: day}
              - id: pwk4
                title: Hand in the vectors booklet
                due: \(d(1))
              - id: pwk5
                title: Choose an exploration topic
                due: \(d(1))
                key: true

            """)
        try? FolderAccess.write(bio.appendingPathComponent("workstream.yaml"), "id: biology-sl\nname: Biology SL\ncolor: teal\nstatus: active\n")
        try? FolderAccess.write(bio.appendingPathComponent("tasks.yaml"), """
            tasks:
              - id: pwk6
                title: Enzyme lab write-up
                plan: [\(d(1)), \(d(2))]
                est: 5h
                due: \(d(3))
              - id: pwk7
                title: Flashcards on the cell
                est: 20m
                every: {freq: day}
              - id: pwk8
                title: Return the field trip slip
                due: \(d(1))
              - id: pwk9
                title: Order the lab notebook
                due: \(d(1))
              - id: pwka
                title: Read chapter 9
                plan: [\(d(5))]
                est: 45m

            """)
        store.reload()
    }

    /// `-NexusTestEvenWeek` (after `-NexusTestPlanWeek`, whose two subjects it uses): two days far over their free time, and no goals
    /// for this week or the next (PlannerLookTests.testGoalsAndEvenOut).
    static func evenWeek(_ store: NexusStore) {
        // BrowserTests' timetable (lessons all day, every day) stays in the simulator's sample folder: no day would have free time to move into
        try? FileManager.default.removeItem(at: store.folder.appendingPathComponent(Timetable.file))
        let d = { (n: Int) in Days.add(store.today, n) }
        let file = store.folder.appendingPathComponent("classes/maths-aa-hl/tasks.yaml")
        guard let text = try? FolderAccess.read(file) else { return }
        let more = [("Statistics project draft", 3, "8h"), ("Complex numbers problem set", 3, "7h"), ("Proof by induction set", 1, "5h")]
        try? FolderAccess.write(file, text + more.enumerated().map { "  - {id: evn\($0.offset), title: \($0.element.0), plan: [\(d($0.element.1))], est: \($0.element.2)}\n" }.joined())
        for n in [0, 7] { try? FileManager.default.removeItem(at: store.folder.appendingPathComponent(WeekGoals.path(Days.weekStart(d(n))))) }
        store.reload()
    }

    /// `-NexusTestStretches`: sample data, then what he is working on over some days (UITests/StretchTests), and only these: Math IA
    /// from yesterday for five days, with a task of its class due tomorrow, and Physics IA from in two days for eight.
    static func stretches(_ store: NexusStore) {
        if !store.snapshot.isDataFolder { store.makeSample() }
        let root = store.folder, math = "classes/math-aa-hl"
        try? FolderAccess.write(root.appendingPathComponent(math + "/workstream.yaml"),
                                "id: math-aa-hl\nname: Math AA HL\ncolor: rose\naliases: [math]\nstatus: active\n")
        try? FolderAccess.write(root.appendingPathComponent(math + "/tasks.yaml"),
                                "tasks:\n  - id: smst1\n    title: Math IA first draft\n    due: \(Days.add(store.today, 1))\n    est: 2h\n")
        try? FileManager.default.removeItem(at: root.appendingPathComponent(Stretches.file))
        store.reload()
        SharedBackend.shared.changed(nil)
        var seeds: [(String, String, Int, Int)] = [("Math IA", "math-aa-hl", -1, 3), ("Physics IA", "physics-hl", 2, 9)]
        // (with the holiday, four at once on today: more than the iPhone's two bars)
        if ProcessInfo.processInfo.arguments.contains("-NexusTestAllDay") {
            seeds += [("Modern robotics", "physics-hl", -2, 21), ("Bed alarm", "math-aa-hl", 0, 5), ("Paper sorter", "physics-hl", 0, 21)]
        }
        for (title, ws, from, to) in seeds {
            let args: [(String, JSONValue)] = [("title", .string(title)), ("ws", .string(ws)),
                                               ("from", .string(Days.add(store.today, from))), ("to", .string(Days.add(store.today, to)))]
            do { _ = try SharedBackend.shared.call("stretchSave", args, folder: root) } catch { store.problem = "stretchSave: \(error)" }
        }
        store.reload()
        store.toast = nil
    }

    /// `-NexusTestProject`: sample data, then the sample's Nexus project as its own Claude keeps it through the connector (nexus
    /// desktop/backend/src/projects.rs): a stage, goal and next milestone, two log entries, a question for you and a message from
    /// another project's Claude (UITests/ProjectPageTests).
    static func sideProject(_ store: NexusStore) {
        if !store.snapshot.isDataFolder { store.makeSample() }
        let p = "projects/nexus", root = store.folder
        let next = Days.add(store.today, 9)
        try? FolderAccess.write(root.appendingPathComponent(p + "/workstream.yaml"),
            "id: nexus\nname: Nexus\ncolor: violet\nstatus: active\nstage: building\ngoal: One calm place for plans, notes and study\nnext: Project pages on the iPad\nnext_due: \(next)\nstage_dates: \"idea \(Days.add(store.today, -40)), building \(Days.add(store.today, -15))\"\n")
        try? FolderAccess.write(root.appendingPathComponent(p + "/notes.md"),
            "# Nexus\n\n## What it is\nPlain files, one calm place for them.\n\n## Decisions\n- \(Days.add(store.today, -1)) Pages first, widgets after (Nexus Claude)\n\n## Parts\nThe app, the hub and the laptop.\n")
        // a photo in its log
        let size = CGSize(width: 480, height: 360)
        let bench = UIGraphicsImageRenderer(size: size).jpegData(withCompressionQuality: 0.8) { c in
            UIColor.systemTeal.setFill(); c.fill(CGRect(origin: .zero, size: size))
            UIColor.systemOrange.setFill(); c.fill(CGRect(x: 150, y: 110, width: 180, height: 170))
        }
        let files = root.appendingPathComponent(p + "/files", isDirectory: true)
        try? FileManager.default.createDirectory(at: files, withIntermediateDirectories: true)
        try? bench.write(to: files.appendingPathComponent("bench.jpg"))
        try? FolderAccess.write(root.appendingPathComponent(p + "/\(Days.add(store.today, -1)) Sync test.md"),
            "*progress · Nexus Claude*\n\nThe iPad and the laptop stayed in step through **20 edits** without a conflict.\n\n![The bench](files/bench.jpg)\n")
        try? FolderAccess.write(root.appendingPathComponent(p + "/\(store.today) Widget slow.md"),
            "*blocker · Nexus Claude*\n\nThe widget takes 4 s to refresh after a sync; needs a lighter read.\n")
        // a project's Claude asking the Nexus Claude (nexus projmsg.rs: one file a message in claude/messages)
        try? FolderAccess.write(root.appendingPathComponent("claude/messages/\(store.today) m1.md"),
            "---\nid: m1\nfrom: Paper sorter\nto: Nexus\nby: Paper sorter Claude\nat: \(store.today)T09:00:00Z\n---\n\nCan Nexus show each sorted paper's unit on the bank card? The sorter already writes it.\n")
        try? FolderAccess.write(root.appendingPathComponent(p + "/\(Days.add(store.today, -2)) Sync bench.md"),
            "*notebook · you*\n\n## Goal\nTime a sync of 20 edits.\n\n## What we did\nRan the bench on the iPad and the laptop.\n\nTeam: Murtaza · Hours: 1 · Area: Testing\n")
        // a course with a goal keeps a log as a project does (Dec 21: his Coursera courses moved from Projects to Courses)
        let c = "classes/plc-course"
        try? FolderAccess.write(root.appendingPathComponent(c + "/workstream.yaml"),
            "id: plc-course\nname: PLC course\ncolor: slate\nstatus: active\nstage: idea\ngoal: A PLC course on Coursera, done by February\n")
        try? FolderAccess.write(root.appendingPathComponent(c + "/\(store.today) Week 1.md"), "*progress · Courses Claude*\n\nLadder logic basics.\n")
        store.reload()
        let title = "Show the log on the iPhone too?"
        if !store.snapshot.tasks.values.contains(where: { $0.title == title && !$0.done }), let id = store.add(title: title, workstream: "nexus"), let t = store.task(id) {
            store.setTags(t, [Projects.questionTag])
            if let t2 = store.task(id) {
                store.setNote(t2, "It fits, but the phone's page gets long. I'd show the last three entries.\n\nAsked by Nexus Claude. Answer in this note, or tell Nexus Claude; tick it when it's settled.")
            }
        }
        store.toast = nil
    }

    /// `-NexusTestClaudeAsks`: sample data and a school with two questions the essays' Claude left and a task it added, as the
    /// laptop's connector writes them (`by:`), written anew each launch; `-NexusTestClaudeAsksOff` takes the school away after
    /// (UITests/ClaudeAsksTests)
    static func claudeAsksOff(_ store: NexusStore) {
        try? FileManager.default.removeItem(at: store.folder.appendingPathComponent("applications/test-duke"))
        SharedBackend.shared.changed(nil)
        store.reload()
    }

    static func claudeAsks(_ store: NexusStore) {
        if !store.snapshot.isDataFolder { store.makeSample() }
        let p = "applications/test-duke", root = store.folder
        try? FolderAccess.write(root.appendingPathComponent(p + "/workstream.yaml"), "id: test-duke\nname: Duke\ncolor: blue\nstatus: active\n")
        let asked = "Asked by college_essays Claude. Answer in this note, or tell college_essays Claude; tick it when it's settled."
        try? FolderAccess.write(root.appendingPathComponent(p + "/tasks.yaml"), """
        tasks:
          - id: tdq1
            title: How many papers can the feeder hold?
            tags: [question]
            note: |-
              The draft says 30 sheets: https://example.com/draft

              \(asked)
            by: college_essays Claude
            added: 2026-01-01
          - id: tdq2
            title: Did you build the first version alone?
            tags: [question]
            note: |-
              \(asked)
            by: college_essays Claude
            added: 2026-01-01
          - id: tdt1
            title: Rewrite the Duke essay in your own words
            by: college_essays Claude
            added: 2026-01-01

        """)
        SharedBackend.shared.changed([p + "/workstream.yaml", p + "/tasks.yaml"])
        store.reload()
        store.toast = nil
    }

    /// `-NexusTestCoursera`: sample data, then his Coursera robotics course (classes/plc-course), known by the link in its notes,
    /// with nothing ticked (UITests/CourseraTests). With `-NexusTestBrowser` its pages open as small local ones, never Coursera's.
    static func courseraCourse(_ store: NexusStore) {
        if !store.snapshot.isDataFolder { store.makeSample() }
        let root = store.folder, c = "classes/plc-course"
        try? FileManager.default.removeItem(at: root.appendingPathComponent(c + "/study"))
        try? FolderAccess.write(root.appendingPathComponent(c + "/workstream.yaml"),
            "id: plc-course\nname: PLC course\ncolor: slate\nstatus: active\nstage: idea\ngoal: A robotics course on Coursera, done by February\n")
        try? FolderAccess.write(root.appendingPathComponent(c + "/notes.md"), "The course: https://www.coursera.org/learn/modernrobotics-course1\n")
        SharedBackend.shared.changed([c])
        store.reload()
        store.toast = nil
    }

    /// `-NexusTestSchoolMail`: sample data, then a Chemistry task made from school mail (its From `nexus://schoolmail/<id>`, as the
    /// laptop's schoolmail.rs writes it), set through the core's taskEdit (UITests/JoinUpPadTests).
    static func schoolMailTask(_ store: NexusStore) {
        if !store.snapshot.isDataFolder { store.makeSample() }
        let title = "Bring the signed trip form"
        guard !store.snapshot.tasks.values.contains(where: { $0.title == title }), let id = store.add(title: title, workstream: "chemistry-hl") else { return }
        let source: JSONValue = .object([("url", .string("nexus://schoolmail/AAMkTripForm42")), ("label", .string("School mail · Trip form"))])
        SharedBackend.shared.changed(nil)
        _ = try? SharedBackend.shared.call("taskEdit", [("id", .string(id)), ("set", .object([("source", source)]))], folder: store.folder)
        store.reload()
        store.toast = nil
    }

    /// `-NexusTestGmailFrom`: sample data, then a Chemistry task made from an email, its From in Gmail's own "#inbox/<id>" form (the
    /// pretend mailbox's Redox practice set), and one from an email the mailbox doesn't have (UITests/JoinUpPadTests: every email
    /// opens in Mail, Dec 21 2026); and one whose From is an email link (mailto:), which writes in Mail (Dec 22 2026)
    static func gmailTask(_ store: NexusStore) {
        if !store.snapshot.isDataFolder { store.makeSample() }
        for (title, link) in [("Redox set from the email", "https://mail.google.com/mail/u/0/#inbox/t3"), ("Old trip email", "https://mail.google.com/mail/u/0/#inbox/FMfcgzNotHere"),
                              ("Ask about the course page", "mailto:office@school.example?subject=Course%20page&body=Hello%2C%0D%0AIs%20the%20page%20up%3F")] {
            guard !store.snapshot.tasks.values.contains(where: { $0.title == title }), let id = store.add(title: title, workstream: "chemistry-hl") else { continue }
            let source: JSONValue = .object([("url", .string(link)), ("label", .string("Email · " + title))])
            SharedBackend.shared.changed(nil)
            _ = try? SharedBackend.shared.call("taskEdit", [("id", .string(id)), ("set", .object([("source", source)]))], folder: store.folder)
        }
        store.reload()
        store.toast = nil
    }

    /// `-NexusTestEventLink`: sample data, then a Chemistry task linked to a calendar event (`event:`, the laptop's evlinks.rs), set
    /// through the core's taskEventLink (UITests/JoinUpPadTests testEventLink)
    static func eventLinkedTask(_ store: NexusStore) {
        if !store.snapshot.isDataFolder { store.makeSample() }
        let title = "Past paper 1 for the mock"
        guard !store.snapshot.tasks.values.contains(where: { $0.title == title }), let id = store.add(title: title, workstream: "chemistry-hl") else { return }
        let day = Days.iso(Date().addingTimeInterval(3 * 86400))
        let event: JSONValue = .object([("id", .string("mock42@google.com")), ("title", .string("Chemistry mock exam")), ("day", .string(day)), ("start", .string("09:00"))])
        SharedBackend.shared.changed(nil)
        _ = try? SharedBackend.shared.call("taskEventLink", [("id", .string(id)), ("event", event)], folder: store.folder)
        store.reload()
        store.toast = nil
    }

    /// `-NexusTestDueFromOthers`: sample data, then a Chemistry task due today that waits on Ms K (a promise she owes him), so
    /// Today shows it on its "Due from others" line and not as a row of his own (UITests/TodayLookTests).
    static func dueFromOthers(_ store: NexusStore) {
        if !store.snapshot.isDataFolder { store.makeSample() }
        let title = "Send the essay outline"
        guard !store.snapshot.tasks.values.contains(where: { $0.title == title }) else { return }
        guard let id = store.add(title: title, workstream: "chemistry-hl", due: store.today), let t = store.task(id) else { return }
        store.setWaiting(t, on: "Ms K", since: Days.add(store.today, -2))
        store.toast = nil
    }

    /// `-NexusTestProjectTimer`: the side project as `-NexusTestProject` keeps it, and a timer on its task "Try the iPad planner"
    /// running for 45 minutes on this device, so Stop offers Log it and Notebook entry (UITests/ProjectPageTests).
    static func projectTimer(_ store: NexusStore) {
        sideProject(store)
        guard TimeTracker.shared.current == nil else { return }
        let now = Date()
        let url = store.folder.appendingPathComponent(TimeLog.file(device: TimeTracker.device, start: now))
        let e = TimeLog.Entry(task: "smpb", title: "Try the iPad planner", start: TimeLog.stamp(now.addingTimeInterval(-45 * 60)))
        let before = try? FolderAccess.read(url)
        try? FolderAccess.write(url, TimeLog.append(before, device: TimeTracker.device, e))
        store.reload()
        store.toast = nil
    }

    /// `-NexusTestDayOld`: the sample made anew as if it were yesterday (a run across 4 am): most days of the Month are empty and the
    /// bank holds what slipped. The iPad's Planner froze on Month in that folder (WorkstreamsAndPlannerTests, Dec 23 2026).
    static func dayOld(_ store: NexusStore) {
        try? FileManager.default.removeItem(at: store.folder)
        try? SampleFolder.make(at: store.folder, today: Days.add(store.today, -1))
        store.reload()
    }

    /// `-NexusTestFourViews`: sample data, then deadlines today on two tasks planned today, the Redox worksheet (no time) and Q1–5
    /// (at 16:00), so the Planner, the Calendar and the task rows show each once (UITests/FourViewsTests, Dec 20 2026).
    static func fourViews(_ store: NexusStore) {
        if !store.snapshot.isDataFolder { store.makeSample() }
        // planned today too, whatever day the sample was made on (the simulator keeps it; a run across 4 am made it "yesterday's")
        let plans: [(String, String?)] = [("smp8", nil), ("smp4", "16:00")]
        for (id, time) in plans {
            if let t = store.task(id), !t.plannedDays.contains(store.today) {
                _ = try? TaskEditor(root: store.folder).plan(t, on: store.today, time: time, in: store.snapshot)
                store.reload()
            }
            if let t = store.task(id), t.due != store.today {
                _ = try? TaskEditor(root: store.folder).setDue(t, store.today, in: store.snapshot)
                store.reload()
            }
        }
    }

    /// `-NexusTestYourDay`: sample data, then three exams (Physics' Paper 1 yesterday, Chemistry in 3 days at 09:00, Physics' Paper 2 in 6), a morning plan drafted by
    /// Claude for two open tasks, and the backend's clock at 21:30 so the evening shutdown shows (UITests/YourDayTests).
    static func yourDay(_ store: NexusStore) {
        if !store.snapshot.isDataFolder { store.makeSample() }
        // deadlines on two of today's planned tasks, so the shutdown says "due today" (first, kept on today by the carry) and
        // "due tomorrow" (round 1 of Dec 7)
        let dues: [(String, Int)] = [("smpb", 0), ("smp8", 1)]
        for (id, n) in dues {
            // planned today too: in a sample made before 4 am they were yesterday's by now, and the shutdown listed only one
            if let t = store.task(id), !t.plannedDays.contains(store.today) {
                _ = try? TaskEditor(root: store.folder).plan(t, on: store.today, time: nil, in: store.snapshot)
                store.reload()
            }
            let day: String = Days.add(store.today, n)
            if let t = store.task(id), t.due != day {
                _ = try? TaskEditor(root: store.folder).setDue(t, day, in: store.snapshot)
                store.reload()
            }
        }
        UserDefaults.standard.removeObject(forKey: DayLibrary.closedKey)
        let root = store.folder, b = SharedBackend.shared
        toConfirm(store)
        b.changed(nil)
        _ = try? b.call("setNow", [("now", .string("21:30"))], folder: root)
        // the simulator keeps the folder between the light and dark runs: the last run's exams go first, so none is doubled
        for t in store.snapshot.tasks.values where t.tags.contains("exam") && !t.done {
            _ = try? b.call("examClear", [("id", .string(t.id))], folder: root)
        }
        // a paper already sat (yesterday): the finals ask how it went
        _ = try? b.call("examSet", [("subject", .string("physics-hl")), ("date", .string(Days.add(store.today, -1))), ("time", .string("09:00")), ("paper", .string("Paper 1"))], folder: root)
        // `-NexusTestPaperDay` too: Chemistry's paper is today at 23:00 in Hall B (the paper day card), not in 3 days
        if ProcessInfo.processInfo.arguments.contains("-NexusTestPaperDay") {
            let ex = try? b.call("examSet", [("subject", .string("chemistry-hl")), ("date", .string(store.today)), ("time", .string("23:00")), ("paper", .string("Paper 1")), ("room", .string("Hall B"))], folder: root)
            // the laptop put a school invite on it that waits on his answer (invites.rs): its Answer subtask, tagged rsvp
            if let examId = ex?["id"]?.string {
                let src: JSONValue = .object([("url", .string("https://outlook.office.com/calendar/view/day/2026/12/14")), ("label", .string("School invite from Maya Reed"))])
                let args: JSONValue = .object([("title", .string("Answer Maya Reed's invite: Room 12 Study Skills")), ("parent", .string(examId)), ("tags", .array([.string("rsvp")])),
                                               ("source", src), ("due", .string(store.today)), ("new", .bool(true))])
                _ = try? b.call("duetDo", [("action", .string("add")), ("args", args), ("by", .string("school-invites"))], folder: root)
            }
        } else {
            _ = try? b.call("examSet", [("subject", .string("chemistry-hl")), ("date", .string(Days.add(store.today, 3))), ("time", .string("09:00")), ("paper", .string("Paper 1"))], folder: root)
        }
        _ = try? b.call("examSet", [("subject", .string("physics-hl")), ("date", .string(Days.add(store.today, 6))), ("paper", .string("Paper 2"))], folder: root)
        try? FileManager.default.removeItem(at: root.appendingPathComponent("claude/morning"))
        store.reload()
        var open: [NexusTask] = []
        for t in store.snapshot.tasks.values where !t.done && !t.someday && t.workstream != nil && !t.tags.contains("exam") { open.append(t) }
        open.sort { $0.id < $1.id }
        var place: [JSONValue] = []
        for (i, t) in open.prefix(2).enumerated() {
            let time = i == 0 ? "10:00" : "14:30"
            place.append(.object([("id", .string(t.id)), ("time", .string(time))]))
        }
        b.changed(nil)
        _ = try? b.call("morningSet", [("by", .string("claude")), ("say", .string("A light day before the Chemistry paper: two blocks, then cards.")), ("place", .array(place))], folder: root)
        store.reload()
    }

    /// To confirm's two rows (part of `-NexusTestYourDay`): a Schoology assignment of Chemistry HL due in 2 days (its gradebook,
    /// as a look writes it, with a graded quiz the list leaves out) and a teacher's deadline in a followed WhatsApp group in 4 days
    /// (a waiting suggestion, as suggest.rs keeps it). Each run starts with both waiting: what an earlier run let go is forgotten.
    /// `-NexusTestLibrary`: two papers in the research library as the laptop's papers.rs keeps them (papers/library.json), one
    /// journal article tagged IA and one book; each run starts from them (UITests/LibraryTests)
    static func library(_ store: NexusStore) {
        let json = """
        {"papers": [
          {"id": "smith2021rates", "key": "smith2021rates", "type": "article", "title": "Rates of reaction in water", "authors": ["Smith, John A.", "Rao, Priya"],
           "year": "2021", "journal": "Journal of Chemistry", "volume": "12", "issue": "3", "pages": "45-60", "doi": "10.1000/xyz",
           "abstract": "How temperature moves the rate of a reaction in water.", "tags": ["IA"], "for": "Chemistry IA", "notes": "Table 2 has the rates", "read": "to read", "added": "2026-12-09"},
          {"id": "atkins2018physical", "key": "atkins2018physical", "type": "book", "title": "Physical Chemistry", "authors": ["Atkins, Peter"],
           "year": "2018", "publisher": "Oxford University Press", "tags": ["textbook"], "read": "reading", "added": "2026-12-08"}
        ]}
        """
        try? FolderAccess.write(store.folder.appendingPathComponent("papers/library.json"), json)
        // the IA the article is for: its page lists it under Sources (PageSources.swift)
        if !store.snapshot.isDataFolder { store.makeSample() }
        try? FileManager.default.createDirectory(at: store.folder.appendingPathComponent("projects/chemistry-ia"), withIntermediateDirectories: true)
        try? FolderAccess.write(store.folder.appendingPathComponent("projects/chemistry-ia/workstream.yaml"),
                                "id: chemistry-ia\nname: Chemistry IA\ncolor: teal\nkind: project\nstatus: active\n")
        store.reload()
    }

    /// `-NexusTestIAs`: a Physics IA with a teacher's comments read from its Doc, one added by hand and a hand-in in 26 days, and a
    /// Maths IA written in LaTeX on Overleaf; each run starts from them (UITests/IAsTests)
    static func ias(_ store: NexusStore) {
        if !store.snapshot.isDataFolder { store.makeSample() }
        let due: String = Days.add(store.today, 26)
        let docs = """
        {"syncedAt": 1766000000000, "docs": [{"id": "draft00001", "name": "IA draft", "modified": "2026-12-04T09:37:25Z", "words": 2229,
          "parts": [{"name": "1 Research design", "words": 1000}, {"name": "2 Data analysis", "words": 900}, {"name": "3 Conclusion", "words": 329}],
          "sources": ["Homer, David. Physics. 2023.", "Rao, Priya. Springs. 2021."],
          "comments": [
            {"id": "c1", "who": "Ms Rivera", "mine": false, "at": "2026-11-29T08:00:00Z", "text": "Put the word count", "quote": "Word count: N/A", "part": "", "placed": true, "resolved": false, "replies": []},
            {"id": "c2", "who": "Ms Rivera", "mine": false, "at": "2026-11-29T09:00:00Z", "text": "Check the figures", "quote": "0.1778", "part": "2 Data analysis", "placed": true, "resolved": false, "replies": [{"who": "Sam", "mine": true, "at": "2026-11-30T09:00:00Z", "text": "Fixed"}]},
            {"id": "c3", "who": "Ms Rivera", "mine": false, "at": "2026-10-08T09:00:00Z", "text": "Not clear", "quote": "the length", "part": "", "placed": false, "resolved": false, "replies": []},
            {"id": "c4", "who": "Ms Rivera", "mine": false, "at": "2026-10-08T11:00:00Z", "text": "Which mass did you change?", "quote": "the mass", "part": "1 Research design", "placed": true, "resolved": false, "replies": []},
            {"id": "c5", "who": "Sam", "mine": true, "at": "2026-12-04T09:00:00Z", "text": "Add a photo", "quote": "the set-up", "part": "1 Research design", "placed": true, "resolved": false, "replies": []}
          ]}]}
        """
        let files: [(String, String)] = [
            ("projects/physics-ia/workstream.yaml", "id: physics-ia\nname: Physics IA\ncolor: blue\nkind: project\nstatus: active\n"),
            ("projects/physics-ia/tasks.yaml", "tasks:\n  - id: iahand\n    title: Hand in the Physics IA\n    due: \(due)\n"),
            ("projects/physics-ia/ia.yaml", "question: How does the length of a pendulum change its period?\ndocs:\n  - url: https://docs.google.com/document/d/draft00001/edit\n"
                + "    label: The one you're writing\n    main: true\nfeedback:\n  - id: f1\n    who: Mr Lopez\n    from: in person\n    at: 2026-12-01\n    part: Conclusion\n    text: Say what the gradient means\n"),
            ("projects/physics-ia/ia-docs.json", docs),
            ("projects/maths-ia/workstream.yaml", "id: maths-ia\nname: Maths IA\ncolor: green\nkind: project\nstatus: active\n"),
            ("projects/maths-ia/latex.yaml", "main: main.tex\noverleaf:\n  project: 0123456789abcdef01234567\n"),
            ("projects/maths-ia/latex/main.tex", "\\documentclass{article}\n\\begin{document}\n\\section{The cone}\nA cone.\n\\section{Evaluation}\nIt leaks.\n\\begin{equation}\nV = x\n\\end{equation}\n"
                + "\\begin{thebibliography}{9}\n\\bibitem{a} A Book on Cones. 2001.\n\\end{thebibliography}\n\\end{document}\n"),
        ] + latexReport
        for (path, text) in files {
            let url = store.folder.appendingPathComponent(path)
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? FolderAccess.write(url, text)
        }
        try? FileManager.default.removeItem(at: store.folder.appendingPathComponent("projects/maths-ia/ia.yaml"))
        SharedBackend.shared.changed(files.map(\.0) + ["projects/maths-ia/ia.yaml"])
        store.reload()
    }

    static func toConfirm(_ store: NexusStore) {
        let root = store.folder
        let soon: String = Days.add(store.today, 2), later: String = Days.add(store.today, 4), before: String = Days.add(store.today, -3)
        let grades = "courses:\n  - id: 1\n    name: Chem 12 HL\n    periods:\n      - name: Semester 1\n        items:\n"
            + "          - {id: '801', title: R3.4 Redox worksheet, category: Homework, due: '\(soon)'}\n"
            + "          - {id: '802', title: Graded quiz, due: '\(before)', score: 8, max: 10}\n"
        try? FolderAccess.write(root.appendingPathComponent("classes/chemistry-hl/grades/grades.yaml"), grades)
        let ask: JSONValue = .object([("id", .string("w1")), ("what", .string("date")), ("title", .string("Titration lab write-up")),
                                      ("due", .string(later)), ("time", .null), ("why", .string("Ms Sutton: hand it in by Friday"))])
        let chat: JSONValue = .object([("kind", .string("whatsapp")), ("key", .string("chemclass")), ("label", .string("WhatsApp · Chem HL class")),
                                       ("link", .string("nexus://whatsapp/Chem%20HL%20class")), ("subject", .string("chemistry-hl")),
                                       ("upto", .number(1)), ("suggestions", .array([ask]))])
        try? FolderAccess.write(root.appendingPathComponent("suggest/pending/whatsapp-chemclass.json"), chat.text + "\n")
        try? FileManager.default.removeItem(at: root.appendingPathComponent("suggest/radar.json"))
        // a task an earlier run added and didn't take back would keep its row off the list; the radar compares words in any case,
        // so this does too (train 4 run 8: HomeLookTests' radar Add left "R3.4 redox worksheet" on the same simulator)
        let gone: Set<String> = ["r3.4 redox worksheet", "titration lab write-up"]
        for t in store.snapshot.tasks.values where gone.contains(t.text.lowercased()) { store.delete(t) }
        store.toast = nil
    }

    /// `-NexusTestSchoolDay`: sample data, then Chemistry HL today 09:00-10:00 in Room 204 and Physics HL at 11:00 (events.yaml),
    /// one Chemistry task due today, and the backend's clock at 09:20, in the Chemistry lesson (UITests/SchoolDayTests).
    static func schoolDay(_ store: NexusStore) {
        if !store.snapshot.isDataFolder { store.makeSample() }
        // BrowserTests' timetable (Chemistry 00:01-23:59 every day) stays in the simulator's sample folder: without this the day
        // is "in class now until 11:59 PM" (train 14 run 1)
        try? FileManager.default.removeItem(at: store.folder.appendingPathComponent(Timetable.file))
        let root = store.folder, b = SharedBackend.shared, d = store.today
        let events = "events:\n  - title: Chemistry HL\n    date: \(d)\n    start: \"09:00\"\n    end: \"10:00\"\n    where: Room 204\n"
            + "  - title: Physics HL\n    date: \(d)\n    start: \"11:00\"\n    end: \"12:00\"\n"
            + "  - title: Chemistry HL\n    date: \(Days.add(d, 1))\n    start: \"09:00\"\n    end: \"10:00\"\n"
        try? events.write(to: root.appendingPathComponent("events.yaml"), atomically: true, encoding: .utf8)
        if !store.snapshot.tasks.values.contains(where: { $0.text == "Hand in the titration sheet" && !$0.done }) {
            _ = store.add(title: "Hand in the titration sheet", workstream: "chemistry-hl", due: d)
        }
        // R3.2 (the unit taught: the last one partly covered) has a Learn lesson with its explainer video, for Watch
        let learn = "classes/chemistry-hl/study/learn"
        let fm = FileManager.default
        try? fm.createDirectory(at: root.appendingPathComponent(learn + "/R3.2"), withIntermediateDirectories: true)
        try? fm.createDirectory(at: root.appendingPathComponent(learn + "/clips"), withIntermediateDirectories: true)
        let lesson = "---\nid: chem-R3.2-cells\nunit: R3.2\ntitle: Electrochemical cells\norder: 2\nminutes: 15\n---\n\nA cell turns a redox reaction into a current.\n"
        try? lesson.write(to: root.appendingPathComponent(learn + "/R3.2/02-cells.md"), atomically: true, encoding: .utf8)
        if let clip = Data(base64Encoded: schoolDayClip) { try? clip.write(to: root.appendingPathComponent(learn + "/clips/chem-R3.2-cells.mp4")) }
        // `-NexusTestAlsoUpNext`: the cells lesson started yesterday and one of its checks due again today (Today's Also up next)
        if ProcessInfo.processInfo.arguments.contains("-NexusTestAlsoUpNext") {
            let progress = "lessons:\n  chem-R3.2-cells: { at: \(Days.add(d, -1)), ok: [], score: 0/2 }\nmissed:\n  - lesson: chem-R3.2-cells\n    check: c1\n    due: \(d)\n"
            try? progress.write(to: root.appendingPathComponent("classes/chemistry-hl/study/learn.yaml"), atomically: true, encoding: .utf8)
        }
        store.reload()
        b.changed(nil)
        _ = try? b.call("studyUnitSet", [("id", .string("chemistry-hl")), ("code", .string("R3.2")), ("status", .string("partial"))], folder: root)
        // `-NexusTestClassEnded`: the clock at 10:20, just after Chemistry, with R3.2 (the unit taught) partly covered
        if ProcessInfo.processInfo.arguments.contains("-NexusTestClassEnded") {
            // `-NexusTestClassRecorded` too: the lesson was recorded (at 09:10), its notes naming R3.2 and cells, so the card has Go
            // over it (classStudy: the R3.2 Learn lesson)
            if ProcessInfo.processInfo.arguments.contains("-NexusTestClassRecorded"), let at = Self.localTime(d, "09:10") {
                let dir = root.appendingPathComponent("recordings/Chemistry-class")
                try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
                let started = ISO8601DateFormatter().string(from: at)
                let meta = #"{"format": "nexus-recordings/1", "id": "Chemistry-class", "kind": "class", "title": "Chemistry HL", "subject": "chemistry-hl", "started": "\#(started)", "duration": 3000, "device": "iPad", "state": "done", "audio": "audio.m4a", "pictures": []}"#
                let proposal = #"{"title": "Cells", "subject": "chemistry-hl", "summary": "", "tasks": [], "class": {"unit": "R3.2", "taught": "Electrochemical cells: a redox reaction as a current", "examples": []}}"#
                try? meta.write(to: dir.appendingPathComponent("recording.json"), atomically: true, encoding: .utf8)
                try? proposal.write(to: dir.appendingPathComponent("proposal.json"), atomically: true, encoding: .utf8)
                store.reload()
                b.changed(nil)
            }
            _ = try? b.call("setNow", [("now", .string("10:20"))], folder: root)
            return
        }
        _ = try? b.call("setNow", [("now", .string("09:20"))], folder: root)
    }

    /// 09:10 on the store's day (not on `Date()`'s: just after midnight the store's day is still yesterday's, train 8 run 3)
    static func localTime(_ day: String, _ hm: String) -> Date? {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd HH:mm"
        return f.date(from: "\(day) \(hm)")
    }

    /// With `-NexusTestSchoolDay`: a one-second 160×90 H.264 clip (blue), the R3.2 lesson's explainer video for Watch.
    static let schoolDayClip = "AAAAIGZ0eXBpc29tAAACAGlzb21pc28yYXZjMW1wNDEAAAM5bW9vdgAAAGxtdmhkAAAAAAAAAAAAAAAAAAAD6AAAA+gAAQAAAQAAAAAAAAAAAAAAAAEAAAAAAAAAAAAAAAAAAAABAAAAAAAAAAAAAAAAAABAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAgAAAmN0cmFrAAAAXHRraGQAAAADAAAAAAAAAAAAAAABAAAAAAAAA+gAAAAAAAAAAAAAAAAAAAAAAAEAAAAAAAAAAAAAAAAAAAABAAAAAAAAAAAAAAAAAABAAAAAAKAAAABaAAAAAAAkZWR0cwAAABxlbHN0AAAAAAAAAAEAAAPoAAAAAAABAAAAAAHbbWRpYQAAACBtZGhkAAAAAAAAAAAAAAAAAAAoAAAAKABVxAAAAAAALWhkbHIAAAAAAAAAAHZpZGUAAAAAAAAAAAAAAABWaWRlb0hhbmRsZXIAAAABhm1pbmYAAAAUdm1oZAAAAAEAAAAAAAAAAAAAACRkaW5mAAAAHGRyZWYAAAAAAAAAAQAAAAx1cmwgAAAAAQAAAUZzdGJsAAAAunN0c2QAAAAAAAAAAQAAAKphdmMxAAAAAAAAAAEAAAAAAAAAAAAAAAAAAAAAAKAAWgBIAAAASAAAAAAAAAABFUxhdmM2MC4zMS4xMDIgbGlieDI2NAAAAAAAAAAAAAAAGP//AAAAMGF2Y0MBQsAK/+EAGGdCwArZAo35MBEAAAMAAQAAAwAKDxImSAEABWjLg8sgAAAAEHBhc3AAAAABAAAAAQAAABRidHJ0AAAAAAAAFyAAABcgAAAAGHN0dHMAAAAAAAAAAQAAAAUAAAgAAAAAFHN0c3MAAAAAAAAAAQAAAAEAAAAcc3RzYwAAAAAAAAABAAAAAQAAAAUAAAABAAAAKHN0c3oAAAAAAAAAAAAAAAUAAAK6AAAACwAAAAsAAAAKAAAACgAAABRzdGNvAAAAAAAAAAEAAANpAAAAYnVkdGEAAABabWV0YQAAAAAAAAAhaGRscgAAAAAAAAAAbWRpcmFwcGwAAAAAAAAAAAAAAAAtaWxzdAAAACWpdG9vAAAAHWRhdGEAAAABAAAAAExhdmY2MC4xNi4xMDAAAAAIZnJlZQAAAuxtZGF0AAACcAYF//9s3EXpvebZSLeWLNgg2SPu73gyNjQgLSBjb3JlIDE2NCByMzEwOCAzMWUxOWY5IC0gSC4yNjQvTVBFRy00IEFWQyBjb2RlYyAtIENvcHlsZWZ0IDIwMDMtMjAyMyAtIGh0dHA6Ly93d3cudmlkZW9sYW4ub3JnL3gyNjQuaHRtbCAtIG9wdGlvbnM6IGNhYmFjPTAgcmVmPTMgZGVibG9jaz0xOjA6MCBhbmFseXNlPTB4MToweDExMSBtZT1oZXggc3VibWU9NyBwc3k9MSBwc3lfcmQ9MS4wMDowLjAwIG1peGVkX3JlZj0xIG1lX3JhbmdlPTE2IGNocm9tYV9tZT0xIHRyZWxsaXM9MSA4eDhkY3Q9MCBjcW09MCBkZWFkem9uZT0yMSwxMSBmYXN0X3Bza2lwPTEgY2hyb21hX3FwX29mZnNldD0tMiB0aHJlYWRzPTMgbG9va2FoZWFkX3RocmVhZHM9MSBzbGljZWRfdGhyZWFkcz0wIG5yPTAgZGVjaW1hdGU9MSBpbnRlcmxhY2VkPTAgYmx1cmF5X2NvbXBhdD0wIGNvbnN0cmFpbmVkX2ludHJhPTAgYmZyYW1lcz0wIHdlaWdodHA9MCBrZXlpbnQ9MjUwIGtleWludF9taW49NSBzY2VuZWN1dD00MCBpbnRyYV9yZWZyZXNoPTAgcmNfbG9va2FoZWFkPTQwIHJjPWNyZiBtYnRyZWU9MSBjcmY9MjMuMCBxY29tcD0wLjYwIHFwbWluPTAgcXBtYXg9NjkgcXBzdGVwPTQgaXBfcmF0aW89MS40MCBhcT0xOjEuMDAAgAAAAEJliIQEfEYoAAkvxwABHWjgACMTJycnJycnJycnXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXgAAAAHQZo4CPg9gAAAAAdBmlQCPg9gAAAABkGaYBDwewAAAAZBmoA/wew="

    /// `-NexusTestLogPhoto` (with `-NexusTestWorkshop`): a photo already waiting beside the log's line, as after the camera, which a
    /// simulator doesn't have.
    static var logPhotos: [UIImage] { ProcessInfo.processInfo.arguments.contains("-NexusTestLogPhoto") ? [benchPhoto(0)] : [] }

    /// A made-up photo of the crank on a bench; `n` moves its wheel and its light.
    static func benchPhoto(_ n: Int) -> UIImage {
        UIGraphicsImageRenderer(size: CGSize(width: 800, height: 600)).image { c in
            UIColor(red: 0.80, green: 0.78 - CGFloat(n) * 0.02, blue: 0.72, alpha: 1).setFill(); c.fill(CGRect(x: 0, y: 0, width: 800, height: 600))
            UIColor(red: 0.52, green: 0.38, blue: 0.27, alpha: 1).setFill(); c.fill(CGRect(x: 0, y: 420, width: 800, height: 180))
            UIColor(red: 0.20, green: 0.32, blue: 0.36, alpha: 1).setFill()
            UIBezierPath(roundedRect: CGRect(x: 210, y: 360, width: 380, height: 80), cornerRadius: 12).fill()
            guard n < 6 else { return }
            UIColor(red: 0.90, green: 0.49, blue: 0.25, alpha: 1).setFill()
            UIBezierPath(ovalIn: CGRect(x: 280 + n * 20, y: 150, width: 220, height: 220)).fill()
            UIColor(white: 0.95, alpha: 1).setFill()
            UIBezierPath(ovalIn: CGRect(x: 365 + n * 20, y: 235, width: 50, height: 50)).fill()
        }
    }

    /// `-NexusTestWorkshop` (UITests/WorkshopTests): sample data and a made-up build, "Desk crank" (a crank that turns a wheel): its 3D
    /// model with its joints, six parts in every state, a print file with an older version, and four steps, one done. Beside it a second
    /// build ("Phone stand"), a paused one ("Marble run"), a print that runs and two more in the queue, all made up
    static func workshopBuild(_ store: NexusStore) {
        if !store.snapshot.isDataFolder { store.makeSample() }
        let root = store.folder
        let b = SharedBackend.shared
        // the simulator keeps what other tests wrote: the page starts over each time
        let name = "Desk crank"
        let goal = "A small crank for the desk that turns a wheel the other way"
        let first = try? b.call("workshopStart", [("name", .string(name)), ("goal", .string(goal))], folder: root)
        guard let made = first ?? (try? b.call("workshopStart", [("id", .string(name))], folder: root)),
            let folder = made["folder"]?.string else { return }
        let dir = root.appendingPathComponent(folder + "/build", isDirectory: true)
        try? FileManager.default.removeItem(at: dir)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try? ModelSample.glb.write(to: dir.appendingPathComponent("Desk crank.glb"))
        try? ModelSample.joints.write(to: dir.appendingPathComponent("Desk crank.joints.json"))
        for f in ["Wheel.stl", "Wheel_v2.stl", "Crank.stl"] { try? ModelSample.beam.write(to: dir.appendingPathComponent(f)) }
        // two dated entries with a photo each, so its log has a strip: written afresh each time
        let project = root.appendingPathComponent(folder)
        for f in (try? FileManager.default.contentsOfDirectory(atPath: project.path)) ?? [] where Projects.dated(f) != nil { try? FileManager.default.removeItem(at: project.appendingPathComponent(f)) }
        try? FileManager.default.createDirectory(at: project.appendingPathComponent("files"), withIntermediateDirectories: true)
        for (back, title, words) in [(6, "Base printed", "Three hours, no lifting at the corners."), (2, "Bearings in", "Both pressed in by hand.")] {
            let file = "crank-\(back).jpg", day = Days.add(store.today, -back)
            try? benchPhoto(back).jpegData(compressionQuality: 0.8)?.write(to: project.appendingPathComponent("files/\(file)"))
            try? "*progress · Nexus*\n\n\(words)\n\n![\(title)](files/\(file))\n".write(to: project.appendingPathComponent("\(day) \(title).md"), atomically: true, encoding: .utf8)
        }
        let yaml = """
        # One thing being built (Nexus writes this file, docs/data-format.md "Workshop"): a part or a step a line.
        format: nexus-build/1
        about: {"model": "Desk crank.glb", "currency": "INR"}
        parts:
        - {"id": "Wheel", "name": "Wheel", "group": "Drive", "how": "print", "qty": 1, "material": "PETG", "settings": "4 walls, 40% gyroid"}
        - {"id": "Crank", "name": "Crank arm", "group": "Drive", "how": "print", "qty": 1, "material": "PLA"}
        - {"id": "bearing", "name": "Bearing 608", "group": "Drive", "how": "buy", "qty": 2, "cost": 45, "supplier": "Corner Hardware", "state": "ordered"}
        - {"id": "Base", "name": "Base", "group": "Frame", "how": "print", "qty": 1, "material": "PETG", "settings": "3 walls, 20% gyroid", "have": 1}
        - {"id": "screws", "name": "M4 x 16 screws", "group": "Frame", "how": "buy", "qty": 8, "cost": 6, "have": 3}
        steps:
        - {"id": "s1", "title": "Press the bearings into the base", "group": "Frame", "parts": ["Base", "bearing"], "done": "\(Days.add(store.today, -1))"}
        - {"id": "s2", "title": "Slide the wheel onto its axle", "text": "The flat side faces out. It should spin freely before you go on.", "group": "Drive", "parts": ["Wheel"]}
        - {"id": "s3", "title": "Fit the crank arm and its knob", "group": "Drive", "parts": ["Crank", "Knob"]}
        - {"id": "s4", "title": "Turn it ten times and listen for rubbing", "group": "Drive"}
        changes:
        - {"id": "c1", "part": "Crank", "ask": "Make it stiffer, it bends when I turn it", "at": "2026-12-01T10:00", "did": "The arm is 14 mm wide instead of 8 and 10 mm thick instead of 6. The hub is the same.", "set": {"grams": 19}}
        """
        let change = dir.appendingPathComponent("changes/c1", isDirectory: true)
        try? FileManager.default.createDirectory(at: change, withIntermediateDirectories: true)
        try? ModelSample.arm(stronger: false).write(to: change.appendingPathComponent("before.stl"))
        try? ModelSample.arm(stronger: true).write(to: change.appendingPathComponent("after.stl"))
        try? ModelSample.arm(stronger: true).write(to: change.appendingPathComponent("Crank.stl"))
        try? (yaml + "\n").write(to: dir.appendingPathComponent("build.yaml"), atomically: true, encoding: .utf8)
        // the crank is the one touched last, so it stands large: a log line of today's, once a day
        let last = Workshop.front((try? b.call("workshop", [], folder: root)) ?? .null).builds.first { $0.name == name }?.lastLog
        if last != store.today, let id = made["id"]?.string {
            _ = try? b.call("projLog", [("id", .string(id)), ("kind", .string("progress")), ("text", .string("Printed the base"))], folder: root)
        }
        let stand = otherBuild("Phone stand", stage: "building", parts: [("arm", "Folding arm", 1), ("foot", "Heavy foot", 0), ("pad", "Rubber pad", 1)], root)
        _ = otherBuild("Marble run", stage: "paused", parts: [("track", "Long track", 0), ("cup", "Catch cup", 1)], root)
        queueFiles(root, job: "Tool tray", rows: [
            ("w1", "Tool tray", "", "", "PLA", ""), ("w2", "Folding arm, second size", stand, "arm", "PETG", ""), ("w3", "Cable clips", "", "", "PLA", "ten of them"),
        ])
        b.changed(nil)
        store.reload()
    }

    /// `-NexusTestDryRun` (UITests/DryRunPadTests): a made-up build, "Wake-up shaker", with nothing on its bench yet: a test puts the
    /// engine's own example on it. Started over each time.
    static func dryRunBuild(_ store: NexusStore) {
        if !store.snapshot.isDataFolder { store.makeSample() }
        let root = store.folder, b = SharedBackend.shared, name = "Wake-up shaker"
        if let v = try? b.call("workshopGet", [("id", .string(name))], folder: root), let folder = v["folder"]?.string {
            for d in ["build", "code"] { try? FileManager.default.removeItem(at: root.appendingPathComponent(folder + "/" + d)) }
        }
        b.changed(nil)
        _ = otherBuild(name, stage: "building", parts: [("motor", "Motor", 1), ("board", "Board", 1)], root)
        b.changed(nil)
        store.reload()
    }

    /// one more made-up build with nothing but its parts, starting over each time: its project's id
    private static func otherBuild(_ name: String, stage: String, parts: [(id: String, name: String, have: Int)], _ root: URL) -> String {
        let b = SharedBackend.shared
        let first = try? b.call("workshopStart", [("name", .string(name)), ("goal", .string(""))], folder: root)
        guard let made = first ?? (try? b.call("workshopStart", [("id", .string(name))], folder: root)),
            let folder = made["folder"]?.string, let id = made["id"]?.string else { return "" }
        let dir = root.appendingPathComponent(folder + "/build", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        var lines = ["format: nexus-build/1", "about: {\"currency\": \"INR\"}", "parts:"]
        for p in parts { lines.append("- {\"id\": \"\(p.id)\", \"name\": \"\(p.name)\", \"how\": \"print\", \"qty\": 1, \"have\": \(p.have)}") }
        lines += ["steps:", "- {\"id\": \"s1\", \"title\": \"Glue the pad on\"}"]
        try? (lines.joined(separator: "\n") + "\n").write(to: dir.appendingPathComponent("build.yaml"), atomically: true, encoding: .utf8)
        _ = try? b.call("projSet", [("id", .string(id)), ("stage", .string(stage))], folder: root)
        return id
    }

    /// the print queue, and a report from this minute of `job` printing in PLA (nil: the report stays as it is)
    private static func queueFiles(_ root: URL, job: String?, rows: [(id: String, name: String, project: String, part: String, material: String, note: String)]) {
        let dir = root.appendingPathComponent("printer", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        var lines = ["# What to print next (Nexus writes this file): one print a line, in order.", "format: nexus-print-queue/1", "queue:"]
        for r in rows {
            let pairs = [("id", r.id), ("name", r.name), ("note", r.note), ("link", ""), ("added", "2026-12-20"), ("done", ""),
                         ("project", r.project), ("projectName", r.project), ("part", r.part), ("material", r.material)]
            lines.append("- {" + pairs.map { "\"\($0.0)\": \"\($0.1)\"" }.joined(separator: ", ") + "}")
        }
        try? (lines.joined(separator: "\n") + "\n").write(to: root.appendingPathComponent(PrintQueueModel.file), atomically: true, encoding: .utf8)
        guard let job else { return }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd'T'HH:mm"
        let at = f.string(from: Date()), end = f.string(from: Date().addingTimeInterval(72 * 60))
        let now = """
        {"at": "\(at)", "state": "RUNNING", "words": "Printing", "job": "\(job)", "percent": 62, "left": 72, "eta": {"day": "\(end.prefix(10))", "time": "\(end.suffix(5))"}, \
        "error": null, "filament": [{"slot": "A1", "type": "PLA", "name": "", "color": "#161616", "remain": 70, "active": true}], "hms": []}
        """
        try? now.write(to: dir.appendingPathComponent("now.json"), atomically: true, encoding: .utf8)
    }

    /// `-NexusTestPrinter` (UITests/PrinterTests): sample data, the laptop's last report of a print running (with a printer
    /// message and the AMS), three queued prints, and two prints in the Print archive, one with a Motion JPEG timelapse to play (the P1S's AVI)
    static func printerFiles(_ store: NexusStore) {
        if !store.snapshot.isDataFolder { store.makeSample() }
        let root = store.folder
        func scene(_ h: CGFloat) -> Data {
            UIGraphicsImageRenderer(size: CGSize(width: 640, height: 360)).jpegData(withCompressionQuality: 0.8) { c in
                UIColor(white: 0.13, alpha: 1).setFill(); c.fill(CGRect(x: 0, y: 0, width: 640, height: 360))
                UIColor(white: 0.28, alpha: 1).setFill(); c.fill(CGRect(x: 90, y: 298, width: 460, height: 26))
                UIColor(red: 0.91, green: 0.89, blue: 0.84, alpha: 1).setFill()
                UIBezierPath(roundedRect: CGRect(x: 250, y: 298 - h, width: 140, height: h), cornerRadius: 4).fill()
                UIColor(white: 0.38, alpha: 1).setFill(); c.fill(CGRect(x: 300 + h.truncatingRemainder(dividingBy: 40), y: 254 - h, width: 38, height: 44))
            }
        }
        func chunk(_ id: String, _ body: Data) -> Data {
            var d = Data(id.utf8)
            withUnsafeBytes(of: UInt32(body.count).littleEndian) { d.append(contentsOf: $0) }
            d.append(body)
            if body.count & 1 == 1 { d.append(0) }
            return d
        }
        let frames = (0..<16).map { scene(CGFloat(4 + $0 * 9)) }
        let movi = Data("movi".utf8) + frames.map { chunk("00dc", $0) }.reduce(Data(), +)
        let avi = chunk("RIFF", Data("AVI ".utf8) + chunk("LIST", Data("hdrl".utf8) + chunk("avih", Data(count: 56))) + chunk("LIST", movi) + chunk("idx1", Data()))
        func put(_ rel: String, _ d: Data) {
            let u = root.appendingPathComponent(rel)
            try? FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? FolderAccess.writeData(u, d)
        }
        put("printer/now.json", Data(##"{"at": "\##(store.today)T10:02", "state": "RUNNING", "words": "Printing", "job": "Desk hook", "percent": 58, "left": 41, "eta": {"day": "\##(store.today)", "time": "10:43"}, "layer": 88, "layers": 150, "nozzle": 220, "nozzleTarget": 220, "bed": 65, "bedTarget": 65, "error": null, "filament": [{"slot": "A1", "type": "PLA", "name": "", "color": "#161616", "remain": 70, "active": true}, {"slot": "A2", "type": "PETG HF", "name": "", "color": "#F2F2F2", "remain": 90, "active": false}], "hms": [{"code": "0700_2000_0003_0001", "level": 3, "words": "Check when you can", "link": "https://e.bambulab.com/index.php?e=0700200000030001&s=device_hms&lang=en"}], "spot": false, "problems": [{"title": "Print not moving", "words": "Desk hook has been on layer 88 for 30 minutes. It may be stuck or printing into the air.", "when": "\##(store.today)T10:01"}]}"##.utf8))
        // watching for problems starts off on every launch (the simulator keeps files other tests wrote)
        put("printer/settings.json", Data(Printer.spotSettings(false).utf8))
        let hook = "printer/archive/2026-12-10 Desk hook"
        put("\(hook)/Timelapse 2026-12-10 1602.avi", avi)
        put("\(hook)/Timelapse 2026-12-10 1602.jpg", frames[15])
        put("\(hook)/print.json", Data(#"{"format": "nexus-print-archive/1", "name": "Desk hook", "day": "2026-12-10", "picture": "Timelapse 2026-12-10 1602.jpg", "files": [{"file": "Desk hook.gcode.3mf", "kind": "model", "size": 1843200}, {"file": "Timelapse 2026-12-10 1602.avi", "kind": "timelapse", "size": 4200000}, {"file": "Timelapse 2026-12-10 1602.jpg", "kind": "timelapse-picture", "size": 40000}], "prints": [{"start": "2026-12-10T16:02", "end": "2026-12-10T17:40", "result": "finished", "min": 98, "timelapse": "Timelapse 2026-12-10 1602.avi"}]}"#.utf8))
        let clip = "printer/archive/2026-12-11 Cable clip"
        put("\(clip)/picture.jpg", frames[5])
        put("\(clip)/print.json", Data(#"{"format": "nexus-print-archive/1", "name": "Cable clip", "day": "2026-12-11", "picture": "picture.jpg", "project": "ftc-robot", "projectName": "FTC robot", "files": [{"file": "Cable clip.gcode.3mf", "kind": "model", "size": 640000}, {"file": "Timelapse 2026-12-11 0930.avi", "kind": "timelapse", "size": 1500000}], "prints": [{"start": "2026-12-11T09:30", "end": "2026-12-11T10:05", "result": "finished", "min": 35, "timelapse": "Timelapse 2026-12-11 0930.avi"}]}"#.utf8))
        queueFiles(root, job: nil, rows: [
            ("q1", "Cable tray", "", "", "PLA", "0.2 mm"), ("q2", "Hinge pin", "", "", "PETG", "four of them"), ("q3", "Drawer knob", "", "", "", ""),
        ])
        SharedBackend.shared.changed(nil)
        store.reload()
    }

    static func dropFiles(_ store: NexusStore) {
        if !store.snapshot.isDataFolder { store.makeSample() }
        let paperPhotos = ProcessInfo.processInfo.arguments.contains("-NexusTestPaperPhotos")
        let fm = FileManager.default
        let dir = store.folder.appendingPathComponent(DropFolder.folder, isDirectory: true)
        try? fm.removeItem(at: dir)
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let other = Device.isPhone ? "iPad" : "iPhone"
        func picture(_ top: UIColor, _ bottom: UIColor) -> Data {
            UIGraphicsImageRenderer(size: CGSize(width: 640, height: 480)).jpegData(withCompressionQuality: 0.85) { c in
                let colors = [top.cgColor, bottom.cgColor] as CFArray
                if let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1]) {
                    c.cgContext.drawLinearGradient(g, start: .zero, end: CGPoint(x: 0, y: 480), options: [])
                }
                UIColor.white.withAlphaComponent(0.85).setFill()
                UIBezierPath(ovalIn: CGRect(x: 420, y: 70, width: 120, height: 120)).fill()
                UIColor.black.withAlphaComponent(0.35).setFill()
                UIBezierPath(rect: CGRect(x: 0, y: 360, width: 640, height: 120)).fill()
            }
        }
        let pdf = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 595, height: 842)).pdfData { c in
            c.beginPage()
            ("Redox: half-equations" as NSString).draw(at: CGPoint(x: 60, y: 70), withAttributes: [.font: UIFont.boldSystemFont(ofSize: 24)])
            ("Atoms, then O with water, then H with H+, then the charge with electrons." as NSString)
                .draw(in: CGRect(x: 60, y: 120, width: 475, height: 200), withAttributes: [.font: UIFont.systemFont(ofSize: 15)])
        }
        var files: [(String, Data, String, Double, Bool)] = [
            ("IMG_0042.jpg", picture(.systemTeal, .systemIndigo), "Duo", 2, false),
            ("Redox notes.pdf", pdf, "Duo", 50, false),
            ("Essay outline.txt", Data("Intro\nThree points\nConclusion\n".utf8), other, 190, false),
            ("Physics data.csv", Data("t,x\n0,0\n1,4.9\n2,19.6\n".utf8), "G14", 26 * 60, false),
            ("Whiteboard.jpg", picture(.systemOrange, .systemPink), "", 30 * 60, true),
        ]
        if paperPhotos {
            // `-NexusTestPaperPhotos` (UITests/PaperPhotosTests): a paper's other pages, sent from Duo with IMG_0042
            files.append(("Paper page 2.jpg", picture(.systemGray, .systemBlue), "Duo", 3, false))
            files.append(("Paper markscheme.jpg", picture(.systemGray2, .systemGreen), "Duo", 4, false))
        }
        let now = Date()
        var items: [DropItem] = []
        for (name, data, from, minutesAgo, here) in files {
            let at = now.addingTimeInterval(-minutesAgo * 60)
            let url = dir.appendingPathComponent(name)
            try? data.write(to: url)
            try? fm.setAttributes([.modificationDate: at], ofItemAtPath: url.path)
            items.append(DropItem(path: DropFolder.folder + "/" + name, from: from, at: DropFolder.stamp(at), here: here))
        }
        // the record as the sync client leaves it (oldest given first, so the newest ends on top)
        try? fm.removeItem(at: store.folder.appendingPathComponent(DropFolder.logPath))
        try? DropLog.note(items.reversed(), in: store.folder)
        UserDefaults.standard.removeObject(forKey: "dropSeen")
        // papers from photos: one job Claude is part way through on the G14 (Running now says how far), none left from before
        let papers = store.folder.appendingPathComponent(PaperJob.folder, isDirectory: true)
        try? fm.removeItem(at: papers)
        UserDefaults.standard.removeObject(forKey: "nexus.paperJobsSeen")
        if paperPhotos {
            let job = papers.appendingPathComponent("2026-12-11-sample", isDirectory: true)
            try? fm.createDirectory(at: job, withIntermediateDirectories: true)
            let json = #"{"id":"2026-12-11-sample","status":"reading","photos":["01.jpg","02.jpg","03.jpg","04.jpg","05.jpg","06.jpg"],"subject":"chemistry-hl","subjectName":"Chemistry HL","from":"iPhone","added":"\#(DropFolder.stamp(now.addingTimeInterval(-300)))","papers":[{"title":"Moles practice","done":true,"questions":6},{"title":"Redox practice","done":false},{"title":"Energetics practice","done":false}]}"#
            try? Data(json.utf8).write(to: job.appendingPathComponent("job.json"))
            SharedBackend.shared.changed([PaperJob.folder + "/2026-12-11-sample/job.json"])
        }
        let folder = store.folder
        Task { @MainActor in await PaperJobsWatch.refresh(folder) }
        store.reload()
    }

    /// `-NexusTestStudyWatch`: a study watch that counts since three days ago and two hours 40 minutes of studying yesterday (step 7);
    /// `-NexusTestStudyWatchDone`: six hours, so it is finished. A folder of its own too (`-NexusTestFresh`).
    static func studyWatch(_ store: NexusStore, minutes: Double) {
        if !store.snapshot.isDataFolder { store.makeSample() }
        guard let (since, _) = TimeLog.dayRange(Days.add(store.today, -3)), let (yesterday, _) = TimeLog.dayRange(Days.add(store.today, -1)) else { return }
        let from: Date = yesterday.addingTimeInterval(10 * 3600)
        let e = TimeLog.Entry(task: "study:physics-hl", title: "Physics HL: study", start: TimeLog.stamp(from), end: TimeLog.stamp(from.addingTimeInterval(minutes * 60)))
        let file: String = TimeLog.file(device: "laptop", start: from)
        try? FolderAccess.write(store.folder.appendingPathComponent(file), TimeLog.append(nil, device: "laptop", e))
        try? FolderAccess.write(store.folder.appendingPathComponent(StudyWatch.path), "from: \"\(TimeLog.stamp(since))\"\n")
        SharedBackend.shared.changed([file, StudyWatch.path])
        store.reload()
    }

    /// `-NexusTestTimeWeeks`: sample data with five weeks of tracked time in four subjects, some days more than others and every
    /// ninth none, for the Time screen's squares. A folder of its own (`-NexusTestFresh`), so no other test meets the sessions.
    static func timeWeeks(_ store: NexusStore) {
        if !store.snapshot.isDataFolder { store.makeSample() }
        let kinds: [(task: String, title: String)] = [("smp8", "Redox worksheet"), ("smp3", "Physics HW sheet"), ("study:nexus", "Nexus: study"), ("smap6", "Columbia short answers")]
        let lengths: [Double] = [95, 40, 130, 60, 25, 150, 75]
        var files: [String: String] = [:]
        for back in (1...34).reversed() where back % 9 != 0 {
            guard let (start, _) = TimeLog.dayRange(Days.add(store.today, -back)) else { continue }
            // the afternoon, the evening, and on every other day the morning
            for (i, hour) in [12.0, 15.5, 5.0].enumerated() where i < 2 || back % 2 == 1 {
                let from: Date = start.addingTimeInterval(hour * 3600)
                let kind = kinds[(back + i) % kinds.count]
                let minutes: Double = lengths[(back * 3 + i * 2) % lengths.count]
                let e = TimeLog.Entry(task: kind.task, title: kind.title, start: TimeLog.stamp(from), end: TimeLog.stamp(from.addingTimeInterval(minutes * 60)))
                let file: String = TimeLog.file(device: "laptop", start: from)
                files[file] = TimeLog.append(files[file], device: "laptop", e)
            }
        }
        for (file, text) in files { try? FolderAccess.write(store.folder.appendingPathComponent(file), text) }
        SharedBackend.shared.changed(Array(files.keys))
        // `-NexusTestPaperSoon`: a paper in Chemistry within the week, for the hours Goals suggests
        if ProcessInfo.processInfo.arguments.contains("-NexusTestPaperSoon") {
            _ = try? SharedBackend.shared.call("examSet", [("subject", .string("chemistry-hl")), ("date", .string(Days.add(store.today, 6))), ("time", .string("13:00")), ("paper", .string("Paper 1"))], folder: store.folder)
        }
        store.reload()
    }

    static func timeSessions(_ store: NexusStore) {
        if !store.snapshot.isDataFolder { store.makeSample() }
        guard TimeTracker.shared.entries.isEmpty else {
            // an earlier test on this simulator stopped it (LiveActivityPhoneTests stops it from the Lock Screen): it runs again
            if let c = TimeTracker.shared.current {
                if c.task == "smp8" { return }
                // another timer an earlier class left running (StudyFriendsTests' 50 minute session "Chemistry unit 8"): the
                // tests here expect the Redox worksheet, 25 minutes in (train 13: the check-in asked about the session instead)
                TimeTracker.shared.stop(store: store)
            }
            let now = Date()
            let url = store.folder.appendingPathComponent(TimeLog.file(device: TimeTracker.device, start: now))
            let e = TimeLog.Entry(task: "smp8", title: "Redox worksheet", start: TimeLog.stamp(now.addingTimeInterval(-25 * 60)))
            let before = try? FolderAccess.read(url)
            try? FolderAccess.write(url, TimeLog.append(before, device: TimeTracker.device, e))
            store.reload()
            return
        }
        let now = Date()
        func at(_ minutesAgo: Double) -> String { TimeLog.stamp(now.addingTimeInterval(-minutesAgo * 60)) }
        func put(_ device: String, _ list: [TimeLog.Entry]) {
            var text: String? = nil
            for e in list { text = TimeLog.append(text, device: device, e) }
            guard let text else { return }
            try? FolderAccess.write(store.folder.appendingPathComponent(TimeLog.file(device: device, start: now)), text)
        }
        let day = 24 * 60.0
        put(TimeTracker.device, [
            .init(task: "smp3", title: "Physics HW sheet", start: at(2 * day + 300), end: at(2 * day + 255)),
            .init(task: "smp4", title: "Q1–5", start: at(day + 200), end: at(day + 150)),
            .init(task: "smp4", title: "Q1–5", start: at(180), end: at(140)),
            .init(task: "smp8", title: "Redox worksheet", start: at(25)),
        ])
        put("laptop", [
            .init(task: "smp9", title: "Flashcards for R3.2", start: at(3 * day + 120), end: at(3 * day + 60)),
            .init(task: "smp8", title: "Redox worksheet", start: at(day + 90), end: at(day + 20)),
            .init(task: "smpb", title: "Try the iPad planner", start: at(110), end: at(95)),
        ])
        store.reload()
    }

    /// `-NexusTestDayOrder`: sample data, then today's order as if dragged on the laptop (`nexus-day-order.yaml`): "Try the iPad
    /// planner" before "Redox worksheet", against their file order (UITests/DayOrderTests).
    /// `-NexusTestDayEdges`: sample data, then a task tonight at 21:30 for 3 hours (past the day's 10 pm line), five tasks crowded
    /// into tomorrow morning and one alone in the evening, so the day's hours must reach midnight, Tomorrow's strip labels must not
    /// overlap, and a label with room must still show (UITests/TodayEdgesTests).
    static func dayEdges(_ store: NexusStore) {
        if !store.snapshot.isDataFolder { store.makeSample() }
        // no timetable left by BrowserTests or PlannerLookTests: its classes fill Tomorrow's strip (train 14 run 1)
        try? FileManager.default.removeItem(at: store.folder.appendingPathComponent(Timetable.file))
        let tomorrow = Days.add(store.today, 1)
        let adds: [(String, String, String, String)] = [
            ("Physics IA lock in", store.today, "21:30", "3h"),
            ("Chemistry practice paper", tomorrow, "08:30", "1h"),
            ("TOK essay draft", tomorrow, "09:30", "1h"),
            ("Advisory form", tomorrow, "11:30", "30m"),
            ("Flex reading", tomorrow, "12:00", "45m"),
            ("MathAA problem set", tomorrow, "13:00", "1h"),
            ("Evening run", tomorrow, "19:00", "1h"),
        ]
        for (title, day, time, est) in adds where !store.snapshot.tasks.values.contains(where: { $0.text == title }) {
            _ = store.add(title: title, workstream: "physics-hl", plan: [PlanEntry(day: day, time: time)], est: est)
        }
    }

    /// `-NexusTestExpiryDays N`: this install stops N days from now (ThisInstall.faked); sample data, and the card's Not now from an
    /// earlier run forgotten, so it shows again (UITests/InstallExpiryUITests).
    static func installExpiry(_ store: NexusStore) {
        if !store.snapshot.isDataFolder { store.makeSample() }
        UserDefaults.standard.removeObject(forKey: ThisInstall.dismissedKey)
    }

    /// `-NexusTestNoBankCheck`: the "Bank check" notebook BankTests leaves in the simulator's sample data (its board holds the
    /// Acids paper, so that paper would already have a board) is taken away first (UITests/WriteOnItPadTests).
    static func noBankCheck(_ store: NexusStore) {
        let nb = store.folder.appendingPathComponent("notebooks/Bank check", isDirectory: true)
        if FileManager.default.fileExists(atPath: nb.path) { try? FileManager.default.removeItem(at: nb); store.reload() }
    }

    /// With the sample clients the hub's answers about the Community are samples too (NexusCore ClientsSample): nothing reaches a network.
    static var clientsHub: Bool { ProcessInfo.processInfo.arguments.contains("-NexusTestClients") }
    @MainActor private static var clientsHubAsked = false
    /// `-NexusTestHubAway`: the G14 can't be reached the first time.
    @MainActor static func clientsHubAnswer(_ route: String, who: String? = nil) throws -> JSONValue {
        if !clientsHubAsked, ProcessInfo.processInfo.arguments.contains("-NexusTestHubAway") {
            clientsHubAsked = true
            throw HubAsk.Failure(kind: "unreachable", words: "away")
        }
        return ClientsSample.hub(route, who: who, now: Date())
    }

    /// `-NexusTestClients` (UITests/ClientsTests): sample data, with an invented client as the laptop writes one (NexusCore ClientsSample):
    /// Northgate, its two people, their talk, requests and updates, and the marked picture one of them sent.
    static func clients(_ store: NexusStore) {
        if !store.snapshot.isDataFolder { store.makeSample() }
        let fm = FileManager.default
        let now = Date()
        try? fm.removeItem(at: store.folder.appendingPathComponent(Clients.folder))
        UserDefaults.standard.removeObject(forKey: "clients-typing")
        #if targetEnvironment(simulator)
        ClientPresses.shared.reset()
        #endif
        // `-NexusTestClientsBuilds`: two co-developers, and what they built
        let builds = ProcessInfo.processInfo.arguments.contains("-NexusTestClientsBuilds")
        var files: [String: String] = ClientsSample.files(now: now, builds: builds)
        // `-NexusTestClientsBoard`: Nexus Community too, a client with a board
        if ProcessInfo.processInfo.arguments.contains("-NexusTestClientsBoard") {
            files.merge(ClientsSample.boardFiles(now: now)) { a, _ in a }
        }
        // `-NexusTestClientsTry`: a try-out in each state and the map of the app
        if ProcessInfo.processInfo.arguments.contains("-NexusTestClientsTry") {
            files.merge(ClientsSample.tryoutFiles(now: now)) { _, b in b }
        }
        // Northgate's own project; `-NexusTestClientsNoProject`: none yet
        try? fm.removeItem(at: store.folder.appendingPathComponent("projects/" + ClientsSample.client))
        if !ProcessInfo.processInfo.arguments.contains("-NexusTestClientsNoProject"), !ProcessInfo.processInfo.arguments.contains("-NexusTestClientsApp") {
            files.merge(ClientsSample.project(today: store.today)) { a, _ in a }
        }
        // `-NexusTestClientsReady`: the version that is ready, alone
        if ProcessInfo.processInfo.arguments.contains("-NexusTestClientsReady") {
            let ready = "\(Clients.folder)/\(ClientsSample.client)/ready.json"
            files[ready] = ClientsSample.appFiles(now: now, today: store.today, tomorrow: store.today)[ready]
        }
        // `-NexusTestClientsApp`: a version that is ready, Northgate's project with two tasks, and an app with eight people
        if ProcessInfo.processInfo.arguments.contains("-NexusTestClientsApp") {
            files.merge(ClientsSample.appFiles(now: now, today: store.today, tomorrow: Days.add(store.today, 1))) { _, b in b }
        }
        for (path, text) in files {
            let url = store.folder.appendingPathComponent(path)
            try? fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? Data(text.utf8).write(to: url)
        }
        let size = CGSize(width: 900, height: 520)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let png = UIGraphicsImageRenderer(size: size, format: format).pngData { ctx in
            UIColor.white.setFill()
            ctx.fill(CGRect(origin: .zero, size: size))
            func words(_ s: String, _ x: CGFloat, _ y: CGFloat, _ font: UIFont, _ color: UIColor = .black) {
                (s as NSString).draw(at: CGPoint(x: x, y: y), withAttributes: [.font: font, .foregroundColor: color])
            }
            words("Orders", 40, 30, .boldSystemFont(ofSize: 34))
            let rows: [(String, String)] = [("Blue Hill Stores", "4,200"), ("Lakeview Chemist", "8,200"), ("Total", "31,950")]
            for (i, r) in rows.enumerated() {
                let y: CGFloat = 110 + CGFloat(i) * 90
                UIColor(white: i == 2 ? 0.88 : 0.95, alpha: 1).setFill()
                UIBezierPath(roundedRect: CGRect(x: 40, y: y, width: 820, height: 74), cornerRadius: 10).fill()
                words(r.0, 64, y + 22, .systemFont(ofSize: 24))
                words(r.1, 730, y + 22, .boldSystemFont(ofSize: 24))
            }
            UIColor.systemRed.setStroke()
            let ring = UIBezierPath(ovalIn: CGRect(x: 700, y: 286, width: 150, height: 82))
            ring.lineWidth = 5
            ring.stroke()
            words("only my branch", 520, 400, .boldSystemFont(ofSize: 28), .systemRed)
        }
        for path in ClientsSample.pictures(now: now, builds: builds) {
            let url = store.folder.appendingPathComponent(path)
            try? fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? png.write(to: url)
        }
        SharedBackend.shared.changed(nil)
        store.reload()
    }

    /// `-NexusTestInboxSlip`: sample data, with a mail slip (from Mail, added 24 days ago) open in the Inbox. Earlier classes on the
    /// same simulator file, tick or sort away the sample's own (smpib3), so the hook puts it back, or adds one like it when it is
    /// gone (UITests/PlanHelpersPadTests.testInboxFromAndAge; docs/ci-lessons.md, Dec 11).
    static func inboxSlip(_ store: NexusStore) {
        if !store.snapshot.isDataFolder { store.makeSample() }
        if let t = store.task("smpib3") {
            if t.workstream != nil { store.moveTask(t, to: nil) }
            if let t = store.task("smpib3"), t.done { store.toggleDone(t) }
        } else if !store.snapshot.tasks.values.contains(where: { $0.workstream == nil && !$0.done && $0.email == "gmail/test-slip" }),
                  let id = store.add(title: "Sign the trip permission slip", workstream: nil) {
            let set: JSONValue = .object([("email", .string("gmail/test-slip")), ("added", .string(Days.add(store.today, -24)))])
            SharedBackend.shared.changed(nil)
            _ = try? SharedBackend.shared.call("taskEdit", [("id", .string(id)), ("set", set)], folder: store.folder)
            store.reload()
        }
        store.toast = nil
    }

    /// `-NexusTestEcon`: sample data, then Economics HL set up as the laptop's "Set up Economics study" does (its questions, terms,
    /// examples and evaluation, by the shared backend's econSetup), and Schoology grades for it (UITests/EconTests, EconPhoneTests).
    /// The drafts, marked pieces and diagram tries an earlier run left are taken away, so every run starts fresh.
    static func economics(_ store: NexusStore) {
        if !store.snapshot.isDataFolder { store.makeSample() }
        UserDefaults.standard.removeObject(forKey: "nexus.econ.ch") // and on every chapter
        UserDefaults.standard.removeObject(forKey: "nexus.econ.tab") // opens on Paper 1, whichever tab the last run ended on
        let p = "classes/economics-hl", root = store.folder
        try? FolderAccess.write(root.appendingPathComponent(p + "/workstream.yaml"), "id: economics-hl\nname: Economics HL\ncolor: amber\nstatus: active\n")
        if !FileManager.default.fileExists(atPath: root.appendingPathComponent(p + "/tasks.yaml").path) {
            try? FolderAccess.write(root.appendingPathComponent(p + "/tasks.yaml"), "tasks:\n  - {id: ec1, title: Paper 1 practice, due: 2026-12-10}\n")
        }
        for d in ["study/econ/drafts", "study/econ/essays", "study/econ/drawings", "study/econ/diagrams.yaml", "study/econ/drills.yaml", "study/econ/habits.yaml"] {
            try? FileManager.default.removeItem(at: root.appendingPathComponent(p + "/" + d))
        }
        try? FolderAccess.write(root.appendingPathComponent(p + "/grades/grades.yaml"), """
        # Economics' grades from Schoology. notes and files are yours.
        courses:
          - id: 8476154160
            name: Econ 12 HL
            year: 12
            grade: 6
            periods:
              - name: Semester 1
                grade: 87%
                items:
                  - id: "901"
                    title: Unit 3 test (macro)
                    category: Summative
                    due: 2026-11-14
                    score: 6
                    max: 7
                    grade: "6"
                    comment: Strong diagrams; the evaluation needs a judgement at the end.
                  - id: "902"
                    title: Paper 1 practice essay
                    category: Formative
                    due: 2026-11-28
                    score: 19
                    max: 25

        """)
        store.reload()
        SharedBackend.shared.changed(nil)
        _ = try? SharedBackend.shared.call("econSetup", [("id", .string("economics-hl"))], folder: root)
        // the oil shock example's explainer video, where the laptop keeps it (Watch the video on its row)
        try? FileManager.default.createDirectory(at: root.appendingPathComponent(p + "/study/learn/clips"), withIntermediateDirectories: true)
        if let clip = Data(base64Encoded: schoolDayClip) { try? clip.write(to: root.appendingPathComponent(p + "/study/learn/clips/example-core-oil-shock-india-2026.mp4")) }
        store.reload()
    }

    /// `-NexusTestPhysics`: sample data, then Physics HL's Paper 1 as the laptop's physics.mjs test has it (UITests/PhysicsTests,
    /// PhysicsPhoneTests): units A.1, A.2 and A.5 (not yet), a textbook with three keyed A.1 MCQs, one keyed and one unkeyed A.2 MCQ
    /// and an A.2 1B question, all on one sample page, with the book's answers at the foot. No answers yet: physics-paper1.yaml is
    /// taken away at each launch, so every run starts fresh.
    static func physicsPaper1(_ store: NexusStore) {
        if !store.snapshot.isDataFolder { store.makeSample() }
        let p = "classes/physics-hl", book = p + "/files/Textbooks/Physics MCQ book.pdf"
        // SampleFolder.pdf: 18 pt title at 770, then a line every 26 pt on an 842 pt page, so line n's top is at (58 + 26n) / 842
        func y(_ line: Int) -> String { String(format: "%.4f", Double(58 + 26 * line) / 842) }
        func q(_ unit: String, _ from: Int, _ to: Int, _ extra: String = "") -> String {
            #"{"topics":["\#(unit)"],"type":"mcq","marks":1,"level":"SL","paper":"1A","from":{"page":0,"y":\#(y(from))},"to":{"page":0,"y":\#(y(to))},"ms":{"page":0,"y":\#(y(14))}\#(extra)}"#
        }
        try? FolderAccess.write(store.folder.appendingPathComponent(p + "/study/units.yaml"), """
        units:
          - {code: A.1, title: Kinematics, status: done}
          - {code: A.2, title: Forces and momentum, status: done}
          - {code: A.5, title: Galilean and special relativity, status: not-yet}

        """)
        try? FolderAccess.writeData(store.folder.appendingPathComponent(book), SampleFolder.pdf([
            "A.1 Kinematics and A.2 Forces",
            "1. A ball is thrown straight up. At the top its acceleration is", "A. zero", "B. 9.8 m s-2 downwards", "C. 9.8 m s-2 upwards", "D. changing direction",
            "2. A car goes 100 m in 5 s from rest at constant acceleration. Its acceleration is", "A. 4 m s-2   B. 20 m s-2   C. 2 m s-2   D. 8 m s-2",
            "3. Which is a vector?   A. momentum   B. energy   C. power   D. mass",
            "4. The unit of impulse is   A. N s   B. N m   C. J s   D. kg m-1",
            "5. Which is conserved in an inelastic collision?   A. momentum   B. kinetic energy   C. speed   D. none",
            "1B. A trolley rolls down a ramp. The table shows its distance and time. Plot a graph and find the acceleration [4]",
            "", "Answers: A.1 MCQ 1 B, 2 A, 3 A; A.2 MCQ 1 A, 2 A",
        ]))
        try? FolderAccess.writeData(store.folder.appendingPathComponent(p + "/files/IB physics data booklet.pdf"), SampleFolder.pdf([
            "Physics data booklet", "Fundamental constants: g = 9.81 m s-2, c = 3.00 x 10^8 m s-1", "A.1 Kinematics: s = ut + at^2 / 2, v^2 = u^2 + 2as",
        ]))
        try? FolderAccess.write(store.folder.appendingPathComponent(p + "/study/questions.yaml"), """
        papers:
          \(JSONValue.string(book).text):
            facts: {"kind":"textbook"}
            questions:
              "A.1 MCQ 1": \(q("A.1", 1, 6, #","answer":"B""#))
              "A.1 MCQ 2": \(q("A.1", 6, 8, #","answer":"A""#))
              "A.1 MCQ 3": \(q("A.1", 8, 9, #","answer":"A""#))
              "A.2 MCQ 1": \(q("A.2", 9, 10, #","answer":"A""#))
              "A.2 MCQ 2": \(q("A.2", 10, 11))
              "A.2 P1B 1": {"topics":["A.2"],"type":"data","marks":4,"paper":"1B","from":{"page":0,"y":\(y(11))},"to":{"page":0,"y":\(y(12))}}

        """)
        let answers = store.folder.appendingPathComponent(p + "/study/physics-paper1.yaml")
        try? FileManager.default.removeItem(at: answers)
        // `-NexusTestPhysicsWrong`: two answered wrong, one due again and one back in two days, and one right (UITests/PhysicsMistakesTests)
        if ProcessInfo.processInfo.arguments.contains("-NexusTestPhysicsWrong") {
            func a(_ q: String, _ picked: String, _ right: Bool, _ at: Int, _ redo: Int?) -> String {
                let back: String = redo.map { ",\"redo\":\"\(Days.add(store.today, $0))\",\"step\":0" } ?? ""
                return "  \(JSONValue.string(book + "#" + q).text): {\"picked\":\"\(picked)\",\"right\":\(right),\"at\":\"\(Days.add(store.today, at))\"\(back)}\n"
            }
            let rows: String = a("A.1 MCQ 1", "A", false, -5, -3) + a("A.2 MCQ 1", "B", false, 0, 2) + a("A.1 MCQ 2", "A", true, -1, nil)
            try? FolderAccess.write(answers, "answers:\n" + rows)
        }
        SharedBackend.shared.changed([p + "/study/physics-paper1.yaml", p + "/study/questions.yaml", p + "/study/units.yaml"])
        store.reload()
    }

    /// `-NexusTestFelt`: Chemistry HL's Paper 2 sat two days ago, gone badly, with R3.1 felt hard ("How did it go?"), so the
    /// mastery map marks R3.1 felt hard (UITests/BankTests testMasteryMarksAUnitThatFeltHard; nexus mastery.rs felt)
    static func feltHard(_ store: NexusStore) {
        if !store.snapshot.isDataFolder { store.makeSample() }
        let folder = store.folder
        let day = Days.add(store.today, -2)
        guard let set = try? SharedBackend.shared.call("examSet", [("subject", .string("chemistry-hl")), ("date", .string(day)), ("paper", .string("Paper 2")), ("new", .bool(true))], folder: folder),
              let id = set["id"]?.string else { return }
        _ = try? SharedBackend.shared.call("examSat", [("id", .string(id)), ("felt", .string("badly")), ("hard", .array([.string("R3.1 Proton transfer reactions")]))], folder: folder)
        store.reload()
    }

    /// `-NexusTestNoExams`: sample data with no exam set, so Exams asks to place them; `-NexusTestExams`: every subject's paper set, 40
    /// days on and later, a day or two apart (UITests/ExamsLayoutTests). An earlier run's exams go first.
    static func exams(_ store: NexusStore, set: Bool) {
        if !store.snapshot.isDataFolder { store.makeSample() }
        let folder = store.folder, b = SharedBackend.shared
        b.changed(nil)
        for t in store.snapshot.tasks.values where t.tags.contains("exam") && !t.done {
            _ = try? b.call("examClear", [("id", .string(t.id))], folder: folder)
        }
        if set {
            let v = try? b.call("exams", [], folder: folder)
            for (i, s) in (v?["subjects"]?.array ?? []).enumerated() {
                guard let id = s["id"]?.string else { continue }
                let day = Days.add(store.today, 40 + i * 5)
                _ = try? b.call("examSet", [("subject", .string(id)), ("date", .string(day)), ("time", .string("13:00")), ("paper", .string("Paper 1"))], folder: folder)
                guard i == 0 else { continue }
                if ProcessInfo.processInfo.arguments.contains("-NexusTestExamsSat") { paperSat(id, folder) }
                _ = try? b.call("examSet", [("subject", .string(id)), ("date", .string(Days.add(day, 2))), ("time", .string("09:00")), ("paper", .string("Paper 2")), ("new", .bool(true))], folder: folder)
            }
        }
        store.reload()
    }

    /// `-NexusTestExamsSat` too: the first subject sat a paper three weeks ago, with how it went, a line on it and its score
    private static func paperSat(_ subject: String, _ folder: URL) {
        let b = SharedBackend.shared
        let day = Days.add(Days.today(), -21)
        guard let set = try? b.call("examSet", [("subject", .string(subject)), ("date", .string(day)), ("paper", .string("Mock paper")), ("new", .bool(true))], folder: folder),
              let id = set["id"]?.string else { return }
        _ = try? b.call("examSat", [("id", .string(id)), ("felt", .string("okay")), ("note", .string("Ran out of time on the last question."))], folder: folder)
        _ = try? b.call("examScore", [("id", .string(id)), ("score", .string("61/90"))], folder: folder)
    }

    /// `-NexusTestBankDemo`: sample data, then three made-up mock papers in Chemistry HL's bank, sorted, with a few marks from the last
    /// days (nexus desktop/tools/bank-demo.mjs made them): real pages with graphs, stems, letters and markschemes for the practice
    /// sets (UITests/PracticeSetTests). They come from the UI tests' own bundle (UITests/BankDemo, its path in NEXUS_TEST_FILES).
    static func bankDemo(_ store: NexusStore) {
        if !store.snapshot.isDataFolder { store.makeSample() }
        guard let from = ProcessInfo.processInfo.environment["NEXUS_TEST_FILES"].map({ URL(fileURLWithPath: $0, isDirectory: true) }) else { return }
        let chem = "classes/chemistry-hl", sheets = chem + "/files/Sheets/09 Multi-Topic Papers/"
        let papers: [(file: String, name: String)] = [
            ("mock-1a", "Mock 1 Paper 1A — HL MCQ, 16 mk, 24 min [2025]/Mock 1 Paper 1A"),
            ("mock-1b", "Mock 1 Paper 1B — HL data questions, 15 mk, 25 min [2025]/Mock 1 Paper 1B"),
            ("mock-2", "Mock 1 Paper 2 — HL structured, 35 mk, 50 min [2025]/Mock 1 Paper 2"),
        ]
        for p in papers {
            for (tail, named) in [("", ""), ("-ms", " MS")] {
                guard let data = try? Data(contentsOf: from.appendingPathComponent(p.file + tail + ".pdf")) else { continue }
                try? FolderAccess.writeData(store.folder.appendingPathComponent(sheets + p.name + named + ".pdf"), data)
            }
        }
        // the papers were made on Dec 21 2026: their marks move with today, so the last two weeks have them
        let off = Days.between("2026-12-21", Days.today())
        for name in ["questions.yaml", "question-marks.yaml"] {
            guard var text = try? String(contentsOf: from.appendingPathComponent(name), encoding: .utf8) else { continue }
            text = text.replacingOccurrences(of: "\"classes/chemistry/", with: "\"classes/chemistry-hl/")
            if name == "question-marks.yaml" {
                let days: [String] = (0...14).map { Days.add("2026-12-21", -$0) }
                for d in off > 0 ? days : days.reversed() { text = text.replacingOccurrences(of: "\"at\":\"\(d)\"", with: "\"at\":\"\(Days.add(d, off))\"") }
            }
            try? FolderAccess.write(store.folder.appendingPathComponent(chem + "/study/" + name), text)
        }
        try? FolderAccess.writeData(store.folder.appendingPathComponent(chem + "/files/IB chemistry data booklet.pdf"), SampleFolder.pdf([
            "Chemistry data booklet", "1. Equations: PV = nRT", "2. Physical constants: R = 8.31 J K-1 mol-1", "9. Periodic table: H 1.01, Fe 55.85, Mn 54.94",
        ]))
        if ProcessInfo.processInfo.arguments.contains("-NexusTestBankMany") { moreBankPapers(store, chem) }
        store.reload()
    }

    /// `-NexusTestBank`: sample data, then Chemistry HL's question bank as the laptop leaves it (UITests/BankTests, BankPhoneTests): three
    /// sample papers sorted (`study/questions.yaml`, written fresh at each launch; the Energetics test's question 2 a repeat of the
    /// Atomic structure test's, as bank sort's repeats write it), a mark, Review later, a pin and a bookmark
    /// (`study/question-marks.yaml`), and the Acids paper's board in a notebook filed under the subject (notebook.json), with
    /// writing under question 2. The notebook is "Bank check", never a "Chemistry" one (SidebarTreeTests expects none at the top).
    static func questionBank(_ store: NexusStore) {
        if !store.snapshot.isDataFolder { store.makeSample() }
        let chem = "classes/chemistry-hl", sheets = chem + "/files/Sheets"
        let acids = sheets + "/08 Reactivity 3 — Acids and bases/Acids — Paper 2 structured, 40 mk [2025]/Acids paper 2.pdf"
        let atomic = sheets + "/01 Structure 1 — Models of matter/Mole & Atomic Structure — HL test, 40 mk, 60 min [pre-2025]/Atomic structure test.pdf"
        let energetics = sheets + "/05 Reactivity 1 — Energetics/Energetics — HL test, 30 mk, no MS [2025]/Energetics test.pdf"
        func j(_ s: String) -> String { JSONValue.string(s).text }
        // where the sample PDFs' lines are (SampleFolder.pdf: 18 pt title at 770, then a line every 26 pt on a 842 pt page)
        let one = #"{"page":0,"y":0.1057}"#, two = #"{"page":0,"y":0.1366}"#, end = #"{"page":0,"y":1.0}"#
        let questions = """
        # Written by Nexus (Study › Question bank): each question of your papers, sorted once per paper.
        # facts = the paper's year, session, paper and level; questions = the sort (by the decision model or Claude, with how sure);
        # mine = what you changed by hand, which a new sort never overwrites.
        papers:
          \(j(acids)):
            facts: {"year":2025,"session":"May","paper":"2","level":"HL","sorted":"2026-11-22","by":"decider+claude"}
            questions:
              "1": {"topics":["R3.1"],"type":"short","difficulty":3.0,"marks":1,"command":"calculate","sure":0.93,"by":"decider","from":\(one),"to":\(two)}
              "2": {"topics":["R3.1"],"type":"structured","difficulty":5.5,"marks":2,"command":"explain","by":"claude","model":{"topics":["R3.2"],"sure":0.41},"from":\(two),"to":\(end)}
          \(j(atomic)):
            facts: {"year":2023,"session":"November","paper":"2","level":"HL","sorted":"2026-11-21","by":"decider"}
            questions:
              "1": {"topics":["S1.4"],"type":"short","difficulty":2.0,"marks":2,"command":"calculate","sure":0.97,"by":"decider","from":\(one),"to":\(two)}
              "2": {"topics":["S1.3"],"type":"short","difficulty":4.0,"marks":1,"command":"state","sure":0.88,"by":"decider","from":\(two),"to":\(end)}
          \(j(energetics)):
            facts: {"level":"HL","sorted":"2026-11-22","by":"decider"}
            questions:
              "1": {"topics":["R1.1"],"type":"short","difficulty":3.5,"marks":2,"command":"define","sure":0.9,"by":"decider","from":\(one),"to":\(two)}
              "2": {"topics":["R1.2"],"type":"data","difficulty":7.0,"marks":4,"command":"draw","by":"repeat","same":{"paper":\(j(atomic)),"q":"2"},"from":\(two),"to":\(end)}
            mine:
              "2": {"type":"structured"}

        """
        let marks = """
        # Written by Nexus (Study › Question bank): your marks on questions ("<paper>#<question>": done, hard or review),
        # the sheets you pinned as Working on, and where you stopped on each (bookmarks). One line each.
        marks:
          \(j(atomic + "#1")): {"mark":"done","at":"\(Days.add(Days.today(), -1))"}
          \(j(energetics + "#2")): {"mark":"review","at":"\(Days.today())"}
        pins:
          \(j(acids)): "\(Days.today())"
        bookmarks:
          \(j(acids)): "2"

        """
        // the subjects' data booklets (the question page's and the board's Data booklet): chemistry's, physics' and maths' formula
        // booklet (a maths subject as his, named as his is)
        try? FolderAccess.write(store.folder.appendingPathComponent("classes/math-aa-hl/workstream.yaml"), "id: math-aa-hl\nname: Math AA HL\ncolor: violet\nstatus: active\n")
        try? FolderAccess.writeData(store.folder.appendingPathComponent("classes/math-aa-hl/files/ib-math-aa-formula-booklet-v1.3.pdf"), SampleFolder.pdf([
            "Mathematics: analysis and approaches formula booklet", "SL 1.2 Arithmetic sequences: u_n = u_1 + (n - 1)d", "SL 2.6 Quadratic formula: x = (-b +- sqrt(b^2 - 4ac)) / 2a",
        ]))
        store.reload()
        try? FolderAccess.writeData(store.folder.appendingPathComponent(chem + "/files/IB chemistry data booklet.pdf"), SampleFolder.pdf([
            "Chemistry data booklet", "1. Equations: PV = nRT", "2. Physical constants: R = 8.31 J K-1 mol-1", "9. Periodic table: H 1.01, Fe 55.85, Mn 54.94",
        ]))
        try? FolderAccess.writeData(store.folder.appendingPathComponent("classes/physics-hl/files/IB physics data booklet.pdf"), SampleFolder.pdf([
            "Physics data booklet", "Fundamental constants: g = 9.81 m s-2, c = 3.00 x 10^8 m s-1", "A.1 Kinematics: s = ut + at^2 / 2, v^2 = u^2 + 2as",
        ]))
        try? FolderAccess.write(store.folder.appendingPathComponent(chem + "/study/questions.yaml"), questions)
        try? FolderAccess.write(store.folder.appendingPathComponent(chem + "/study/question-marks.yaml"), marks)
        // a view saved on the laptop, of its Table look: one type of question, the hardest first; and every test starts on the cards
        try? FolderAccess.write(store.folder.appendingPathComponent(BankViews.path), #"""
        {"format": "nexus-views/1", "views": [{"id": "my-structured", "name": "Structured ones", "sort": [{"col": "difficulty", "dir": "desc"}], "cols": ["q", "unit", "difficulty", "marks"],
          "calc": {"marks": "sum"}, "layout": "table", "filter": {"join": "all", "rules": [{"col": "bank:type", "op": "any", "v": ["structured"]}]}}]}

        """#)
        UserDefaults.standard.removeObject(forKey: "bank.look")
        // a paper not sorted yet and with no markscheme: Sort it and Write a markscheme run here (the check never taps them: no Claude)
        try? FolderAccess.writeData(store.folder.appendingPathComponent(sheets + "/06 Reactivity 2 — Kinetics/Kinetics — HL test, 30 mk [2025]/Kinetics test.pdf"), SampleFolder.pdf([
            "Kinetics HL test", "1. Define the rate of a reaction. [1]", "2. Explain why a catalyst increases the rate of a reaction. [2]",
        ]))
        // the Acids paper's board, as the laptop's Write on it makes it, with an answer written under question 2
        let nb = "notebooks/Bank check"
        let rel = nb + "/Papers/08 Reactivity 3 — Acids and bases/Acids paper 2.board"
        let board = store.folder.appendingPathComponent(rel, isDirectory: true)
        try? FolderAccess.write(store.folder.appendingPathComponent(nb + "/notebook.json"), #"{"format":"nexus-notebook/1","subject":"chemistry-hl"}"# + "\n")
        // `-NexusTestBankSpace`: room opened by Insert space inside question 2 (page 1 at 0.3, under its handwriting), so its picture
        // shows the room with the page unstretched (BoardExport.draw). The board is written again whenever that differs from what is
        // there, so the room never reaches the other bank tests on the same simulator.
        let room = ProcessInfo.processInfo.arguments.contains("-NexusTestBankSpace")
        let had = (try? BoardFiles.load(board))?.items.first { $0.id == "pdf1" }
        if let had, (had.json["space"] != nil) == room { store.didWrite(listChanged: true); return }
        try? FolderAccess.write(board.appendingPathComponent("board.json"), BoardFormat.boardJSON())
        var c = BoardContent()
        var fields: [(String, JSONValue)] = [
            ("src", .string(BoardLinks.rel(from: rel, to: acids))), ("w", .number(BoardFormat.pdfWidth)), ("gap", .number(BoardFormat.pdfGap)),
        ]
        if room, let space = try? JSONValue.parse(#"[{"page":1,"at":0.3,"gap":360}]"#) { fields.append(("space", space)) }
        c.items = [BoardItem(id: "pdf1", type: "pdf", x: 0, y: 0, fields: fields)]
        // three lines of handwriting under question 2 (page y 0.15 to 0.25 of an 820-wide page)
        for (k, y) in [205.0, 245.0, 285.0].enumerated() {
            var pts: [[Double]] = []
            for i in 0..<60 {
                let x = 90 + Double(i) * 7
                pts.append([x, y + sin(Double(i) * 0.9) * 9, 1, 0, Double.pi / 2, Double(i) * 0.01, 2.2, 2.2, 1])
            }
            c.strokes.append(BoardStroke(id: "bank\(k)", ink: "com.apple.ink.pen", color: "#1F3A93FF", points: pts))
        }
        _ = try? BoardFiles.save(c, to: board, write: { u, t in try FolderAccess.write(u, t) })
        store.boardsChanged(listChanged: true)
    }

    /// `-NexusTestMaths`: the question bank's sample (questionBank), then Math AA HL's study folder with one past Paper 1 sorted into
    /// the bank (six short questions, two long ones in parts) and its markscheme beside it, a practice paper made, sat and marked five
    /// days ago with question 3 short of full marks (so it is back to redo), and no drill rounds yet (UITests/MathsPrepTests). Written
    /// fresh at each launch.
    static func mathsPrep(_ store: NexusStore) {
        questionBank(store)
        let m = "classes/math-aa-hl"
        let paper = m + "/files/Sheets/Past papers/May 2024 — Paper 1 [2024]/May 2024 Paper 1.pdf"
        let ms = m + "/files/Sheets/Past papers/May 2024 — Paper 1 [2024]/May 2024 Paper 1 MS.pdf"
        // [key, unit, marks, line]: one line each on the sample PDF (SampleFolder.pdf: a line every 26 pt under an 18 pt title at 770)
        let qs: [(String, String, Int, String)] = [
            ("1", "1.2", 5, "1. An arithmetic sequence has u1 = 7 and u5 = 23. Find the sum of the first 20 terms. [5]"),
            ("2", "2.5", 6, "2. f(x) = 3x - 2 and g(x) = x^2 + 1. Find (g o f)(x) and solve f^-1(x) = 4. [6]"),
            ("3", "3.5", 5, "3. Find the exact value of sin(5pi/6) + cos(4pi/3). [5]"),
            ("4", "4.6", 6, "4. A and B are independent, P(A) = 0.4 and P(A u B) = 0.7. Find P(B). [6]"),
            ("5", "5.6", 7, "5. Differentiate y = x^2 e^(3x) and find the tangent at x = 0. [7]"),
            ("6", "1.9", 6, "6. Find the coefficient of x^3 in (2 + x)^6. [6]"),
            ("7a", "5.11", 6, "7. (a) Show that the area between y = x^2 and y = 2x is 4/3. [6]"),
            ("7b", "5.12", 9, "(b) Find the volume when this region is rotated about the x-axis. [9]"),
            ("8a", "3.7", 7, "8. (a) Show that cos 2x = 1 - 2 sin^2 x and solve cos 2x = sin x. [7]"),
            ("8b", "3.8", 8, "(b) Sketch y = 2 cos 2x + 1 for 0 <= x <= pi, showing the intercepts. [8]"),
        ]
        func top(_ k: Int) -> Double { (Double(72 + 26 * k - 16) / 842 * 10000).rounded() / 10000 }
        func j(_ s: String) -> String { JSONValue.string(s).text }
        var lines = ""
        for (k, q) in qs.enumerated() {
            let from = #"{"page":0,"y":\#(top(k + 1))}"#, to = k + 1 < qs.count ? #"{"page":0,"y":\#(top(k + 2))}"# : #"{"page":0,"y":1.0}"#
            let type = q.0.count > 1 ? "structured" : "short"
            lines += "      \"\(q.0)\": {\"topics\":[\"\(q.1)\"],\"type\":\"\(type)\",\"marks\":\(q.2),\"difficulty\":\(3 + k % 5),\"gdc\":\"N\",\"by\":\"decider\",\"sure\":0.9,\"from\":\(from),\"to\":\(to)}\n"
        }
        let units = Set(qs.map(\.1)).sorted { $0.compare($1, options: .numeric) == .orderedAscending }
        let titles = ["1.2": "Arithmetic sequences", "1.9": "The binomial theorem", "2.5": "Composite and inverse functions", "3.5": "The unit circle",
                      "3.7": "Trigonometric identities", "3.8": "Trigonometric graphs", "4.6": "Probability", "5.6": "Differentiation rules",
                      "5.11": "Definite integrals and areas", "5.12": "Volumes of revolution"]
        let today = Days.today()
        let made = Days.add(today, -5), ended = Days.add(today, -4)
        let ms3 = qs[2], ms5 = qs[4]
        let sat = #"{"made":"\#(made)","title":"Quick set, no calculator","calc":"N","length":"short","topics":[],"marks":12,"minutes":15,"#
            + #""questions":[{"n":1,"section":"A","paper":\#(j(paper)),"key":"3","parts":["3"],"marks":\#(ms3.2),"guessed":false,"topics":["3.5"],"from":{"page":0,"y":\#(top(3))},"to":{"page":0,"y":\#(top(4))}},"#
            + #"{"n":2,"section":"A","paper":\#(j(paper)),"key":"5","parts":["5"],"marks":\#(ms5.2),"guessed":false,"topics":["5.6"],"from":{"page":0,"y":\#(top(5))},"to":{"page":0,"y":\#(top(6))}}],"#
            + #""started":1700000000000,"running":null,"used":780,"ended":1700000780000,"endedDay":"\#(ended)","marked":{"1":{"got":3,"of":5},"2":{"got":7,"of":7}}}"#
        let files: [(String, String)] = [
            (m + "/study/study.yaml", "sheets: files/Sheets\n"),
            (m + "/study/units.yaml", "units:\n" + units.map { "  - {code: \"\($0)\", title: \"\(titles[$0] ?? $0)\"}\n" }.joined()),
            (m + "/study/questions.yaml", "papers:\n  \(j(paper)):\n    facts: {\"year\":2024,\"session\":\"May\",\"paper\":\"1\",\"level\":\"HL\",\"ibdp\":true}\n    questions:\n" + lines),
            (m + "/study/maths/papers.yaml", "# Written by Nexus (Study › Practice papers). One line each.\npapers:\n  \"\(made)-1\": \(sat)\nredos: {}\n"),
            (m + "/study/maths/drill.yaml", "rounds: {}\n"),
        ]
        for (rel, text) in files {
            let url = store.folder.appendingPathComponent(rel)
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? FolderAccess.write(url, text)
        }
        let sheet = store.folder.appendingPathComponent(paper).deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: sheet, withIntermediateDirectories: true)
        try? FolderAccess.writeData(store.folder.appendingPathComponent(paper), SampleFolder.pdf(["Mathematics AA HL Paper 1"] + qs.map(\.3)))
        let answers = qs.filter { !$0.0.hasSuffix("b") }.map { q -> String in
            let part = q.0.hasSuffix("a")
            return "\(part ? String(q.0.dropLast()) : q.0). \(part ? "(a) " : "")M1 A1 answer for question \(q.0) [\(q.2)]"
        }
        try? FolderAccess.writeData(store.folder.appendingPathComponent(ms), SampleFolder.pdf(["Markscheme"] + answers))
        store.reload()
        store.didWrite(listChanged: true)
    }

    /// `-NexusTestPerson`: sample data, then a People group (kind person) with Ms Lee, a counsellor: one session note and a decision
    /// in her notes (UITests/WorkstreamsAndPlannerTests: Sessions and Decisions on a person's page; PersonDatesTests, in dark).
    static func person(_ store: NexusStore) {
        if ProcessInfo.processInfo.arguments.contains("-NexusTestDark") {
            for case let scene as UIWindowScene in UIApplication.shared.connectedScenes { scene.windows.forEach { $0.overrideUserInterfaceStyle = .dark } }
        }
        if !store.snapshot.isDataFolder { store.makeSample() }
        guard store.workstream("ms-lee") == nil else { return }
        let files: [(String, String)] = [
            ("people/group.yaml", "label: People\nkind: person\n"),
            ("people/ms-lee/workstream.yaml", "id: ms-lee\nname: Ms Lee\nrole: counsellor\ncadence: every two weeks\nstatus: active\n"),
            ("people/ms-lee/\(Days.add(store.today, -9)) College list.md", WorkstreamText.sessionTemplate + "\nTrimmed to twelve schools.\n"),
            ("people/ms-lee/notes.md", "# Ms Lee\n\n## Decisions\n\n- \(Days.add(store.today, -9)) Apply ED to Columbia, not Northwestern: the programme fits.\n"),
            // her Brain page (PersonOverview: Remember and the timeline's Log)
            ("brain/topics/Ms Lee.md", "---\nkind: person\naliases: [Counsellor]\n---\n\n# Ms Lee\n\nCollege counsellor. Wants drafts two days early.\n\n## Log\n\n- \(Days.add(store.today, -9)): Went through the college list\n"),
        ]
        for (rel, text) in files {
            let url = store.folder.appendingPathComponent(rel)
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? FolderAccess.write(url, text)
        }
        store.reload()
        // a task in the inbox waiting on her, named another way (PersonOverview: Waiting on Ms Lee)
        if let id = store.add(title: "Recommendation letter", workstream: nil), let t = store.task(id) {
            store.setWaiting(t, on: "Lee", since: Days.add(store.today, -3))
        }
        store.toast = nil
    }

    static func dayOrder(_ store: NexusStore) {
        if !store.snapshot.isDataFolder { store.makeSample() }
        let text = DayOrder.text([store.today: ["smpb", "smp8"]], today: store.today)
        try? FolderAccess.write(store.folder.appendingPathComponent(DayOrder.file), text)
        store.reload()
    }

    /// `-NexusTestLongPdf` (UITests/TutorPanelTests): a 30-page worksheet on a board in "Long PDF", opened at page 20, for the tutor's
    /// answer beside the page he is on (Dec 8: it wrote after the last page).
    static func longPdf(_ store: NexusStore) {
        if !store.snapshot.isDataFolder { store.makeSample() }
        let dir = "notebooks/Long PDF"
        let url = store.folder.appendingPathComponent(dir, isDirectory: true)
        // page 20's top: the printout at y 60, pages 820 wide (letter: 1061 tall), 24 apart
        let pageH = BoardFormat.pdfWidth * 792 / 612, top = 60 + 19 * (pageH + BoardFormat.pdfGap)
        let focus = CGRect(x: 60, y: top, width: BoardFormat.pdfWidth, height: 520)
        if let made = NotebookActions.names(in: url).first(where: { $0.hasSuffix(".board") }) {
            store.openBoard = .init(path: dir + "/" + made, focus: focus)
            return
        }
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        let page = CGRect(x: 0, y: 0, width: 612, height: 792)
        let data = UIGraphicsPDFRenderer(bounds: page).pdfData { ctx in
            for p in 1...30 {
                ctx.beginPage()
                let big: [NSAttributedString.Key: Any] = [.font: UIFont.boldSystemFont(ofSize: 20), .foregroundColor: UIColor.black]
                let body: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 13), .foregroundColor: UIColor.black]
                ("Question \(p)" as NSString).draw(at: CGPoint(x: 54, y: 54), withAttributes: big)
                ("Solve 2x + \(p) = \(p + 10) and show your working." as NSString).draw(at: CGPoint(x: 54, y: 92), withAttributes: body)
            }
        }
        try? NotebookActions().newBoard(pdfData: data, named: "Worksheet", in: dir, store)
        if let rel = store.openBoard?.path { store.openBoard = .init(path: rel, focus: focus) }
    }

    /// Three letter pages of small numbered lines and a fine grid, so a blurry or missing page shows at any zoom.
    static func finePrint() -> Data {
        let page = CGRect(x: 0, y: 0, width: 612, height: 792)
        return UIGraphicsPDFRenderer(bounds: page).pdfData { ctx in
            for p in 1...3 {
                ctx.beginPage()
                let cg = ctx.cgContext
                cg.setStrokeColor(UIColor(red: 0.2, green: 0.4, blue: 0.9, alpha: 0.35).cgColor)
                cg.setLineWidth(0.25)
                for x in stride(from: 36.0, through: 576, by: 6) { cg.move(to: CGPoint(x: x, y: 36)); cg.addLine(to: CGPoint(x: x, y: 756)) }
                for y in stride(from: 36.0, through: 756, by: 6) { cg.move(to: CGPoint(x: 36, y: y)); cg.addLine(to: CGPoint(x: 576, y: y)) }
                cg.strokePath()
                let title: [NSAttributedString.Key: Any] = [.font: UIFont.boldSystemFont(ofSize: 22), .foregroundColor: UIColor.black]
                ("Page \(p): zoom test" as NSString).draw(at: CGPoint(x: 48, y: 44), withAttributes: title)
                let small: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 5), .foregroundColor: UIColor.black]
                for line in 0..<110 {
                    let s = "Line \(line + 1) of page \(p). The quick brown fox jumps over the lazy dog; ΔH = −393.5 kJ mol⁻¹, 2H₂ + O₂ → 2H₂O."
                    (s as NSString).draw(at: CGPoint(x: 48, y: 80 + Double(line) * 6), withAttributes: small)
                }
            }
        }
    }

    /// `-NexusTestShareIn` (UITests/ShareInTests): as if Share to Nexus had handed over a photo and a link from Safari.
    static func shareInSample() -> ShareIn {
        let size = CGSize(width: 240, height: 160)
        let img: UIImage = UIGraphicsImageRenderer(size: size).image { ctx in
            UIColor.systemTeal.setFill()
            ctx.fill(CGRect(origin: .zero, size: size))
            UIColor.white.setFill()
            ctx.fill(CGRect(x: 20, y: 20, width: 200, height: 24))
            ctx.fill(CGRect(x: 20, y: 60, width: 150, height: 16))
        }
        let png: Data = img.pngData() ?? Data()
        let link: Data = Data("https://example.com/redox-notes".utf8)
        return ShareIn.stash([("Worksheet.png", "public.png", png), ("Redox notes.txt", "public.utf8-plain-text", link)])
    }

}
