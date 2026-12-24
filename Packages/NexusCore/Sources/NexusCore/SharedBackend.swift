import Foundation
import NexusRust
import PDFKit
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

/// The laptop's backend (nexus `desktop/backend`, the Rust its new app's screens call) over the iPad's data folder: the same commands,
/// by the same names and with the same JSON, so a feature's reading, writing and working out is written once, in Rust, and the iPad
/// and iPhone only draw it (nexus `docs/decisions.md` 2026-11-30, "one feature, both apps"). The question bank is the first feature on
/// it: `call("bankHome", ["id": "chemistry-hl"])` answers what the laptop's Bank screen gets.
///
/// One backend per folder, opened at the first call and kept. It has no folder watcher here: what sync or another part of the app
/// wrote is told with `changed(_:)` (the paths, or nil for "anything may have changed", which reads the folder again before the next
/// call). Calls are taken one at a time (the backend's own lock), so make them off the main thread when they read much.
public final class SharedBackend: @unchecked Sendable {
    public static let shared = SharedBackend()

    private let lock = NSLock()
    private var backend: Backend?
    private var folder: URL?
    private var pending: [String] = []
    private var stale = false

    public init() {}

    /// This device's name in Actions ("ipad", "iphone"; nexus actions.rs `setDevice`), given to each backend as it opens. The app
    /// sets it at launch; without it the backend writes the laptop's log.
    public static var device: String?

    public struct Failure: LocalizedError, CustomStringConvertible {
        public var description: String
        public var errorDescription: String? { description }
        public init(description: String) { self.description = description }
    }

    /// One command. `args` is the command's JSON object; the answer is what the laptop's screens get, or the backend's words as a Failure.
    @discardableResult
    public func call(_ cmd: String, _ args: [(String, JSONValue)] = [], folder: URL) throws -> JSONValue {
        let b = try open(folder)
        let text = b.call(cmd: cmd, args: JSONValue.object(args).text)
        let v = try JSONValue.parse(text)
        if let e = v["error"]?.string { throw Failure(description: e) }
        return v["ok"] ?? .null
    }

    /// Whether this iPad's core has `cmd` (one older than the laptop's answers "unknown command"), asked by calling it with no
    /// arguments: only for commands that refuse that without writing anything (appDecisionSet, appsOffer, brainCapture, appsSet).
    /// A screen leaves out what its core can't do and shows what the files hold.
    public func knows(_ cmd: String, folder: URL) -> Bool {
        do {
            _ = try call(cmd, [], folder: folder)
            return true
        } catch let f as Failure {
            return !f.description.hasPrefix("unknown command")
        } catch {
            return false
        }
    }

    /// Files changed in the folder that the backend didn't write (sync brought them, another screen saved them), relative to the
    /// folder; nil when they aren't known (the folder is then read again before the next call).
    public func changed(_ paths: [String]?) {
        lock.lock(); defer { lock.unlock() }
        guard backend != nil else { return }
        if let paths { pending += paths } else { stale = true }
    }

    /// Forget the open backend (another folder was picked, or tests start over).
    public func close() {
        lock.lock(); defer { lock.unlock() }
        backend = nil; folder = nil; pending = []; stale = false
    }

    private func open(_ url: URL) throws -> Backend {
        lock.lock()
        if let b = backend, folder == url.standardizedFileURL {
            // what changed is taken under this lock, and told to the backend after it: the backend's own lock can be held by a long
            // command on another thread, and `changed(_:)` runs on the main thread, which must never wait for that (BankPhoneTests,
            // Dec 4: the app stopped answering for 20 s and more while Practise now's studyStand ran)
            let reload = stale, paths = pending
            stale = false; pending = []
            lock.unlock()
            if reload {
                _ = b.call(cmd: "reload", args: "{}")
            } else if !paths.isEmpty {
                _ = b.call(cmd: "changed", args: JSONValue.object([("paths", JSONValue.array(paths.map { .string($0) }))]).text)
            }
            return b
        }
        defer { lock.unlock() }
        _ = Self.readerOnce
        do {
            let b = try Backend.open(dir: url.standardizedFileURL.path)
            // an older core answers "unknown command": its Actions just aren't there
            if let d = Self.device { _ = b.call(cmd: "setDevice", args: JSONValue.object([("device", .string(d))]).text) }
            backend = b; folder = url.standardizedFileURL; pending = []; stale = false
            return b
        } catch BackendError.Open(let reason) {
            throw Failure(description: reason)
        }
    }

    /// PDFKit reads the PDFs for the backend (the laptop has PDFium), handed in once.
    private static let readerOnce: Void = { setPdfReader(reader: KitReader()) }()

    /// The app's way to ask Claude for the backend's one-question jobs (englishMark, englishPlanCheck, oralMark…), handed in once
    /// at launch (ClaudeClient lives in the app, not here): `ask(system, blocks, model)` gets the message's content as the API's JSON
    /// and answers `{"text", "model"}` or `{"error"}`. It is called on a job's own thread and may wait there.
    public static func useClaude(_ ask: @escaping @Sendable (_ system: String, _ blocks: String, _ model: String) -> String) {
        setClaude(kit: KitClaude(ask))
    }

    /// A job (`englishMark`, `oralMark`…) started and asked after until it is done: its value, or the backend's words as a Failure.
    /// Call it off the main thread's work (it waits between asks).
    public func job(_ cmd: String, _ args: [(String, JSONValue)], folder: URL, every: Duration = .milliseconds(800)) async throws -> JSONValue {
        let up = try call(cmd, args, folder: folder)
        guard let id = up["job"] else { return up }
        while true {
            try await Task.sleep(for: every)
            let v = try call("claudeJob", [("job", id)], folder: folder)
            if v["done"]?.bool == true { return v["value"] ?? .null }
        }
    }
}

final class KitClaude: ClaudeKit, @unchecked Sendable {
    let f: @Sendable (String, String, String) -> String
    init(_ f: @escaping @Sendable (String, String, String) -> String) { self.f = f }
    func ask(system: String, blocks: String, model: String) -> String { f(system, blocks, model) }
}

/// What the backend asks of a PDF, answered with PDFKit (nexus core/ffi `PdfKit`): the page sizes as a board lays the printout out
/// (the media box, turned when the page is), the outline, each page's lines of text where they start and how tall they are (fractions of the page from its
/// top left; the backend joins pieces on one line as it does PDFium's), and a page drawn as a PNG.
final class KitReader: PdfKit, @unchecked Sendable {
    private let lock = NSLock()
    private var docs: [(path: String, doc: PDFDocument)] = []

    private func doc(_ path: String) -> PDFDocument? {
        lock.lock(); defer { lock.unlock() }
        if let i = docs.firstIndex(where: { $0.path == path }) { let d = docs.remove(at: i); docs.append(d); return d.doc }
        guard let d = PDFDocument(url: URL(fileURLWithPath: path)) else { return nil }
        docs.append((path, d))
        if docs.count > 4 { docs.removeFirst() }
        return d
    }

    private static func failed(_ words: String) -> String { JSONValue.object([("error", .string(words))]).text }

    func info(path: String) -> String {
        guard let d = doc(path) else { return Self.failed("This PDF could not be read.") }
        let sizes: [JSONValue] = (0..<d.pageCount).map { i in
            guard let p = d.page(at: i) else { return .array([.number(612), .number(792)]) }
            let box = p.bounds(for: .mediaBox)
            let (w, h) = p.rotation % 180 == 0 ? (box.width, box.height) : (box.height, box.width)
            return .array([.number(Double(w)), .number(Double(h))])
        }
        var outline: [JSONValue] = []
        func walk(_ o: PDFOutline, _ depth: Int) {
            for i in 0..<o.numberOfChildren {
                guard outline.count < 500, let c = o.child(at: i) else { continue }
                let page = c.destination?.page.flatMap { d.index(for: $0) }.map { JSONValue.number(Double($0)) } ?? .null
                outline.append(.object([("title", .string(c.label ?? "")), ("page", page), ("depth", .number(Double(depth)))]))
                if depth < 6 { walk(c, depth + 1) }
            }
        }
        if let root = d.outlineRoot { walk(root, 0) }
        return JSONValue.object([("sizes", .array(sizes)), ("outline", .array(outline))]).text
    }

    func pieces(path: String) -> String {
        guard let d = doc(path) else { return Self.failed("This PDF could not be read.") }
        let pages: [JSONValue] = (0..<d.pageCount).map { i in
            guard let page = d.page(at: i) else { return .array([]) }
            let box = page.bounds(for: .mediaBox)
            guard box.width > 0, box.height > 0, let sel = page.selection(for: box) else { return .array([]) }
            return .array(sel.selectionsByLine().compactMap { l -> JSONValue? in
                let t = (l.string ?? "").trimmingCharacters(in: .newlines)
                guard !t.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
                let b = l.bounds(for: page)
                return .object([("x", .number(Double((b.minX - box.minX) / box.width))), ("y", .number(Double((box.maxY - b.maxY) / box.height))),
                                ("h", .number(Double(b.height / box.height))), ("text", .string(t))])
            })
        }
        return JSONValue.array(pages).text
    }

    func pagePng(path: String, page: UInt32, width: UInt32) -> Data {
        guard let d = doc(path), let p = d.page(at: Int(page)) else { return Data() }
        let box = p.bounds(for: .mediaBox)
        guard box.width > 0, box.height > 0 else { return Data() }
        let w = Int(width), h = max(1, Int((CGFloat(width) * box.height / box.width).rounded()))
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return Data() }
        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        ctx.scaleBy(x: CGFloat(w) / box.width, y: CGFloat(h) / box.height)
        p.draw(with: .mediaBox, to: ctx)
        guard let img = ctx.makeImage() else { return Data() }
        let out = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(out, UTType.png.identifier as CFString, 1, nil) else { return Data() }
        CGImageDestinationAddImage(dest, img, nil)
        return CGImageDestinationFinalize(dest) ? out as Data : Data()
    }
}
