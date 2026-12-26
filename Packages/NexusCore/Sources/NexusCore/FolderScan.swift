import Foundation
#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif

/// Names, sizes and change times straight from the file system (readdir and lstat). Looking for changes with URL's resource values
/// makes a URL and a dictionary per file, and most of the 2-8 s his iPad and iPhone stopped answering for after a sync was that
/// (freeze reports, Dec 21 2026: `fingerprint` in seven of twenty).
public enum FolderScan {
    public struct Item: Equatable {
        public var name: String
        public var isFolder: Bool
        /// A plain file (not a folder, not a link).
        public var isFile: Bool
    }

    public struct File: Equatable {
        /// Relative to the folder looked in ("decks/verbs.yaml").
        public var path: String
        public var size: Int64
        /// Seconds since 1970.
        public var changed: Double
    }

    /// What a folder holds, by name; hidden names left out, a link is neither a file nor a folder. Empty when it isn't there.
    public static func items(_ folder: String) -> [Item] {
        guard let dir = opendir(folder) else { return [] }
        defer { closedir(dir) }
        let at = MemoryLayout<dirent>.offset(of: \dirent.d_name)!
        var out: [Item] = []
        while let e = readdir(dir) {
            let name = String(cString: (UnsafeRawPointer(e) + at).assumingMemoryBound(to: CChar.self))
            if name.hasPrefix(".") { continue }
            // (some file systems don't say what an entry is: then it is asked)
            let kind = Int32(e.pointee.d_type)
            var isFolder = kind == Int32(DT_DIR), isFile = kind == Int32(DT_REG)
            if kind == Int32(DT_UNKNOWN), let s = look(folder + "/" + name) { isFolder = s.isFolder; isFile = s.isFile }
            out.append(Item(name: name, isFolder: isFolder, isFile: isFile))
        }
        return out.sorted { $0.name < $1.name }
    }

    /// The folders in a folder, by name.
    public static func folders(_ folder: String) -> [String] { items(folder).filter(\.isFolder).map(\.name) }

    static func look(_ path: String) -> (isFolder: Bool, isFile: Bool, size: Int64, changed: Double)? {
        var s = stat()
        guard lstat(path, &s) == 0 else { return nil }
        #if canImport(Darwin)
        let t = s.st_mtimespec
        #else
        let t = s.st_mtim
        #endif
        return (s.st_mode & S_IFMT == S_IFDIR, s.st_mode & S_IFMT == S_IFREG, Int64(s.st_size), Double(t.tv_sec) + Double(t.tv_nsec) / 1_000_000_000)
    }

    /// "size:time" of a file; nil for a folder or nothing there.
    public static func stamp(_ path: String) -> String? {
        guard let s = look(path), !s.isFolder else { return nil }
        return "\(s.size):\(s.changed)"
    }

    /// The paths of every file under a folder at any depth; hidden ones left out, and the folders and files (their paths in it)
    /// `skip` says. The files themselves aren't looked at.
    public static func paths(_ folder: String, skip: (String) -> Bool = { _ in false }) -> [String] {
        var out: [String] = []
        func walk(_ dir: String, _ under: String) {
            for i in items(dir) {
                let rel = under + i.name
                if skip(rel) { continue }
                if i.isFolder { walk(dir + "/" + i.name, rel + "/") } else if i.isFile { out.append(rel) }
            }
        }
        walk(folder, "")
        return out
    }

    /// `paths` with each file's size and time.
    public static func files(_ folder: String, skip: (String) -> Bool = { _ in false }) -> [File] {
        paths(folder, skip: skip).compactMap { p in look(folder + "/" + p).map { File(path: p, size: $0.size, changed: $0.changed) } }
    }

    /// The files under a folder as one text that changes when any of them does.
    public static func stamp(under folder: String, skip: (String) -> Bool = { _ in false }) -> String {
        files(folder, skip: skip).map { "\($0.path):\($0.size):\($0.changed)" }.joined(separator: "|")
    }
}

/// What was made of a file, kept while the file's bytes are the same: a read of the folder parses again only the files that changed
/// (after a tick, one of them) instead of every one. The bytes themselves are compared, so a change that moves neither the size nor
/// the time is seen too.
public final class KeptFiles<Made>: @unchecked Sendable {
    private let lock = NSLock()
    private var kept: [String: (bytes: Data, made: Made)] = [:]

    public init() {}

    public func get(_ key: String, _ bytes: Data, make: (String) throws -> Made) rethrows -> Made {
        lock.lock()
        let was = kept[key]
        lock.unlock()
        if let was, was.bytes == bytes { return was.made }
        let made = try make(String(decoding: bytes, as: UTF8.self))
        lock.lock()
        kept[key] = (bytes, made)
        lock.unlock()
        return made
    }

    /// Forgets the files not in `keys` that start with `prefix` (gone from the folder).
    public func keep(only keys: Set<String>, under prefix: String) {
        lock.lock(); defer { lock.unlock() }
        for k in kept.keys where k.hasPrefix(prefix) && !keys.contains(k) { kept[k] = nil }
    }
}
