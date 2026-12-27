import Foundation
import Observation
import NexusCore

/// Go anywhere's `speed test` (Dec 24 2026; the laptop's, nexus desktop/backend/src/speedtest.rs, measured its way): how fast this
/// internet is against Cloudflare's public speed servers (speed.cloudflare.com, no account), only on a press. The ping, then 4 s
/// down and 4 s up over four connections, the first second of each left out of its number. It uses what the line can carry in that
/// time: hundreds of MB on a fast one. `-NexusTestSpeed` (UI tests): made-up numbers, nothing sent.
@MainActor
@Observable
final class SpeedTest {
    enum Step { case idle, ping, down, up, done }
    private(set) var on = false
    private(set) var step: Step = .idle
    private(set) var ping: Double?
    private(set) var down: Double?
    private(set) var up: Double?
    /// how far along it is, 0 to 1
    private(set) var at: Double = 0
    private(set) var error: String?
    @ObservationIgnored private var task: Task<Void, Never>?

    static let demo = ProcessInfo.processInfo.arguments.contains("-NexusTestSpeed")
    private static let phase: Double = 4, warm: Double = 1, lines = 4

    func start() {
        guard !on else { return }
        clear()
        on = true
        step = .ping
        task = Task { [weak self] in
            do {
                if Self.demo { try await self?.pretend() } else { try await self?.measure() }
                guard !Task.isCancelled, let self else { return }
                self.on = false; self.step = .done; self.at = 1
            } catch {
                // (a stop has already cleared it)
                guard !Task.isCancelled, let self else { return }
                self.on = false
                self.error = (error as? Refused)?.said ?? Refused.noNet
            }
        }
    }

    func stop() {
        task?.cancel()
        task = nil
        clear()
    }

    private func clear() {
        on = false; step = .idle; ping = nil; down = nil; up = nil; at = 0; error = nil
    }

    var line: String { SmallTools.speedLine(down: down, up: up, ping: ping) }
    var short: String { "\(SmallTools.num(down)) Mbps down · \(SmallTools.num(up)) up" }

    // MARK: measuring

    struct Refused: Error {
        let said: String
        static let noNet = "The speed test couldn't reach Cloudflare. Check the internet and try again."
        static func of(status: Int) -> Refused {
            Refused(said: status == 429 ? "Cloudflare has had too many speed tests from here. Try again in a few minutes." : noNet)
        }
    }

    nonisolated static func ask(_ path: String) -> URLRequest {
        var r = URLRequest(url: URL(string: "https://speed.cloudflare.com/" + path)!, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
        r.setValue("Nexus", forHTTPHeaderField: "User-Agent")
        return r
    }

    private func measure() async throws {
        // the ping: the middle of six small asks on one open connection (the first opens it, so it isn't counted)
        let s = URLSession(configuration: .ephemeral)
        defer { s.invalidateAndCancel() }
        var ms: [Double] = []
        for k in 0..<7 {
            let t = ContinuousClock.now
            let (_, r) = try await s.data(for: Self.ask("__down?bytes=0"))
            if let h = r as? HTTPURLResponse, h.statusCode >= 400 { throw Refused.of(status: h.statusCode) }
            if k > 0 { ms.append(Self.seconds(since: t) * 1000) }
        }
        try Task.checkCancellation()
        ping = SmallTools.ping(ms)
        step = .down; at = 0.1
        down = try await oneWay(up: false) { self.down = $0; self.at = 0.1 + $1 * 0.45 }
        step = .up; at = 0.55
        up = try await oneWay(up: true) { self.up = $0; self.at = 0.55 + $1 * 0.45 }
    }

    /// One way for its time: four connections asking again and again, the bytes counted as they pass, the speed said ten times a second.
    private func oneWay(up: Bool, say: (Double, Double) -> Void) async throws -> Double {
        let count = SpeedCount()
        let lines = (0..<Self.lines).map { _ in SpeedLine(up: up, count: count) }
        defer { lines.forEach { $0.end() } }
        let start = ContinuousClock.now
        lines.forEach { $0.begin() }
        var from: (bytes: Int, at: Double)?
        var speed: Double = 0
        while true {
            let t = Self.seconds(since: start)
            if t >= Self.phase { break }
            try await Task.sleep(for: .milliseconds(100))
            let now = Self.seconds(since: start), b = count.bytes
            if let f = from {
                speed = SmallTools.mbps(b - f.bytes, now - f.at)
            } else if now >= Self.warm {
                from = (b, now)
            } else {
                speed = SmallTools.mbps(b, now)
            }
            say(speed, min(1, now / Self.phase))
        }
        if speed <= 0 { throw count.failed ?? Refused(said: Refused.noNet) }
        return speed
    }

    private static func seconds(since t: ContinuousClock.Instant) -> Double {
        let d = t.duration(to: .now).components
        return Double(d.seconds) + Double(d.attoseconds) / 1e18
    }

    private func pretend() async throws {
        try await Task.sleep(for: .milliseconds(500))
        ping = 12; step = .down; at = 0.1
        for k in 1...20 {
            try await Task.sleep(for: .milliseconds(100))
            down = Double(12 * k + 5); at = 0.1 + Double(k) / 20 * 0.45
        }
        step = .up
        for k in 1...20 {
            try await Task.sleep(for: .milliseconds(100))
            up = Double(k) * 1.5 + 0.4; at = 0.55 + Double(k) / 20 * 0.45
        }
    }
}

/// The bytes the test's connections have passed, and what stopped one of them.
final class SpeedCount: @unchecked Sendable {
    private let lock = NSLock()
    private var n = 0
    private var stopped: SpeedTest.Refused?
    var bytes: Int { lock.withLock { n } }
    var failed: SpeedTest.Refused? { lock.withLock { stopped } }
    func add(_ k: Int) { lock.withLock { n += k } }
    func fail(_ r: SpeedTest.Refused) { lock.withLock { stopped = r } }
}

/// One connection of the test (a session of its own, so four are really four): 25 MB down or up, again until it is ended.
final class SpeedLine: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    private static let size = 25_000_000
    private static let zeros = Data(count: size)
    private let up: Bool
    private let count: SpeedCount
    private let lock = NSLock()
    private var over = false
    private var session: URLSession?

    init(up: Bool, count: SpeedCount) {
        self.up = up
        self.count = count
    }

    func begin() {
        let c = URLSessionConfiguration.ephemeral
        c.httpMaximumConnectionsPerHost = 1
        let s = URLSession(configuration: c, delegate: self, delegateQueue: nil)
        lock.withLock { session = s }
        next(s)
    }

    func end() {
        let s: URLSession? = lock.withLock { over = true; return session }
        s?.invalidateAndCancel()
    }

    private func next(_ s: URLSession) {
        // (held while the task starts: one made after the session is ended would crash)
        lock.withLock {
            if over { return }
            if up {
                var r = SpeedTest.ask("__up")
                r.httpMethod = "POST"
                r.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
                s.uploadTask(with: r, from: Self.zeros).resume()
            } else {
                s.dataTask(with: SpeedTest.ask("__down?bytes=\(Self.size)")).resume()
            }
        }
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
                    completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        if let h = response as? HTTPURLResponse, h.statusCode >= 400 {
            count.fail(.of(status: h.statusCode))
            completionHandler(.cancel)
        } else {
            completionHandler(.allow)
        }
    }
    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        if !up { count.add(data.count) }
    }
    func urlSession(_ session: URLSession, task: URLSessionTask, didSendBodyData bytesSent: Int64, totalBytesSent: Int64, totalBytesExpectedToSend: Int64) {
        if up { count.add(Int(bytesSent)) }
    }
    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        // (one that failed doesn't ask again; the others go on, as the laptop's)
        if error == nil { next(session) }
    }
}
