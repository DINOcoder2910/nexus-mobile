import CryptoKit
import UIKit
import NexusCore

/// Where he stopped in each video or episode, and how fast episodes play: kept on this device.
@MainActor
enum SourceHeard {
    private static let key = "nexus-heard", speedKey = "nexus-heard-speed"
    private static var kept: SourceCard.Heard = SourceCard.Heard(UserDefaults.standard.dictionary(forKey: key) as? [String: [Double]] ?? [:])

    static func to(_ id: String) -> Double { kept.to(id) }
    static func keep(_ id: String, _ t: Double) {
        kept.keep(id, t, now: Date().timeIntervalSince1970)
        UserDefaults.standard.set(kept.at, forKey: key)
    }
    static func forget() {
        kept = SourceCard.Heard()
        UserDefaults.standard.removeObject(forKey: key)
        UserDefaults.standard.removeObject(forKey: speedKey)
    }
    static var speed: Double {
        get { let s = UserDefaults.standard.double(forKey: speedKey); return SourceCard.speeds.contains(s) ? s : 1 }
        set { UserDefaults.standard.set(newValue, forKey: speedKey) }
    }
}

/// The pictures of cards as files: one of the data folder is itself; one on the web, or a book's cover, is fetched once into this
/// device's caches. A card asks as it comes near the view and never waits: until then (or offline) a quiet drawn one stands for it.
@MainActor
enum SourcePictures {
    private enum From { case web(URL), cover(path: String, folder: URL) }
    private static var from: [String: From] = [:]
    private static var going: [String: Task<Bool, Never>] = [:]
    /// not asked for again for a minute
    private static var failed: [String: Date] = [:]

    private static let folder: URL = {
        let u = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("source-pictures", isDirectory: true)
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }()

    static func url(_ n: CardNote?, _ root: URL) -> URL? {
        guard let n else { return nil }
        if let pic = SourceCard.what(n) == nil ? n.pic : SourceCard.picture(n) {
            guard SourceCard.isWeb(pic) else { return root.appendingPathComponent(pic) }
            guard let u = URL(string: pic) else { return nil }
            return kept(pic, .web(u))
        }
        guard SourceCard.what(n) == .book, let path = n.source else { return nil }
        return kept("cover " + path, .cover(path: path, folder: root))
    }

    private static func kept(_ key: String, _ f: From) -> URL {
        let name: String = SHA256.hash(data: Data(key.utf8)).prefix(16).map { String(format: "%02x", $0) }.joined()
        let file: URL = folder.appendingPathComponent(name + ".jpg")
        from[file.path] = f
        return file
    }

    /// True when the file is there to be read, fetched first if it comes from elsewhere.
    static func there(_ file: URL) async -> Bool {
        guard let f = from[file.path] else { return true }
        if FileManager.default.fileExists(atPath: file.path) { return true }
        if let t = going[file.path] { return await t.value }
        if let when = failed[file.path], when.timeIntervalSinceNow > -60 { return false }
        let t = Task.detached(priority: .utility) { () -> Bool in
            guard let d = await data(f), UIImage(data: d) != nil else { return false }
            return (try? d.write(to: file, options: .atomic)) != nil
        }
        going[file.path] = t
        let ok: Bool = await t.value
        going[file.path] = nil
        failed[file.path] = ok ? nil : Date()
        return ok
    }

    private nonisolated static func data(_ f: From) async -> Data? {
        switch f {
        case .web(let u):
            guard !SourceTest.on else { return nil }
            return await SourceReader.get(u, most: 12 << 20)?.data
        case .cover(let path, let folder):
            return (try? SharedBackend.shared.call("bookCover", [("path", .string(path))], folder: folder)).flatMap { BookPage.picture($0) }
        }
    }
}

/// The books' titles, authors and how far he is, read once for all the cards of a book and again after a while. A core from before the
/// reader has none: the card then says the file's name.
@MainActor
enum SourceBooks {
    private static var all: [String: BookPage.Book] = [:]
    private static var read: Date?
    static func book(_ path: String?) -> BookPage.Book? { path.flatMap { all[$0] } }

    static func load(_ folder: URL, then: @escaping @MainActor () -> Void) {
        if let read, read.timeIntervalSinceNow > -60 { return }
        read = Date()
        Task {
            let s: [BookPage.Book] = await Task.detached(priority: .utility) {
                (try? SharedBackend.shared.call("books", [], folder: folder)).map { BookPage.Shelf($0).all } ?? []
            }.value
            let now = Dictionary(s.map { ($0.path, $0) }, uniquingKeysWith: { a, _ in a })
            if now != all { all = now; then() }
        }
    }
}

/// `-NexusTestSources`: nothing is asked of the network, and a player that only counts stands for the real ones.
enum SourceTest {
    static let on = ProcessInfo.processInfo.arguments.contains("-NexusTestSources")
    /// `-NexusTestSourceBad`: the video's owner keeps it to YouTube
    static let bad = ProcessInfo.processInfo.arguments.contains("-NexusTestSourceBad")
    /// `-NexusTestCopied <address>`: stands for what was copied (iOS asks before the real one is read)
    static let copied: String? = on ? UserDefaults.standard.string(forKey: "NexusTestCopied") : nil
}

/// Reads a web address for a card of it: the shared core says what it needs (`sourceLook`), this device opens those pages.
enum SourceReader {
    /// Nil when it can't be read here now. Throws when the core has no such command.
    static func look(_ url: String, folder: URL) async throws -> SourceCard.Look? {
        if SourceTest.on { return nil }
        return try await SourceCard.look(url, ask: { args in
            try await Task.detached(priority: .userInitiated) { try SharedBackend.shared.call("sourceLook", args, folder: folder) }.value
        }, fetch: { want in
            await withTaskGroup(of: (String, SourceCard.Page).self) { g in
                for a in want { g.addTask { (a, await page(a)) } }
                var out: [String: SourceCard.Page] = [:]
                for await (a, p) in g { out[a] = p }
                return out
            }
        })
    }

    static func page(_ address: String, most: Int? = nil, agent: String = plainAgent) async -> SourceCard.Page {
        guard SourceCard.isWeb(address), let u = URL(string: address), let r = await get(u, most: most ?? SourceCard.most(address), agent: agent) else { return .none }
        if (300..<400).contains(r.answer.statusCode) {
            guard let to = r.answer.value(forHTTPHeaderField: "Location"), let next = URL(string: to, relativeTo: u) else { return .none }
            return .to(next.absoluteString)
        }
        guard (200..<300).contains(r.answer.statusCode) else { return .status(r.answer.statusCode) }
        let type: String = (r.answer.value(forHTTPHeaderField: "Content-Type") ?? "text/html").lowercased()
        guard ["text", "json", "xml", "rss", "javascript"].contains(where: { type.contains($0) }) else { return .type(type) }
        return .words(String(decoding: r.data, as: UTF8.self))
    }

    static let plainAgent = "Mozilla/5.0 (compatible; Nexus)"
    /// One GET, twelve seconds at the most and no further than `most` bytes, never sent on by the site itself.
    static func get(_ u: URL, most: Int, agent: String = plainAgent) async -> (data: Data, answer: HTTPURLResponse)? {
        var q = URLRequest(url: u, cachePolicy: .useProtocolCachePolicy, timeoutInterval: 12)
        q.setValue(agent, forHTTPHeaderField: "User-Agent")
        let one = OneRead(most: most)
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 12
        c.timeoutIntervalForResource = 12
        let s = URLSession(configuration: c, delegate: one, delegateQueue: nil)
        defer { s.finishTasksAndInvalidate() }
        return await withCheckedContinuation { go in
            one.done = { go.resume(returning: $0) }
            s.dataTask(with: q).resume()
        }
    }

    /// (its calls come one at a time, on the session's own queue)
    private final class OneRead: NSObject, URLSessionDataDelegate, @unchecked Sendable {
        let most: Int
        var done: (((data: Data, answer: HTTPURLResponse)?) -> Void)?
        private var data = Data()
        private var full = false
        init(most: Int) { self.most = most }

        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                        completionHandler: @escaping (URLRequest?) -> Void) { completionHandler(nil) }
        func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive d: Data) {
            guard !full else { return }
            data.append(d.prefix(most - data.count))
            if data.count >= most { full = true; dataTask.cancel() }
        }
        func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
            let answer = task.response as? HTTPURLResponse
            done?(error == nil || full ? answer.map { (data, $0) } : nil)
            done = nil
        }
    }
}
