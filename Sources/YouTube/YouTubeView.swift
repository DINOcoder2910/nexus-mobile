import SwiftUI
import WebKit
import NexusCore

/// YouTube, as the laptop's (nexus desktop/src/youtube/, docs/guide.md "YouTube"): youtube.com itself in a web view (search,
/// watch, signed in as in Safari), and beside it the video's transcript (tap a line to go to it, + to pick lines) and its
/// description with chapters. Snap saves the frame on screen onto the subject's Videos board with a link back to its second,
/// Add to board saves the picked lines as one block. The page is read by the laptop's own script (YouTubePage, NexusCore
/// YouTube); nothing is downloaded. `-NexusTestYouTube` loads a small page shaped like YouTube's instead (YouTubeFake).
@MainActor @Observable
final class YouTubeModel {
    static let shared = YouTubeModel()
    static let test = ProcessInfo.processInfo.arguments.contains("-NexusTestYouTube")

    struct Now: Equatable {
        var id = ""
        var title = ""
        var t = 0.0
        var duration = 0.0
        var paused = true
        var ad = false
    }

    struct Info: Equatable {
        var title = ""
        var channel = ""
        var description = ""
        var published = ""
        var chapters: [YouTube.Line] = []
    }

    enum Transcript: Equatable { case idle, loading, missing, failed(String) }

    /// The page script's answer: what it said, or the error it gave.
    enum Answer {
        case value(JSONValue)
        case error(String)
    }

    var state = Now()
    var info = Info()
    var lines: [YouTube.Line] = []
    var transcript = Transcript.idle
    var picked: Set<Int> = []
    var said = ""
    var saidWarn = false
    var lastBoard: String?
    var thumbs: [UIImage] = []
    var snapping = false
    /// A second asked for while an ad played: gone to once it is over.
    var later: Double?

    @ObservationIgnored private var webView: WKWebView?
    @ObservationIgnored private var host: YouTubeWebHost?
    @ObservationIgnored private var started = false
    @ObservationIgnored private var asking = 0

    /// The one web view, kept while the app runs so going back to YouTube finds the page as it was left.
    var web: WKWebView {
        if let webView { return webView }
        let w = makeWeb()
        webView = w
        return w
    }

    private func makeWeb() -> WKWebView {
        let h = YouTubeWebHost()
        host = h
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.defaultWebpagePreferences.preferredContentMode = .desktop
        let w = WKWebView(frame: .zero, configuration: config)
        w.allowsBackForwardNavigationGestures = true
        w.navigationDelegate = h
        w.uiDelegate = h
        w.isInspectable = Self.test
        return w
    }

    /// Opens YouTube the first time the screen shows.
    func start() {
        guard !started else { return }
        started = true
        if Self.test { web.loadHTMLString(YouTubeFake.page, baseURL: URL(string: "https://www.youtube.com/watch?v=abc123XYZ")) } else { web.load(URLRequest(url: YouTube.home)) }
    }

    func go(_ text: String) {
        if Self.test { return }
        web.load(URLRequest(url: YouTube.target(text)))
    }

    // MARK: reading the page

    /// One of the page script's answers (`yt.state()`, `yt.info()`, …), awaited, or the error the page gave.
    func run(_ body: String) async -> Answer {
        let js = YouTubePage.script + "\nreturn JSON.stringify(await (" + body + "));"
        do {
            let r = try await web.callAsyncJavaScript(js, arguments: [:], in: nil, contentWorld: .page)
            guard let s = r as? String, let v = try? JSONValue.parse(s) else { return .error("YouTube didn't answer.") }
            return .value(v)
        } catch {
            let ns = error as NSError
            var m = (ns.userInfo["WKJavaScriptExceptionMessage"] as? String) ?? ns.localizedDescription
            if m.hasPrefix("Error: ") { m.removeFirst(7) }
            return .error(m)
        }
    }

    /// Every second while the screen shows: where the video is, and what follows from a new video or an ad ending.
    func tick() async {
        guard case .value(let v) = await run("yt.state()") else { return }
        var s = Now()
        s.id = v["id"]?.string ?? ""
        s.title = v["title"]?.string ?? ""
        s.ad = v["ad"] == .bool(true)
        s.paused = v["paused"] != .bool(false)
        // an ad's own time isn't the video's
        s.t = s.ad ? state.t : (v["t"]?.number ?? 0)
        s.duration = s.ad ? state.duration : (v["duration"]?.number ?? 0)
        let newVideo = s.id != state.id
        state = s
        if newVideo {
            info = Info()
            lines = []
            picked = []
            transcript = .idle
            later = nil
            if !s.id.isEmpty { await readInfo() }
        } else if !s.id.isEmpty, info.description.isEmpty && info.chapters.isEmpty, Int(Date().timeIntervalSince1970) % 5 == 0 {
            await readInfo()
        }
        if !s.id.isEmpty, !s.ad {
            if let t = later {
                later = nil
                _ = await run("yt.seek(\(t))")
                if said.hasPrefix("An ad is playing") { said = "" }
            }
            if transcript == .idle { await readTranscript() }
        }
    }

    func readInfo() async {
        guard case .value(let v) = await run("yt.info()") else { return }
        var i = Info()
        i.title = v["title"]?.string ?? ""
        i.channel = v["channel"]?.string ?? ""
        i.description = v["description"]?.string ?? ""
        i.published = v["published"]?.string ?? ""
        if case .array(let a)? = v["chapters"] {
            for c in a { if let title = c["title"]?.string { i.chapters.append(YouTube.Line(t: c["t"]?.number ?? 0, text: title)) } }
        }
        if i.chapters.isEmpty { i.chapters = YouTube.chapters(i.description) }
        info = i
    }

    func readTranscript() async {
        asking += 1
        let n = asking
        let id = state.id
        transcript = .loading
        let r = await run("yt.transcript()")
        guard n == asking, id == state.id else { return }
        switch r {
        case .value(let v):
            lines = YouTube.lines(v)
            transcript = lines.isEmpty ? .missing : .idle
        case .error(let m):
            // an ad: asked again once it is over
            transcript = m.hasPrefix("An ad is playing") ? .idle : .failed(m)
        }
    }

    func seek(_ t: Double) {
        if state.ad {
            later = t
            say("An ad is playing: the video goes to \(YouTube.clock(t)) once it's over.", warn: true)
            return
        }
        state.t = t
        Task { _ = await run("yt.seek(\(t))") }
    }

    func pause() { Task { _ = await run("yt.pause()") } }

    func say(_ m: String, warn: Bool = false) { said = m; saidWarn = warn }

    // MARK: saving

    /// The frame on screen onto the subject's Videos board.
    func snap(_ store: NexusStore, subject: String) async {
        guard !snapping else { return }
        snapping = true
        defer { snapping = false }
        let r = await run("yt.snap()")
        guard case .value(let v) = r else {
            if case .error(let m) = r { say(m, warn: true) }
            return
        }
        let t = v["t"]?.number ?? state.t
        var data: Data?
        var size = CGSize(width: v["width"]?.number ?? 0, height: v["height"]?.number ?? 0)
        if let b64 = v["data"]?.string { data = Data(base64Encoded: b64) }
        if data == nil, let r = v["rect"] {
            // the page couldn't draw the video: the view's own picture of where it is
            let cfg = WKSnapshotConfiguration()
            cfg.rect = CGRect(x: r["x"]?.number ?? 0, y: r["y"]?.number ?? 0, width: r["w"]?.number ?? 0, height: r["h"]?.number ?? 0)
            if let img = try? await web.takeSnapshot(configuration: cfg) {
                data = img.jpegData(compressionQuality: 0.92)
                size = CGSize(width: img.size.width * img.scale, height: img.size.height * img.scale)
            }
        }
        guard let data, size.width > 0 else { say("Couldn't take the frame.", warn: true); return }
        let title = v["title"]?.string ?? state.title
        let snap = YouTube.Snap(file: YouTube.snapFile(title: title, t: t), width: Double(size.width), height: Double(size.height), t: t)
        if save(store, subject: subject, snaps: [(snap, data)], text: nil) {
            if let img = UIImage(data: data) { thumbs.insert(img, at: 0) }
            say("Frame at \(YouTube.clock(t)) saved to \(boardName).")
        }
    }

    /// The picked transcript lines as one block.
    func addLines(_ store: NexusStore, subject: String) {
        let chosen = picked.sorted().compactMap { lines.indices.contains($0) ? lines[$0] : nil }
        guard let first = chosen.first else { return }
        let last = chosen[chosen.count - 1]
        let text = (from: first.t, to: chosen.count > 1 ? Optional(last.t) : nil, words: YouTube.words(chosen))
        if save(store, subject: subject, snaps: [], text: text) {
            say("\(chosen.count) line\(chosen.count == 1 ? "" : "s") added to \(boardName).")
            picked = []
        }
    }

    var boardName: String { ((lastBoard ?? "") as NSString).lastPathComponent.replacingOccurrences(of: ".board", with: "") }

    private func save(_ store: NexusStore, subject: String, snaps: [(YouTube.Snap, Data)], text: (from: Double, to: Double?, words: String)?) -> Bool {
        let s = store.snapshot
        guard s.isDataFolder, s.readOnlyReason == nil else { say(s.readOnlyReason ?? "Open your data folder to save.", warn: true); return false }
        guard !state.id.isEmpty else { say("No video is open.", warn: true); return false }
        let title = info.title.isEmpty ? state.title : info.title
        guard let where_ = YouTube.videoBoard(subject: subject, title: title, store.writeSubjects()) else { say("Pick a subject to save to.", warn: true); return false }
        let board = where_.board
        let nb = where_.notebook
        let url = store.folder.appendingPathComponent(board, isDirectory: true)
        let fm = FileManager.default
        do {
            var made = false
            if !fm.fileExists(atPath: url.appendingPathComponent("board.json").path) {
                try FolderAccess.write(url.appendingPathComponent("board.json"), YouTube.boardMeta(url: YouTube.link(state.id, at: 0)))
                let nbMeta = store.folder.appendingPathComponent(nb, isDirectory: true).appendingPathComponent("notebook.json")
                if !fm.fileExists(atPath: nbMeta.path) { try FolderAccess.write(nbMeta, WriteOnIt.notebookJSON(subject: subject)) }
                made = true
            }
            var c = try BoardFiles.load(url)
            var placed: [YouTube.Snap] = []
            for (snap, data) in snaps {
                var p = snap
                if fm.fileExists(atPath: url.appendingPathComponent(p.file).path) {
                    p.file = p.file.replacingOccurrences(of: ".jpg", with: " \(Int(Date().timeIntervalSince1970)).jpg")
                }
                try FolderAccess.writeData(url.appendingPathComponent(p.file), data)
                placed.append(p)
            }
            let stamp = Int(Date().timeIntervalSince1970 * 1000)
            let r = YouTube.items(video: state.id, title: title, channel: info.channel, snaps: placed, text: text, below: YouTube.bottomLeft(c), stamp: stamp)
            guard !r.items.isEmpty else { say("Nothing to save: snap a frame or pick lines first.", warn: true); return false }
            c.items += r.items
            for (k, v) in r.texts { c.texts[k] = v }
            _ = try BoardFiles.save(c, to: url, write: { u, t in try FolderAccess.write(u, t) })
            store.boardsChanged(listChanged: made)
            lastBoard = board
            return true
        } catch {
            say("Couldn't save: \(error.localizedDescription)", warn: true)
            return false
        }
    }
}

/// The web view's links: YouTube and Google's sign-in stay in it, any other page opens in Safari.
@MainActor
final class YouTubeWebHost: NSObject, WKNavigationDelegate, WKUIDelegate {
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction, preferences: WKWebpagePreferences,
                 decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy, WKWebpagePreferences) -> Void) {
        preferences.preferredContentMode = .desktop
        if let url = action.request.url, action.targetFrame?.isMainFrame == true, !YouTube.allowed(url) {
            UIApplication.shared.open(url)
            decisionHandler(.cancel, preferences)
            return
        }
        decisionHandler(.allow, preferences)
    }

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for action: WKNavigationAction,
                 windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let url = action.request.url {
            if YouTube.allowed(url) { webView.load(action.request) } else { UIApplication.shared.open(url) }
        }
        return nil
    }
}

private struct YouTubeWeb: UIViewRepresentable {
    let web: WKWebView
    func makeUIView(context: Context) -> UIView {
        let box = UIView()
        box.backgroundColor = .black
        web.removeFromSuperview()
        web.frame = box.bounds
        web.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        box.addSubview(web)
        return box
    }
    func updateUIView(_ box: UIView, context: Context) {
        if web.superview !== box {
            web.removeFromSuperview()
            web.frame = box.bounds
            box.addSubview(web)
        }
    }
}

struct YouTubeView: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.horizontalSizeClass) private var size
    @State private var model = YouTubeModel.shared
    @State private var query = ""
    @State private var tab = "transcript"
    @State private var find = ""
    @AppStorage("nexus.ytSaveTo") private var subject = ""
    /// inside the Browser (a video opened there): no bar of its own, the Browser's title
    private let embedded: Bool

    init(embedded: Bool = false) { self.embedded = embedded }

    var body: some View {
        VStack(spacing: 0) {
            if !embedded { bar }
            if size == .compact {
                // the iPhone: the page above (its player), the transcript taking the rest
                GeometryReader { g in
                    VStack(spacing: 0) {
                        YouTubeWeb(web: model.web).frame(height: min(g.size.height * 0.42, g.size.width * 0.75))
                        Divider()
                        pane.frame(maxHeight: .infinity)
                    }
                }
            } else {
                HStack(spacing: 0) {
                    YouTubeWeb(web: model.web)
                    Divider()
                    pane.frame(width: 360)
                }
            }
        }
        .navigationTitle(embedded ? "Browser" : "YouTube")
        .navigationBarTitleDisplayMode(.inline)
        .preferredColorScheme(ProcessInfo.processInfo.arguments.contains("-NexusTestDark") ? .dark : nil)
        .onAppear {
            model.start()
            if subject.isEmpty || !subjects.contains(where: { $0.id == subject }) { subject = subjects.first?.id ?? "" }
        }
        .onDisappear { model.pause() }
        .task {
            while !Task.isCancelled {
                await model.tick()
                try? await Task.sleep(nanoseconds: 1_000_000_000)
            }
        }
    }

    /// The subjects a video can be saved to: the classes first, then the rest still open.
    private var subjects: [Workstream] {
        let open = store.snapshot.workstreams.values.filter { !$0.parked && !$0.finished }
        let classes = open.filter { $0.folder.hasPrefix("classes/") }.sorted { $0.name < $1.name }
        let rest = open.filter { !$0.folder.hasPrefix("classes/") }.sorted { $0.name < $1.name }
        return classes + rest
    }

    private var bar: some View {
        HStack(spacing: 8) {
            Button { model.web.goBack() } label: { Image(systemName: "chevron.left") }
                .accessibilityLabel("Back")
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Search YouTube or paste a link", text: $query)
                    .textFieldStyle(.plain)
                    .submitLabel(.search)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .onSubmit { model.go(query) }
                    .accessibilityIdentifier("yt-q")
            }
            .padding(.horizontal, 10).padding(.vertical, 7)
            .background(Color.secondary.opacity(0.12), in: RoundedRectangle(cornerRadius: 9))
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
    }

    // MARK: the pane beside the video

    private var pane: some View {
        VStack(alignment: .leading, spacing: 10) {
            if model.state.id.isEmpty {
                Text("Open a video: what it says and its description show here, and Snap saves the frame on screen.")
                    .font(.callout).foregroundStyle(.secondary)
                    .accessibilityIdentifier("yt-pane-empty")
                Spacer()
            } else {
                head
                Picker("", selection: $tab) {
                    Text("Transcript").tag("transcript")
                    Text("Description").tag("about")
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("yt-tabs")
                if tab == "transcript" { transcriptList } else { about }
            }
        }
        .padding(12)
        .background(Color(uiColor: .systemBackground))
    }

    private var head: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(model.info.title.isEmpty ? model.state.title : model.info.title)
                .font(.headline).lineLimit(2)
                .accessibilityIdentifier("yt-title")
            if !model.info.channel.isEmpty && size != .compact {
                Text(model.info.channel).font(.subheadline).foregroundStyle(.secondary)
            }
            HStack(spacing: 8) {
                Picker("Save to", selection: $subject) {
                    ForEach(subjects) { w in Text(w.name).tag(w.id) }
                }
                .pickerStyle(.menu)
                .accessibilityIdentifier("yt-dest")
                Spacer()
                Button {
                    Task { await model.snap(store, subject: subject) }
                } label: {
                    Label(model.state.ad ? "Ad playing" : "Snap \(YouTube.clock(model.state.t))", systemImage: "camera")
                }
                .buttonStyle(.borderedProminent)
                .disabled(model.state.ad || model.snapping || subject.isEmpty)
                .accessibilityIdentifier("yt-snap")
            }
            if !model.said.isEmpty {
                HStack(spacing: 8) {
                    Text(model.said).font(.footnote)
                        .foregroundStyle(model.saidWarn ? Color.orange : Color.secondary)
                        .accessibilityIdentifier("yt-said")
                    Spacer()
                    if !model.saidWarn, let b = model.lastBoard {
                        Button("Open") { store.openBoard = .init(path: b, focus: nil) }
                            .font(.footnote.weight(.semibold))
                            .accessibilityIdentifier("yt-open-board")
                    }
                }
            }
            if !model.thumbs.isEmpty && size != .compact {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(Array(model.thumbs.prefix(8).enumerated()), id: \.offset) { _, img in
                            Image(uiImage: img).resizable().scaledToFill().frame(width: 72, height: 41).clipShape(RoundedRectangle(cornerRadius: 5))
                        }
                    }
                }
                .accessibilityIdentifier("yt-snaps")
            }
        }
    }

    private struct Shown: Identifiable {
        let id: Int
        let line: YouTube.Line
    }

    /// The transcript's lines Find keeps, by their place in the whole transcript.
    private var shown: [Shown] {
        let f = find.trimmingCharacters(in: .whitespaces).lowercased()
        var out: [Shown] = []
        for (i, l) in model.lines.enumerated() where f.isEmpty || l.text.lowercased().contains(f) { out.append(Shown(id: i, line: l)) }
        return out
    }

    @ViewBuilder
    private var transcriptList: some View {
        switch model.transcript {
        case .loading where model.lines.isEmpty:
            HStack { ProgressView(); Text("Reading the transcript…").foregroundStyle(.secondary) }
            Spacer()
        case .missing, .failed:
            VStack(alignment: .leading, spacing: 8) {
                Text(noTranscript).font(.callout).foregroundStyle(.secondary)
                    .accessibilityIdentifier("yt-no-transcript")
                Button("Try again") { Task { await model.readTranscript() } }
                    .accessibilityIdentifier("yt-transcript-again")
            }
            Spacer()
        default:
            TextField("Find in the transcript", text: $find)
                .textFieldStyle(.roundedBorder)
                .accessibilityIdentifier("yt-find")
            let now = YouTube.lineAt(model.lines, model.state.t)
            ScrollViewReader { reader in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        ForEach(shown) { s in line(s.id, s.line, now: now == s.id) }
                    }
                }
                .accessibilityIdentifier("yt-lines")
                .onChange(of: now) { _, n in
                    if let n, find.isEmpty, model.picked.isEmpty { withAnimation { reader.scrollTo(n, anchor: .center) } }
                }
            }
            if !model.picked.isEmpty {
                HStack {
                    Text("\(model.picked.count) picked").font(.footnote).foregroundStyle(.secondary)
                        .accessibilityIdentifier("yt-picked")
                    Spacer()
                    Button("Clear") { model.picked = [] }
                    Button("Add to board") { model.addLines(store, subject: subject) }
                        .buttonStyle(.borderedProminent)
                        .accessibilityIdentifier("yt-add-lines")
                }
            }
        }
    }

    private var noTranscript: String {
        if case .failed(let m) = model.transcript { return "Couldn't read the transcript: \(m)" }
        return "This video has no transcript YouTube shows."
    }

    private func line(_ i: Int, _ l: YouTube.Line, now: Bool) -> some View {
        let picked = model.picked.contains(i)
        return HStack(alignment: .firstTextBaseline, spacing: 8) {
            Button {
                if picked { model.picked.remove(i) } else { model.picked.insert(i) }
            } label: {
                Image(systemName: picked ? "checkmark.circle.fill" : "plus.circle")
                    .foregroundStyle(picked ? Color.accentColor : Color.secondary)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("yt-pick-\(i)")
            Button { model.seek(l.t) } label: {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(YouTube.clock(l.t)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    Text(l.text).font(.callout).foregroundStyle(.primary).multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("yt-line-\(i)")
        }
        .padding(.vertical, 5).padding(.horizontal, 6)
        .background(now ? Color.accentColor.opacity(0.14) : (picked ? Color.accentColor.opacity(0.07) : Color.clear), in: RoundedRectangle(cornerRadius: 7))
        .id(i)
    }

    private var about: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                if !model.info.published.isEmpty {
                    Text(model.info.published).font(.caption).foregroundStyle(.secondary)
                }
                if !model.info.chapters.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(Array(model.info.chapters.enumerated()), id: \.offset) { i, c in
                            Button { model.seek(c.t) } label: {
                                HStack(spacing: 8) {
                                    Text(YouTube.clock(c.t)).font(.caption.monospacedDigit()).foregroundStyle(Color.accentColor)
                                    Text(c.text).font(.callout).foregroundStyle(.primary)
                                    Spacer(minLength: 0)
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("yt-chapter-\(i)")
                        }
                    }
                }
                Text(model.info.description.isEmpty ? "No description." : model.info.description)
                    .font(.callout)
                    .textSelection(.enabled)
                    .accessibilityIdentifier("yt-desc")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// The page `-NexusTestYouTube` opens instead of youtube.com: shaped as YouTube's watch page is where the page script reads it
/// (the player's record of the video, the description's "...more" with the transcript button inside, the transcript panel), as
/// the laptop's test page (nexus desktop/tests/youtube.mjs). Its video shows a drawn frame, so Snap has a picture to save.
enum YouTubeFake {
    static let page = #"""
    <!doctype html><html><head><meta name="viewport" content="width=device-width,initial-scale=1">
    <style>body{margin:0;font:15px -apple-system,sans-serif;background:#0f0f0f;color:#f1f1f1}#movie_player{position:relative;width:100%;aspect-ratio:16/9;background:linear-gradient(135deg,#1e3a5f,#0b6e4f);display:flex;align-items:center;justify-content:center}#movie_player video{position:absolute;inset:0;width:100%;height:100%;opacity:0}.big{font-size:42px;font-weight:700}h1{font-size:20px;margin:14px 16px 6px}#description-inline-expander{margin:0 16px;color:#aaa}button{font:inherit}</style></head>
    <body><div id="movie_player"><div class="big">r = a + λd</div><video playsinline></video></div>
    <ytd-watch-metadata><h1>Vectors in 3D</h1><div id="description-inline-expander">Lines and planes. <button id="expand">...more</button></div></ytd-watch-metadata>
    <script>
    const p = document.querySelector('#movie_player'), v = p.querySelector('video');
    let now = 75;
    Object.defineProperty(v, 'videoWidth', { get: () => 640 });
    Object.defineProperty(v, 'videoHeight', { get: () => 360 });
    Object.defineProperty(v, 'currentTime', { get: () => now, set: (t) => { now = t; } });
    Object.defineProperty(v, 'duration', { get: () => 700 });
    Object.defineProperty(v, 'paused', { get: () => true });
    // the video has no frames of its own: drawing it draws the frame the page shows
    const draw = CanvasRenderingContext2D.prototype.drawImage;
    CanvasRenderingContext2D.prototype.drawImage = function (src, ...a) {
      if (src !== v) return draw.call(this, src, ...a);
      const g = this.createLinearGradient(0, 0, 640, 360);
      g.addColorStop(0, '#1e3a5f'); g.addColorStop(1, '#0b6e4f');
      this.fillStyle = g; this.fillRect(0, 0, 640, 360);
      this.fillStyle = '#fff'; this.font = 'bold 48px sans-serif'; this.textAlign = 'center';
      this.fillText('r = a + λd', 320, 170);
      this.font = '24px sans-serif'; this.fillText('at ' + Math.floor(now / 60) + ':' + String(Math.floor(now % 60)).padStart(2, '0'), 320, 220);
    };
    p.getPlayerResponse = () => ({ videoDetails: { videoId: 'abc123XYZ', title: 'Vectors in 3D', author: 'Maths Hub', shortDescription: 'Lines and planes in three dimensions.\n0:00 Start\n2:15 Lines\n10:02 Planes', lengthSeconds: '700' }, microformat: { playerMicroformatRenderer: { publishDate: '2024-01-02' } } });
    p.seekTo = (t) => { now = t; };
    p.pauseVideo = () => {};
    document.querySelector('#expand').addEventListener('click', () => {
      if (document.querySelector('ytd-video-description-transcript-section-renderer')) return;
      const sec = document.createElement('ytd-video-description-transcript-section-renderer');
      const b = document.createElement('button');
      b.textContent = 'Show transcript';
      b.addEventListener('click', () => setTimeout(() => {
        const panel = document.createElement('ytd-engagement-panel-section-list-renderer');
        panel.innerHTML = '<div id="visibility-button"><button>x</button></div>'
          + '<transcript-segment-view-model><div class="ytwTranscriptSegmentViewModelTimestamp">0:01</div><span role="text">Today: lines and planes in three dimensions.</span></transcript-segment-view-model>'
          + '<transcript-segment-view-model><div class="ytwTranscriptSegmentViewModelTimestamp">1:10</div><span role="text">A line needs a point and a direction.</span></transcript-segment-view-model>'
          + '<transcript-segment-view-model><div class="ytwTranscriptSegmentViewModelTimestamp">2:16</div><span role="text">So r equals a plus lambda d.</span></transcript-segment-view-model>'
          + '<transcript-segment-view-model><div class="ytwTranscriptSegmentViewModelTimestamp">10:05</div><span role="text">A plane needs a point and a normal.</span></transcript-segment-view-model>';
        panel.querySelector('#visibility-button button').addEventListener('click', () => panel.remove());
        document.body.append(panel);
      }, 200));
      sec.append(b);
      document.querySelector('ytd-watch-metadata').append(sec);
    });
    </script></body></html>
    """#
}
