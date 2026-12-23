import Foundation

/// Watching mode in the Browser (Dec 24 2026, his "every time I press something it opens a random page in a new tab"): the rules
/// both apps keep, as nexus dev/shared/watch/cases.json has them and the laptop's webwatch.rs does them. Which address is the
/// show's own site and which an advert (`sameSite`, `decide`), and what he is watching: `nexus-watching.yaml`, one show a line,
/// newest first, so the hub's line merge joins the two devices. The page's half is Resources/Watch/watch.js.
public enum Watching {
    public static let file = "nexus-watching.yaml"
    static let head = "# What you are watching in the Nexus Browser's Watching mode: one show a line, newest first (url = the episode's page, t of d = seconds in, seen = episodes finished, at)\nformat: nexus-watching/1\nitems:\n"
    static let most = 200
    /// this far in is finished (the rest is the credits)
    static let done = 0.9

    // MARK: whose site

    /// places where every name before the ending is somebody else's site
    private static let shared: Set<String> = ["github.io", "pages.dev", "vercel.app", "netlify.app", "workers.dev", "web.app", "blogspot.com"]
    private static let countrySecond: Set<String> = ["co", "com", "org", "net", "gov", "ac", "edu"]

    /// the registrable name and its first word
    private static func registrable(_ host: String) -> (name: String, word: String) {
        let l = host.split(separator: ".").map(String.init)
        let two = max(0, l.count - 2)
        let country = l.count >= 3 && l[l.count - 1].count == 2 && countrySecond.contains(l[l.count - 2])
        let from = country || shared.contains(l[two...].joined(separator: ".")) ? max(0, l.count - 3) : two
        return (l[from...].joined(separator: "."), from < l.count ? l[from] : "")
    }

    private static func isNumber(_ host: String) -> Bool {
        if host.hasPrefix("[") { return true }
        let l = host.split(separator: ".", omittingEmptySubsequences: false)
        return l.count == 4 && l.allSatisfy { UInt8($0) != nil }
    }

    /// a web address (http or https)
    public static func isWeb(_ url: String) -> Bool {
        let u = url.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return u.hasPrefix("https://") || u.hasPrefix("http://")
    }

    /// Both addresses are one site: the same host or registrable name, or the same name of five letters or more with another
    /// ending (these sites change theirs). A number address is only itself.
    public static func sameSite(_ a: String, _ b: String) -> Bool {
        let a = WebLists.site(a), b = WebLists.site(b)
        if a.isEmpty || b.isEmpty { return false }
        if a == b { return true }
        if isNumber(a) || isNumber(b) { return false }
        let x = registrable(a), y = registrable(b)
        return x.name == y.name || (x.word == y.word && x.word.count >= 5)
    }

    public enum Ask: String, Sendable { case move, window }
    public enum Answer: String, Sendable {
        case allow
        /// a window's page opens in the tab he has
        case here
        case stop
        case nothing
    }

    /// What happens to a page asking to go somewhere (`move`) or for a window (`window`), from the page `at`.
    public static func decide(_ kind: Ask, at: String, to: String) -> Answer {
        let to = to.trimmingCharacters(in: .whitespacesAndNewlines)
        if kind == .move { return isWeb(to) && sameSite(at, to) ? .allow : .stop }
        let low = to.lowercased()
        if to.isEmpty || low.hasPrefix("about:") || low.hasPrefix("javascript:") { return .nothing }
        if !isWeb(to) || !sameSite(at, to) { return .stop }
        return page(at) == page(to) ? .nothing : .here
    }

    private static func page(_ u: String) -> String { String(u.prefix { $0 != "#" }) }

    // MARK: what he is watching

    public struct Show: Equatable, Sendable, Identifiable {
        public var show: String
        public var site: String
        /// the episode's page
        public var url: String
        public var episode: Int?
        public var season: Int?
        public var name: String
        public var image: String
        public var next: String
        /// seconds in, of `d`
        public var t: Int
        public var d: Int
        /// the episodes finished
        public var seen: [Int]
        public var at: Int64
        public var id: String { show.lowercased() }

        public init(show: String, url: String, site: String = "", episode: Int? = nil, season: Int? = nil, name: String = "", image: String = "", next: String = "",
                    t: Int = 0, d: Int = 0, seen: [Int] = [], at: Int64 = 0) {
            self.show = show; self.site = site; self.url = url; self.episode = episode; self.season = season; self.name = name
            self.image = image; self.next = next; self.t = t; self.d = d; self.seen = seen; self.at = at
        }

        public var finished: Bool { d > 0 && Double(t) >= Double(d) * Watching.done }

        /// one episode of one show (its number, or its page when it has none)
        public func sameEpisode(_ o: Show) -> Bool {
            episode == o.episode && (episode != nil || Watching.page(url) == Watching.page(o.url))
        }

        /// as the file has it: words on one line, bad addresses left out; nil without a show or a web address
        var clean: Show? {
            let show = WebLists.oneLine(self.show), url = WebLists.oneLine(self.url)
            guard !show.isEmpty, Watching.isWeb(url) else { return nil }
            let site = WebLists.oneLine(self.site)
            func web(_ u: String) -> String { let u = WebLists.oneLine(u); return Watching.isWeb(u) ? u : "" }
            return Show(show: show, url: url, site: site.isEmpty ? WebLists.site(url) : site, episode: episode.flatMap { $0 >= 0 ? $0 : nil }, season: season.flatMap { $0 >= 0 ? $0 : nil },
                        name: WebLists.oneLine(name), image: web(image), next: web(next), t: max(0, t), d: max(0, d), seen: Set(seen.filter { $0 >= 0 }).sorted(), at: max(0, at))
        }
    }

    /// a whole number from the page or the file (nothing below 0, nothing too large to be one)
    public static func whole(_ v: Any?) -> Int? {
        guard let x = (v as? NSNumber)?.doubleValue, x.isFinite, x >= 0, x < 9e15 else { return nil }
        return Int(x.rounded())
    }

    /// a show from a line's fields, or the page's own words about itself (watch.js `info`)
    public static func show(_ o: [String: Any]) -> Show? {
        func s(_ k: String) -> String { o[k] as? String ?? "" }
        return Show(show: s("show"), url: s("url"), site: s("site"), episode: whole(o["episode"]), season: whole(o["season"]), name: s("name"), image: s("image"), next: s("next"),
                    t: whole(o["t"]) ?? 0, d: whole(o["d"]) ?? 0, seen: (o["seen"] as? [Any] ?? []).compactMap { whole($0) }, at: Int64(whole(o["at"]) ?? 0)).clean
    }

    /// the shows in the file's words (a line that isn't one is skipped)
    public static func parse(_ text: String?) -> [Show] {
        guard let text else { return [] }
        return text.split(whereSeparator: \.isNewline).compactMap { line -> Show? in
            let t = line.trimmingCharacters(in: .whitespaces)
            guard t.hasPrefix("- "), let d = t.dropFirst(2).data(using: .utf8), let o = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] else { return nil }
            return show(o)
        }
    }

    /// the file's words, as the laptop writes them (each show once, the first kept)
    public static func text(_ items: [Show]) -> String {
        var had = Set<String>()
        var t = head
        for n in items.compactMap(\.clean).filter({ had.insert($0.id).inserted }).prefix(most) {
            var p = ["\"show\":\(WebLists.json(n.show))", "\"site\":\(WebLists.json(n.site))", "\"url\":\(WebLists.json(n.url))"]
            if let e = n.episode { p.append("\"episode\":\(e)") }
            if let s = n.season { p.append("\"season\":\(s)") }
            for (k, v) in [("name", n.name), ("image", n.image), ("next", n.next)] where !v.isEmpty { p.append("\"\(k)\":\(WebLists.json(v))") }
            p += ["\"t\":\(n.t)", "\"d\":\(n.d)"]
            if !n.seen.isEmpty { p.append("\"seen\":[\(n.seen.map(String.init).joined(separator: ","))]") }
            p.append("\"at\":\(n.at)")
            t += "- {" + p.joined(separator: ",") + "}\n"
        }
        return t
    }

    /// A report from the page put into the list: its show goes first; the same episode just opened keeps his place in it, and an
    /// episode nine tenths in is seen.
    public static func put(_ items: [Show], _ report: Show, now: Int64) -> [Show] {
        guard var n = report.clean else { return items }
        if let w = items.first(where: { $0.id == n.id }) {
            let same = n.sameEpisode(w)
            if same, n.t < 5 {
                n.t = w.t
                if n.d == 0 { n.d = w.d }
            }
            if n.image.isEmpty { n.image = w.image }
            if same {
                if n.next.isEmpty { n.next = w.next }
                if n.name.isEmpty { n.name = w.name }
            }
            n.seen = w.seen
        }
        if n.finished, let e = n.episode { n.seen = Set(n.seen + [e]).sorted() }
        n.at = now
        return Array(([n] + items.filter { $0.id != n.id }).prefix(most))
    }

    /// a show just removed, put back where it stood (Undo)
    public static func back(_ items: [Show], _ b: Show) -> [Show] {
        var v = items.filter { $0.id != b.id }
        v.insert(b, at: v.firstIndex { $0.at < b.at } ?? v.count)
        return v
    }

    static func clock(_ s: Int) -> String {
        let h = s / 3600, m = s / 60 % 60, x = String(format: "%02d", s % 60)
        return h > 0 ? "\(h):" + String(format: "%02d", m) + ":" + x : "\(m):" + x
    }

    /// "Episode 3 · 12:40 of 23:40", with what is known of it
    public static func place(episode: Int?, t: Int, d: Int) -> String {
        [episode.map { "Episode \($0)" }, d > 0 ? "\(clock(t)) of \(clock(d))" : nil].compactMap { $0 }.joined(separator: " · ")
    }

    public struct Card: Equatable, Sendable {
        public var url: String
        public var episode: Int?
        public var t: Int
        public var line: String
    }

    /// The show's card on the start page: where a press goes (the episode at his place, or the next once it is finished) and the
    /// line under its name.
    public static func card(_ v: Show) -> Card {
        guard v.finished else { return Card(url: v.url, episode: v.episode, t: v.t, line: place(episode: v.episode, t: v.t, d: v.d)) }
        switch (v.next.isEmpty, v.episode) {
        case (false, let e?): return Card(url: v.next, episode: e + 1, t: 0, line: "Episode \(e + 1) next")
        case (false, nil): return Card(url: v.next, episode: nil, t: 0, line: "The next one")
        case (true, let e?): return Card(url: v.url, episode: e, t: 0, line: "Finished episode \(e)")
        case (true, nil): return Card(url: v.url, episode: nil, t: 0, line: "Finished")
        }
    }
}
