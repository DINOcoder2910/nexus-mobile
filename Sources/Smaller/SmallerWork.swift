import Foundation
import PDFKit
import NexusCore

/// How far a piece of work is, said from wherever it runs; it throws once Cancel is pressed, so the work ends there.
typealias SmallerSaid = @Sendable (_ k: Double, _ note: String, _ left: Double?) throws -> Void

/// Cancel, readable from the encoder's own queues.
final class SmallerStop: @unchecked Sendable {
    private let lock = NSLock()
    private var on = false
    var pressed: Bool { lock.lock(); defer { lock.unlock() }; return on }
    func press() { lock.lock(); on = true; lock.unlock() }
}

/// Make smaller, off the main thread: the original is only read, the new file is made in this app's own temporary folder and moved
/// beside it when it is whole, so nothing half made is ever listed or synced.
enum SmallerWork {
    struct Failure: LocalizedError {
        let words: String
        init(_ words: String) { self.words = words }
        var errorDescription: String? { words }
    }

    static func run(_ file: URL, name: String, kind: Smaller.Kind, mb: Double?, stop: SmallerStop, said: @escaping SmallerSaid) async throws -> (Smaller.Out, URL?) {
        guard let before = (try? file.resourceValues(forKeys: [.fileSizeKey]))?.fileSize, before > 0 else { throw Failure("The file isn’t there any more.") }
        let most = mb.map(Smaller.bytes)
        if let most, before <= most { return (.none(.under, before: before), nil) }
        if kind == .film { return try await SmallerFilm.run(file, name: name, before: before, mb: mb, stop: stop, said: said) }

        try said(0, kind == .pdf ? "Reading the PDF…" : "Reading the picture…", nil)
        guard let data = try? Data(contentsOf: file, options: .mappedIfSafe) else { throw Failure("The file couldn’t be read.") }
        let made = kind == .pdf ? try pdf(data, most: most, said: said) : try SmallerPicture.make(data, most: most, said: said)
        guard case .new(let new) = made else {
            if case .none(let why, let after) = made { return (.none(why, before: before, after: after), nil) }
            return (.none(.same, before: before), nil)
        }
        try said(0.98, "Saving it…", nil)
        let tmp = scratch(new.ext)
        try new.data.write(to: tmp)
        let at = try beside(file, name: name, ext: new.ext, from: tmp)
        var out = new.out
        out.made = at.lastPathComponent
        out.before = before
        out.after = new.data.count
        return (out, at)
    }

    /// what came of a picture or a PDF: the new file's bytes and kind, or why there is none
    enum Made {
        struct New { var data: Data; var ext: String; var out: Smaller.Out }
        case new(New)
        case none(Smaller.Why, after: Int)
    }

    static func scratch(_ ext: String) -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("nexus-smaller-\(UUID().uuidString.prefix(8)).\(ext)")
    }

    /// moved to the first free name beside the original, never over a file that is there
    static func beside(_ file: URL, name: String, ext: String, from tmp: URL) throws -> URL {
        let fm = FileManager.default, dir = file.deletingLastPathComponent()
        defer { try? fm.removeItem(at: tmp) }
        let taken = Set(((try? fm.contentsOfDirectory(atPath: dir.path)) ?? []).map { $0.lowercased() })
        guard let new = Smaller.beside(name, ext: Smaller.ending(name, ext), taken: { taken.contains($0.lowercased()) }) else {
            throw Failure("There are too many smaller copies of this file already.")
        }
        let to = dir.appendingPathComponent(new)
        do { try fm.moveItem(at: tmp, to: to) } catch { throw Failure("The smaller file couldn’t be written here (\(error.localizedDescription)).") }
        return to
    }

    // MARK: a PDF

    static func pdf(_ data: Data, most: Int?, said: SmallerSaid) throws -> Made {
        let made: SmallerPdf.Made
        do {
            made = try SmallerPdf.smaller(data, most: most, said: { try said($0 * 0.96, "Making its pictures lighter…", nil) }, lighter: { p, level in
                try said(-1, "Making its pictures lighter…", nil)
                return try autoreleasepool { try SmallerPicture.inPdf(p, level) }
            })
        } catch let p as SmallerPdf.Problem {
            switch p {
            case .signed: throw Failure("This PDF is signed, and any change would break the signature: it was left as it is.")
            case .locked: throw Failure("This PDF has a password: take it off first (open it, All tools, Take the password off), then make it smaller.")
            case .odd: throw Failure("This PDF is built in a way Nexus can’t safely change here, so it was left as it is. The laptop may manage it.")
            }
        }
        switch made {
        case .none(let why, let after): return .none(why, after: after)
        case .new(let d, let n):
            // read back, with as many pages, before it is offered
            guard let was = PDFDocument(data: data), let now = PDFDocument(data: d), !now.isLocked, now.pageCount == was.pageCount else {
                throw Failure("The smaller PDF didn’t come out whole, so it was thrown away. The PDF itself is as it was.")
            }
            var out = Smaller.Out(made: nil, before: data.count, after: d.count)
            out.pictures = n
            out.exact = n == 0
            return .new(.init(data: d, ext: "pdf", out: out))
        }
    }
}
