import NexusCore
import SwiftUI
import UIKit
import WebKit

/// A book a page opens on top of itself.
struct BookOpen: Identifiable, Hashable {
    let path: String
    var id: String { path }
}

/// The board a book was opened from on the iPad, for the page it opens on: asked for once, by that book's page.
@MainActor
struct BookFrom {
    static var shared: BookFrom?
    let book: String
    let board: String
    static func take(_ book: String) -> String? {
        defer { shared = nil }
        return shared?.book == book ? shared?.board : nil
    }
}

/// The book reader on the iPad and iPhone: the laptop's own reader laid out for touch, in a web view, for any .epub of the data folder.
/// The page is nexus `desktop/src/books/pad`, built into Resources/Tools/book.html; what they say to each other is BookPage.swift.
/// Its commands are answered by the shared Rust backend (nexus books.rs), and each file one writes (Book highlights/<book>.md: his
/// highlights and the place he stopped) goes to sync at once. The bar over it is the app's: what is open on the page lights its button.
struct BookView: View {
    let path: String
    /// a highlight to open at (its id), or a place ("3:120")
    var mark: String?
    var at: String?
    /// goes back to what it was opened over (a board on the iPhone); nil: the app's own Back, or Books
    var close: (() -> Void)?
    @Environment(NexusStore.self) private var store
    @Environment(\.isPresented) private var isPresented
    @Environment(\.dismiss) private var dismiss
    @Environment(\.selectScreen) private var selectScreen
    @Environment(\.pushPage) private var pushPage
    @Environment(\.openURL) private var openURL
    @Environment(\.colorScheme) private var scheme
    /// the board it was opened from (the iPad)
    @State private var board: String?
    @State private var title = ""
    @State private var state = BookPage.State()
    @State private var ready = false
    /// this build's core reads books; nil until it said
    @State private var knows: Bool?
    /// there is no page to show: this build has none, or it stopped again and again
    @State private var failed = BookBridge.page() == nil
    @State private var remote = BookRemote()
    @State private var width: CGFloat = 0
    @State private var preview: URL?
    @State private var pdf: PdfOpen?

    private var can: Bool { !failed && knows == true }
    /// no room for a button each: an iPhone, or a narrow half of the iPad's screen
    private var narrow: Bool { Device.isPhone || (width > 0 && width < 620) }
    private var quiet: Bool { can && BookQuiet.shared.on }

    var body: some View {
        Group {
            if failed || knows == false {
                EmptyNote(title: "This book can’t be opened here yet", detail: "The book and your highlights are safe. Read it on your laptop, or update Nexus on this \(Device.name).", icon: "book")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("book-failed")
            } else if knows == nil {
                LoadingNote(what: "Opening the book", page: true)
            } else {
                BookWeb(path: path, mark: mark, at: at, store: store, dark: scheme == .dark, remote: remote, onReady: { ready = true }, onFailed: { failed = true }) { answer($0) }
                    .id("\(store.folder.path)|\(path)")
                    .overlay { if !ready { LoadingNote(what: "Opening the book", page: true) } }
                    .task { try? await Task.sleep(for: .seconds(8)); ready = true }
            }
        }
        .background(Kit.page)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        // the page's own foot has where he is in the book: no floating + over it
        .ownFoot()
        .navigationTitle(title.isEmpty ? ((path as NSString).lastPathComponent as NSString).deletingPathExtension : title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            // on its own (a tab's first page), there is nothing under it to go back to: the shelf
            if let close = close ?? toBoard {
                ToolbarItem(placement: .topBarLeading) {
                    Button(action: close) { Label("Board", systemImage: "chevron.left") }
                        .tint(Kit.ink)
                        .accessibilityIdentifier("book-to-board")
                }
            } else if !isPresented {
                ToolbarItem(placement: .topBarLeading) {
                    Button { selectScreen?(.books) } label: { Label("Books", systemImage: "chevron.left") }
                        .accessibilityIdentifier("book-back")
                }
            }
            if can && narrow {
                ToolBarItems(plainMore: true) {
                    tool("Contents", "list.bullet", on: state.side == .toc, .contents)
                    tool("Text and page", "textformat.size", on: state.look, .look)
                } claude: { } main: { } more: {
                    row(marksName, "highlighter", .marks)
                    row("Find in the book", "magnifyingglass", .find)
                    row(state.talking ? "Stop listening" : "Listen", state.talking ? "stop.circle" : "headphones", .listen)
                    row("Ask Claude", "sparkles", .ask)
                }
            }
            if can && !narrow {
                ToolBarItems {
                    tool("Contents", "list.bullet", on: state.side == .toc, .contents)
                    marksTool
                    tool("Find in the book", "magnifyingglass", on: state.side == .find, .find)
                    tool(state.talking ? "Stop listening" : "Listen", "headphones", on: state.talking, .listen)
                    tool("Text and page", "textformat.size", on: state.look, .look)
                } claude: {
                    Button { remote.run(.ask) } label: { Label("Ask Claude", systemImage: "sparkles") }
                        .tint(Theme.claude)
                        .accessibilityIdentifier("book-ask")
                } main: { } more: { }
            }
        }
        .navigationBarBackButtonHidden(toBoard != nil)
        .swipeBack(toBoard)
        .onAppear { if board == nil { board = BookFrom.take(path) } }
        // reading in peace: a tap on the words hides the bars, another brings them back (the status bar: RootView)
        .toolbar(quiet ? .hidden : .automatic, for: .navigationBar)
        .toolbar(quiet && Device.isPhone ? .hidden : .automatic, for: .tabBar)
        .task { knows = await BooksHere.shared.look(store.folder) }
        .onDisappear { BookQuiet.shared.on = false }
        .onChange(of: failed) { _, f in if f { BookQuiet.shared.on = false } }
        .quickLookPreview($preview)
        .pdfPage($pdf)
    }

    /// Back to the board: this page goes first, or it would be under the board when that closes.
    private var toBoard: (() -> Void)? {
        guard let board else { return nil }
        return {
            dismiss()
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(100))
                store.openBoard = .init(path: board, focus: nil)
            }
        }
    }

    private var marksName: String { state.marks == 0 ? "Highlights" : "Highlights, \(state.marks)" }

    private func tool(_ name: String, _ icon: String, on: Bool, _ d: BookPage.Do) -> some View {
        Button { remote.run(d) } label: { Label(name, systemImage: icon).modifier(BookLit(on: on)) }
            // (the bar draws a button in its tint, whatever its label says)
            .tint(on ? Theme.accent : Kit.ink)
            // (a button in the bar doesn't pass "selected" on to VoiceOver, its name does)
            .accessibilityLabel(on && d != .listen ? "\(name), open" : name)
            .accessibilityIdentifier("book-\(d.rawValue)")
    }

    private var marksTool: some View {
        Button { remote.run(.marks) } label: {
            HStack(spacing: 4) {
                Image(systemName: "highlighter")
                if state.marks > 0 { Text("\(state.marks)").font(.nx(.footnote, .medium)).monospacedDigit() }
            }
            .modifier(BookLit(on: state.side == .marks))
        }
        .tint(state.side == .marks ? Theme.accent : Kit.ink)
        .accessibilityLabel(state.side == .marks ? "\(marksName), open" : marksName)
        .accessibilityIdentifier("book-marks")
    }

    private func row(_ name: String, _ icon: String, _ d: BookPage.Do) -> some View {
        Button { remote.run(d) } label: { Label(name, systemImage: icon) }
            .accessibilityIdentifier("book-\(d.rawValue)")
    }

    private func answer(_ a: BookPage.Ask) {
        switch a {
        case .title(let t, _): title = t
        case .state(let s): if s != state { state = s }
        case .chrome: withAnimation(.easeInOut(duration: 0.2)) { BookQuiet.shared.on.toggle() }
        case .web(let u): openURL(u)
        case .file(let f): open(f)
        case .claude(let text, let about): ClaudeChatSession.open(looking: BookPage.looking(text, about: about, title: title))
        case .copy(let t): UIPasteboard.general.string = t
        case .typing: break
        }
    }

    /// As Files opens it, over the book: another book on its page, a board, a PDF on its page, anything else in Quick Look.
    private func open(_ rel: String) {
        let url = store.folder.appendingPathComponent(rel)
        guard SyncPaths.isSafe(rel), FileManager.default.fileExists(atPath: url.path) else {
            store.toast = .init(message: "“\((rel as NSString).lastPathComponent)” isn’t on this \(Device.name) yet.")
            return
        }
        if BookPage.opens(rel) { (pushPage ?? selectScreen)?(.book(rel, nil, nil)) }
        else if rel.lowercased().hasSuffix(".board") { store.openBoard = .init(path: rel, focus: nil) }
        else if PdfOpen.isPDF(url) { pdf = PdfOpen(path: rel) }
        else { preview = url }
    }
}

/// A bar's button whose panel is open.
private struct BookLit: ViewModifier {
    let on: Bool
    func body(content: Content) -> some View {
        content
            .foregroundStyle(on ? Theme.accent : Kit.ink)
            .padding(.horizontal, 6).padding(.vertical, 4)
            .background(on ? Kit.accentWash : Color.clear, in: RoundedRectangle(cornerRadius: Kit.chipRadius, style: .continuous))
    }
}

/// Reading with the app's bars away. RootView hides the status bar by it.
@MainActor
@Observable
final class BookQuiet {
    static let shared = BookQuiet()
    var on = false
}

/// The bar's buttons, to the page that is open.
@MainActor
final class BookRemote {
    weak var web: WKWebView?
    func run(_ d: BookPage.Do) { web?.evaluateJavaScript(BookPage.run(d), completionHandler: nil) }
}

/// Whether this build's core reads books (one from before nexus books.rs says "unknown command"): asked once, off the main thread.
@MainActor
final class BooksHere {
    static let shared = BooksHere()
    private var asked: Task<Bool, Never>?

    func look(_ folder: URL) async -> Bool {
        let t = asked ?? Task.detached(priority: .userInitiated) { SharedBackend.shared.knows(BookPage.sign, folder: folder) }
        asked = t
        return await t.value
    }
}

private struct BookWeb: UIViewRepresentable {
    let path: String
    let mark: String?
    let at: String?
    let store: NexusStore
    let dark: Bool
    let remote: BookRemote
    let onReady: () -> Void
    let onFailed: () -> Void
    let onAsk: (BookPage.Ask) -> Void

    func makeCoordinator() -> BookBridge { BookBridge(path: path, store: store) }

    func makeUIView(context: Context) -> WKWebView {
        let bridge = context.coordinator
        bridge.onReady = onReady
        bridge.onFailed = onFailed
        bridge.onAsk = onAsk
        bridge.dark = dark
        bridge.mark = mark
        bridge.at = at
        let web = bridge.make()
        remote.web = web
        return web
    }

    func updateUIView(_ web: WKWebView, context: Context) {
        let bridge = context.coordinator
        bridge.onAsk = onAsk
        if bridge.dark != dark {
            bridge.dark = dark
            web.evaluateJavaScript(BookPage.theme(dark: dark), completionHandler: nil)
        }
        if bridge.mark != mark || bridge.at != at {
            // the same book asked for at another place
            bridge.mark = mark
            bridge.at = at
            if let go = BookPage.go(mark: mark, at: at) { web.evaluateJavaScript(go, completionHandler: nil) }
        }
    }

    static func dismantleUIView(_ web: WKWebView, coordinator: BookBridge) { coordinator.close(web) }
}

/// The page shows a bar of its own over picked words, so iOS's edit menu stays away from them; in a box he types in (Find, a note) it is
/// as ever. Copy itself still works, so an attached keyboard's Command-C copies.
final class BookWebView: WKWebView {
    /// a box on the page has the cursor
    var typing = false

    override func buildMenu(with builder: any UIMenuBuilder) {
        super.buildMenu(with: builder)
        // (.context is the edit menu; the attached keyboard's commands are the main menu's)
        guard builder.system == .context, !typing else { return }
        builder.replaceChildren(ofMenu: .root) { _ in [] }
    }

    /// Look Up, Translate and Share are asked for here and not through the builder.
    override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool {
        if !typing, NSStringFromSelector(action).hasPrefix("_") { return false }
        return super.canPerformAction(action, withSender: sender)
    }

    /// The book whose words `r` (WebKit's own text view) shows, while its own bar is the menu.
    static func reading(_ r: UIResponder) -> Bool {
        var at: UIResponder? = r
        while let x = at {
            if let b = x as? BookWebView { return !b.typing }
            at = x.next
        }
        return false
    }
}

@MainActor
final class BookBridge: NSObject, WKScriptMessageHandler, WKURLSchemeHandler, WKNavigationDelegate {
    let path: String
    let folder: URL
    var mark: String?
    var at: String?
    var dark = false
    var onAsk: ((BookPage.Ask) -> Void)?
    var onReady: (() -> Void)?
    var onFailed: (() -> Void)?
    private let store: NexusStore
    private weak var web: BookWebView?
    private var observers: [NSObjectProtocol] = []
    /// our own didWrite is going round: not news to the page
    private var telling = false
    private var wrote = false
    private var leaving: Task<Void, Never>?
    private var deaths: [Date] = []

    init(path: String, store: NexusStore) {
        self.path = path
        self.store = store
        folder = store.folder
        super.init()
    }

    static func page() -> Data? {
        Bundle.main.url(forResource: "book", withExtension: "html", subdirectory: "Tools").flatMap { try? Data(contentsOf: $0) }
    }

    func make() -> WKWebView {
        let cfg = WKWebViewConfiguration()
        cfg.setURLSchemeHandler(self, forURLScheme: BookPage.scheme)
        cfg.allowsInlineMediaPlayback = true
        let weak = WeakPageMessages(self)
        cfg.userContentController.add(weak, name: "nexus")
        // (the page speaks to the app on the LaTeX editor's channel; our own script below on nexusBook)
        cfg.userContentController.add(weak, name: "nexusLatex")
        cfg.userContentController.add(weak, name: "nexusBook")
        // whether a box has the cursor: its edit menu is iOS's own (BookWebView)
        cfg.userContentController.addUserScript(WKUserScript(source: """
        (() => {
          const box = (t) => !!t && t.nodeType === 1 && t.matches('input, textarea, [contenteditable]:not([contenteditable="false"])');
          const tell = (typing) => window.webkit.messageHandlers.nexusBook.postMessage({ typing });
          document.addEventListener('focusin', (e) => tell(box(e.target)), true);
          document.addEventListener('focusout', () => tell(false), true);
        })();
        """, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        let web = BookWebView(frame: .zero, configuration: cfg)
        web.isOpaque = false
        web.backgroundColor = Kit.ui.page
        web.scrollView.backgroundColor = Kit.ui.page
        web.scrollView.bounces = false
        web.allowsLinkPreview = false
        web.accessibilityIdentifier = "book-web"
        web.isInspectable = true
        web.navigationDelegate = self
        self.web = web
        load()
        observers = WebPageHost.listen(changed: { [weak self] in self?.changed($0) }, leave: { [weak self] in _ = self?.leave() })
        return web
    }

    private func load() {
        if let url = BookPage.url(path, dark: dark, phone: Device.isPhone, mark: mark, at: at) { web?.load(URLRequest(url: url)) }
    }

    private func changed(_ touched: [String]?) {
        guard !telling else { return }
        let mine = BookPage.changed(touched, path: path)
        if let mine, mine.isEmpty { return }
        // the core before the page, which reads the files again through it
        SharedBackend.shared.changed(mine)
        web?.evaluateJavaScript(BookPage.tell(mine), completionHandler: nil)
    }

    /// Has the page save the place he stopped. The web view and this stay until it has, or 5 s.
    @discardableResult
    private func leave() -> Task<Void, Never> {
        if let leaving { return leaving }
        guard let web else { return Task {} }
        let words = WebPageHost.lastWords(web, "if (window.__bookLeave) await window.__bookLeave(); return true", name: "Nexus book")
        let t = Task { @MainActor in
            await words.value
            self.leaving = nil
        }
        leaving = t
        return t
    }

    /// The screen is gone.
    func close(_ web: WKWebView) {
        observers.forEach { NotificationCenter.default.removeObserver($0) }
        observers = []
        onAsk = nil
        onReady = nil
        onFailed = nil
        let before = leaving
        Task { @MainActor in
            // a page turned after a save for the background that is still going needs one of its own
            if let before { await before.value }
            await self.leave().value
            web.navigationDelegate = nil
            // the shelf under it reads how far he is again
            if self.wrote { self.store.reload() }
        }
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        // iOS took the page's memory: it opens again where he stopped; one that can't stay up says so instead of going round
        deaths = deaths.filter { $0.timeIntervalSinceNow > -60 } + [Date()]
        mark = nil
        at = nil
        if deaths.count > 3 { onFailed?() } else { load() }
    }

    func userContentController(_ c: WKUserContentController, didReceive message: WKScriptMessage) {
        if message.name != "nexus" {
            for a in BookPage.asks(message.body as? [String: Any] ?? [:]) {
                if case .typing(let t) = a { web?.typing = t } else { onAsk?(a) }
            }
            return
        }
        guard let (id, cmd, args) = WebPageHost.ask(message) else { return }
        let folder = self.folder
        // the backend answers one call at a time and may read much: off the main thread
        Task.detached {
            do {
                let v = try SharedBackend.shared.call(cmd, args.object ?? [], folder: folder)
                let json = v.text
                await self.answered(BookPage.wrote(cmd, args, v))
                await self.reply(id, json, nil)
            } catch {
                await self.reply(id, "null", WebPageHost.words(error))
            }
        }
    }

    /// What the core wrote goes to sync at once (the hub has it in a second) and to the other screens.
    private func answered(_ files: LatexPage.Wrote) {
        guard files != .nothing else { return }
        wrote = true
        telling = true
        if case .paths(let p) = files { store.didWrite(touched: p) } else { store.didWrite() }
        telling = false
    }

    private func reply(_ id: Int, _ json: String, _ err: String?) {
        web?.evaluateJavaScript(WebPageHost.reply(id, json, err)) { [weak self] _, _ in
            guard let self, let ready = self.onReady else { return }
            self.onReady = nil
            ready()
            // an attached keyboard's arrows and space turn the pages (no box has the cursor, so no keyboard comes up)
            _ = self.web?.becomeFirstResponder()
        }
    }

    // MARK: the page and the folder's files

    func webView(_ webView: WKWebView, start task: WKURLSchemeTask) {
        WebPageHost.serve(task, names: ["/book.html", "/"], folder: folder) { Self.page() }
    }

    func webView(_ webView: WKWebView, stop task: WKURLSchemeTask) {}
}
