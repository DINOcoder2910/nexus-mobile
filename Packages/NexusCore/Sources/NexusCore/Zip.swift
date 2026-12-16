import Foundation
import Compression

/// A .zip read like a folder, the laptop's Files `zipList` / `unzip` (nexus desktop/backend/src/files.rs): what it holds
/// (each file's path and size, its folders, which are locked with a password) without unpacking it, and Unpack here, into a
/// new folder beside it named after it ("Papers (2)" when "Papers" is taken). Plain zips only: stored and deflated files (what
/// Windows, macOS, Google Drive and most tools make); a path that would climb out of the folder and macOS's `__MACOSX`
/// leftovers are never shown or unpacked.
public enum ZipFile {
    public struct Item: Equatable, Sendable {
        public var path: String
        public var size: UInt64
        public var isFolder: Bool
        public var locked: Bool
        public init(path: String, size: UInt64, isFolder: Bool, locked: Bool) {
            self.path = path; self.size = size; self.isFolder = isFolder; self.locked = locked
        }
        public var name: String { path.split(separator: "/").last.map(String.init) ?? path }
        public var depth: Int { path.split(separator: "/").count - 1 }
    }

    public enum Failure: Error, Equatable, CustomStringConvertible {
        case notZip, locked, unsupported(String), damaged(String)
        public var description: String {
            switch self {
            case .notZip: return "it isn't a zip Nexus can read"
            case .locked: return "it is locked with a password"
            case .unsupported(let name): return "\(name) is packed in a way Nexus can't unpack"
            case .damaged(let what): return "it is damaged (\(what))"
            }
        }
    }

    struct Raw { var name: String; var method: UInt16; var flags: UInt16; var csize: Int; var usize: Int; var local: Int; var folder: Bool }

    /// a path inside the zip made safe to show and unpack: `\` read as `/`, no empty or `.` parts; nil for one that climbs out
    /// (`..`), starts at the top (`/`, `C:`) or is macOS's `__MACOSX` copy
    public static func safePath(_ name: String) -> String? {
        let flat = name.replacingOccurrences(of: "\\", with: "/")
        if flat.hasPrefix("/") { return nil }
        let parts = flat.split(separator: "/", omittingEmptySubsequences: true).map(String.init).filter { $0 != "." }
        guard let first = parts.first, !parts.contains(".."), !first.contains(":"), first != "__MACOSX" else { return nil }
        return parts.joined(separator: "/")
    }

    /// What it holds, folders first inside each folder (as a tree shows it), and how big it is unpacked.
    public static func items(of url: URL) throws -> (items: [Item], total: UInt64) {
        let bytes = try read(url)
        var seen: [String: Item] = [:]
        for r in try central(bytes) {
            guard let p = safePath(r.name) else { continue }
            var up = parent(p)
            while !up.isEmpty {
                if seen[up] == nil { seen[up] = Item(path: up, size: 0, isFolder: true, locked: false) }
                up = parent(up)
            }
            seen[p] = Item(path: p, size: r.folder ? 0 : UInt64(r.usize), isFolder: r.folder, locked: !r.folder && r.flags & 1 != 0)
        }
        let list = seen.values.sorted(by: treeOrder)
        return (list, list.reduce(0) { $0 + $1.size })
    }

    /// Unpack it into a new folder beside it, named after it; answers that folder. Nothing is left behind when it fails.
    @discardableResult
    public static func unpack(_ url: URL) throws -> URL {
        let bytes = try read(url)
        let raws = try central(bytes)
        let dir = url.deletingLastPathComponent()
        let root = dir.appendingPathComponent(freeName(in: dir, url.deletingPathExtension().lastPathComponent), isDirectory: true)
        let fm = FileManager.default
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        do {
            for r in raws {
                guard let p = safePath(r.name) else { continue }
                let to = root.appendingPathComponent(p, isDirectory: r.folder)
                if r.folder { try fm.createDirectory(at: to, withIntermediateDirectories: true); continue }
                try fm.createDirectory(at: to.deletingLastPathComponent(), withIntermediateDirectories: true)
                try body(of: r, in: bytes).write(to: to)
            }
        } catch {
            try? fm.removeItem(at: root)
            throw error
        }
        return root
    }

    /// "Papers", or "Papers (2)", "Papers (3)"… when that name is taken in `dir`
    public static func freeName(in dir: URL, _ name: String) -> String {
        let fm = FileManager.default
        if !fm.fileExists(atPath: dir.appendingPathComponent(name).path) { return name }
        var n = 2
        while fm.fileExists(atPath: dir.appendingPathComponent("\(name) (\(n))").path) { n += 1 }
        return "\(name) (\(n))"
    }

    /// As a tree shows them: a folder, then what is inside it; within a folder, folders first, then files, by name (numbers in order).
    public static func treeOrder(_ a: Item, _ b: Item) -> Bool {
        let x = a.path.split(separator: "/").map(String.init), y = b.path.split(separator: "/").map(String.init)
        for i in 0..<min(x.count, y.count) where x[i] != y[i] {
            let xd = i < x.count - 1 || a.isFolder, yd = i < y.count - 1 || b.isFolder
            if xd != yd { return xd }
            return x[i].localizedStandardCompare(y[i]) == .orderedAscending
        }
        return x.count < y.count
    }

    // MARK: reading

    /// the folder a path inside the zip is in ("" at its top)
    public static func parent(_ p: String) -> String {
        guard let i = p.lastIndex(of: "/") else { return "" }
        return String(p[..<i])
    }

    static func read(_ url: URL) throws -> [UInt8] {
        guard let d = try? Data(contentsOf: url, options: .mappedIfSafe) else { throw Failure.notZip }
        return [UInt8](d)
    }

    static func u16(_ d: [UInt8], _ o: Int) -> Int { o >= 0 && o + 2 <= d.count ? Int(d[o]) | Int(d[o + 1]) << 8 : 0 }
    static func u32(_ d: [UInt8], _ o: Int) -> Int { u16(d, o) | u16(d, o + 2) << 16 }

    /// the zip's own list of its files (the central directory, found from its end record)
    static func central(_ d: [UInt8]) throws -> [Raw] {
        guard d.count >= 22 else { throw Failure.notZip }
        var end = -1
        var i = d.count - 22
        let lowest = max(0, d.count - 22 - 65_535)
        while i >= lowest {
            if u32(d, i) == 0x0605_4b50 { end = i; break }
            i -= 1
        }
        guard end >= 0 else { throw Failure.notZip }
        let count = u16(d, end + 10)
        var at = u32(d, end + 16)
        var out: [Raw] = []
        for _ in 0..<count {
            guard at + 46 <= d.count, u32(d, at) == 0x0201_4b50 else { throw Failure.damaged("its list of files is broken") }
            let flags = u16(d, at + 8), method = u16(d, at + 10)
            let csize = u32(d, at + 20), usize = u32(d, at + 24)
            let nameLen = u16(d, at + 28), extraLen = u16(d, at + 30), noteLen = u16(d, at + 32)
            guard at + 46 + nameLen <= d.count else { throw Failure.damaged("a name runs past its end") }
            let raw = Array(d[(at + 46)..<(at + 46 + nameLen)])
            let name = String(decoding: raw, as: UTF8.self)
            out.append(Raw(name: name, method: UInt16(method), flags: UInt16(flags), csize: csize, usize: usize, local: u32(d, at + 42),
                           folder: name.hasSuffix("/") || name.hasSuffix("\\")))
            at += 46 + nameLen + extraLen + noteLen
        }
        return out
    }

    /// one file's bytes, unpacked
    static func body(of r: Raw, in d: [UInt8]) throws -> Data {
        if r.flags & 1 != 0 { throw Failure.locked }
        guard u32(d, r.local) == 0x0403_4b50 else { throw Failure.damaged("\(r.name) can't be found in it") }
        let start = r.local + 30 + u16(d, r.local + 26) + u16(d, r.local + 28)
        guard start + r.csize <= d.count else { throw Failure.damaged("\(r.name) is cut short") }
        let packed = d[start..<(start + r.csize)]
        switch r.method {
        case 0: return Data(packed)
        case 8: return try inflate(packed, size: r.usize, name: r.name)
        default: throw Failure.unsupported(r.name)
        }
    }

    /// a deflated file (Apple's COMPRESSION_ZLIB is the raw deflate a zip holds)
    static func inflate(_ packed: ArraySlice<UInt8>, size: Int, name: String) throws -> Data {
        if size == 0 { return Data() }
        guard !packed.isEmpty else { throw Failure.damaged("\(name) is empty inside") }
        var out = [UInt8](repeating: 0, count: size)
        let src = Array(packed)
        let n = src.withUnsafeBufferPointer { s in
            out.withUnsafeMutableBufferPointer { o in
                compression_decode_buffer(o.baseAddress!, size, s.baseAddress!, s.count, nil, COMPRESSION_ZLIB)
            }
        }
        guard n == size else { throw Failure.damaged("\(name) doesn't unpack") }
        return Data(out)
    }

    /// A small zip of past papers for the iPad's UI test (`-NexusTestZip`) and the unit tests: "2024 May/" with Paper 1.txt
    /// (deflated, 380 bytes) and Markscheme.txt (stored, 10), read me.txt (deflated, 35) and a `__MACOSX` leftover.
    public static let sample = Data(base64Encoded: "UEsDBBQAAAAAAAAAIQAAAAAAAAAAAAAAAAAJAAAAMjAyNCBNYXkvUEsDBBQAAAAIADipjV0rWQT8GgAAAHwBAAAUAAAAMjAyNCBNYXkvUGFwZXIgMS50eHQLSCxILVIw1FHwTaxUMDIwMtFTCBgVoo8QAFBLAwQUAAAAAAA4qY1dmBHyWwoAAAAKAAAAFwAAADIwMjQgTWF5L01hcmtzY2hlbWUudHh0UTEgQgpRMiBDClBLAwQUAAAACAA4qY1dhNofTiUAAAAjAAAACwAAAHJlYWQgbWUudHh0C0gsLlEoSCxILSpWSCvKz1UoyUhVKM5ILEpNUUgpyixL1eMCAFBLAwQUAAAAAAA4qY1dgxbcjAEAAAABAAAAFgAAAF9fTUFDT1NYLy5fcmVhZCBtZS50eHR4UEsBAhQDFAAAAAAAAAAhAAAAAAAAAAAAAAAAAAkAAAAAAAAAAAAAAIABAAAAADIwMjQgTWF5L1BLAQIUAxQAAAAIADipjV0rWQT8GgAAAHwBAAAUAAAAAAAAAAAAAACAAScAAAAyMDI0IE1heS9QYXBlciAxLnR4dFBLAQIUAxQAAAAAADipjV2YEfJbCgAAAAoAAAAXAAAAAAAAAAAAAACAAXMAAAAyMDI0IE1heS9NYXJrc2NoZW1lLnR4dFBLAQIUAxQAAAAIADipjV2E2h9OJQAAACMAAAALAAAAAAAAAAAAAACAAbIAAAByZWFkIG1lLnR4dFBLAQIUAxQAAAAAADipjV2DFtyMAQAAAAEAAAAWAAAAAAAAAAAAAACAAQABAABfX01BQ09TWC8uX3JlYWQgbWUudHh0UEsFBgAAAAAFAAUAOwEAADUBAAAAAA==")!
}
