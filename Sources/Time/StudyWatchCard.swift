import NexusCore
import SwiftUI
import UIKit
import WebKit

/// The study watch on the Time screen: tracked time on classes puts a mechanical watch together, a step every 25 minutes (NexusCore
/// `StudyWatch` counts, Resources/Tools/studywatch.html draws: the laptop's own picture, by tools/studywatch/copy.sh). In the list it is
/// only looked at, so a drag over it scrolls the page; a tap opens it over the screen, where a drag turns it and its controls are.
struct StudyWatchSection: View {
    @Environment(NexusStore.self) private var store
    /// the Time screen's clock, every 30 s
    let now: Date
    let wide: Bool

    var body: some View {
        let watch = StudyWatchNow.read(store, now)
        Section {
            StudyWatchPicture(watch: watch, height: wide ? 520 : 560)
                .listRowInsets(EdgeInsets())
                .listRowBackground(Kit.page)
                .listRowSeparator(.hidden)
            if watch.finished && store.snapshot.readOnlyReason == nil {
                Button("Build another") { TimeTracker.shared.anotherWatch(store: store) }
                    .accessibilityIdentifier("study-watch-new")
            }
        }
    }
}

@MainActor
private enum StudyWatchNow {
    /// How far it is now (`tick` can be up to 30 s old, so a timer stopped since would step back a little).
    static func read(_ store: NexusStore, _ tick: Date) -> StudyWatch {
        StudyWatch(TimeTracker.shared.watch, entries: TimeTracker.shared.entries, in: store.snapshot, now: max(tick, Date()))
    }

    /// The words under the picture when it isn't being built; nil: the page's own ("Start a timer and it carries on").
    static func line(_ w: StudyWatch) -> String? {
        if w.start > Date() { return "It starts on \(w.start.formatted(.dateTime.day().month(.wide)))" }
        return TimeTracker.shared.current != nil && !w.live ? "This timer isn’t on a class, so the watch waits" : nil
    }

    static func label(_ w: StudyWatch) -> String {
        w.finished ? "The watch you are building, finished: step \(StudyWatch.steps) of \(StudyWatch.steps)" : "The watch you are building, step \(w.step) of \(StudyWatch.steps)"
    }
}

/// The row: the web view exists only while the row is on screen and the full one isn't open.
private struct StudyWatchPicture: View {
    let watch: StudyWatch
    let height: CGFloat
    @State private var showing = false
    @State private var open = false
    @State private var ready = false

    var body: some View {
        ZStack {
            Kit.page
            if showing && !open {
                StudyWatchWeb(watch: watch, looking: true) { ready = true }
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: height)
        .contentShape(Rectangle())
        .onTapGesture { open = true }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(StudyWatchNow.label(watch))
        .accessibilityAddTraits(.isImage)
        .accessibilityIdentifier("study-watch")
        .overlay(alignment: .bottomTrailing) { opener }
        // the page is up, for the UI check: a web page's own ids aren't in the app's tree
        .overlay(alignment: .topLeading) { if ready && !open { StudyWatchReady(id: "study-watch-ready") } }
        .onAppear { showing = true }
        .onDisappear { showing = false; ready = false }
    }

    /// Over the picture's foot, above the page's own line of words and bar.
    private var opener: some View {
        Button { open = true } label: { Label("Turn it", systemImage: "rotate.3d") }
            .softButton()
            .accessibilityLabel("Open the watch to turn it")
            .accessibilityIdentifier("study-watch-open")
            .padding(.trailing, 16)
            .padding(.bottom, 74)
            .fullScreenCover(isPresented: $open, onDismiss: { ready = false }) { StudyWatchFull() }
    }
}

private struct StudyWatchReady: View {
    let id: String
    var body: some View {
        Text("watch ready").accessibilityIdentifier(id).font(.system(size: 2)).opacity(0.02).allowsHitTesting(false)
    }
}

/// Over the whole screen: drag to turn, pinch to come closer, pull it apart, follow the power.
private struct StudyWatchFull: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var ready = false

    var body: some View {
        NavigationStack {
            TimelineView(.periodic(from: .now, by: 30)) { ctx in
                StudyWatchWeb(watch: StudyWatchNow.read(store, ctx.date), looking: false) { ready = true }
            }
            .background(Kit.page)
            .ignoresSafeArea(.container, edges: .bottom)
            .navigationTitle("Your watch")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() }.accessibilityIdentifier("study-watch-done") }
            }
        }
        .overlay(alignment: .topLeading) { if ready { StudyWatchReady(id: "study-watch-full-ready") } }
    }
}

private struct StudyWatchWeb: UIViewRepresentable {
    let watch: StudyWatch
    /// in the list: no controls, no touches
    let looking: Bool
    let onReady: () -> Void
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var calm

    private var told: StudyWatchBridge.Told {
        StudyWatchBridge.Told(n: watch.n, live: watch.live, keep: watch.from, line: StudyWatchNow.line(watch), dark: scheme == .dark, calm: calm)
    }

    func makeCoordinator() -> StudyWatchBridge { StudyWatchBridge() }

    func makeUIView(context: Context) -> WKWebView {
        let bridge = context.coordinator
        bridge.told = told
        bridge.onReady = onReady
        // (the default data store: the page keeps in localStorage what was last seen of each watch)
        let cfg = WKWebViewConfiguration()
        cfg.setURLSchemeHandler(bridge, forURLScheme: StudyWatchBridge.scheme)
        cfg.userContentController.add(WeakWatchMessages(bridge), name: "nexusWatch")
        // told before it loads, so its first picture is in the right colours and at the right step
        cfg.userContentController.addUserScript(WKUserScript(source: "window.__told = \(told.json)", injectionTime: .atDocumentStart, forMainFrameOnly: true))
        if looking {
            // the controls' place stays free for the button over it
            let css = ".sw-tools{visibility:hidden!important;max-height:40px;overflow:hidden}.sw-full{display:none}"
            cfg.userContentController.addUserScript(WKUserScript(source: "document.head.appendChild(document.createElement('style')).textContent = '\(css)'", injectionTime: .atDocumentEnd, forMainFrameOnly: true))
        }
        let web = WKWebView(frame: .zero, configuration: cfg)
        web.isOpaque = false
        web.backgroundColor = Kit.ui.page
        web.scrollView.backgroundColor = Kit.ui.page
        web.scrollView.isScrollEnabled = false
        web.scrollView.contentInsetAdjustmentBehavior = .never
        web.isUserInteractionEnabled = !looking
        web.accessibilityIdentifier = looking ? "study-watch-web" : "study-watch-full"
        web.isInspectable = true
        web.navigationDelegate = bridge
        bridge.web = web
        if let url = URL(string: "\(StudyWatchBridge.scheme)://localhost/studywatch.html") { web.load(URLRequest(url: url)) }
        return web
    }

    func updateUIView(_ web: WKWebView, context: Context) {
        context.coordinator.onReady = onReady
        context.coordinator.tell(told)
    }

    /// Gone from the screen: nothing of it keeps drawing.
    static func dismantleUIView(_ web: WKWebView, coordinator: StudyWatchBridge) {
        coordinator.onReady = nil
        coordinator.web = nil
        web.navigationDelegate = nil
        web.stopLoading()
        web.loadHTMLString("", baseURL: nil)
    }
}

@MainActor
private final class StudyWatchBridge: NSObject, WKScriptMessageHandler, WKURLSchemeHandler, WKNavigationDelegate {
    static let scheme = "nexus-watch"

    /// What the page is told (nexus desktop/src/studywatch/pad/main.tsx `Told`).
    struct Told: Equatable {
        var n: Double
        var live: Bool
        var keep: String
        var line: String?
        var dark: Bool
        var calm: Bool

        var json: String {
            var o: [(String, JSONValue)] = [("n", .number(n)), ("live", .bool(live)), ("keep", .string(keep))]
            if let line { o.append(("line", .string(line))) }
            o += [("theme", .string(dark ? "dark" : "light")), ("calm", .bool(calm))]
            return JSONValue.object(o).text
        }

        /// The page goes on by itself while a timer counts: a few seconds more is no news.
        func isNews(after was: Told) -> Bool {
            var same = was
            same.n = n
            return self != same || (live ? abs(n - was.n) * StudyWatch.stepSeconds >= 20 : n != was.n)
        }
    }

    weak var web: WKWebView?
    var onReady: (() -> Void)?
    var told: Told?
    private var up = false

    func tell(_ t: Told) {
        guard let was = told, t.isNews(after: was) else { return }
        told = t
        if up { say() }
    }

    private func say() {
        guard let told else { return }
        web?.evaluateJavaScript("window.__watch && __watch(\(told.json))", completionHandler: nil)
    }

    func userContentController(_ c: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.frameInfo.isMainFrame, let d = message.body as? [String: Any], d["ready"] != nil else { return }
        up = true
        say()
        onReady?()
    }

    /// iOS took the page's memory back: it starts again.
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        up = false
        webView.reload()
    }

    func webView(_ webView: WKWebView, start task: WKURLSchemeTask) {
        guard let url = task.request.url, url.path == "/studywatch.html",
              let data = Bundle.main.url(forResource: "studywatch", withExtension: "html", subdirectory: "Tools").flatMap({ try? Data(contentsOf: $0) }) else {
            task.didFailWithError(URLError(.fileDoesNotExist))
            return
        }
        let head = ["Content-Type": "text/html; charset=utf-8", "Content-Length": String(data.count)]
        if let r = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: head) { task.didReceive(r) }
        task.didReceive(data)
        task.didFinish()
    }

    func webView(_ webView: WKWebView, stop task: WKURLSchemeTask) {}
}

private final class WeakWatchMessages: NSObject, WKScriptMessageHandler {
    weak var target: WKScriptMessageHandler?
    init(_ t: WKScriptMessageHandler) { target = t }
    func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage) { target?.userContentController(c, didReceive: m) }
}
