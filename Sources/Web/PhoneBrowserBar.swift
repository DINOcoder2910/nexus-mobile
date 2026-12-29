import SwiftUI
import WebKit
import NexusCore

// The iPhone's Browser (Dec 29 2026, his "the browser window is so small and there is so much stuff up and down … no way to see the
// url or quickly switch between tabs"; the drawing: phone-browser). The page has the whole screen: no title, no tab bar, no floating +.
// One bar at the foot holds Back, the site, the tabs and ⋯, and shrinks to the site while he reads down. The page itself, its start
// page and its lists are BrowserPage, as on the iPad.

struct PhoneBrowser: View {
    /// what the bar takes of the page's foot, over the home bar's strip
    static let barRoom: CGFloat = 56
    /// a recording is running (one that films has its own page)
    static var recording: Bool { RecordingService.shared.active.map { !$0.filming } == true }
    @Environment(NexusStore.self) private var store
    private var tabs: PhoneWebTabs { .shared }

    var body: some View {
        let m = tabs.page
        BrowserPage(model: m).id(ObjectIdentifier(m))
            .environment(\.browserTab, m.tab)
            .accessibilityHidden(tabs.listing)
            .overlay { if tabs.listing { PhoneTabsPage() } }
            .background { KeepsPhoneTabs() }
            .toolbar(.hidden, for: .navigationBar)
            .toolbar(.hidden, for: .tabBar)
            .onReceive(NotificationCenter.default.publisher(for: NavTabs.openWeb)) { tabs.openWeb($0) }
            .onReceive(NotificationCenter.default.publisher(for: NavTabs.steer)) { tabs.steer($0) }
            .onReceive(NotificationCenter.default.publisher(for: NavTabs.closeSites)) { n in
                let gone = tabs.closeSites(n)
                if gone > 0 { store.toast = .init(message: "Closed \(gone) tab\(gone == 1 ? "" : "s")") }
            }
            .onDisappear { tabs.listing = false }
    }
}

/// Writes the tabs down as they change; a view of its own, so a page's title draws nothing else again.
private struct KeepsPhoneTabs: View {
    var body: some View {
        Color.clear.accessibilityHidden(true)
            .onChange(of: PhoneWebTabs.shared.now, initial: true) { PhoneWebTabs.shared.keep() }
    }
}

extension BrowserPage {
    var phonePage: some View {
        // (Watching mode has a bar of its own at the top, with Back, Done and the rest in ⋯)
        let watching: Bool = model.watching != nil && !model.showStart
        return VStack(spacing: 0) {
            if let w = model.watching, watching {
                WatchBar(watch: w, model: model).background { keys }
                PhoneWatchLine(model: model)
            }
            if let c = model.coursera, !model.showStart {
                CourseraBar(model: model, here: c, open: { open($0) }, book: { b, page in if let p = b.path { pdf = PdfOpen(path: p, page: page) } })
                Divider()
            }
            ZStack {
                BrowserWeb(web: model.web, foot: (watching ? 0 : PhoneBrowser.barRoom) + stripHeight)
                    .ignoresSafeArea(.container, edges: .bottom)
                if model.video != nil && !model.showStart { videoPane }
                if let w = model.watching, w.countdown != nil, !model.showStart { NextEpisodeCard(watch: w) }
                if model.showStart { start.background(Kit.page) }
                if let page = library { libraryPage(page) }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) { phoneFoot(watching) }
        }
        // (the keyboard stands under the address being typed, not under the page: it isn't laid out again)
        .ignoresSafeArea(editing ? .keyboard : [], edges: .bottom)
        .background { PhonePageStrip(model: model, plain: library != nil || model.video != nil || watching) }
        .accessibilityHidden(editing)
        .overlay {
            if editing {
                PhoneAddress(model: model, bookmarks: lists.bookmarks, go: { model.go($0) }, open: { open($0) }, close: { editing = false })
            }
        }
        .onChange(of: model.address) { PhoneWebTabs.shared.bar.whole() }
        .onChange(of: model.showStart) { PhoneWebTabs.shared.bar.whole() }
    }

    private func phoneFoot(_ watching: Bool) -> some View {
        VStack(spacing: 0) {
            VStack(spacing: 0) { WebVoiceStrip(model: model) }
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { stripHeight = $0 }
            if !watching {
                PhoneBrowserBar(model: model, hidden: editing, edit: { library = nil; editing = true }, leave: { dismiss() }) { phoneMore }
                    .background { keys }
            }
        }
    }

    /// ⋯: what he does most in a row at the top, the page's own list, and the way out
    @ViewBuilder private var phoneMore: some View {
        // (the recording's own pill isn't over a page: its Stop is here, and ⋯ shows a red dot)
        if PhoneBrowser.recording {
            Button(role: .destructive) { Task { await RecordingService.shared.stop() } } label: { Label("Stop recording", systemImage: "stop.circle") }
                .accessibilityIdentifier("browser-stop-recording")
            Divider()
        }
        if model.showStart {
            Button { WebVoice.shared.toggle(model) } label: {
                Label(WebVoice.shared.on ? "Stop listening" : "Use by voice", systemImage: WebVoice.shared.on ? "mic.slash" : "mic")
            }
            .accessibilityIdentifier("browser-voice")
            if !model.address.isEmpty {
                Button { model.showStart = false } label: { Label("Back to the page", systemImage: "doc.richtext") }
                    .accessibilityIdentifier("browser-start")
            }
        } else {
            ControlGroup {
                Button { model.web.goForward() } label: { Label("Forward", systemImage: "chevron.right") }
                    .disabled(!model.canForward).accessibilityIdentifier("browser-forward")
                // (not on a Coursera course's page: Nexus never reads those)
                if CourseraAddress.mayReadPage(model.address) {
                    Button { Task { await openReader() } } label: { Label("Reader", systemImage: "book") }
                        .accessibilityIdentifier("browser-reader-btn")
                }
                Button { setBookmark(!bookmarked) } label: { Label(bookmarked ? "Remove bookmark" : "Bookmark", systemImage: bookmarked ? "star.fill" : "star") }
                    .accessibilityIdentifier("browser-star")
                if let u = URL(string: WebLists.cleanURL(model.address)) {
                    Button { PdfShare.present(u) } label: { Label("Share", systemImage: "square.and.arrow.up") }
                        .accessibilityIdentifier("browser-share")
                }
            }
            if Quizlet.isSet(model.address) { quizletMenu }
            Button { model.showStart = true } label: { Label("Start page", systemImage: "square.grid.2x2") }
                .accessibilityIdentifier("browser-start")
            keepItems
            pinItem
            sendItem
            watchItem
            // (the rest a step in, so the way out shows without sliding the menu)
            Menu {
                voiceItem
                translateItems
                passwordItem
                linkItems
            } label: { Label("More", systemImage: "ellipsis") }
                .accessibilityIdentifier("browser-more")
        }
        Divider()
        Button { dismiss() } label: { Label("Leave the Browser", systemImage: "rectangle.portrait.and.arrow.right") }
            .accessibilityIdentifier("browser-leave")
    }
}

/// A show's page loading, under Watching mode's bar
private struct PhoneWatchLine: View {
    let model: BrowserModel
    var body: some View {
        if model.progress < 1 {
            ProgressView(value: model.progress).progressViewStyle(.linear).frame(height: 2).tint(Theme.accent)
        } else { Divider() }
    }
}

/// Behind the clock and beside the page on its side: the page's own colour, where the clock can be read on it.
private struct PhonePageStrip: View {
    let model: BrowserModel
    /// something of Nexus's own is there, not the page
    let plain: Bool
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        (colour ?? Kit.page).ignoresSafeArea()
    }
    private var colour: Color? {
        guard !plain, !model.showStart, let tone = model.tone else { return nil }
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        guard tone.getRed(&r, green: &g, blue: &b, alpha: &a), a > 0.9,
              PageStripColour.suits(red: Double(r), green: Double(g), blue: Double(b), dark: scheme == .dark) else { return nil }
        return Color(uiColor: tone)
    }
}

/// The one bar at the foot.
struct PhoneBrowserBar<More: View>: View {
    let model: BrowserModel
    /// the address is being typed over it
    let hidden: Bool
    let edit: () -> Void
    let leave: () -> Void
    @ViewBuilder let more: () -> More
    @Environment(\.space) private var space
    @Environment(\.accessibilityReduceMotion) private var still
    @GestureState private var drag: CGFloat = 0
    private var tabs: PhoneWebTabs { .shared }
    private var side: CGFloat { space.compact ? 44 : 48 }

    var body: some View {
        let small = tabs.bar.small && !model.showStart
        ZStack(alignment: .bottom) {
            // (its room stays the same whatever shows, so the page never moves; while he types on a page the keyboard has the foot)
            Color.clear.allowsHitTesting(false).accessibilityHidden(true)
            if !hidden && !KeyboardWatch.shared.up {
                if small { mini.transition(.opacity) } else { whole.transition(.opacity) }
            }
        }
        .frame(height: PhoneBrowser.barRoom)
        .animation(still ? nil : .easeOut(duration: 0.15), value: small)
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    private var whole: some View {
        HStack(spacing: 8) {
            backButton
            pill
            tabsButton
            Menu { more() } label: {
                round("ellipsis").overlay(alignment: .topTrailing) {
                    if PhoneBrowser.recording { Circle().fill(Color.red).frame(width: 10, height: 10).padding(3) }
                }
            }
                .menuOrder(.fixed)
                .accessibilityLabel(PhoneBrowser.recording ? "Page actions, recording" : "Page actions").accessibilityIdentifier("browser-menu")
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 12)
        .frame(maxWidth: 620)
        .padding(.bottom, 4)
    }

    private func round(_ sign: String) -> some View {
        Image(systemName: sign).font(.nx(.body, .semibold)).foregroundStyle(Kit.ink)
            .frame(width: side, height: side)
            .barGlass(Circle())
            .contentShape(Circle())
    }

    // MARK: Back

    private var backButton: some View {
        Menu {
            let earlier: [WKBackForwardListItem] = model.canBack ? model.earlier : []
            ForEach(Array(earlier.enumerated()), id: \.offset) { _, p in
                Button(p.title?.isEmpty == false ? p.title! : WebLists.site(p.url.absoluteString)) { model.showStart = false; model.web.go(to: p) }
            }
            if !earlier.isEmpty { Divider() }
            Button(action: leave) { Label("Leave the Browser", systemImage: "rectangle.portrait.and.arrow.right") }
        } label: { round("chevron.left") } primaryAction: { back() }
            .menuOrder(.fixed)
            .accessibilityLabel("Back").accessibilityIdentifier("browser-back")
    }
    /// A page back; the start page goes back to the page behind it; a tab's first page leaves the Browser.
    private func back() {
        if model.showStart {
            if model.address.isEmpty { leave() } else { model.showStart = false }
        } else if model.canBack { model.web.goBack() } else { leave() }
    }

    // MARK: the address

    private var pill: some View {
        HStack(spacing: 0) {
            Button(action: edit) {
                let site = WebLists.site(model.address)
                Text(model.showStart || site.isEmpty ? "Search or address" : site)
                    .font(.nx(.callout)).foregroundStyle(model.showStart ? Kit.muted : Kit.ink)
                    .lineLimit(1).truncationMode(.middle)
                    .padding(.leading, model.showStart ? 12 : 16)
                    .offset(x: drag * 0.3)
                    .frame(maxWidth: .infinity).frame(height: side)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Address")
            .accessibilityValue(model.showStart ? "" : model.address)
            .accessibilityHint("Swipe sideways for another tab")
            .accessibilityIdentifier("browser-address")
            if model.showStart { Color.clear.frame(width: 12, height: 1) } else { PhoneReload(model: model, side: side) }
        }
        .overlay(alignment: .bottomLeading) { PhoneProgress(model: model) }
        .clipShape(Capsule())
        .barGlass(Capsule())
        .highPriorityGesture(
            DragGesture(minimumDistance: 16)
                .updating($drag) { v, d, _ in d = abs(v.translation.width) > abs(v.translation.height) ? v.translation.width : 0 }
                .onEnded { v in
                    let x = v.translation.width
                    if abs(x) > 40, abs(x) > abs(v.translation.height) { swiped(next: x < 0) }
                }
        )
        .accessibilityAction(named: "Next tab") { swiped(next: true) }
        .accessibilityAction(named: "Tab before") { swiped(next: false) }
    }
    private func swiped(next: Bool) {
        switch PhoneTabs.swipe(next: next, tabs: tabs.tabs, active: tabs.active) {
        case .show(let id): tabs.show(id)
        case .new: tabs.new()
        case .stay: break
        }
    }

    /// while he reads down: the site alone, on a target as tall as any other
    private var mini: some View {
        Button { tabs.bar.whole() } label: {
            Text(WebLists.site(model.address)).font(.nx(.footnote)).foregroundStyle(Kit.ink).lineLimit(1).truncationMode(.middle)
                .padding(.horizontal, 14).frame(height: 30)
                .barGlass(Capsule())
                .frame(maxWidth: 240, minHeight: 44, alignment: .bottom)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Show the Browser's bar").accessibilityValue(WebLists.site(model.address))
        .accessibilityIdentifier("browser-mini")
    }

    // MARK: tabs

    private var tabsButton: some View {
        Menu {
            Button { tabs.new() } label: { Label("New tab", systemImage: "plus") }
            Button { tabs.close(tabs.active) } label: { Label("Close this tab", systemImage: "xmark") }
            Divider()
            ForEach(tabs.tabs) { t in
                Button { tabs.show(t.id) } label: {
                    if t.id == tabs.active { Label(t.words, systemImage: "checkmark") } else { Text(t.words) }
                }
            }
        } label: {
            Text("\(tabs.ids.count)").font(.nx(.caption2, .bold)).monospacedDigit().foregroundStyle(Kit.ink)
                .lineLimit(1).minimumScaleFactor(0.6).frame(width: 18, height: 18)
                .padding(2)
                .overlay { RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Kit.ink, lineWidth: 1.8) }
                .frame(width: side, height: side)
                .barGlass(Circle())
                .contentShape(Circle())
        } primaryAction: {
            tabs.photograph()
            tabs.laptopSide = false
            tabs.listing = true
        }
        .menuOrder(.fixed)
        .accessibilityLabel("Tabs").accessibilityValue("\(tabs.ids.count)").accessibilityIdentifier("browser-tabs")
    }
}

extension PhoneTabs.Tab {
    /// what a tab is called in a list
    var words: String { url.isEmpty ? "Start page" : (title.isEmpty ? WebLists.site(url) : title) }
}

/// Reload, or Stop while the page loads; with the line below, the only parts of the bar that watch the loading.
private struct PhoneReload: View {
    let model: BrowserModel
    let side: CGFloat
    var body: some View {
        let loading = model.progress < 1
        Button { if loading { model.web.stopLoading() } else { model.web.reload() } } label: {
            Image(systemName: loading ? "xmark" : "arrow.clockwise").font(.nx(.callout, .medium)).foregroundStyle(Kit.ink)
                .frame(width: 44, height: side).contentShape(Rectangle())
        }
        .accessibilityLabel(loading ? "Stop" : "Reload")
    }
}
private struct PhoneProgress: View {
    let model: BrowserModel
    var body: some View {
        if model.progress < 1 && !model.showStart {
            GeometryReader { g in
                Theme.accent.frame(width: max(12, g.size.width * model.progress), height: 2).frame(maxHeight: .infinity, alignment: .bottom)
            }
            .allowsHitTesting(false).accessibilityHidden(true)
        }
    }
}

/// The address being typed: the whole of it picked, so a key replaces it, and above it where he may want to go: his open tabs first,
/// then pages from before, then a search.
struct PhoneAddress: View {
    let model: BrowserModel
    let bookmarks: [WebLists.Bookmark]
    let go: (String) -> Void
    let open: (String) -> Void
    let close: () -> Void
    @State private var words = ""
    /// what stood there first: until he changes it, it isn't looked for
    @State private var first = ""
    @FocusState private var on: Bool
    @Environment(\.space) private var space
    private var side: CGFloat { space.compact ? 44 : 48 }
    private var typed: String { words == first ? "" : words.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        let tabs = PhoneWebTabs.shared
        let marked = Set(bookmarks.map(\.url))
        let before = BrowserHistory.shared.visits.map { PhoneTabs.Page(url: $0.url, title: $0.title) } + bookmarks.map { PhoneTabs.Page(url: $0.url, title: $0.title) }
        let got = PhoneTabs.suggest(typed, tabs: tabs.tabs, active: tabs.active, before: before)
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                if !got.open.isEmpty {
                    head("On this iPhone")
                    ForEach(Array(got.open.enumerated()), id: \.element.id) { i, t in
                        row(title: t.words, under: WebLists.site(t.url), end: "Open tab") { SiteMark(url: t.url, size: 22) } press: { close(); tabs.show(t.id) }
                            .accessibilityIdentifier("browser-suggest-tab-\(i)")
                    }
                }
                if !got.before.isEmpty {
                    head("From before")
                    ForEach(Array(got.before.enumerated()), id: \.element.id) { i, p in
                        row(title: p.title.isEmpty ? WebLists.site(p.url) : p.title, under: WebLists.site(p.url)) {
                            Image(systemName: marked.contains(p.url) ? "bookmark" : "clock").foregroundStyle(Kit.muted)
                        } press: { close(); open(p.url) }
                            .accessibilityIdentifier("browser-suggest-page-\(i)")
                    }
                }
                if !typed.isEmpty, let to = WebLists.target(typed) {
                    let site = WebLists.site(to.absoluteString), search = site == "google.com"
                    head(search ? "Search" : "Address")
                    row(title: typed, under: search ? "Google" : site) {
                        Image(systemName: search ? "magnifyingglass" : "globe").foregroundStyle(Kit.muted)
                    } press: { submit() }
                        .accessibilityIdentifier("browser-suggest-search")
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 8)
            .frame(maxWidth: 652).frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.never)
        .safeAreaInset(edge: .bottom, spacing: 0) { field }
        .background(Kit.page.ignoresSafeArea())
        .swipeBack { close() }
        .onAppear {
            first = model.showStart ? "" : model.address
            words = first
        }
        .task { on = true }
        .onReceive(NotificationCenter.default.publisher(for: UITextField.textDidBeginEditingNotification)) { n in
            guard let f = n.object as? UITextField else { return }
            DispatchQueue.main.async { f.selectAll(nil) }
        }
    }

    private func submit() {
        let t = words.trimmingCharacters(in: .whitespacesAndNewlines)
        close()
        if !t.isEmpty, t != first { go(t) }
    }

    private var field: some View {
        HStack(spacing: 8) {
            HStack(spacing: 0) {
                TextField("Search or address", text: $words)
                    .textFieldStyle(.plain).font(.nx(.callout)).submitLabel(.go).autocorrectionDisabled().textInputAutocapitalization(.never).keyboardType(.webSearch)
                    .focused($on)
                    .onSubmit { submit() }
                    .padding(.leading, 16)
                    .frame(height: side)
                    .accessibilityIdentifier("browser-address")
                if !words.isEmpty {
                    Button { words = ""; on = true } label: {
                        Image(systemName: "xmark").font(.nx(.footnote, .semibold)).foregroundStyle(Kit.muted).frame(width: 44, height: side).contentShape(Rectangle())
                    }
                    .accessibilityLabel("Clear").accessibilityIdentifier("browser-address-clear")
                } else { Color.clear.frame(width: 16, height: 1) }
            }
            .background(Kit.rests, in: Capsule())
            .overlay { Capsule().strokeBorder(Theme.accent, lineWidth: 1).allowsHitTesting(false) }
            Button(action: close) {
                Text("Cancel").font(.nx(.callout)).foregroundStyle(Kit.ink).fixedSize().padding(.horizontal, 16).frame(height: side)
                    .barGlass(Capsule()).contentShape(Capsule())
            }
            .accessibilityIdentifier("browser-address-cancel")
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 12).padding(.vertical, 8)
        .frame(maxWidth: 620)
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    private func head(_ words: String) -> some View {
        Text(words).font(.nx(.footnote, .semibold)).foregroundStyle(Kit.muted).padding(.top, 14).padding(.bottom, 2).accessibilityAddTraits(.isHeader)
    }
    private func row(title: String, under: String, end: String = "", @ViewBuilder sign: () -> some View, press: @escaping () -> Void) -> some View {
        Button(action: press) {
            HStack(spacing: 12) {
                sign().font(.nx(.body)).frame(width: 24)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.nx(.callout)).foregroundStyle(Kit.ink).lineLimit(1)
                    Text(under).font(.nx(.footnote)).foregroundStyle(Kit.muted).lineLimit(1)
                }
                Spacer(minLength: 8)
                if !end.isEmpty { Text(end).font(.nx(.footnote)).foregroundStyle(Kit.muted).fixedSize() }
            }
            .frame(minHeight: space.row2)
            .overlay(alignment: .bottom) { Kit.line.frame(height: 0.5) }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

private extension View {
    /// Glass with most of the bar's own colour in it: over a white page in dark mode bare glass went grey and its white signs were
    /// hard to read.
    func barGlass<S: InsettableShape>(_ shape: S) -> some View {
        background(Kit.rests.opacity(0.82), in: shape).glassLayer(shape, solid: Kit.rests)
    }
}
