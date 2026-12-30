import SwiftUI
import NexusCore

/// The open board in the app's detail column, beside the sidebar (the board's bar shows and hides the sidebar). Side by side lives
/// inside it (SideBySide.swift); this view gives it the app's screens (Today, the Calendar) with the app's environment.
struct BoardPanes: View {
    @Environment(NexusStore.self) private var store
    @Environment(CalendarStore.self) private var calendar
    @Environment(SyncService.self) private var sync
    let main: NexusStore.BoardTarget
    @Binding var columns: NavigationSplitViewVisibility
    /// the tab row, folded over a board, shown or folded again
    var onTabs: (() -> Void)?

    var body: some View {
        BoardHost(target: main, root: store.folder, store: store, onClose: { NavTrace.note("board onClose"); store.openBoard = nil }, onSaved: { path in
            // a save writes inside the board's folder only: sync looks there, not at the whole data folder
            store.boardsChanged(touched: [path])
            HandwritingIndex.shared.boardSaved(path, root: store.folder)
        }, onSidebar: {
            withAnimation { columns = columns == .detailOnly ? .all : .detailOnly }
        }, onTabs: onTabs, makeScreen: { screen, close in
            let host = UIHostingController(rootView: SidePaneScreen(screen: screen, close: close)
                .environment(store).environment(calendar).environment(sync).tint(Theme.accent))
            // half the iPad's width: the screens lay out as they do on a narrow screen (the Planner stacks its days, and so on)
            host.traitOverrides.horizontalSizeClass = .compact
            return host
        })
        .id(main.id)
        // a swipe in from the left edge closes the board: back to the page it was opened from
        .swipeBack { store.openBoard = nil }
        .ignoresSafeArea()
        .toolbar(.hidden, for: .navigationBar)
        // solving a question: the whole screen is the board (no status bar, the home bar fades)
        .statusBarHidden(main.solve)
        .persistentSystemOverlays(main.solve ? .hidden : .automatic)
        // the "Opening…" sign over the board until it has been read (OpeningSign.swift)
        .overlay(alignment: .top) { OpeningSign() }
    }
}

/// An app screen in Side by side's second pane, in its own navigation, with a button to close the pane.
struct SidePaneScreen: View {
    let screen: SideScreen
    let close: () -> Void

    @Environment(NexusStore.self) private var store

    /// What leads elsewhere from the day's page: the pane closes, and on an iPhone the board, which covers the tabs.
    private func leave(_ s: Screen) {
        close()
        if Device.isPhone { store.openBoard = nil }
        PagePushes.ask(s)
    }

    /// No screen shows a bar in the iPad's pane, and Today shows none on an iPhone either (Dec 26 and 27: the pane had nothing to close it
    /// with), so there the close button has a line of its own.
    private var ownLine: Bool { !Device.isPhone || screen == .today }

    private var closer: some View {
        Button(action: close) { Image(systemName: "xmark") }.accessibilityLabel("Close this pane").accessibilityIdentifier("pane-close")
    }

    var body: some View {
        NavigationStack {
            Group {
                switch screen {
                case .today: TodayView()
                case .calendar: CalendarView()
                case .dayPage: DayPage(day: store.today, go: leave, barless: ownLine)
                }
            }
            .toolbar {
                if !ownLine {
                    ToolbarItem(placement: .topBarLeading) { closer }
                }
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            if ownLine {
                HStack {
                    closer.buttonStyle(KitButtonStyle(kind: .plain, small: true))
                    Spacer()
                }
                .padding(.horizontal, 12).padding(.top, 4)
                .background(Kit.page)
            }
        }
    }
}
