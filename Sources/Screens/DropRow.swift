import SwiftUI
import ImageIO
import NexusCore

/// One file or folder in Drop, with where it came from (this device's record).
struct DropRow: Identifiable, Equatable {
    let entry: FileEntry
    let record: DropItem?
    /// When it came or went (the record's time, else the file's).
    let at: Date
    let isNew: Bool

    var id: String { entry.rel }
    var rel: String { entry.rel }
    var url: URL { entry.url }
    var name: String { entry.name }
    var isFolder: Bool { entry.isFolder }
    var isBoard: Bool { entry.isBoard }
    var isImage: Bool { ["jpg", "jpeg", "png", "heic", "heif", "gif", "webp", "tif", "tiff", "bmp"].contains(entry.ext) }
    /// a photo the question bank can take (its PDF is made of JPEGs and PNGs; Drop's own photos are JPEGs)
    var isPaperPhoto: Bool { !isFolder && ["jpg", "jpeg", "png"].contains(entry.ext) }

    /// "From Duo", "Sent from here", or "In Drop" (put there by hand, no record).
    var who: String {
        guard let r = record else { return "In Drop" }
        if r.here { return "Sent from here" }
        return r.from.isEmpty ? "From another device" : "From \(r.from)"
    }

    /// Drop's entries, newest first.
    static func list(_ folder: URL) -> [DropRow] {
        let dir = folder.appendingPathComponent(DropFolder.folder, isDirectory: true)
        let log = DropLog.read(folder)
        let seen = DropCount.seen
        return FileEntry.list(dir, rel: DropFolder.folder, showHidden: false).map { e in
            let r = log.record(for: e.rel)
            let at = r.flatMap { DropFolder.date($0.at) } ?? e.modified ?? .distantPast
            let new = r.map { !$0.here && !$0.from.isEmpty } == true && at > seen
            return DropRow(entry: e, record: r, at: at, isNew: new)
        }
        .sorted { ($0.at, $1.name) > ($1.at, $0.name) }
    }

    /// "2026-11-22 1904", for a photo taken here
    static func stampName(_ d: Date = Date()) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second], from: d)
        return String(format: "%04d-%02d-%02d %02d%02d%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0, c.hour ?? 0, c.minute ?? 0, c.second ?? 0)
    }
}

/// What a file's row says: its picture, its name, who sent it and when, and New until it is pressed (To sort's New in Drop has it too).
struct DropRowView: View {
    let row: DropRow
    let isNew: Bool

    var body: some View {
        HStack(spacing: 12) {
            DropPic(row: row, size: Self.pic)
            VStack(alignment: .leading, spacing: 2) {
                Text(row.entry.display).fontWeight(isNew ? .semibold : .regular).lineLimit(1).truncationMode(.middle)
                Text("\(row.who), \(Self.ago(row.at))").font(.nx(.footnote)).foregroundStyle(Kit.muted).lineLimit(1)
                    .accessibilityIdentifier("drop-who")
            }
            Spacer(minLength: 6)
            if isNew {
                Chip(text: "New", color: Theme.accent, strong: true)
                    .accessibilityIdentifier("drop-new")
            }
        }
        .contentShape(Rectangle())
    }

    static let pic: CGFloat = 44

    static func ago(_ d: Date, now: Date = Date()) -> String {
        let m = Int(now.timeIntervalSince(d) / 60)
        if m < 1 { return "just now" }
        if m < 60 { return "\(m) min ago" }
        if Calendar.current.isDateInToday(d) { return "today " + d.formatted(date: .omitted, time: .shortened) }
        if Calendar.current.isDateInYesterday(d) { return "yesterday " + d.formatted(date: .omitted, time: .shortened) }
        return d.formatted(date: .abbreviated, time: .omitted)
    }

    nonisolated static func thumbnail(_ u: URL, side: Int = 160) -> UIImage? {
        guard let src = CGImageSourceCreateWithURL(u as CFURL, nil) else { return nil }
        let opts: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                                     kCGImageSourceThumbnailMaxPixelSize: side]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else { return nil }
        return UIImage(cgImage: cg)
    }
}

/// A file in Drop's list: a press picks it, a new picture has Sort it, ⋯ and a hold have the rest.
struct DropRowLine: View {
    let acts: DropActs
    let row: DropRow
    let isNew: Bool
    @Environment(\.space) private var space

    private var sorts: Bool { isNew && acts.canSort(row) }
    private var tap: CGFloat { max(44, space.tap) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 4) {
                Button { acts.pick(row) } label: {
                    DropRowView(row: row, isNew: isNew)
                        .padding(.leading, space.colPad)
                        .frame(minHeight: max(space.row2, DropRowView.pic + 12))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(acts.desk.picked == row.rel ? .isSelected : [])
                .accessibilityIdentifier("drop-item-\(row.name)")
                if sorts && !Device.isPhone { sort.padding(.leading, 6) }
                Menu { DropMenu(acts: acts, row: row) } label: {
                    Image(systemName: "ellipsis").font(.nx(.subheadline, .semibold)).foregroundStyle(Kit.muted)
                        .frame(width: tap, height: tap).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("More for \(row.name)")
                .accessibilityIdentifier("drop-more-\(row.name)")
            }
            // (beside two buttons an iPhone has no room for the name)
            if sorts && Device.isPhone {
                sort.padding(.leading, space.colPad + DropRowView.pic + 12).padding(.bottom, 10)
            }
        }
        .padding(.trailing, max(0, space.colPad - 12))
    }

    private var sort: some View {
        Button { acts.sortIt(row) } label: { Label("Sort it", systemImage: "sparkles").frame(minHeight: 30) }
            .softButton().tint(Theme.claude)
            .accessibilityLabel("Sort it: \(row.name)")
            .accessibilityHint("Claude reads the picture and files it, with Undo")
            .accessibilityIdentifier("drop-sort-btn")
    }
}

/// The sidebar's count: files from other devices since Drop was last looked at. Plain numbers in its cache key (ci-lessons, Nov 21).
enum DropCount {
    private static let key = "dropSeen"
    static var seen: Date { Date(timeIntervalSince1970: UserDefaults.standard.double(forKey: key)) }
    static func markSeen() { UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: key); cache = nil }

    /// arrivals not opened yet (DropMap.key), on this device
    private static let waiting = "dropUnopened"
    static var unopened: [String] { UserDefaults.standard.stringArray(forKey: waiting) ?? [] }
    static func arrived(_ new: [DropItem]) {
        if !new.isEmpty { UserDefaults.standard.set(DropMap.arrived(unopened, new), forKey: waiting) }
    }
    static func opened(_ i: DropItem) { UserDefaults.standard.set(unopened.filter { $0 != DropMap.key(i) }, forKey: waiting) }

    private struct Key: Equatable { let folder: String; let loaded: Double; let version: Int; let seen: Double }
    private static var cache: (key: Key, n: Int)?

    static func new(_ store: NexusStore, version: Int) -> Int? {
        let k = Key(folder: store.folder.path, loaded: store.snapshot.loadedAt.timeIntervalSince1970, version: version,
                    seen: UserDefaults.standard.double(forKey: key))
        if let c = cache, c.key == k { return c.n == 0 ? nil : c.n }
        let n = DropRow.list(store.folder).filter(\.isNew).count
        cache = (k, n)
        return n == 0 ? nil : n
    }
}
