import SwiftUI
import CoreSpotlight
import NexusCore

@main
struct NexusMobileApp: App {
    /// Read aloud in every edit menu (ReadAloudAnywhere.swift).
    @UIApplicationDelegateAdaptor(NexusAppDelegate.self) private var delegate
    // shared by every window, also reached by Siri and Shortcuts (AppServices); each window has its own NexusStore (WindowRoot)
    @State private var sync = AppServices.sync
    @State private var calendar = AppServices.calendar
    @State private var reminders = AppServices.reminders
    @State private var router = WindowRouter.shared
    /// The app as a whole (all its windows): sync runs while any window is in front.
    @Environment(\.scenePhase) private var phase

    init() {
        TestSpeed.start()
        // the kit's type (Gabarito and Onest), before the first window draws
        KitFonts.register()
        // the day start chosen in Settings, before anything works out today
        Days.loadDayStart()
        // Actions: what this device does goes in its own log (actions/ipad.jsonl or iphone.jsonl)
        SharedBackend.device = Device.isPhone ? "iphone" : "ipad"
        WebRender.warmUp()
        // Applications' Ask Claude opens the Claude chat on its own conversation, with what the page shows
        AppsData.askHandler = { looking, ctx in ClaudeChatSession.open(conversation: "apps", looking: looking, context: { ctx }) }
    }

    var body: some Scene {
        // one kind of window, opened plain or on a board ("Open in a new window"); on the iPad there can be several
        WindowGroup(for: WindowStart.self) { $start in
            WindowRoot(start: start)
                .stillInTests()
                .environment(sync)
                .environment(calendar)
                .environment(reminders)
                .environment(router)
                .tint(Theme.accent)
                // text that names no style of its own is the kit's body type
                .font(.nx(.body))
                // Normal or Compact (Kit/LayoutMode.swift), for every page and sheet
                .layoutSpacing()
        }
        .onChange(of: phase) { _, now in appPhase(now) }
        // iOS wakes the app now and then: sync once, read the folder, and give iOS the reminders again
        .backgroundTask(.appRefresh(ReminderCenter.refreshId)) { await refreshInBackground() }
    }

    @MainActor
    private func appPhase(_ now: ScenePhase) {
        HangWatch.note("app phase: \(now)")
        switch now {
        case .active:
            AppServices.start()
            AppServices.store.reloadIfChanged()
            // a timer started on another device, or while Nexus was closed, goes on the Lock Screen now (iOS starts one only in front)
            LiveActivities.refresh()
            calendar.refreshStatus()
            sync.becameActive()
            // this device's battery, for the laptop's Settings › Phone and iPad
            DeviceLinkService.shared.noteBattery()
            Task { await reminders.refreshStatus() }
        case .background:
            sync.enteredBackground()
            ReminderCenter.scheduleRefresh()
        default:
            break
        }
    }

    @MainActor
    private func refreshInBackground() async {
        ReminderCenter.scheduleRefresh()
        AppServices.start()
        await sync.backgroundCycle(AppServices.store)
        AppServices.store.reloadIfChanged()
        reminders.reschedule()
        // (worked out off the main thread now: wait for it before iOS puts the app away again)
        await reminders.settled()
        // a Live Activity already on the Lock Screen takes a timer started on the laptop now (iOS lets it be updated, not started, from here)
        LiveActivities.shared.apply()
    }
}

/// The app's services, made once. The windows get them through the environment; an App Intent (Siri, Shortcuts, the Action
/// button) runs in the same process and reaches them here. `store` is the shared store: sync, reminders and Spotlight follow it,
/// and each window's own store keeps in step with it (NexusStore's notices).
@MainActor
enum AppServices {
    static let store = NexusStore()
    static let sync = SyncService()
    static let calendar = CalendarStore()
    static let reminders = ReminderCenter()
    private static var started = false

    /// Wires them together once (the first window, or a launch straight into the background).
    static func start() {
        guard !started else { return }
        started = true
        HangWatch.shared.start(folder: store.folder)
        // the UI check's own freeze, to see that the watcher records one (UITests/PdfPickerTests)
        if ProcessInfo.processInfo.arguments.contains("-NexusTestStall") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 6) {
                HangWatch.note("test: stalling the main thread for 7 s")
                Thread.sleep(forTimeInterval: 7)
            }
        }
        sync.attach(store)
        reminders.attach(store, calendar)
        SpotlightIndex.update(store)
        WalletModel.shared.start()
        ShareIn.sweep()
        store.onReload = {
            reminders.reschedule()
            SpotlightIndex.update(store)
        }
    }
}

/// What a new window opens on: Today (each its own, so a second ask opens another), or a board (asking again brings that one forward).
enum WindowStart: Hashable, Codable {
    case plain(UUID)
    case board(String)
    /// a tab opened in a window of its own (its place, or a web page's address; NexusTabs.swift, Dec 15 2026)
    case screen(Screen)
    case web(String)

    /// A plain window asked for again gets a new id, so it is a new window.
    var fresh: WindowStart {
        if case .plain = self { return .plain(UUID()) }
        return self
    }
}

/// "Open in a new window" on a board's menu, where there can be several windows (the iPad; nothing on the iPhone).
/// There is no plain "New window" button: it was too easy to press by accident (Nov 12). A new window comes from the system:
/// hold the app's icon › New Window, or Show All Windows › +.
struct NewWindowButton: View {
    var start: WindowStart
    var label = "Open in a new window"
    @Environment(\.openWindow) private var openWindow
    @Environment(\.supportsMultipleWindows) private var multiple

    var body: some View {
        if multiple {
            Button { openWindow(value: start.fresh) } label: { Label(label, systemImage: "macwindow.badge.plus") }
        }
    }
}

/// Asks from outside a window (a tapped reminder, Siri's "New Nexus task") that one window should answer: the one in front last.
@MainActor
@Observable
final class WindowRouter {
    static let shared = WindowRouter()
    /// The window used last.
    var front: UUID?
    /// A task to open.
    var openTask: String?
    /// The add sheet is asked for.
    var addSheet = false
    /// Ideas is asked for (the "Add an idea" shortcut that opens the app), with the cursor in its add box.
    var ideas = false
    var focusIdeas = false
    /// The quick page is asked for (the Action button's "Open the Nexus quick page").
    var quick = false
    /// Go (the launch grid) is asked for (the Go control in Control Center or on the Action button, the "Open Nexus Go" shortcut).
    var go = false
    /// The Capture box is asked for on the camera (the "Capture anything in Nexus" shortcut).
    var photo = false
    /// Share to Nexus handed something over (ShareToNexusIntent): the sheet that asks where it goes.
    var shareIn: ShareIn?
    /// A `nexus://` link tapped inside the app (a task's From, an event's subject, "Open it" on a reply): opened as the system's
    /// links are (RootView.openLink), without a trip through the system.
    var link: URL?
    /// Words selected anywhere in Nexus to look up ("What Nexus has on …" in the edit menu): Go anywhere opens on them.
    var lookUp: String?
    /// Nexus Live asks for something (LiveSession): a place he named, the page before, or what is on screen now.
    var live: LiveAsk?
}

/// One window: its own store (its task panel, add sheet, Undo and open board), on the shared data folder.
struct WindowRoot: View {
    let start: WindowStart?
    @State private var store = NexusStore()

    var body: some View {
        // (a UI test's page of one part, in place of the app: TestHooks+Parts.swift)
        if let part = TestHooks.parts { PartPage(part) } else { window }
    }

    private var window: some View {
        RootView(start: start)
            .overlay(alignment: .topLeading) { DataInSign() }
            .environment(store)
            // calls (Messages): the ring card and the call panels over every screen, touchable only where they are; under the
            // status bar, where the ring card's buttons took no tap on an iPhone
            .overlay {
                if MessagesService.shared.setUp {
                    CallOverlay().ignoresSafeArea(.all, edges: [.horizontal, .bottom]).allowsHitTesting(CallState.shared.active)
                }
            }
    }
}

/// Where the sidebar can take you.
enum Screen: Hashable, Codable {
    case today, planner, calendar, tasks, someday, inbox, workstream(String), boards, boardSearch, settings, study, ideas, time
    /// Home (the laptop's first screen) and How Nexus works.
    case home, guide
    /// Files: a folder of the data folder ("" is the folder itself).
    case files(String)
    /// The Claude conversation as its own screen (the iPad also has it as a column beside any screen).
    case claude
    /// A notebook's page (its path in the data folder, "notebooks/Chem").
    case notebook(String)
    /// Applications (the tracker and Research), and a school's page by its workstream id.
    case applications, school(String)
    /// Recordings: meetings, classes and filmed classes, transcribed here and prepared by Claude for review.
    case recordings
    /// Drop: files sent between your devices through the hub (Drop/ at the data folder's top).
    case drop
    /// Mail: the laptop's Gmail through the hub (Sources/Mail).
    case mail
    /// YouTube: youtube.com with the video's transcript and description beside it, Snap onto a subject's Videos board (Sources/YouTube).
    case youtube
    /// Browser: the laptop's Nexus Browser lists here (class spaces and their pinned sites, bookmarks, Read later, highlights) and pages (Sources/Web).
    case browser
    /// Messages: end-to-end encrypted chats with friends on Nexus (Sources/Messages).
    case messages
    /// Study with friends: the study groups of Messages, a page of its own so the chat stands beside the room (Sources/Messages/StudyFriends.swift)
    case studyFriends
    /// Clients: everyone he builds an app for, what they say and asked for, and their versions (Sources/Clients; clients/)
    case clients
    /// a client's page on top of where he is, on the iPhone (from its project's page, and from the list of clients)
    case client(String)
    /// A subject's page (a workstream in the new look: its next tasks, notebooks, study and files), and its Study page.
    case subject(String), studyPage(String)
    /// A Spanish subject's Oral practice page (Today's From Study oral card).
    case oralPage(String)
    /// A subject's Study pages opened on top of it (by its workstream id): a theme's units, a unit, a question of the bank. Screens
    /// of their own so that they sit in the stack's path: pages a view pushed itself went whenever the split view looked at its
    /// stack again (stepping out of a subject in the sidebar, a board closing), so Back "went all the way back" (Dec 1 2026).
    case studyTheme(String, String), studyUnit(String, String), bankQuestion(String, String, String)
    /// A subject's question bank (one paper's questions, or every paper's), opened on top as those pages are (Dec 2 2026).
    case bank(String, String?)
    /// A practice set of a subject's question bank (its id), a page of the path too, so its board full screen closes back to it (Dec 22 2026)
    case bankSet(String, String)
    /// one paper of the question bank by itself: what stands at its list's side, where a slim iPad window has no side (BankPaperPage)
    case bankPaper(String, String)
    /// a test made from the question bank (its paper key), a page of the path as those are
    case bankTest(String, String)
    /// Study › Courses beyond IB, a page of the stack's path too, so Start can open the new subject's Study page on top of it (Dec 5 2026)
    case courses
    /// Courses › From Canvas: Canvas's assignments as tasks (Sources/Study/CanvasFeed.swift), a page of the path as Courses is (Dec 27 2026)
    case canvas
    /// Courses › From a syllabus: a university course made from its syllabus, checked first (Sources/Study/SyllabusView.swift, Dec 26 2026)
    case syllabus
    /// Exams: each subject's paper, day and time, the papers sat (the laptop's Exams panel; Study and Go anywhere open it)
    case exams
    /// Study walk: exam questions asked and answered aloud, AirPods in ("": every class, else the class it was opened from).
    case studyWalk(String)
    /// A page Exams opened: a subject's cram, mastery or mistakes, or All papers with no subject (ExamGoPage), a page of the path as those above
    case examPage(String, String)
    /// Habits: a few habits for a healthy day, streaks and goals, sleep beside the hours studied (Sources/Habits; backend habits.rs)
    case habits
    /// Sticky notes: the laptop's desktop sticky notes, one sticky/<id>.md each (Sources/Sticky; backend stickies.rs, Dec 21 2026)
    case stickyNotes
    /// 3D printer: the printer live as the laptop sees it, its camera live on the home network, the Print archive from its card
    /// (Sources/Printer/PrinterScreen.swift; nexus printer.rs + printercard.rs)
    case printer
    /// Smart home: his lights as a room, the speakers, what happens by itself, the printer's part (Sources/Screens/SmartHomeView.swift)
    case smartHome
    /// Wallet: passes, cards, IDs, passwords and keys, sealed (Sources/Wallet/WalletView.swift; nexus docs/wallet.md)
    case wallet
    /// Travel: money, a two-way translator with a camera, phrases to say or show (Sources/Travel/TravelView.swift)
    case travel
    /// Workshop: a page for each physical thing he builds; "" is its front, else a build's page by its project's id
    /// (Sources/Workshop; nexus workshop.rs)
    case workshop(String)
    /// History: every change in one place, what you did on any device, what each Claude did, each Nexus update, with Undo
    /// (Sources/Screens/ActionsView.swift; was Settings › Actions and Duet changes, Dec 10 2026)
    case history
    /// Money › What to do now: every money stream, its next step, captures to weigh (Sources/Money; backend money.rs)
    case money
    /// Money › What I pay for: every subscription and free trial (Sources/Money/PayingView.swift; backend paying.rs)
    case paying
    /// Money › Spending: everything he spent, by month and trip, and a receipt's photo read (Sources/Money/SpendingView.swift; backend spending.rs)
    case spending
    /// Money › Invoices: each quote and invoice and where it stands (Sources/Money/BillsSection.swift; backend bills.rs)
    case invoices
    /// Money › University, at the monthly budget (Sources/Money/UniversityView.swift; backend unimoney.rs)
    case budget
    /// My writing voice: how he writes, a part per tone, and writing in it (Sources/Writing/MyVoiceView.swift; backend writingvoice.rs)
    case voice
    /// Live reports: a sheet of monthly figures as a dashboard and a report of every month.
    case reports
    /// Studio: the films he keeps on his devices ("" is all of them), and one of them by its id (Sources/Studio).
    case studio(String)
    /// Research library: papers and sources for an IA, the EE or a paper, cited in APA, MLA or BibTeX (Sources/Study/LibraryView.swift;
    /// backend papers.rs, papers/library.json)
    case library
    /// Your tools: small tools Claude makes for him on his own data (Sources/MyTools; backend mytools.rs, Tools/): "" the place, else one tool
    case mytools(String)
    /// A class's Learn (Sources/Learn) at a place: "" the course map, "unit:<code>" a unit's lessons, a lesson's id (Go anywhere's lessons)
    case learn(String, String)
    /// Notifications: the focus mode and the modes, Claude's sweep and what Claude did on its own, with Undo (Sources/Notices)
    case notices
    /// Go: the iPhone's launch grid (Sources/Screens/PhoneLauncher.swift; nexus://go, the Go widget)
    case launcher
    /// The Second screen: the laptop's calm page for a device propped beside it (Sources/Screens/SecondScreenView.swift)
    case second
    /// The linked Brain (Sources/Ideas/BrainLinked.swift, BrainMap.swift): a hub's page by its key, a person's or topic's page by its
    /// name, and the map of everything linked, opened on a thing by its key ("" the whole of it)
    case brainHub(String), brainTopic(String), brainMap(String)
    /// the Brain's people, topics and hubs as a list (BrainRows.swift), where it has no room beside what was kept
    case brainList
    /// IAs: every Internal Assessment side by side, its feedback, words and dates (Sources/Screens/IAsView.swift)
    case ias
    /// The LaTeX editor on a project folder, a .tex or a .bib (Sources/Writing/LatexView.swift)
    case latex(String)
    /// Books: the shelf (Sources/Books/BooksView.swift), and a book in the reader: its .epub, a highlight's id or a place in it to open at
    case books, book(String, String?, String?)
    /// The card library: all the cards, one tag's, or those without a tag; a card by its id; a day's page by its day (Sources/Cards)
    case cards(CardsPlace), card(String), dayPage(String)
}

extension Screen {
    var isBook: Bool { if case .book = self { true } else { false } }
}

/// The shell: the sidebar on the left (where you go), the screen on the right, and the task panel, add sheet and undo bar over both.
struct RootView: View {
    var start: WindowStart? = nil
    @Environment(NexusStore.self) private var store
    @Environment(SyncService.self) private var sync
    @Environment(CalendarStore.self) private var calendar
    @Environment(ReminderCenter.self) private var reminders
    @Environment(WindowRouter.self) private var router
    /// This window's phase.
    /// compact: an iPhone on its side (PhoneSideways)
    @Environment(\.verticalSizeClass) private var tall
    @Environment(\.scenePhase) private var phase
    @State private var screen: Screen? = .today
    /// The iPad: the screens a link inside the screen opened on top of it (a subject's notebook, Today's study card, a school), so
    /// Back goes one step at a time; picking a place in the sidebar starts again from that place (Dec 1 2026).
    @State private var detailPath: [Screen] = []
    /// Changed to take the screen back to its first page (the sidebar's row picked again, also over pages a page pushed itself).
    @State private var detailRound = 0
    /// The pages that were open under the board showing (the stack goes while a board takes the column), for when it closes.
    @State private var pathUnderBoard: [Screen] = []
    /// The board takes the column (a moment after it opens, once the pages under it are taken back).
    @State private var boardShown = false
    /// Folded from the start when a board opens with the window: the split view kept its sidebar when it was folded in the same moment
    /// it first showed, over the board's name (Dec 25 2026, BoardRoundsTests)
    @State private var columns: NavigationSplitViewVisibility
    /// On the iPhone the sidebar and the screen are one stack: it opens on the screen (Today), with the sidebar one step back.
    @State private var compactColumn = NavigationSplitViewColumn.detail
    /// This window, for the asks that only one window should answer.
    @State private var windowId = UUID()
    /// The iPhone's tab bar: the tab, and each tab's stack.
    @State private var tab: PhoneTab = .today
    @State private var todayPath: [Screen] = []
    @State private var calendarPath: [Screen] = []
    @State private var studyPath: [Screen] = []
    @State private var subjectsPath: [Screen] = []
    @State private var morePath: [Screen] = []
    /// The screens before this one, for the swipe from the left edge and "go back" (SwipeBack.swift).
    @State private var way = SwipeWay()
    @State private var quickOpen = false
    /// This window has put back what was open last time, and a link that came before that (.onOpenURL).
    @State private var started = false
    @State private var linkAtStart: URL?
    /// The iPad's tabs (NexusTabs.swift, Dec 15 2026), and the tab whose place is being picked (its pages and board follow it).
    @State private var tabs = NavTabs()
    @State private var pendingTab: NavTab?
    /// the board that was open before this one (a Cmd+click leaves it in its tab)
    @State private var shownBoard: String?
    @Environment(\.openWindow) private var openWindow

    init(start: WindowStart? = nil) {
        self.start = start
        var board = false
        if case .board? = start { board = true } else if start == nil { board = LastBoard.kept() != nil }
        _columns = State(initialValue: board ? .detailOnly : .all)
    }

    var body: some View {
        @Bindable var store = store
        shell
        // solving a question full screen: no status bar on the iPad either (its board is in the split view's detail column)
        .statusBarHidden(store.openBoard?.solve == true || (Device.isPhone && BookQuiet.shared.on))
        .background {
            AppShortcutKeys(enabled: (store.openTaskId == nil || store.taskOpenAs.shown(roomBeside: store.sideRoom) == .side) && store.capture == nil && store.openBoard == nil && !store.goAnywhere && !store.sayIt && store.shareIn == nil,
                            canRun: canRunShortcut, perform: { CmdClickWatch.clear(); runShortcut($0) })
        }
        // an opened task over the page, or full screen (Open as, TaskOpen.swift); beside the screen it is TaskBeside in the detail
        .modifier(TaskOverPage())
        .sheet(item: $store.capture) { start in CaptureSheet(start: start) }
        // the one box (⌘K, the sidebar's magnifier, the iPhone's Go anywhere row): a place opens as if picked in the sidebar
        .sheet(isPresented: $store.goAnywhere) { GoAnywhereSheet(go: { pickScreen($0) }, run: { runShortcut($0) }) }
        .sheet(isPresented: $store.sayIt) { SayItSheet() }
        .sheet(item: $store.feedback) { start in FeedbackSheet(start: start) }
        .sheet(item: $store.shareIn) { share in ShareInSheet(share: share) }
        .sheet(item: $store.walletIn) { w in WalletAddSheet(start: w.start) }
        .sheet(isPresented: $store.shutDown) { EveningShutdownSheet() }
        .onChange(of: store.openBoard?.id) { old, now in
            if now != nil, CmdClickWatch.take() { boardInNewTab(hadBoard: old != nil) }
            shownBoard = store.openBoard?.path
            // the main window's board, remembered for a launch after iPadOS closed Nexus (LastBoard)
            if start == nil { LastBoard.remember(store.openBoard?.path) }
            // what is open here, for Continue on the laptop (Phone Link): only a board for now
            if let path = store.openBoard?.path {
                let title = ((path as NSString).lastPathComponent as NSString).deletingPathExtension
                DeviceLinkService.shared.sayHere(kind: "board", path: path, title: title)
            }
            NavTrace.note((now == nil ? "board closed" : "board open") + ", path \(detailPath.count), kept \(pathUnderBoard.count)")
            // the sidebar goes at once as a board opens, so the board is laid out once, at its own width, and opens straight at its
            // question (sliding it away made the board start at one width and fit the question to another while it was read, Dec 2
            // 2026: "it opens in full, then moves to the question, slow and laggy"); it slides back as the board closes
            if now == nil { withAnimation { columns = .all } } else { columns = .detailOnly }
            // The pages under a board: put aside while it is open, back when it closes. The split view's detail column keeps the
            // stack's pushed pages even when the board takes the stack's place, and they cover the board: the stack takes them back
            // first (while it still shows), then the board comes. Always, also with no pages in the path: pages a page pushed itself
            // (Study › Question bank › a question, Write on it) are not in it and cover the board just the same (Dec 2 2026).
            if old == nil, now != nil {
                // (pages still waiting to come back from the last board stay put aside)
                if !detailPath.isEmpty { pathUnderBoard = detailPath }
                var quiet = Transaction()
                quiet.disablesAnimations = true
                // a new stack too: the column let go of its pushed pages only when the stack itself was new (toFirstPage)
                withTransaction(quiet) { detailPath = []; detailRound += 1 }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                    boardShown = store.openBoard != nil
                    NavTrace.note("board shown, path \(detailPath.count)")
                }
            }
            if now == nil {
                // the stack comes back and gives the pages back itself (restoreUnderBoard): a new stack empties its path as it
                // starts, so the pages are set a moment after it shows. The pages come back themselves, so the question bank's way
                // back to its question (returnTo, for pages that weren't in the path) is not wanted: it would open them twice.
                if !pathUnderBoard.isEmpty { BankLibrary.shared.returnTo = nil }
                boardShown = false
            }
        }
        .onChange(of: screen) { _, now in
            NavTrace.note("screen -> \(String(describing: now))")
            guard let now else { return }
            if !Device.isPhone && (ClaudeChatSession.shared.presented == "main" || LiveSession.shared.on) { ClaudeChatSession.shared.conversation("main").looking = lookingName(now) }
            // a tab picked: its own pages and board, not a fresh start
            if let t = pendingTab, t.screen == now { pendingTab = nil; applyTab(t); return }
            pendingTab = nil
            store.openBoard = nil
            detailPath = []
            pathUnderBoard = []
            // the iPhone has no selection: the screen goes to its tab, and the ask is cleared so the same one works again
            if Device.isPhone { showOnPhone(now); screen = nil }
        }
        .alert("Couldn't do that", isPresented: Binding(get: { store.problem != nil }, set: { if !$0 { store.problem = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(store.problem ?? "") }
        .timerCheckIn()
        .onChange(of: phase) { _, now in
            HangWatch.note("window phase: \(now)")
            // the tabs kept while the app is away, dropped as it comes back (NavTabs.Kept)
            if !Device.isPhone {
                if now == .active { NavTabs.forget() } else { tabs.keep(liveTab) }
            }
            if now == .active {
                router.front = windowId
                store.reloadIfChanged()
                answerRouter()
            }
        }
        // the Live Activity's links (nexus://task/<id>, nexus://recordings, nexus://snap; NexusLive), and the laptop's links to
        // places in Nexus (a board, a recording, an idea, a school, a subject; NexusCore NexusLinkTarget)
        // (as the app starts, a link waits until the tabs and the board of last time are back, or they came over the place it opened)
        .onOpenURL { url in if started || url.isFileURL { openLink(url) } else { linkAtStart = url } }
        // every email opens in Mail (Dec 21 2026): a Gmail link any screen opens (a task's From, a notice, Claude's memory, a chat's
        // link) goes to the conversation in Mail; anything else, and Gmail when Mail isn't set up, the system opens (MailLinks)
        .environment(\.openURL, OpenURLAction { url in WrittenOpen.open(url, store: store) ? .handled : .systemAction })
        // a Spotlight result: a task, a workstream or a board
        .onContinueUserActivity(CSSearchableItemActionType) { activity in
            guard let hit = SpotlightIndex.target(activity) else { return }
            let value = hit.value
            switch hit.kind {
            case "task": if store.task(value) != nil { store.openTaskId = value }
            case "ws": screen = .workstream(value)
            case "board": store.openBoard = .init(path: value)
            default: break
            }
        }
        // the reminders follow the calendars too (the files: AppServices.start)
        .onChange(of: calendar.version) { _, _ in reminders.reschedule() }
        .modifier(RouterAsks(router: router, answer: answerRouter))
        // the quick page (the Action button), over everything; recording shows its bar on every screen
        .fullScreenCover(isPresented: $quickOpen) { QuickPage(close: { quickOpen = false }).environment(store).recordingCovers(pill: false) }
        .recordingCovers(pill: !Device.isPhone && screen != .recordings)
        // the UI check's Spanish demo, with the folder (here, not in the sidebar: the iPhone shows its sidebar only under More)
        .task(id: store.snapshot.loadedAt) { SpanishDemo.prepare(store) }
        // and its English demo (an English workstream with quotes, feedback and a marked essay)
        .task(id: store.snapshot.loadedAt) { EnglishDemo.prepare(store) }
        // the school timetable (the data folder's timetable.json, every device's): its periods show with the calendars' events
        .task(id: store.snapshot.loadedAt) {
            let t = Timetable.parse(DataFolder.text(store.folder, Timetable.file))
            let subjects = store.snapshot.workstreams.values.filter { $0.folder.hasPrefix("classes/") }.map { (id: $0.id, name: $0.name) }
            var colors: [String: Color] = [:]
            for s in t?.slots ?? [] { if let id = WebLists.subjectOf(s.title, subjects) { colors[s.title] = store.color(workstream: id) } }
            AppServices.calendar.periodColors = colors
            AppServices.calendar.timetable = t
        }
        // people's birthdays and other yearly dates, on their pages: all-day rows in the Calendar
        .task(id: store.snapshot.loadedAt) {
            let asked = PersonDates.Files(store)
            let people = await Task.detached(priority: .utility) { asked.people() }.value
            if !Task.isCancelled { AppServices.calendar.people = people }
        }
        .task {
            AppServices.start()
            CardStore.shared.use(store)
            if router.front == nil { router.front = windowId }
            if case .board(let path)? = start { store.openBoard = .init(path: path) }
            else if case .screen(let s)? = start { screen = s }
            else if case .web(let url)? = start {
                if let u = URL(string: url) { BrowserModel.page(tabs.active).open(u) }
                screen = .browser
            }
            // the iPad's tabs as they were when iPadOS closed the app (Dec 17 2026), the one you were on with its pages and board
            else if start == nil, !Device.isPhone, let kept = NavTabs.claimKept() { bringBackTabs(kept) }
            else if start == nil, store.openBoard == nil, let path = LastBoard.toReopen(store.folder) { store.openBoard = .init(path: path) }
            // the board is gone (renamed or deleted on another device), or another tab came back: the sidebar as always
            if store.openBoard == nil, columns == .detailOnly { columns = .all }
            started = true
            answerRouter()
            if let url = linkAtStart {
                linkAtStart = nil
                openLink(url)
            }
            InkBoardMove.runIfNeeded(store)
            TestHooks.run(store)
            RecordingDemo.atStart(store)
            RecordingService.shared.resume()
            // papers from photos: how far Claude got, in Running now (Common/PaperJobsWatch.swift; a task of its own, not another
            // modifier on this long chain)
            let papers = Task { await PaperJobsWatch.run(store) }
            defer { papers.cancel() }
            // Another writer (sync, the Files app) can change the folder at any time: look every few seconds while open,
            // and tell the other stores (and sync) what changed.
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(3))
                if phase == .active, await store.lookForChanges() {
                    NotificationCenter.default.post(name: NexusStore.readAgain, object: store)
                    sync.wake()
                }
            }
        }
    }

    /// A page a chip opens, on top of what is showing.
    private func showPage(_ s: Screen) {
        // (on the iPhone a board covers the tabs: it closes first; else the page goes on the tab he is in, so Back comes back)
        if Device.isPhone { store.openBoard = nil }
        PagePushes.ask(s)
    }

    /// A `nexus://` link, from the system (the Live Activity, an alert, a link tapped in another app) or from inside the app
    /// (WindowRouter.link): a place in Nexus opens over whatever is showing, the task panel closing first.
    private func openLink(_ url: URL) {
        // a sound shared to Nexus (the Phone app's call recording from Notes › Share Audio, a voice memo): into Recordings
        if url.isFileURL {
            // a PDF opened in Nexus from another app (Files › Share › Nexus, Open in…): Nexus PDF, the file edited where it is
            if PdfOpen.isPDF(url) { NexusPdf.shared.open(url, root: store.folder, scoped: true); return }
            // a book handed over the same way: into Books, and open
            if BookPage.opens(url.lastPathComponent) {
                BookAdd.handed(url, store: store) { rel in
                    if Device.isPhone { screen = .book(rel, nil, nil) } else { PagePushes.ask(.book(rel, nil, nil)) }
                }
                return
            }
            // a pass or a picture from another app (Mail's boarding pass, a screenshot's Share): the same choices as Share to Nexus
            if let share = ShareIn.opened(url) { WindowRouter.shared.shareIn = share; return }
            guard SharedSound.isSound(url) else { return }
            store.openTaskId = nil
            screen = .recordings
            Task { if let path = await RecordingService.shared.importShared(url) { store.recordingOpen = path } }
            return
        }
        guard url.scheme == "nexus" else { return }
        let target = NexusLinkTarget.read(url.absoluteString)
        switch target {
        case .place?, nil: break
        default: store.openTaskId = nil
        }
        switch target {
        case .task(let id)?:
            if store.task(id) != nil { store.openTaskId = id }
            return
        case .board(let path, let x, let y)?:
            var focus: CGRect? = nil
            if let x, let y { focus = CGRect(x: x - 400, y: y - 300, width: 800, height: 600) }
            store.openBoard = .init(path: path, focus: focus)
            return
        case .recording(let path, let at)?:
            // the recording itself, at the moment the link names (Recordings takes it)
            store.recordingOpen = path
            store.recordingAt = at
            screen = .recordings
            return
        case .idea(let id)?:
            store.ideaFocus = id
            screen = .ideas
            return
        case .school(let id, _)?:
            if store.workstream(id) != nil { screen = .school(id) } else { screen = .applications }
            return
        case .subject(let id)?:
            guard let w = store.workstream(id) else { return }
            let kind: String? = store.snapshot.groups.first(where: { $0.id == w.group })?.kind
            // a class opens the page the sidebar and Subjects open (its old page has no Study, Notebooks or Files)
            if kind == "school" { screen = .school(id) } else if w.kind == "class" || w.kind == "person" { screen = .subject(id) } else { screen = .workstream(id) }
            return
        case .person(let who)?:
            // a birthday in the Calendar or its reminder: their People page, else their Brain page
            if let w = store.workstream(who) { screen = w.kind == "person" ? .subject(who) : .workstream(who) } else { showPage(.brainTopic(who)) }
            return
        case .project(let id)?:
            // someone wrote to a side project's mailbox (Queries): its page, on the overview that shows them
            guard store.workstream(id) != nil else { return }
            SubjectNav.shared.tabs[id] = .overview
            screen = .subject(id)
            return
        case .whatsapp?:
            store.toast = .init(message: "WhatsApp chats open in Nexus on the laptop.")
            return
        case .schoolMail?:
            store.toast = .init(message: "School mail opens in Nexus on the laptop.")
            return
        case .calendar(let day)?:
            // the event a task prepares for: the Calendar on its day (CalendarView takes the day)
            store.calendarDay = day
            screen = .calendar
            return
        case .card(let id)?:
            showPage(.card(id))
            return
        case .dayPage(let day)?:
            showPage(.dayPage(day))
            return
        case .design(let link)?:
            // a shared design or deck, over whatever is showing (Sources/Studio/StudioDesigns.swift)
            if let l = StudioRooms.pasted(link) { StudioDesignBox.open(.link(l)) }
            return
        case .file(let path)?:
            // a file it came from (inside the data folder only: NexusLinkTarget.inDataFolder): Files opens it, in its folder
            store.fileOpen = path
            screen = .files((path as NSString).deletingLastPathComponent)
            return
        default:
            break
        }
        // a place: what is open over the page goes first (a task beside the page stays, as when a place is picked in the sidebar;
        // sheets with words you haven't sent, Capture and Say it, stay up over the place)
        var place = false
        if let host = url.host, case .place? = Launcher.link(host) { place = true }
        let before = screen
        if place {
            pendingTab = nil
            quickOpen = false
            store.goAnywhere = false
            if store.taskOpenAs.shown(roomBeside: store.sideRoom) != .side { store.openTaskId = nil }
        }
        // the place already picked, under a board or pages opened from it: back to its first page, since `screen` doesn't change
        defer {
            if place, let now = screen, now == before {
                toFirstPage()
                if Device.isPhone { showOnPhone(now); screen = nil }
            }
        }
        switch url.host {
        case "task":
            let id = url.pathComponents.dropFirst().joined(separator: "/")
            if store.task(id) != nil { store.openTaskId = id }
        case "recordings": screen = .recordings
        case "today": screen = .today
        // the phone's ping for a timer started on the laptop (nexus devices.rs): opening Nexus puts it on the Lock Screen
        case "time": screen = .time
        // the Planner's and the Calendar's Lanes | Time | Agenda switch (PlanSwitch)
        case "planner": screen = .planner
        case "calendar": screen = .calendar
        // Snap on a recording's Live Activity: the camera (filming: this moment marked for a picture from the film)
        case "snap": RecordingService.shared.snap()
        // the laptop's alerts through ntfy (files in Drop), and your laptop's buttons (DeviceLinkService)
        case "drop": screen = .drop
        case "mail": screen = .mail
        case "youtube": screen = .youtube
        case "designs": StudioDesignBox.showList()
        case "habits": screen = .habits
        case "sticky", "stickies": screen = .stickyNotes
        case "printer": screen = .printer
        case "smarthome": screen = .smartHome
        case "wallet": screen = .wallet
        case "travel": screen = .travel
        case "workshop": screen = .workshop(url.pathComponents.dropFirst().joined(separator: "/"))
        case "notices": screen = .notices
        case "history", "actions": screen = .history
        case "money": screen = .money
        // the notice before a trial or a yearly plan charges
        case "paying": screen = .paying
        case "spending": screen = .spending
        case "invoices": screen = .invoices
        // the syllabus's review (Undo of Make the course, the open PDF's Make a course from it), over the pages opened from it
        case "syllabus": if Device.isPhone { screen = .syllabus } else { openOnTop(.syllabus) }
        // nexus://budget: the box for what he just spent
        case "budget": screen = .budget
        case "books": screen = .books
        case "voice": screen = .voice
        // Study walk; /start from Siri, Shortcuts or the Action button (StartStudyWalkIntent)
        case "studywalk":
            if url.lastPathComponent == "start" { StudyWalkPlace.shared.startAsked = true }
            screen = .studyWalk("")
        // Your tools, or one of them (the toast when Claude has made one)
        case "mytools": screen = .mytools(url.pathComponents.dropFirst().first ?? "")
        case "reports": screen = .reports
        case "studio":
            // nexus://studio, and nexus://studio/<id>: that film, on top of where he is
            let id = url.pathComponents.dropFirst().joined(separator: "/")
            if id.isEmpty || Device.isPhone { screen = .studio(id) } else { PagePushes.ask(.studio(id)) }
        case "browser":
            // nexus://browser?url=…: that page (a page alert's notice), in a tab of its own
            if let u = PageAlerts.page(url) {
                store.openBoard = nil
                if Device.isPhone { BrowserModel.shared.open(u); screen = .browser }
                else { keepTab(); let t = tabs.add(.browser); BrowserModel.page(t.id).open(u); showTab(t.id) }
            } else { screen = .browser }
        case "pagealerts":
            store.openBoard = nil
            if Device.isPhone { BrowserModel.shared.wantLibrary = .alerts; screen = .browser }
            else { keepTab(); let t = tabs.add(.browser); BrowserModel.page(t.id).wantLibrary = .alerts; showTab(t.id) }
        case "messages": screen = .messages
        // the laptop's notice about a client's requests (nexus clients/work.rs: nexus://clients/<client>)
        case "clients":
            if Clients.isName(url.lastPathComponent) { ClientsLibrary.shared.ask = .requests(client: url.lastPathComponent, open: nil) }
            screen = .clients
        // Go and its widget's tiles: nexus://go, capture, add, say, search, a place (NexusCore Launcher.link)
        case let host? where Launcher.link(host) != nil: launch(Launcher.link(host)!)
        // any screen by its View map name (Shell/ScreenNames.swift; the UI check's WidthTests opens every screen this way)
        case "screen":
            let of = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "class" }?.value
            if let s = Screen.named(url.lastPathComponent, store, of: of) { screen = s }
        case "devices":
            Task { @MainActor in
                if let words = await DeviceLinkService.shared.open(url) { store.toast = .init(message: words) }
            }
        default: break
        }
    }

    /// What a Go link asks for (the Go widget's tiles, nexus://go): a sheet at once, or a screen.
    private func launch(_ link: Launcher.Link) {
        let writable = store.snapshot.isDataFolder && store.snapshot.readOnlyReason == nil
        switch link {
        case .launcher: screen = .launcher
        case .capture: if writable { store.capture = .init(workstream: nil, parent: nil, plan: nil) }
        case .task: if writable { store.capture = .init(workstream: nil, parent: nil, plan: nil) }
        case .sayIt: if writable { store.sayIt = true }
        case .search: store.goAnywhere = true
        case .place(IntroCourse.id) where !store.snapshot.introCourse:
            store.toast = .init(message: "The \(IntroCourse.name) isn't in this folder.")
        case .place(let id): if let s = PhoneLauncherGrid.screen(id) { screen = s }
        }
    }

    /// The iPad: the sidebar and the screen. The iPhone: a tab bar (Today, Calendar, Inbox, Notebooks, More).
    private var shell: some View {
        Group { if Device.isPhone { phoneTabs } else { split } }
            .modifier(SwipeBackWindow(way: way, spot: spot, pages: Device.isPhone ? phonePath(tab).count : detailPath.count, can: canSwipeBack, back: stepBack))
    }

    // MARK: back to the screen before (SwipeBack.swift)

    /// The screen showing, for the trail: nil while a board stands over it or it is still on its way there.
    private var spot: PlaceTrail<RootPlace, Screen>.Spot? {
        guard started else { return nil }
        if Device.isPhone { return .init(base: .phone(tab), path: phonePath(tab)) }
        guard let screen, store.openBoard == nil, !boardShown, pathUnderBoard.isEmpty, pendingTab == nil else { return nil }
        return .init(base: .pad(tabs.active, screen), path: detailPath)
    }

    /// The swipe is Nexus's own: the screen before isn't the page under this one (that one is the system's swipe), or, on the iPad,
    /// the sidebar is out, where the system's swipe doesn't reach the page. `barless`: the page hides its bar, and the system's
    /// swipe is off with it, so one page back is Nexus's too.
    private func canSwipeBack(_ barless: Bool) -> Bool {
        forgetClosedTabs()
        if Device.isPhone { return way.trail.jumped || (barless && !phonePath(tab).isEmpty) }
        if store.openBoard != nil || (tabs.besideLeft && tabs.tab(tabs.beside) != nil) { return false }
        return way.trail.jumped || ((barless || columns != .detailOnly) && !detailPath.isEmpty)
    }

    private func forgetClosedTabs() {
        way.trail.keep { base in
            if case .pad(let id, _) = base { return tabs.index(id) != nil }
            return true
        }
    }

    /// To the screen before this one, with the pages it had open; with none before it, one page back.
    private func stepBack() {
        forgetClosedTabs()
        guard way.trail.jumped, let to = way.trail.back() else {
            if Device.isPhone { setPhonePath(tab, Array(phonePath(tab).dropLast())) } else if !detailPath.isEmpty { detailPath.removeLast() }
            return
        }
        switch to.base {
        case .phone(let t):
            tab = t
            setPhonePath(t, to.path)
        case .pad(let id, let s):
            if id != tabs.active { showTab(id); return }
            var t = tabs.tab(id) ?? NavTab(screen: s)
            t.screen = s
            t.path = to.path
            t.board = nil
            if s != screen { pendingTab = t; screen = s } else { applyTab(t) }
        }
    }

    private func setPhonePath(_ which: PhoneTab, _ path: [Screen]) {
        guard phonePath(which) != path else { return }
        switch which {
        case .today: todayPath = path
        case .calendar: calendarPath = path
        case .study: studyPath = path
        case .subjects: subjectsPath = path
        case .go: morePath = path
        }
    }

    private var split: some View {
        NavigationSplitView(columnVisibility: $columns, preferredCompactColumn: $compactColumn) {
            Sidebar(selection: Binding(get: { screen }, set: { pickInSidebar($0) }))
                .navigationSplitViewColumnWidth(min: 240, ideal: 280, max: 340)
        } detail: {
            // the tabs above whatever is open (Dec 15 2026), and a second tab beside it when asked
            VStack(spacing: 0) {
                tabRow
                GeometryReader { geo in
                    HStack(spacing: 0) {
                        // (a tab dragged to the page's left side shows there, Dec 18 2026)
                        if tabs.besideLeft, let b = tabs.tab(tabs.beside) {
                            besidePane(b).frame(width: max(280, geo.size.width * tabs.besideShare))
                            besideDivider(geo.size.width)
                        }
                        mainColumn
                        if !tabs.besideLeft, let b = tabs.tab(tabs.beside) {
                            besideDivider(geo.size.width)
                            besidePane(b).frame(width: max(280, geo.size.width * tabs.besideShare))
                        }
                        // an opened task beside the screen (Open as: Side panel, the default; TaskOpen.swift)
                        TaskBeside(width: geo.size.width)
                    }
                    .overlay(alignment: .trailing) { dockAndFloat(geo.size) }
                    .modifier(TabDropPage(tabs: tabs, place: placeTab))
                    .environment(\.besideTab, tabs.tab(tabs.beside) != nil)
                }
            }
        }
        // App feedback (FeedbackSheet): a small round button at the bottom right of every screen but a board and Claude
        .overlay(alignment: .bottomTrailing) {
            let top = detailPath.last ?? screen
            if !(store.openBoard != nil && boardShown) && top != .claude && store.snapshot.isDataFolder && store.snapshot.readOnlyReason == nil && !KeyboardWatch.shared.up {
                FeedbackButton(size: 44) { store.feedback = .init(screen: (top ?? .today).feedbackName(store), shot: FeedbackPictures.screen()) }
                    .padding(.trailing, 20)
                    // (above a page's own box at the foot: Studio's comment and the Claude column, whose send buttons it covered)
                    .modifier(AboveUndoBar(rest: KeyboardWatch.shared.ownFoot || ClaudeChatSession.shared.presented != nil ? 84 : 20, lifted: 84))
            }
        }
        // the running timer over a board or any screen while the sidebar (its timer row) is hidden, as on the iPhone (Dec 8 2026); not over
        // the Second screen, which shows it large with its own Stop
        .overlay(alignment: .bottomLeading) {
            let top = detailPath.last ?? screen
            if columns == .detailOnly && store.snapshot.isDataFolder && TimeTracker.shared.current != nil && top != .claude && top != .second {
                RunningTimerPill()
                    .frame(maxWidth: 360, alignment: .leading)
                    .padding(.leading, 20)
                    .modifier(AboveUndoBar(rest: 20, lifted: 84))
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        // (the "Opening…" sign at the top, OpeningSign.swift, rides in the same overlay: no new modifier in this long chain)
        .overlay(alignment: .bottom) { ZStack(alignment: .bottom) { OpeningSign(); LivePill(); SlidingUndoBar() } }
        // the drawer on the left edge (Shell/DrawerPanel.swift; the laptop's edge drawer, Dec 15)
        .modifier(DrawerEdge(board: store.openBoard != nil))
        // what a page in the path opens (PagePushes): an observed value read in the detail column didn't wake RootView (Dec 2)
        .onReceive(NotificationCenter.default.publisher(for: PagePushes.name)) { n in
            if let s = n.userInfo?["screen"] as? Screen { openOnTop(s) }
        }
        // a board already open as the window starts (no stack under it to take back)
        .onAppear { if store.openBoard != nil { boardShown = true; shownBoard = store.openBoard?.path } }
        .overlay(alignment: .topLeading) {
            if NavTrace.on {
                Text(NavTrace.shared.lines.joined(separator: " | ")).font(.system(size: 1)).opacity(0.02).frame(width: 2, height: 2)
                    .accessibilityIdentifier("nav-trace").accessibilityLabel(NavTrace.shared.lines.joined(separator: " | "))
            }
        }
        // the sidebar's rows and a workstream just made pick a screen; the one showing, picked again, goes back to its first page
        .environment(\.selectScreen, { s in
            NavTrace.note("selectScreen \(s) on \(String(describing: screen))")
            if CmdClickWatch.take() { openTab(s, front: true); return }
            // the sidebar's Browser: a new web tab, leaving the tab you're on as it is (Dec 15 2026)
            if s == .browser, screen != .browser { openTab(.browser, front: true); return }
            if s == screen { toFirstPage() } else { screen = s }
        })
        .environment(\.screenAgain, {
            NavTrace.note("screenAgain path \(detailPath.count)")
            if CmdClickWatch.take() { openTab(screen ?? .today, front: true); return }
            pathUnderBoard = []
            store.openBoard = nil
            if !detailPath.isEmpty { detailPath = [] }
        })
        .modifier(TabsAround(active: tabs.active, open: { s in openTab(s, front: false) }, openWeb: openWebTab, give: giveHands))
    }

    /// The tabs' part of the window, in a modifier of its own (the split view's chain is long enough already).
    private struct TabsAround: ViewModifier {
        let active: UUID
        let open: (Screen) -> Void
        let openWeb: (Notification) -> Void
        /// hands the tabs to the Claude conversation, as the window shows and each time he comes back to it
        let give: () -> Void
        @Environment(\.scenePhase) private var phase
        func body(content: Content) -> some View {
            content
                .background { CmdClickSensor() }
                .environment(\.openInNewTab, open)
                .environment(\.browserTab, active)
                .onReceive(NotificationCenter.default.publisher(for: NavTabs.openWeb), perform: openWeb)
                .onAppear(perform: give)
                .onChange(of: phase) { _, now in if now == .active { give() } }
        }
    }

    /// a web page's link that opens a new window (in front), or its hold menu's Open in new tab (behind): a tab of this window's
    private func openWebTab(_ n: Notification) {
        guard let u = n.userInfo?["url"] as? URL, let from = n.userInfo?["from"] as? UUID, tabs.tab(from) != nil else { return }
        keepTab()
        let t = tabs.add(.browser, after: from)
        BrowserModel.page(t.id).open(u)
        if n.userInfo?["front"] as? Bool == true { showTab(t.id) } else { store.toast = .init(message: "Opened in a new tab") }
    }

    /// What the Claude conversation can do with this window's tabs (ClaudeHands), through the same steps as a tap.
    private func giveHands() {
        tabs.hands = NavTabs.Hands(
            open: { url in
                keepTab()
                let onClaude = liveTab.board == nil && liveTab.top == .claude
                let t = tabs.add(.browser)
                BrowserModel.page(t.id).open(url)
                if onClaude { store.toast = .init(message: "Opened in a new tab") } else { showTab(t.id) }
                return t.id
            },
            show: { showTab($0) },
            close: { closeTab($0) },
            reopen: { url in
                let t = tabs.add(.browser)
                BrowserModel.page(t.id).restore(url)
            },
            live: { liveTab })
        NavTabs.front = tabs
    }

    // MARK: tabs (the iPad; NexusTabs.swift)

    /// An open board takes the detail column, beside the sidebar (its bar shows and hides the sidebar). Closing it comes back to the
    /// very page it was opened from (a Study unit, a question, a subject's tab), not to the screen's first page (Dec 1 2026: Back
    /// "went all the way back"): the pages are the stack's path, put aside while the board shows (pathUnderBoard) and given back
    /// after, so the stack opens on them again. (Pages pushed in the column cover anything put in their place.)
    @ViewBuilder
    private var mainColumn: some View {
        if let target = store.openBoard, boardShown {
            BoardPanes(main: target, columns: $columns, onTabs: { withAnimation(.snappy) { tabs.peek.toggle() } }).id(target.id)
        } else {
            detailStack
                .onAppear { restoreUnderBoard() }
        }
    }

    private var tabRow: some View {
        TabRow(tabs: tabs, current: liveTab, pick: { showTab($0) }, close: { closeTab($0) },
               add: { openTab(.browser, front: true) },
               duplicate: { duplicateTab($0) },
               besideIt: { id in withAnimation(.snappy) { tabs.beside = id } },
               window: { t in openTabWindow(t) },
               open: { s in openTab(s, front: true) },
               writing: store.openBoard != nil,
               place: placeTab)
            .onChange(of: store.openBoard?.path) { _, _ in tabs.peek = false }
    }

    /// the tab you're on, as it is now
    private var liveTab: NavTab {
        var t = tabs.tab(tabs.active) ?? NavTab(screen: .today)
        t.screen = screen ?? t.screen
        t.path = store.openBoard != nil ? pathUnderBoard : detailPath
        t.board = store.openBoard?.path
        return t
    }

    /// the tab you're on, kept as it is before another shows
    private func keepTab() {
        if let i = tabs.index(tabs.active) { tabs.list[i] = liveTab }
    }

    private func openTab(_ s: Screen, front: Bool) {
        keepTab()
        let t = tabs.add(s)
        if front { showTab(t.id) }
        else { store.toast = .init(message: "Opened in a new tab") }
    }

    /// a tab again, right after it, in front: the same place and pages, a web tab at the same page (a page of its own)
    private func duplicateTab(_ id: UUID) {
        keepTab()
        guard let t = tabs.tab(id) else { return }
        let copy = tabs.add(t.screen, after: id)
        if let i = tabs.index(copy.id) {
            tabs.list[i].path = t.path
            tabs.list[i].board = t.board
        }
        if t.board == nil, t.top == .browser, let m = BrowserModel.peek(id), !m.showStart, let u = URL(string: m.address) {
            BrowserModel.page(copy.id).restore(u)
        }
        showTab(copy.id)
    }

    /// a place picked (the sidebar, Go anywhere): in this tab, or in a new one after a Cmd+click
    private func pickScreen(_ s: Screen) {
        if CmdClickWatch.take() { openTab(s, front: true) } else { screen = s }
    }

    /// The sidebar's list. A Cmd+click on the row already picked may let go of it (nil): that is the same screen in a new tab.
    private func pickInSidebar(_ s: Screen?) {
        if let s { pickScreen(s) } else if CmdClickWatch.take() { openTab(screen ?? .today, front: true) } else { screen = nil }
    }

    /// The stack's pages. A link of the stack's own (NavigationLink(value:)) adds its page here; a Cmd+click's goes to a new tab.
    private var stackPath: Binding<[Screen]> {
        Binding(get: { detailPath }, set: { p in
            if p.count > detailPath.count, let s = p.last, CmdClickWatch.take() { openTab(s, front: true) } else { detailPath = p }
        })
    }

    /// A Cmd+click opened a board: the tab he was on keeps what it showed, and the board (open already) is a new tab's, over the
    /// same page, so closing it there comes back to where it was opened from.
    private func boardInNewTab(hadBoard: Bool) {
        guard let i = tabs.index(tabs.active) else { return }
        var was = liveTab
        if !hadBoard, !detailPath.isEmpty { was.path = detailPath }
        was.board = hadBoard ? shownBoard : nil
        tabs.list[i] = was
        let t = tabs.add(was.screen)
        if let n = tabs.index(t.id) {
            tabs.list[n].path = was.path
            tabs.list[n].board = store.openBoard?.path
        }
        tabs.active = t.id
        if tabs.beside == t.id { tabs.beside = nil }
    }

    private func showTab(_ id: UUID) {
        CmdClickWatch.clear()
        guard id != tabs.active, let t = tabs.tab(id) else { return }
        NavTrace.note("tab \(t.top)")
        keepTab()
        tabs.active = id
        if tabs.beside == id { tabs.beside = nil }
        if t.screen != screen { pendingTab = t; screen = t.screen } else { applyTab(t) }
    }

    /// the tabs kept from the last run (NavTabs.Kept): each web tab's page loads when it shows, the one you were on shows now
    private func bringBackTabs(_ kept: NavTabs.Kept) {
        tabs.list = kept.list
        tabs.docked = kept.docked ?? []
        for t in kept.list + tabs.docked { if let w = t.web, let u = URL(string: w) { BrowserModel.page(t.id).restore(u) } }
        guard let t = tabs.tab(kept.active) else { return }
        tabs.active = t.id
        if t.screen != screen { pendingTab = t; screen = t.screen } else { applyTab(t) }
    }

    /// a tab's pages and board back in the column (the place is already picked), as after a board closes (restoreUnderBoard)
    private func applyTab(_ t: NavTab) {
        var quiet = Transaction()
        quiet.disablesAnimations = true
        withTransaction(quiet) {
            detailPath = []
            pathUnderBoard = t.path
            detailRound += 1
            store.openBoard = t.board.map { NexusStore.BoardTarget(path: $0) }
        }
        if t.board == nil { restoreUnderBoard() }
    }

    private func closeTab(_ id: UUID) {
        if id == tabs.active {
            guard let next = tabs.neighbour(id) else { return }
            showTab(next)
        }
        if tabs.beside == id { tabs.beside = nil }
        if tabs.floating == id { tabs.floating = nil }
        tabs.list.removeAll { $0.id == id }
        tabs.docked.removeAll { $0.id == id }
        BrowserModel.drop(id)
    }

    /// (Dec 18 2026, his "dragging tabs to split and dock and overlay doesnt work") a tab dragged onto the page, or its hold menu:
    /// beside the one you're on (either side), floating over the page, or on the dock at the right edge. The tab you're on, moved
    /// away, leaves the tab he was on before it showing; a board stays a tab (its pens want the whole column).
    private func placeTab(_ z: TabPlace, _ id: UUID) {
        tabs.dragging = nil
        guard let t = tabs.tab(id) else { return }
        let live = id == tabs.active ? liveTab : t
        if live.board != nil { store.toast = .init(message: "A board stays a tab: hold it for Open in a new window"); return }
        if id == tabs.active {
            guard let other = tabs.neighbour(id) else { store.toast = .init(message: "Open another tab first"); return }
            showTab(other)
        }
        withAnimation(.snappy) {
            switch z {
            case .left, .right:
                if tabs.docked.contains(where: { $0.id == id }) { tabs.undock(id) }
                tabs.besideLeft = z == .left
                tabs.beside = id
            case .float, .dock:
                tabs.dock(id, open: z == .float)
            }
        }
    }

    /// the dock's strip at the page's right edge, and the docked tab floating over the page beside it
    @ViewBuilder
    private func dockAndFloat(_ size: CGSize) -> some View {
        let wide: CGFloat = floatWidth(size.width)
        let high: CGFloat = max(300, size.height - 24)
        if !tabs.docked.isEmpty {
            HStack(alignment: .center, spacing: 8) {
                if let f = tabs.tab(tabs.floating), tabs.docked.contains(where: { $0.id == f.id }) {
                    floatPane(f)
                        .frame(width: wide, height: high)
                        .transition(.move(edge: .trailing).combined(with: .opacity))
                }
                DockStrip(tabs: tabs, place: placeTab, close: closeTab)
            }
            .padding(.trailing, 8)
        }
    }

    private func floatWidth(_ width: CGFloat) -> CGFloat {
        let share: CGFloat = width * 0.46
        return min(620, max(320, share))
    }

    /// a docked tab over the page: its place and pages (links open in it), with Show beside, Back to the tabs and fold
    private func floatPane(_ t: NavTab) -> some View {
        let id = t.id
        let go: (Screen) -> Void = { s in besideGo(id, s) }
        // (no pushes here either: see besidePane)
        return NavigationStack {
            screenView(t.top, go: go)
            .id(t.top)
            .toolbar {
                if !t.path.isEmpty {
                    ToolbarItem(placement: .topBarLeading) {
                        Button { besideBack(id) } label: { Label("Back", systemImage: "chevron.left") }
                            .accessibilityIdentifier("tabs-float-page-back")
                    }
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button { placeTab(.right, id) } label: { Image(systemName: "rectangle.split.2x1") }
                        .accessibilityLabel("Show beside").accessibilityIdentifier("tabs-float-beside")
                    Button { withAnimation(.snappy) { tabs.undock(id) } } label: { Image(systemName: "arrow.up.square") }
                        .accessibilityLabel("Back to the tabs").accessibilityIdentifier("tabs-float-back")
                    Button { withAnimation(.snappy) { tabs.floating = nil } } label: { Image(systemName: "chevron.right") }
                        .accessibilityLabel("Fold into the dock").accessibilityIdentifier("tabs-float-fold")
                }
            }
        }
        .environment(\.browserTab, id)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Kit.faint.opacity(0.35), lineWidth: 0.5))
        .shadow(color: .black.opacity(0.18), radius: 18, y: 6)
        // (contain: the page inside keeps its own ids)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("tabs-float")
        .id(t.id)
    }

    /// a tab in a window of its own (iPadOS moves and sizes it): its place, or its web page
    private func openTabWindow(_ t: NavTab) {
        let tab = t.id == tabs.active ? liveTab : t
        if let b = tab.board { openWindow(value: WindowStart.board(b)) }
        else if tab.top == .browser, let m = BrowserModel.peek(tab.id), !m.showStart, !m.address.isEmpty { openWindow(value: WindowStart.web(m.address)) }
        else { openWindow(value: WindowStart.screen(tab.top)) }
        if tabs.list.count > 1 { closeTab(tab.id) }
    }

    /// the line between the two tabs: drag it to share the width
    private func besideDivider(_ width: CGFloat) -> some View {
        Rectangle().fill(Kit.rests).frame(width: 8)
            .overlay(Capsule().fill(Kit.faint).frame(width: 4, height: 44))
            .contentShape(Rectangle())
            .gesture(DragGesture().onChanged { v in
                let share = tabs.besideShare + (tabs.besideLeft ? 1 : -1) * v.translation.width / max(width, 1)
                tabs.besideShare = min(0.7, max(0.3, share))
            })
            .accessibilityLabel("Share the width").accessibilityIdentifier("tabs-beside-divider")
    }

    /// the tab shown beside: its place and the pages opened on it, a web page with its own page, with ✕ to stop. Its links open
    /// in it, with Back, not in the tab you're on (Dec 17 2026).
    private func besidePane(_ t: NavTab) -> some View {
        let id = t.id
        let go: (Screen) -> Void = { s in besideGo(id, s) }
        // (Dec 18 2026) no pushes here: a page pushed on a second stack inside the split view's detail took over the whole column
        // (train 18, NexusTabsTests), so the pane shows the tab's top page itself, with its own Back
        return NavigationStack {
            screenView(t.top, go: go)
            .id(t.top)
            .toolbar {
                if !t.path.isEmpty {
                    ToolbarItem(placement: .topBarLeading) {
                        Button { besideBack(id) } label: { Label("Back", systemImage: "chevron.left") }
                            .accessibilityIdentifier("tabs-beside-back")
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { withAnimation(.snappy) { tabs.beside = nil } } label: { Image(systemName: "xmark") }
                        .accessibilityLabel("Stop showing beside").accessibilityIdentifier("tabs-beside-close")
                }
            }
        }
        // its web pages are its own (BrowserView reads the tab from here)
        .environment(\.browserTab, id)
        .id(t.id)
    }

    /// Back in the tab beside or floating: the page under the top one
    private func besideBack(_ id: UUID) {
        guard let t = tabs.tab(id), !t.path.isEmpty else { return }
        tabs.setPath(id, Array(t.path.dropLast()))
    }

    /// a link in the tab beside: on top of its pages there (a page already among them goes back to it; its own place, to the start)
    private func besideGo(_ id: UUID, _ s: Screen) {
        if CmdClickWatch.take() { openTab(s, front: true); return }
        guard let t = tabs.tab(id) else { return }
        var p = t.path
        if s == t.screen { p = [] } else if let k = p.lastIndex(of: s) { p.removeSubrange((k + 1)...) } else { p.append(s) }
        tabs.setPath(id, p)
    }

    /// The screen and the pages opened from it, with Back between them.
    private var detailStack: some View {
        NavigationStack(path: stackPath) {
            detail
                .claudeColumnButton(screen ?? .today, store: store, tabs: tabs, looking: lookingName)
                // the page's name in the bar on every page: a large one, over the tabs' strip, showed on some pages and was an empty
                // bar on the rest (Recordings, Habits, Files)
                .navigationBarTitleDisplayMode(.inline)
                .onAppear { DetailTop.shown = nil }
                .navigationDestination(for: Screen.self) { s in
                    // a page's links go through PagePushes: RootView's state written from this closure later was dropped
                    screenView(s, go: { PagePushes.ask($0) })
                        .claudeColumnButton(s, store: store, tabs: tabs, looking: lookingName)
                        .onAppear { DetailTop.shown = s }
                }
        }
        .onChange(of: detailPath) { old, new in NavTrace.note("path \(old.count) -> \(new.count)") }

        .id(DetailKey(screen: screen, round: detailRound))
        .modifier(ClaudeBeside(allowed: (screen != .claude || ClaudePlaceRoute.shared.tab != .chats) && store.openBoard == nil))
    }

    /// Claude in a column beside the screen (iPad). Its own view, so the open conversation is read in a body that is watched: read
    /// in NavigationSplitView's detail closure it woke nothing, and a Claude opened from outside a SwiftUI tap (the Learn page's
    /// web view, Dec 7 2026) never showed.
    private struct ClaudeBeside: ViewModifier {
        let allowed: Bool

        func body(content: Content) -> some View {
            let claude = ClaudeChatSession.shared
            let open = claude.presented != nil && allowed
            return content.inspector(isPresented: Binding(get: { open }, set: { if !$0 { claude.presented = nil } })) {
                // its own header row in view (an inspector's toolbar items would join the screen's toolbar, even while it is closed)
                Group {
                    if let key = claude.presented {
                        ClaudeChatView(conversation: key, onClose: { claude.presented = nil }, inColumn: true)
                    }
                }
                .inspectorColumnWidth(min: 320, ideal: 400, max: 520)
            }
        }
    }

    /// What tells the screen to start again: another screen, or the same one picked again.
    private struct DetailKey: Hashable {
        let screen: Screen?
        let round: Int
    }

    /// Back to the screen's first page (and the board closed): its sidebar row picked again.
    private func toFirstPage() {
        NavTrace.note("toFirstPage")
        pathUnderBoard = []
        store.openBoard = nil
        detailPath = []
        detailRound += 1
    }

    /// A link inside a screen on the iPad: whatever it opens (a place like Today or Tasks, a subject, a notebook, a school, a Study
    /// page, a folder) opens on top, with Back to the page it was opened from, as on the iPhone. A page already in the stack (a
    /// notebook's crumbs) goes back to it instead of opening again. Only the sidebar (and Go anywhere) switches places (Dec 9 2026:
    /// Home's tiles switched the place, so the only way back to Home was its sidebar row).
    private func openOnTop(_ s: Screen) {
        NavTrace.note("openOnTop \(s), board \(store.openBoard != nil)")
        if CmdClickWatch.take() { openTab(s, front: true); return }
        // from a board: on top of the pages that were under it (none: the screen's own first page), given back when the stack shows
        // again. A page pushed while the board stood in the stack's place was dropped (a book's card opened Today, Dec 26 2026).
        if store.openBoard != nil, boardShown || !pathUnderBoard.isEmpty, s != screen {
            var p = pathUnderBoard
            if let i = p.lastIndex(of: s) { p.removeSubrange((i + 1)...) } else { p.append(s) }
            pathUnderBoard = p
            store.openBoard = nil
            return
        }
        store.openBoard = nil
        if s == screen { toFirstPage(); return }
        var p = detailPath
        if let i = p.lastIndex(of: s) { p.removeSubrange((i + 1)...) } else { p.append(s) }
        NavTrace.note("push \(s) on \(detailPath.count)")
        setPath(p)
    }

    /// The stack's pages changed from here (not by a link of its own). A stack showing pushed pages kept them and let the change
    /// go (the path said 3, the column still showed 2: "Go on at", a Study theme, Dec 2 2026), so where the top page didn't show,
    /// the stack starts again and is given the pages a moment after it shows, as after a board (restoreUnderBoard).
    private func setPath(_ p: [Screen]) {
        let wasEmpty = detailPath.isEmpty
        detailPath = p
        guard !wasEmpty, let top = p.last else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
            guard detailPath == p, store.openBoard == nil, DetailTop.shown != top else { return }
            NavTrace.note("stack kept \(String(describing: DetailTop.shown)), new stack for \(p.count)")
            var quiet = Transaction()
            quiet.disablesAnimations = true
            withTransaction(quiet) {
                pathUnderBoard = p
                detailPath = []
                detailRound += 1
            }
            restoreUnderBoard()
        }
    }

    /// The pages put aside under a board that has closed: back into the stack a moment after it shows (as it starts, a new stack
    /// empties its path, which took them away again, Dec 1 2026).
    private func restoreUnderBoard() {
        guard store.openBoard == nil, !pathUnderBoard.isEmpty else { return }
        let pages = pathUnderBoard
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
            guard store.openBoard == nil, pathUnderBoard == pages else { return }
            pathUnderBoard = []
            var quiet = Transaction()
            quiet.disablesAnimations = true
            withTransaction(quiet) { detailPath = pages }
            NavTrace.note("pages back \(pages.count)")
        }
    }

    /// The screens that are places of the sidebar (a row or an icon of their own).
    static func isPlace(_ s: Screen) -> Bool {
        switch s {
        case .workstream, .notebook, .school, .subject, .studyPage, .oralPage, .studyTheme, .studyUnit, .bankQuestion, .bank, .bankSet, .bankPaper, .bankTest, .courses, .canvas, .syllabus, .examPage, .brainHub, .brainTopic, .brainMap, .brainList, .book, .cards, .card, .dayPage: return false
        case .files(let path): return path.isEmpty
        case .studio(let id): return id.isEmpty
        default: return true
        }
    }

    private var claude: ClaudeChatSession { .shared }

    /// What Claude is told the user is looking at, for a screen.
    private func lookingName(_ s: Screen) -> String {
        switch s {
        case .today: return "Today"
        case .planner: return "the Planner (this week)"
        case .calendar: return "the Calendar"
        case .tasks: return "Tasks"
        case .someday: return "Someday"
        case .inbox: return "the Inbox (inbox.yaml)"
        case .workstream(let id): return store.workstream(id).map { "\($0.name) (\($0.folder))" } ?? id
        case .boards, .boardSearch: return "Notebooks"
        case .notebook(let path): return "the notebook \(path)"
        case .settings: return "Settings"
        case .study: return "Study"
        case .ideas: return "Roadmap"
        case .time: return "Time (tracked time)"
        case .claude: return "Claude (its brief, what it did on its own, its jobs: claude/sweep, claude/did, claude/background.json)"
        case .applications: return "Applications"
        case .school(let id): return store.workstream(id).map { "\($0.name)'s page in Applications (\($0.folder))" } ?? id
        case .home: return "Home"
        case .guide: return "How Nexus works"
        case .files(let path): return path.isEmpty ? "Files (the data folder)" : "Files: \(path)"
        case .recordings: return "Recordings (recordings/)"
        case .drop: return "Drop (files sent between your devices, Drop/)"
        case .mail: return "Mail (your Gmail, through the hub)"
        case .youtube: return "YouTube (a video, its transcript and description)"
        case .browser: return "Browser (course spaces, bookmarks, Read later: nexus-bookmarks.yaml, Read later/)"
        case .messages: return "Messages (encrypted chats with friends)"
        case .studyFriends: return "Study with friends (the study groups in Messages)"
        case .subject(let id): return store.workstream(id).map { "\($0.name)'s page (\($0.folder))" } ?? id
        case .studyPage(let id): return store.workstream(id).map { "\($0.name)'s Study (\($0.folder)/study)" } ?? id
        case .oralPage(let id): return store.workstream(id).map { "\($0.name)'s Oral practice (\($0.folder)/study/spanish/oral)" } ?? id
        case .studyTheme(let id, let code): return (store.workstream(id).map { "\($0.name)'s Study" } ?? id) + ", the theme \(code)"
        case .studyUnit(let id, let code): return (store.workstream(id).map { "\($0.name)'s Study" } ?? id) + ", the unit \(code)"
        case .bankQuestion(let id, let paper, let q): return (store.workstream(id).map { "\($0.name)'s question bank" } ?? id) + ", \(paper) question \(q)"
        case .bankSet(let id, _): return (store.workstream(id).map { "a practice set in \($0.name)'s question bank" } ?? id)
        case .bankTest(let id, _): return (store.workstream(id).map { "a test in \($0.name)'s question bank" } ?? id)
        case .bankPaper(let id, let paper): return (store.workstream(id).map { "\($0.name)'s question bank" } ?? id) + ", \(paper)"
        case .bank(let id, let paper): return (store.workstream(id).map { "\($0.name)'s question bank" } ?? id) + (paper.map { ", \($0)" } ?? "")
        case .courses: return "Courses beyond IB (university courses)"
        case .examPage(let id, let page): return (store.workstream(id).map { "\($0.name)'s \(page)" } ?? "All papers (every question bank's papers)")
        case .studyWalk: return "Study walk (exam questions asked aloud and answered aloud, AirPods in)"
        case .canvas: return "From Canvas (Canvas's assignments as tasks: study/canvas.yaml)"
        case .syllabus: return "From a syllabus (a university course made from its syllabus)"
        case .exams: return "Exams (each subject's finals paper, day and time)"
        case .habits: return "Habits (streaks and goals, sleep beside study, habits/)"
        case .stickyNotes: return "Sticky notes (the laptop's desktop notes: sticky/)"
        case .printer: return "3D printer (live, its camera, the Print archive: printer/)"
        // (the place alone, never what is in it: Claude and the other devices read this)
        case .wallet: return "the Wallet"
        case .travel: return "Travel (currencies, a two-way translator with a camera, Japanese phrases)"
        case .smartHome: return "Smart home (the lights, speakers, wake-up light and schedules, the printer)"
        case .workshop(let id):
            if id.isEmpty { return "the Workshop (the things you build: each project's build/build.yaml)" }
            if let b = DryRun.build(id) { return "the Dry run of \(store.workstream(b)?.name ?? b) (its sketch on pretend parts: build/bench.yaml)" }
            return store.workstream(id).map { "the Workshop build \($0.name) (\($0.folder)/build: its parts, print files and steps)" } ?? id
        case .notices: return "Notifications (focus modes: focus/)"
        case .history: return "History (what you, Claude and Nexus updates changed, with Undo: actions/, claude/duet/)"
        case .budget: return "Money › University (the monthly budget, what each school costs and what pays for it: income/university.yaml)"
        case .money: return "Money (what to do now, every money stream, Money ideas streams.yaml)"
        case .spending: return "Money › Spending (everything he spent, by month and by trip, in the home currency: income/university.yaml and trips.yaml)"
        case .paying: return "Money › What I pay for (subscriptions and free trials, their next charges and what a year costs: income/subscriptions.yaml)"
        case .invoices: return "Money › Invoices (quotes and invoices, what is unpaid and what is late: income/bills.yaml)"
        case .clients: return "Clients (what the people he builds apps for say and asked for, and their versions: clients/)"
        case .client(let id): return "Clients, the page of \(id) (clients/\(id)/)"
        case .voice: return "My writing voice (how you write, a part per tone, and writing in it: writing/voice.md)"
        case .mytools(let id): return id.isEmpty ? "Your tools (small tools Claude made for him: Tools/)" : "his own tool \(id) (Tools/\(id)/)"
        case .reports: return "Reports (sheets of monthly figures as a dashboard and a report of every month: reports/)"
        case .studio(let id): return id.isEmpty ? "Studio (launch films, ads and films kept on this device: Studio/)" : "a film, launch film or ad set in Studio (Studio/\(id)/)"
        case .library: return "Research library (papers and sources, papers/library.json)"
        case .learn(IntroCourse.id, let at): return "\(IntroCourse.name) (\(IntroCourse.folder))" + (at.isEmpty ? "" : ", at \(at)")
        case .ias: return "IAs (each IA's feedback, words and dates: ia.yaml and ia-docs.json in its folder)"
        case .latex(let path): return "the LaTeX editor on \(path)"
        case .books: return "Books (every .epub in the folder; highlights in \(BookPage.notes)/)"
        case .book(let path, _, _): return "the book \(path)"
        case .cards(let place):
            switch place {
            case .all: return "the card library (every card: brain/)"
            case .tag(let t): return "the cards tagged \(t) (brain/tags/\(t).json has its properties and views)"
            case .untagged: return "the cards without a tag (brain/)"
            }
        case .card(let id): return "the card \(s.feedbackName(store)) (\(CardStore.shared.cardOf(id)?.path ?? id))"
        case .dayPage(let day): return "the page of \(day) (journal/\(day).md)"
        case .learn(let id, let at): return (store.workstream(id).map { "\($0.name)'s Learn course" } ?? id) + (at.isEmpty ? "" : ", at \(at)")
        case .launcher: return "Go (the launch grid)"
        case .second: return "the Second screen (the day or the running timer, propped beside the laptop)"
        case .brainHub(let key): return "a hub's page in the Brain (\(key)) and what is linked to it"
        case .brainTopic(let name): return "\(name)'s page in the Brain (brain/topics/\(name).md)"
        case .brainList: return "the Brain's people, topics and hubs as a list"
        case .brainMap(let key): return "the Brain's map of everything linked" + (key.isEmpty ? "" : ", at \(key)")
        }
    }

    /// A reminder tapped or Siri's add sheet: the window in front answers.
    private func answerRouter() {
        guard router.front == windowId || router.front == nil else { return }
        if let id = router.openTask {
            router.openTask = nil
            if store.task(id) != nil { store.openTaskId = id }
        }
        if router.addSheet {
            router.addSheet = false
            store.capture = .init(workstream: nil, parent: nil, plan: nil)
        }
        if router.ideas {
            router.ideas = false
            router.focusIdeas = true
            quickOpen = false
            screen = .ideas
        }
        if router.quick {
            router.quick = false
            quickOpen = true
        }
        if router.go {
            router.go = false
            screen = .launcher
        }
        if let share = router.shareIn {
            router.shareIn = nil
            store.capture = nil
            store.shareIn = share
        }
        if router.photo {
            router.photo = false
            store.capture = .init(workstream: nil, parent: nil, plan: nil, camera: true)
        }
        if let words = router.lookUp {
            router.lookUp = nil
            store.goAnywhereText = words
            store.goAnywhere = true
        }
        if let url = router.link {
            router.link = nil
            quickOpen = false
            openLink(url)
        }
        if let ask = router.live {
            router.live = nil
            answerLive(ask)
        }
    }

    /// Nexus Live: "open planner", "go back", and what he is looking at, for Claude.
    private func answerLive(_ ask: LiveAsk) {
        switch ask {
        case .screen(let s): liveOpen(s)
        case .tab(let id, let t):
            SubjectNav.shared.tabs[id] = t
            liveOpen(.subject(id))
        case .back: goBack()
        case .looking: break
        }
        if !Device.isPhone { ClaudeChatSession.shared.conversation("main").looking = lookingName(detailPath.last ?? screen ?? .today) }
    }

    private func liveOpen(_ s: Screen) {
        quickOpen = false
        store.goAnywhere = false
        if Device.isPhone { store.openBoard = nil; showOnPhone(s); ClaudeChatSession.shared.conversation("main").looking = lookingName(s) }
        else if s == screen { toFirstPage() } else { screen = s }
    }

    /// One step back: an open task, the board, then the screen before this one, as the swipe from the left edge.
    private func goBack() {
        if store.openTaskId != nil { store.openTaskId = nil; return }
        if store.openBoard != nil { store.openBoard = nil; return }
        stepBack()
    }

    // MARK: the iPad's app-wide keys (Settings › Shortcuts)

    private func canRunShortcut(_ id: String) -> Bool {
        switch id {
        case "app.undo": return store.toast?.change != nil || store.toast?.action?.testId == "toast-undo-action"
        case "app.newTask", "app.search", "app.newNotebook": return store.snapshot.isDataFolder
        default: return true
        }
    }

    private func runShortcut(_ id: String) {
        func go(_ s: Screen) { pickScreen(s) }
        switch id {
        case "app.today": go(.today)
        case "app.planner": go(.planner)
        case "app.tasks": go(.tasks)
        case "app.notebooks": go(.boardSearch); columns = .all
        case "app.inbox": go(.inbox)
        case "app.someday": go(.someday)
        case "app.settings": go(.settings)
        case "app.sidebar": columns = columns == .detailOnly ? .all : .detailOnly
        case "app.drawer": DrawerState.shared.toggle()
        case "app.newTask":
            if case .workstream(let w) = screen { store.capture = .init(workstream: w, parent: nil, plan: nil) }
            else if case .school(let w) = screen { store.capture = .init(workstream: w, parent: nil, plan: nil) }
            else { store.capture = .init(workstream: nil, parent: nil, plan: screen == .today ? store.today : nil) }
        case "app.search":
            ShortcutCenter.shared.searchPending = true
            go(.tasks)
        case "app.newNotebook":
            columns = .all
            ShortcutCenter.shared.notebookRequest += 1
        case "app.undo":
            // an Actions bar (a question's Done or Hard) undoes through its own button
            if store.toast?.change == nil, let a = store.toast?.action, a.testId == "toast-undo-action" { store.toast = nil; a.run() } else { store.undo() }
        case "app.goAnywhere": store.goAnywhere = true
        case "app.live": LiveSession.shared.toggle(store)
        // the box's own commands (no key of their own)
        case "app.shutdown": store.shutDown = true
        case "app.weekFilm": WeekFilmPage.open(store)
        case "app.nexusPdf": NexusPdf.shared.showStart()
        case "app.editSidebar":
            columns = .all
            SidebarLayoutModel.shared.editing = true
        case "app.reload":
            store.reload()
            store.toast = NexusStore.Toast(message: "Read the data folder again")
        case "app.stopTimer": TimeTracker.shared.stop(store: store)
        default: break
        }
    }

    @ViewBuilder
    private var detail: some View {
        screenView(screen ?? .today, go: openOnTop)
    }

    /// One screen. `go` is where a link inside it goes (the split view's selection, or a push on the iPhone's tab); pages inside it
    /// that open more pages (Study) get it as `pushPage`.
    private func screenView(_ s: Screen, go: @escaping (Screen) -> Void) -> some View {
        screenBody(s, go: go).environment(\.pushPage, go)
    }

    @ViewBuilder
    private func screenBody(_ s: Screen, go: @escaping (Screen) -> Void) -> some View {
        if !store.snapshot.isDataFolder, s != .boards, s != .settings, s != .calendar, s != .guide {
            FolderSetupView()
        } else {
            switch s {
            case .today: TodayView(go: go)
            case .home: HomeView(go: go)
            case .files(let path): FilesView(path: path, go: go)
            case .guide: GuideView()
            case .planner: PlannerView()
            case .calendar: CalendarView()
            case .tasks: TasksView(lens: .all)
            case .someday: TasksView(lens: .someday)
            case .inbox: InboxView()
            case .workstream(let id): WorkstreamView(workstreamId: id)
            case .boards: BoardsView()
            case .boardSearch: BoardSearchView()
            case .notebook(let path): NotebookPage(path: path, go: go)
            case .settings: SettingsView()
            case .study: StudyHome()
            case .applications: ApplicationsView(go: go)
            case .school(let id): SchoolPage(id: id, go: go)
            case .ideas: IdeasView()
            case .time: TimeView()
            // the Claude place (Dec 21 2026): its brief, chats, what it did, its jobs, memory and setup (Sources/Claude/ClaudePlace.swift)
            case .claude: ClaudePlace()
            case .recordings: RecordingsView()
            case .drop: DropView()
            case .mail: MailView()
            case .youtube: YouTubeView()
            case .browser: BrowserView()
            case .messages: MessagesView()
            case .studyFriends: StudyFriendsView()
            case .subject(let id): SubjectPage(workstreamId: id, go: go)
            case .studyPage(let id): StudyPage(workstreamId: id)
            case .oralPage(let id): OralPage(workstreamId: id)
            case .studyTheme(let id, let code): UnitDetailView(workstreamId: id, code: code)
            case .studyUnit(let id, let code): UnitDetailView(workstreamId: id, code: code)
            case .bankQuestion(let id, let paper, let q): BankQuestionView(workstreamId: id, paper: paper, q: q)
            case .bankSet(let id, let set): BankSetView(workstreamId: id, set: set)
            case .bankPaper(let id, let paper): BankPaperPage(workstreamId: id, path: paper)
            case .bankTest(let id, let key): MathsPrepPaperView(workstreamId: id, paper: key)
            case .bank(let id, let paper): BankView(workstreamId: id, paper: paper)
            case .courses: CoursesView()
            case .canvas: CanvasFeedView()
            case .syllabus: SyllabusView(inPath: true)
            case .exams: ExamsView()
            case .studyWalk(let id): StudyWalkView(workstreamId: id.isEmpty ? nil : id)
            case .examPage(let id, let page): ExamGoPage(to: page == "papers" ? .papers : .tool(id, page))
            case .habits: HabitsView(go: go)
            case .stickyNotes: StickyNotesView()
            case .printer: PrinterScreen(go: go)
            case .smartHome: SmartHomeView(go: go)
            case .wallet: WalletView(go: go)
            case .travel: TravelView()
            case .workshop(let id): if id.isEmpty { WorkshopView(go: go) } else if let b = DryRun.build(id) { DryRunPage(id: b, go: go) } else { BuildPage(id: id, go: go) }
            case .notices: NoticesScreen()
            case .history: ActionsView()
            case .money: MoneyView()
            case .paying: MoneyView(part: .inOut, side: .paying)
            case .spending: MoneyView(part: .inOut, side: .spending)
            case .invoices: MoneyView(part: .inOut, side: .invoices)
            case .budget: MoneyView(part: .inOut, side: .university, adding: true)
            case .voice: MyVoiceView()
            case .reports: ReportsView()
            case .clients: ClientsView()
            case .client(let id): ClientOverviewPage(client: id)
            case .studio(let id): if id.isEmpty { StudioView() } else { StudioOpen(id: id) }
            case .library: LibraryView()
            case .mytools(let id): if id.isEmpty { MyToolsView(go: go) } else { MyToolPage(id: id, go: go).id(id) }
            case .ias: IAsView(go: go)
            case .latex(let path): LatexView(path: path)
            case .books: BooksView(go: go)
            case .book(let path, let mark, let at): BookView(path: path, mark: mark, at: at)
            case .learn(let id, let at):
                if let w = store.workstream(id) { LearnView(workstream: w, at: at) }
                else if id == IntroCourse.id { IntroCoursePage(at: at) }
                else { EmptyNote(title: "No such course", icon: "graduationcap").frame(maxHeight: .infinity) }
            case .launcher: PhoneLauncher(open: go)
            case .second: SecondScreenView(go: go)
            case .brainHub(let key): BrainHubPage(key: key, go: go)
            case .brainTopic(let name): BrainTopicScreen(name: name)
            case .brainMap(let key): BrainMapPage(focus: key)
            case .brainList: BrainListPage()
            case .cards(let place): CardLibraryPage(place: place, go: go).id(place)
            case .card(let id): CardPage(id: id, go: go).id(id)
            case .dayPage(let day): DayPage(day: day, go: go).id(day)
            }
        }
    }

    // MARK: the iPhone: a tab bar

    /// Five tabs (Dec 10 2026, "the iPhone app is in shambles, so many menus"): the day, the calendar, Study (one tap, his View map
    /// pick), his subjects and their notebooks, and Go, a grid with every other place one tap in (Sources/Screens/PhoneLauncher.swift).
    /// The Inbox is a tile on Go with its count; More's long sidebar list is gone.
    enum PhoneTab: Hashable {
        case today, calendar, study, subjects, go
        var icon: String {
            switch self {
            case .today: return "sun.max"
            case .calendar: return "calendar"
            case .study: return "rectangle.on.rectangle.angled"
            case .subjects: return "books.vertical"
            case .go: return "square.grid.2x2"
            }
        }
    }

    private var phoneTabs: some View {
        // (a press on a tab, the one that shows too, brings the foot back)
        TabView(selection: Binding(get: { tab }, set: { tab = $0; PhoneFootState.shared.reset() })) {
            phoneStack(.today, $todayPath) { screenView(.today, go: { todayPath.append($0) }) }
                .tabItem { Label("Today", systemImage: PhoneTab.today.icon) }
                .tag(PhoneTab.today)
            phoneStack(.calendar, $calendarPath) { screenView(.calendar, go: { calendarPath.append($0) }) }
                .tabItem { Label("Calendar", systemImage: PhoneTab.calendar.icon) }
                .tag(PhoneTab.calendar)
            // the decks due, each class's study, the bank, papers and Learn (a study tab only once there are decks)
            if store.snapshot.isDataFolder && StudyLibrary.shared.hasStudy {
                phoneStack(.study, $studyPath) { screenView(.study, go: { studyPath.append($0) }) }
                    .tabItem { Label("Study", systemImage: PhoneTab.study.icon) }
                    .badge(StudyLibrary.shared.dueTotal)
                    .tag(PhoneTab.study)
            }
            // each subject opens its page; every notebook below them, and the boards opened lately
            phoneStack(.subjects, $subjectsPath) {
                Sidebar(selection: .constant(nil), pushes: true, subjectsTab: true, title: "Subjects")
            }
            .tabItem { Label("Subjects", systemImage: PhoneTab.subjects.icon) }
            .tag(PhoneTab.subjects)
            // Go: the big buttons (capture, a task, say it, find) and a tile for every place
            phoneStack(.go, $morePath) {
                PhoneGoTab(open: openFromGo)
            }
            .tabItem { Label("Go", systemImage: PhoneTab.go.icon) }
            .badge(store.snapshot.isDataFolder ? store.planning.openCount(nil) : 0)
            .tag(PhoneTab.go)
        }
        .modifier(FootHolds(place: [AnyHashable(tab), AnyHashable(phonePath(tab))]))
        .overlay(alignment: .bottom) { sidewaysFoot }
        .overlay { lowFoot }
        // a link in something over the tabs (an open task's Linked rows) opens on the tab that shows, with Back to where you were
        .onReceive(NotificationCenter.default.publisher(for: PagePushes.name)) { n in
            if let s = n.userInfo?["screen"] as? Screen { pushOnPhone(s) }
        }
        // Claude opened from a screen (Today's menu, a task, Plan with Claude's result): a sheet over the tabs
        .sheet(isPresented: Binding(get: { ClaudeChatSession.shared.presented != nil }, set: { if !$0 { ClaudeChatSession.shared.presented = nil } })) {
            NavigationStack {
                ClaudeChatView(conversation: ClaudeChatSession.shared.presented ?? "main", onClose: { ClaudeChatSession.shared.presented = nil })
            }
            .environment(store)
        }
        // a board takes the whole phone; its sidebar button (and Close) go back to the tabs
        .fullScreenCover(item: Binding(get: { store.openBoard }, set: { store.openBoard = $0 })) { target in
            BoardPanes(main: target, columns: Binding(get: { .detailOnly }, set: { if $0 != .detailOnly { store.openBoard = nil } }))
        }
    }

    /// A tile on Go: Today and the Calendar are tabs of their own, a subject or a notebook opens on Subjects, the rest push on Go.
    private func openFromGo(_ s: Screen) {
        switch s {
        case .today: tab = .today; todayPath = []
        case .calendar: tab = .calendar; calendarPath = []
        case .study where StudyLibrary.shared.hasStudy: tab = .study; studyPath = []
        case .notebook, .boardSearch, .boards, .subject: tab = .subjects; subjectsPath = [s]
        default: morePath.append(s)
        }
    }

    private func pushOnPhone(_ s: Screen) {
        switch tab {
        case .today: todayPath.append(s)
        case .calendar: calendarPath.append(s)
        case .study: studyPath.append(s)
        case .subjects: subjectsPath.append(s)
        case .go: morePath.append(s)
        }
    }

    /// A tab's stack: its screens push onto it, with the undo bar and the floating + over it (above the tab bar).
    private func phoneStack<Root: View>(_ which: PhoneTab, _ path: Binding<[Screen]>, @ViewBuilder _ root: () -> Root) -> some View {
        let content = root()
        return NavigationStack(path: path) {
            content.modifier(PhoneFoot(top: nil, tab: which))
                .navigationDestination(for: Screen.self) { s in
                    screenView(s, go: { path.wrappedValue.append($0) }).modifier(PhoneFoot(top: s, tab: which))
                }
        }
        // (on its side the iPhone has them on the tab bar's own row, over the whole tab view: PhoneSideways)
        .overlay(alignment: .bottomTrailing) { if !PhoneSideways.on(tall) { FootPlace(low: false) { phoneAdd(which, path.wrappedValue) }.padding(.trailing, 18).modifier(AboveUndoBar(rest: 18, lifted: 84)) } }
        .overlay(alignment: .bottomLeading) { phonePills(which, path.wrappedValue) }
        // (the "Opening…" sign at the top, OpeningSign.swift, rides in the same overlay: no new modifier in this long chain)
        .overlay(alignment: .bottom) { ZStack(alignment: .bottom) { OpeningSign(); LivePill(); SlidingUndoBar() }.padding(.bottom, path.wrappedValue.last == .browser ? PhoneBrowser.barRoom : 0).modifier(OverLowFoot()) }
    }

    /// the pages where the floating + would lie on something of their own (why: in `phoneAdd`)
    private func ownAdd(_ page: Screen?) -> Bool {
        switch page {
        case .claude?, .browser?, .settings?, .wallet?: return true
        default: return page?.hasChat == true
        }
    }

    /// The floating +: one button that opens the Capture box, on every screen with nothing of its own at the foot.
    @ViewBuilder
    private func phoneAdd(_ which: PhoneTab, _ path: [Screen]) -> some View {
        // the Calendar has its own + (a new event) in its bottom bar; Claude has its box and send button there; Settings has no
        // tasks to add, and the + would cover its last row's value (About › Day starts at); Messages has its own send button there
        // the Wallet has its own + in its bar, and this one sat on "Open with Face ID"
        // Go's own first screen has Capture and Photo as big buttons, so no + there either
        let goRoot = which == .go && path.isEmpty
        if which != .calendar && !goRoot && !KeyboardWatch.shared.ownFoot && !ownAdd(path.last) && store.snapshot.isDataFolder && store.snapshot.readOnlyReason == nil && !KeyboardWatch.shared.up {
            // one button, not three (Dec 10 2026): a tap opens the one Capture box (Claude sorts it); a hold has Photo (the same box
            // on the camera), Say it, and feedback on this screen (the feedback and camera buttons stood above it on every screen)
            PhonePlus(label: "Capture", id: "phone-add") { addFrom(which, path.last) }
            .contextMenu {
                Button { store.capture = .init(workstream: nil, parent: nil, plan: nil, camera: true) } label: { Label("Photo", systemImage: "camera") }
                    .accessibilityIdentifier("phone-sortit")
                Button { store.sayIt = true } label: { Label("Say it", systemImage: "mic") }
                Button { LiveSession.shared.toggle(store) } label: { Label(LiveSession.shared.on ? "Stop Nexus Live" : "Nexus Live", systemImage: "waveform") }
                    .accessibilityIdentifier("live-start")
                Button { store.feedback = .init(screen: path.last?.feedbackName(store) ?? phoneRootName(which), shot: FeedbackPictures.screen()) } label: {
                    Label("Feedback on this screen", systemImage: "bubble.left")
                }
                .accessibilityIdentifier("feedback-button")
            }
        }
    }

    /// A recording (not on Recordings, which has its own Stop) and the running timer, over every tab (Snap, Stop; the timer's task opens on a tap).
    @ViewBuilder
    private func phonePills(_ which: PhoneTab, _ path: [Screen]) -> some View {
        let recording = RecordingService.shared.active.map { !$0.filming } == true && path.last != .recordings
        let timing = showsTimer(which, path) && !PhoneSideways.on(tall)
        // (nor over the box you write in: Claude's and Messages' are down there)
        // (nor over the Browser's bar: a page there has the whole screen)
        if (recording || timing) && path.last != .browser && path.last != .claude && path.last?.hasChat != true && !KeyboardWatch.shared.up && !KeyboardWatch.shared.ownFoot {
            VStack(alignment: .leading, spacing: 8) {
                if recording { RecordingPill() }
                if timing { RunningTimerPill().transition(.move(edge: .bottom).combined(with: .opacity)) }
            }
            .padding(.leading, 16)
            .padding(.trailing, 92)
            .modifier(AboveUndoBar(rest: 22, lifted: 88))
            .modifier(OverLowFoot())
            .animation(.snappy, value: recording)
        }
    }

    private func showsTimer(_ which: PhoneTab, _ path: [Screen]) -> Bool {
        // (Go's own first screen, Time's Timer tab and the Second screen show the timer, with Stop, themselves)
        let showsOwnTimer: Bool = (which == .go && path.isEmpty) || path.last == .second || (path.last == .time && TimeTracker.shared.onDial)
        return store.snapshot.isDataFolder && TimeTracker.shared.current != nil && !showsOwnTimer
    }

    /// The timer (its clock and Stop) left of the tab bar and the + right of it, with the iPhone on its side.
    @ViewBuilder
    private var sidewaysFoot: some View {
        if PhoneSideways.on(tall) {
            let path = phonePath(tab)
            HStack {
                if showsTimer(tab, path) && path.last != .browser && path.last != .claude && path.last?.hasChat != true && !KeyboardWatch.shared.up && !KeyboardWatch.shared.ownFoot {
                    RunningTimerPill(short: true)
                }
                Spacer(minLength: 0)
                phoneAdd(tab, path)
            }
            .padding(.horizontal, 12)
        }
    }

    /// The foot while the tab bar is gone, over the whole tab view: at the left the tab that shows, which brings the bar back, at the
    /// right the + on the same line. The Calendar's own + too, which asks the Calendar for its new event.
    @ViewBuilder
    private var lowFoot: some View {
        if !PhoneSideways.on(tall) {
            let path = phonePath(tab)
            FootPlace(low: true) {
                HStack(spacing: 0) {
                    PhoneTabsBack(icon: tab.icon, waits: waits(tab))
                    Spacer(minLength: 0)
                    if tab == .calendar && path.isEmpty {
                        PhonePlus(label: "New event", id: "cal-new-event") { PhoneFootState.shared.newEvents += 1 }
                    } else {
                        phoneAdd(tab, path)
                    }
                }
            }
            .padding(.horizontal, 21).padding(.bottom, 21)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            .ignoresSafeArea(.container, edges: .bottom)
        }
    }

    /// The tab has a badge.
    private func waits(_ which: PhoneTab) -> Bool {
        switch which {
        case .study: return StudyLibrary.shared.dueTotal > 0
        case .go: return store.snapshot.isDataFolder && store.planning.openCount(nil) > 0
        default: return false
        }
    }

    private func phonePath(_ which: PhoneTab) -> [Screen] {
        switch which {
        case .today: return todayPath
        case .calendar: return calendarPath
        case .study: return studyPath
        case .subjects: return subjectsPath
        case .go: return morePath
        }
    }

    /// A tab's first screen (for app feedback's screen name).
    private func phoneRootName(_ which: PhoneTab) -> String {
        switch which {
        case .today: return "Today"
        case .calendar: return "Calendar"
        case .study: return "Study"
        case .subjects: return "Subjects"
        case .go: return "Go"
        }
    }

    /// The floating +: into the workstream on screen, planned today on Today, else the Inbox.
    private func addFrom(_ which: PhoneTab, _ top: Screen?) {
        if case .workstream(let w)? = top { store.capture = .init(workstream: w, parent: nil, plan: nil); return }
        if case .school(let w)? = top { store.capture = .init(workstream: w, parent: nil, plan: nil); return }
        store.capture = .init(workstream: nil, parent: nil, plan: which == .today && top == nil ? store.today : nil)
    }

    /// A screen asked for from elsewhere (a Spotlight result, a key): the tab that has it, or pushed on More.
    private func showOnPhone(_ s: Screen) {
        switch s {
        case .today: tab = .today; todayPath = []
        case .calendar: tab = .calendar; calendarPath = []
        case .study where StudyLibrary.shared.hasStudy: tab = .study; studyPath = []
        case .notebook, .boardSearch, .boards, .subject: tab = .subjects; subjectsPath = [s]
        case .launcher: tab = .go; morePath = []
        default: tab = .go; morePath = [s]
        }
    }
}

/// The iPhone on its side: the timer and the + stood in a row of their own over the tab bar and took a third of the height left for the
/// page. iOS 26's tab bar is a short capsule in the middle with room either side, so they go there. An iPhone too narrow for all three
/// (under 800 points on its side) and iOS before 26, whose bar runs edge to edge, keep them above it.
@MainActor
enum PhoneSideways {
    static func on(_ height: UserInterfaceSizeClass?) -> Bool {
        guard #available(iOS 26.0, *), Device.isPhone, height == .compact else { return false }
        let size = UIScreen.main.bounds.size
        return max(size.width, size.height) >= 800
    }
}

/// Room at a page's foot for the running timer and the + that float there on the iPhone: the page still runs under them, and its last
/// rows scroll clear of them (they sat on top of whatever ended there). Pages with a bar of their own at the foot, and the web, keep
/// their whole height.
private struct PhoneFoot: ViewModifier {
    let top: Screen?
    let tab: RootView.PhoneTab
    @Environment(\.verticalSizeClass) private var tall

    private var bare: Bool {
        switch top {
        case .claude, .calendar, .messages, .studyFriends, .browser, .youtube: return true
        // (a tool's own page leaves that room itself)
        case .mytools(let id): return !id.isEmpty
        case nil: return tab == .calendar || tab == .go
        default: return false
        }
    }

    /// A box to write in stands at the page's foot, or the page hides the tab bar itself: its scrolling moves nothing.
    private var stays: Bool {
        switch top {
        case .claude, .browser: return true
        default: return top?.hasChat == true
        }
    }

    /// The tab bar is away: scrolled away, or by the page itself. (The Browser and a book say it too, further in; with the two of one
    /// mind it doesn't matter which the system hears.)
    private var barGone: Bool { PhoneFootState.shared.low || top == .browser || BookQuiet.shared.on }

    /// the Calendar says itself which of its scroll views moves the foot
    private var feedsItself: Bool { top == .calendar || (top == nil && tab == .calendar) }

    @ViewBuilder
    private func fed(_ content: Content) -> some View {
        if feedsItself { content } else { content.feedsPhoneFoot() }
    }

    func body(content: Content) -> some View {
        fed(content)
        .environment(\.overPhoneFoot, !stays)
        // (a page can be pushed without the tab's path knowing: its coming and the other's going are what tells)
        .onAppear { PhoneFootState.shared.reset() }
        .onDisappear { PhoneFootState.shared.reset() }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            // (on its side only a recording stands over the page)
            let sideways: Bool = PhoneSideways.on(tall) && RecordingService.shared.active == nil
            let floats: CGFloat = bare || sideways || KeyboardWatch.shared.up || KeyboardWatch.shared.ownFoot ? 0 : 70
            // (and the tab bar's own height while it is scrolled away, on every page: what a page leaves free never changes)
            Color.clear.frame(height: floats + (PhoneFootState.shared.low ? PhoneFootState.shared.barHeight : 0))
                .allowsHitTesting(false).accessibilityHidden(true)
        }
        .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.bottom } action: { PhoneFootState.shared.measured($0) }
        .toolbar(barGone ? .hidden : .automatic, for: .tabBar)
    }
}

extension Screen {
    /// a chat's box and send button are at its foot (or on the page it opens): nothing floats over them
    var hasChat: Bool { self == .messages || self == .studyFriends }
}

/// The links of a page opened on top (a Study page, the question bank) on the iPad: RootView opens them (openOnTop). A closure
/// handed to a page from `navigationDestination(for:)` that set RootView's state itself was ignored (the push never reached the
/// path, Dec 2 2026), so the pages ask here and RootView, watching, does it.
/// The page on top of the iPad's detail stack, as it last showed (nil: the screen's first page): what tells RootView whether a
/// change to the path reached the column (setPath).
enum DetailTop {
    nonisolated(unsafe) static var shown: Screen?
}

enum PagePushes {
    static let name = Notification.Name("NexusPushPage")
    static func ask(_ s: Screen) {
        NavTrace.note("page asks \(s)")
        NotificationCenter.default.post(name: name, object: nil, userInfo: ["screen": s])
    }
}

/// Picks a screen in the iPad's sidebar (a workstream just made opens there, and the sidebar follows); nil on the iPhone.
private struct SelectScreenKey: EnvironmentKey { static let defaultValue: ((Screen) -> Void)? = nil }
/// The iPad's sidebar list picking the screen it already has: the board closes, and the screens a link opened on top go.
private struct ScreenAgainKey: EnvironmentKey { static let defaultValue: (() -> Void)? = nil }
/// Where a page inside a screen opens another on top (the stack's path, so Back goes one page at a time); nil outside a screen.
private struct PushPageKey: EnvironmentKey { static let defaultValue: ((Screen) -> Void)? = nil }
extension EnvironmentValues {
    var pushPage: ((Screen) -> Void)? {
        get { self[PushPageKey.self] }
        set { self[PushPageKey.self] = newValue }
    }
    var selectScreen: ((Screen) -> Void)? {
        get { self[SelectScreenKey.self] }
        set { self[SelectScreenKey.self] = newValue }
    }
    var screenAgain: (() -> Void)? {
        get { self[ScreenAgainKey.self] }
        set { self[ScreenAgainKey.self] = newValue }
    }
}

private extension View {
    /// The laptop's pinned Claude column (Ctrl+Shift+J): the ✦ in the screen's toolbar opens the conversation beside it. Left of
    /// it, while the tab row is folded, the button that brings the row back.
    @MainActor
    func claudeColumnButton(_ s: Screen, store: NexusStore, tabs: NavTabs, looking: @escaping (Screen) -> String) -> some View {
        toolbar {
            if !tabs.shown {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { withAnimation(.snappy) { tabs.shown = true } } label: { Label("Show the tabs", systemImage: "square.on.square") }
                        .accessibilityIdentifier("tabs-unfold")
                }
            }
            // (a book has Ask Claude in its own bar, about the words picked in it)
            if s != .claude && !s.isBook && store.snapshot.isDataFolder {
                ToolbarItem(placement: .topBarTrailing) {
                    let claude = ClaudeChatSession.shared
                    Button {
                        if claude.presented == nil { ClaudeChatSession.open(looking: looking(s)) } else { claude.presented = nil }
                    } label: {
                        Label("Claude", systemImage: claude.presented == nil ? "sparkles" : "sparkles.rectangle.stack.fill")
                    }
                    .accessibilityIdentifier("claude-column")
                }
            }
        }
    }
}

/// The window router's asks (WindowRouter: a task to open, the add sheet, Ideas, the quick page, Go, a photo, a share, a link),
/// each answered by `answer`. Kept out of the window's body, whose chain of modifiers grew past what the type checker can do in
/// time (iPad train 12 run 2).
private struct RouterAsks: ViewModifier {
    let router: WindowRouter
    let answer: () -> Void

    func body(content: Content) -> some View {
        content
            .onChange(of: router.openTask) { _, _ in answer() }
            .onChange(of: router.addSheet) { _, _ in answer() }
            .onChange(of: router.ideas) { _, _ in answer() }
            .onChange(of: router.quick) { _, _ in answer() }
            .onChange(of: router.go) { _, _ in answer() }
            .onChange(of: router.photo) { _, _ in answer() }
            .onChange(of: router.shareIn?.id) { _, _ in answer() }
            .onChange(of: router.link) { _, _ in answer() }
            .onChange(of: router.lookUp) { _, _ in answer() }
            .onChange(of: router.live) { _, _ in answer() }
            .nexusPdfHost()
    }
}
