import NexusCore
import PhotosUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers
import WebKit

/// The LaTeX editor on the iPad and iPhone: the laptop's own (Visual, Code, the PDF beside them) for a project folder, a .tex or a
/// .bib, in a web view. The page is nexus `desktop/src/latex/pad/main.tsx`, built into Resources/Tools/latex.html by
/// tools/latex/copy.sh; the contract is nexus docs/latex.md "On the iPad and iPhone". Its commands (`nexus` handler) are answered by
/// the shared Rust backend on this data folder, but `latexHub`, which the G14 answers through the hub (an iPad can't run TeX), each on
/// its own so that a long compile holds nothing up. What it asks of the app comes over `nexusLatex`: back, a file (shown,
/// sent or printed, or in its folder), photos and files for the project, a link, its title. The last words typed are saved before the screen goes (`LatexBridge.leave`).
struct LatexView: View {
    /// A .tex, a .bib or a project folder, relative to the data folder.
    let path: String
    @Environment(NexusStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.isPresented) private var isPresented
    @Environment(\.selectScreen) private var selectScreen
    @Environment(\.openURL) private var openURL
    @Environment(\.colorScheme) private var scheme
    @State private var title = ""
    @State private var ready = false
    /// there is no page to show: this build has none, or it stopped again and again
    @State private var failed = LatexBridge.page() == nil
    @State private var preview: URL?
    @State private var pdf: PdfOpen?
    @State private var sharing: ShareFile?
    /// the project's folder that photos or files are being added to
    @State private var adding = ""
    @State private var asking = false
    @State private var photos = false
    @State private var picked: [PhotosPickerItem] = []

    private struct ShareFile: Identifiable {
        let url: URL
        var id: URL { url }
    }

    var body: some View {
        Group {
            if failed {
                EmptyNote(title: "The LaTeX editor could not open", detail: "Your files are safe. Write in it on your laptop, or update Nexus on this \(Device.name).", icon: "doc.text")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("latex-failed")
            } else {
                // (the keyboard's safe area is kept, so the page ends above the keyboard)
                LatexWebView(path: path, store: store, dark: scheme == .dark, onReady: { ready = true }, onFailed: { failed = true }) { handle($0) }
                    .id("\(store.folder.path)|\(path)")
                    .overlay { if !ready { LoadingNote(what: "Opening the LaTeX editor", page: true) } }
                    .task { try? await Task.sleep(for: .seconds(8)); ready = true }
            }
        }
        .background(Kit.page)
        // the page has buttons at its foot: no floating + over them
        .ownFoot()
        .navigationTitle(title.isEmpty ? ((path as NSString).lastPathComponent == "latex" ? "LaTeX" : (path as NSString).lastPathComponent) : title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            // the iPad's keyboard has a key for it
            if Device.isPhone && KeyboardWatch.shared.up {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil) } label: {
                        Label("Hide the keyboard", systemImage: "keyboard.chevron.compact.down")
                    }
                    .accessibilityIdentifier("latex-keyboard-down")
                }
            }
        }
        .quickLookPreview($preview)
        .pdfPage($pdf)
        .sheet(item: $sharing) { ShareSheet(url: $0.url) }
        .alert("Add to the project", isPresented: $asking) {
            Button("Photos") { photos = true }
            Button("Files") {
                let into = adding
                FilePicker.pick([.item]) { add($0, to: into) }
            }
            Button("Cancel", role: .cancel) {}
        }
        .photosPicker(isPresented: $photos, selection: $picked, maxSelectionCount: 20, matching: .images)
        .onChange(of: picked) { _, items in
            guard !items.isEmpty else { return }
            picked = []
            add(items, to: adding)
        }
    }

    private func handle(_ m: [String: Any]) {
        if let t = m["title"] as? String { title = t }
        if let s = m["web"] as? String, let u = URL(string: s), ["http", "https", "mailto"].contains(u.scheme?.lowercased() ?? "") { openURL(u) }
        if let f = m["file"] as? String, !f.isEmpty {
            if m["reveal"] as? Bool == true { selectScreen?(.files((f as NSString).deletingLastPathComponent)) }
            else { open(f, share: m["share"] as? Bool == true) }
        }
        if let into = m["add"] as? String, SyncPaths.isSafe(into) {
            adding = into
            asking = true
        }
        if m["back"] as? Bool == true {
            // pushed: the page it came from; a tab's own screen: the folder it is in
            if isPresented { dismiss() } else { selectScreen?(.files((path as NSString).deletingLastPathComponent)) }
        }
    }

    /// As Files opens it: a board, a PDF on its page, anything else in Quick Look; or the share sheet, which prints too.
    private func open(_ rel: String, share: Bool = false) {
        let url = store.folder.appendingPathComponent(rel)
        guard SyncPaths.isSafe(rel), FileManager.default.fileExists(atPath: url.path) else {
            store.toast = .init(message: "“\((rel as NSString).lastPathComponent)” isn't on this \(Device.name) yet.")
            return
        }
        if share { sharing = ShareFile(url: url) }
        else if rel.lowercased().hasSuffix(".board") { store.openBoard = .init(path: rel, focus: nil) }
        else if PdfOpen.isPDF(url) { pdf = PdfOpen(path: rel) }
        else { preview = url }
    }

    /// Files he picked, copied into the project; the page hears of them as of any change (NexusStore.wrote).
    private func add(_ urls: [URL], to into: String) {
        guard !urls.isEmpty else { return }
        let store = store
        let dir = store.folder.appendingPathComponent(into, isDirectory: true)
        Task { @MainActor in
            let names = await Task.detached(priority: .userInitiated) {
                urls.compactMap { u in LatexAdd.put(u.lastPathComponent, in: dir) { try FileManager.default.copyItem(at: u, to: $0) } }
            }.value
            added(names, of: urls.count, to: into, store)
        }
    }

    /// Photos, as JPEG: TeX reads no HEIC.
    private func add(_ items: [PhotosPickerItem], to into: String) {
        let store = store
        let dir = store.folder.appendingPathComponent(into, isDirectory: true)
        Task { @MainActor in
            var names: [String] = []
            for item in items {
                guard let data = try? await item.loadTransferable(type: Data.self) else { continue }
                let name = await Task.detached(priority: .userInitiated) { () -> String? in
                    let png = data.starts(with: [0x89, 0x50, 0x4E, 0x47])
                    guard let out = png || data.starts(with: [0xFF, 0xD8]) ? data : UIImage(data: data)?.jpegData(compressionQuality: 0.9) else { return nil }
                    return LatexAdd.put(png ? "picture.png" : "photo.jpg", in: dir) { try out.write(to: $0, options: .atomic) }
                }.value
                if let name { names.append(name) }
            }
            added(names, of: items.count, to: into, store)
        }
    }

    private func added(_ names: [String], of asked: Int, to into: String, _ store: NexusStore) {
        if !names.isEmpty { store.didWrite(touched: names.map { into + "/" + $0 }) }
        let lost = asked - names.count
        if lost > 0 { store.toast = .init(message: lost == 1 ? "One of them could not be added." : "\(lost) of them could not be added.") }
        else { store.toast = .init(message: names.count == 1 ? "Added \(names[0])" : "Added \(names.count) files") }
    }
}

/// Puts one file into a project folder under a name that is free there.
private enum LatexAdd {
    static func put(_ name: String, in dir: URL, _ write: (URL) throws -> Void) -> String? {
        let fm = FileManager.default
        let taken = Set((try? fm.contentsOfDirectory(atPath: dir.path)) ?? [])
        let free = LatexPage.freeName(name, taken: taken)
        do {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
            try write(dir.appendingPathComponent(free))
            return free
        } catch { return nil }
    }
}

/// Whether this build's core can keep a LaTeX project for the editor (a core older than nexus's `latexPack` can't): asked once, off
/// the main thread. Until then a .tex opens as any file does and an IA's draft on Overleaf.
@MainActor
@Observable
final class LatexHere {
    static let shared = LatexHere()
    private(set) var ready = false
    @ObservationIgnored private var asked: Task<Bool, Never>?

    @discardableResult
    func look(_ folder: URL) async -> Bool {
        let t = asked ?? Task.detached(priority: .userInitiated) {
            do {
                // a folder that isn't there: a core that knows the command says so and reads nothing
                _ = try SharedBackend.shared.call("latexPack", [("folder", .string(".nexus-no-such-project"))], folder: folder)
                return true
            } catch let f as SharedBackend.Failure {
                return !f.description.hasPrefix("unknown command")
            } catch {
                return false
            }
        }
        asked = t
        let yes = await t.value
        if ready != yes { ready = yes }
        return yes
    }
}

private struct LatexWebView: UIViewRepresentable {
    let path: String
    let store: NexusStore
    let dark: Bool
    let onReady: () -> Void
    let onFailed: () -> Void
    let onHost: ([String: Any]) -> Void

    func makeCoordinator() -> LatexBridge { LatexBridge(path: path, store: store) }

    func makeUIView(context: Context) -> WKWebView {
        let bridge = context.coordinator
        bridge.onReady = onReady
        bridge.onFailed = onFailed
        bridge.onHost = onHost
        bridge.dark = dark
        return bridge.make()
    }

    func updateUIView(_ web: WKWebView, context: Context) {
        let bridge = context.coordinator
        bridge.onHost = onHost
        if bridge.dark != dark {
            bridge.dark = dark
            web.evaluateJavaScript("window.__latexTheme && __latexTheme('\(dark ? "dark" : "light")')", completionHandler: nil)
        }
    }

    static func dismantleUIView(_ web: WKWebView, coordinator: LatexBridge) { coordinator.close(web) }
}

@MainActor
final class LatexBridge: NSObject, WKScriptMessageHandler, WKURLSchemeHandler, WKNavigationDelegate {
    static let scheme = "nexus-latex"
    let path: String
    let folder: URL
    private let store: NexusStore
    private weak var web: WKWebView?
    var dark = false
    var onHost: (([String: Any]) -> Void)?
    var onReady: (() -> Void)?
    var onFailed: (() -> Void)?
    /// the project's folder as the core answered it (a .tex can lie deeper in it)
    private var project: String
    private var observers: [NSObjectProtocol] = []
    /// our own didWrite is going round: not a change from elsewhere
    private var telling = false
    private var wrote = false
    private var deaths: [Date] = []
    private var leaving: Task<Void, Never>?

    init(path: String, store: NexusStore) {
        self.path = path
        self.store = store
        folder = store.folder
        project = LatexPage.project(path)
        super.init()
    }

    static func page() -> Data? {
        Bundle.main.url(forResource: "latex", withExtension: "html", subdirectory: "Tools").flatMap { try? Data(contentsOf: $0) }
    }

    func make() -> WKWebView {
        let cfg = WKWebViewConfiguration()
        cfg.setURLSchemeHandler(self, forURLScheme: Self.scheme)
        let weak = WeakPageMessages(self)
        cfg.userContentController.add(weak, name: "nexus")
        cfg.userContentController.add(weak, name: "nexusLatex")
        // the rich editor's web view for what it does over the keyboard: with no `accessory`, WebKit's own bar (previous, next, Done)
        // isn't there either; the page has its own row of keys
        let web = RichWebView(frame: .zero, configuration: cfg)
        web.keepsAccessory()
        web.isOpaque = false
        web.backgroundColor = Kit.ui.page
        web.scrollView.backgroundColor = Kit.ui.page
        web.scrollView.keyboardDismissMode = .interactive
        web.allowsLinkPreview = false
        web.accessibilityIdentifier = "latex-web"
        web.isInspectable = true
        web.navigationDelegate = self
        self.web = web
        load()
        listen()
        return web
    }

    private func load() {
        var q = URLComponents()
        q.queryItems = [
            URLQueryItem(name: "path", value: path), URLQueryItem(name: "theme", value: dark ? "dark" : "light"),
            URLQueryItem(name: "phone", value: Device.isPhone ? "1" : "0"),
        ]
        // (URLSearchParams reads a + as a space)
        let query = (q.percentEncodedQuery ?? "").replacingOccurrences(of: "+", with: "%2B")
        if let url = URL(string: "\(Self.scheme)://app/latex.html?\(query)") { web?.load(URLRequest(url: url)) }
    }

    // MARK: changes from elsewhere, and leaving the app

    private func listen() {
        let nc = NotificationCenter.default
        for name in [NexusStore.wrote, NexusStore.readAgain] {
            // no queue: heard while `telling` still says whose it is
            observers.append(nc.addObserver(forName: name, object: nil, queue: nil) { [weak self] n in
                let touched = n.userInfo?["touched"] as? [String]
                if Thread.isMainThread {
                    MainActor.assumeIsolated { self?.changed(touched) }
                } else {
                    Task { @MainActor in self?.changed(touched) }
                }
            })
        }
        for name in [UIApplication.willResignActiveNotification, UIApplication.didEnterBackgroundNotification] {
            observers.append(nc.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { _ = self?.leave() }
            })
        }
    }

    private func changed(_ touched: [String]?) {
        guard !telling else { return }
        let mine = LatexPage.changed(touched, project: project)
        if let mine, mine.isEmpty { return }
        // the core before the page, which reads the files again through it
        SharedBackend.shared.changed(mine)
        web?.evaluateJavaScript("window.__latexChanged && __latexChanged(\(LatexPage.changedArgument(mine)))", completionHandler: nil)
    }

    /// Has the page save what was typed last. The web view and this stay until it has (its writes come back through here), or 5 s.
    @discardableResult
    private func leave() -> Task<Void, Never> {
        if let leaving { return leaving }
        guard let web else { return Task {} }
        let app = UIApplication.shared
        var id = UIBackgroundTaskIdentifier.invalid
        id = app.beginBackgroundTask(withName: "Nexus LaTeX") {
            MainActor.assumeIsolated {
                app.endBackgroundTask(id)
                id = .invalid
            }
        }
        let t = Task { @MainActor in
            await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) -> Void in
                var open = true
                func finish() {
                    guard open else { return }
                    open = false
                    done.resume()
                }
                Task { @MainActor in
                    _ = try? await web.callAsyncJavaScript("if (window.__latexLeave) await window.__latexLeave(); return true", arguments: [:], in: nil, contentWorld: .page)
                    finish()
                }
                Task { @MainActor in
                    try? await Task.sleep(for: .seconds(5))
                    finish()
                }
            }
            self.leaving = nil
            if id != .invalid { app.endBackgroundTask(id); id = .invalid }
        }
        leaving = t
        return t
    }

    /// The screen is gone.
    func close(_ web: WKWebView) {
        observers.forEach { NotificationCenter.default.removeObserver($0) }
        observers = []
        onHost = nil
        onReady = nil
        onFailed = nil
        let before = leaving
        Task { @MainActor in
            // words typed after a save for the background that is still going need one of their own
            if let before { await before.value }
            await self.leave().value
            web.navigationDelegate = nil
            // the pages under it (an IA's draft: its parts, its sources) read the folder again
            if self.wrote { self.store.reload() }
        }
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        // iOS took the page's memory: it opens again on what was saved; one that can't stay up says so instead of going round
        deaths = deaths.filter { $0.timeIntervalSinceNow > -60 } + [Date()]
        if deaths.count > 3 { onFailed?() } else { load() }
    }

    // MARK: its commands

    func userContentController(_ c: WKUserContentController, didReceive message: WKScriptMessage) {
        if message.name == "nexusLatex" {
            if let m = message.body as? [String: Any] { onHost?(m) }
            return
        }
        guard let (id, cmd, args) = WebPageHost.ask(message) else { return }
        if cmd == LatexPage.hubCommand {
            Task.detached {
                let (json, err) = await Self.hub(args)
                await self.reply(id, json, err)
            }
            return
        }
        let folder = self.folder
        // the backend answers one call at a time and may read much: off the main thread
        Task.detached {
            do {
                let v = try SharedBackend.shared.call(cmd, args.object ?? [], folder: folder)
                let json = v.text
                let files = LatexPage.wrote(cmd, args, v)
                await self.answered(cmd, v["folder"]?.string, files)
                await self.reply(id, json, nil)
            } catch {
                await self.reply(id, "null", WebPageHost.words(error))
            }
        }
    }

    /// One request to the G14, off the main thread (a PDF's answer is megabytes).
    private nonisolated static func hub(_ args: JSONValue) async -> (String, String?) {
        guard let ask = LatexPage.hubAsk(args) else { return ("null", "latexHub names no command") }
        do {
            let v = try await HubAsk.call("POST", LatexPage.route, body: ask.body, timeout: LatexPage.timeout(ask.cmd))
            switch LatexPage.answer(v) {
            case .ok(let ok): return (ok.text, nil)
            case .failed(let words): return ("null", words)
            }
        } catch let f as HubAsk.Failure {
            return ("null", LatexPage.words(kind: f.kind, f.words))
        } catch {
            return ("null", error.localizedDescription)
        }
    }

    /// What the core wrote goes to sync at once (the hub has it in a second) and to the other screens.
    private func answered(_ cmd: String, _ at: String?, _ files: LatexPage.Wrote) {
        if cmd == "latexOpen" || cmd == "latexSet", let at, !at.isEmpty { project = at }
        guard files != .nothing else { return }
        wrote = true
        telling = true
        if case .paths(let p) = files { store.didWrite(touched: p) } else { store.didWrite() }
        telling = false
    }

    private func reply(_ id: Int, _ json: String, _ err: String?) {
        web?.evaluateJavaScript(WebPageHost.reply(id, json, err)) { [weak self] _, _ in
            self?.onReady?()
            self?.onReady = nil
        }
    }

    // MARK: the page and the folder's files

    func webView(_ webView: WKWebView, start task: WKURLSchemeTask) {
        WebPageHost.serve(task, names: ["/latex.html", "/"], folder: folder) { Self.page() }
    }

    func webView(_ webView: WKWebView, stop task: WKURLSchemeTask) {}
}
