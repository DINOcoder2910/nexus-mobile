import Foundation

/// Learn's explainer videos on the iPad and iPhone (Dec 7 2026, round 6). The laptop writes each Learn lesson into
/// `<class folder>/study/learn/<unit>/<n>-<name>.md`, markdown with front matter (`id`, `unit`, `title`, `order`, optional
/// `video`), and keeps a lesson's explainer video in `study/learn/clips/`: the front matter's `video`, else `<id>.mp4` (nexus
/// desktop/backend/src/learn.rs `learnLesson`). Sync brings both; this finds, per unit, the lessons whose clip is here, for Watch
/// on a unit's page and on the class card. Only the files are read: no backend command, so any core will do.
public enum LessonVideos {
    public struct Lesson: Identifiable, Equatable, Sendable {
        public var id: String
        public var unit: String
        public var title: String
        public var order: Int
        /// the clip, relative to the data folder ("classes/chemistry-hl/study/learn/clips/chem-R1.1-enthalpy.mp4")
        public var clip: String
        public init(id: String, unit: String, title: String, order: Int, clip: String) {
            self.id = id; self.unit = unit; self.title = title; self.order = order; self.clip = clip
        }
    }

    public static let lessons = "study/learn"
    public static let clips = "study/learn/clips"

    /// a lesson file's front matter as its plain `key: value` lines (quotes taken off); empty when it has none
    public static func front(_ text: String) -> [String: String] {
        let t = text.replacingOccurrences(of: "\r\n", with: "\n")
        guard t.hasPrefix("---\n") else { return [:] }
        var out: [String: String] = [:]
        for raw in t.dropFirst(4).split(separator: "\n", omittingEmptySubsequences: false) {
            let line = String(raw)
            if line.hasPrefix("---") { break }
            guard let c = line.firstIndex(of: ":"), !line.hasPrefix(" "), !line.hasPrefix("#") else { continue }
            let key = String(line[..<c]).trimmingCharacters(in: .whitespaces)
            var value = String(line[line.index(after: c)...]).trimmingCharacters(in: .whitespaces)
            if value.count >= 2, let f = value.first, let l = value.last, (f == "\"" && l == "\"") || (f == "'" && l == "'") {
                value = String(value.dropFirst().dropLast())
            }
            if !key.isEmpty { out[key] = value }
        }
        return out
    }

    /// One lesson file read: nil without an id. `folderUnit` is the unit folder it sits in, for a file whose front matter names none.
    /// `classFolder` is the class's folder relative to the data folder.
    public static func lesson(_ text: String, classFolder: String, folderUnit: String) -> Lesson? {
        let f = front(text)
        guard let id = f["id"], !id.isEmpty else { return nil }
        let unit: String = filled(f["unit"]) ?? folderUnit
        let video: String = filled(f["video"]) ?? "\(id).mp4"
        let order: Int = Int(f["order"] ?? "") ?? 0
        let title: String = filled(f["title"]) ?? id
        return Lesson(id: id, unit: unit, title: title, order: order, clip: "\(classFolder)/\(clips)/\(video)")
    }

    static func filled(_ s: String?) -> String? {
        guard let s, !s.isEmpty else { return nil }
        return s
    }

    /// Every lesson of a class whose clip is in the folder, by unit, then order. `root` is the data folder, `classFolder` the
    /// class's folder in it ("classes/chemistry-hl").
    public static func scan(root: URL, classFolder: String) -> [Lesson] {
        let fm = FileManager.default
        let dir = root.appendingPathComponent(classFolder).appendingPathComponent(lessons)
        let clipDir = root.appendingPathComponent(classFolder).appendingPathComponent(clips)
        guard let clipNames = try? fm.contentsOfDirectory(atPath: clipDir.path), !clipNames.isEmpty else { return [] }
        let here = Set(clipNames)
        var out: [Lesson] = []
        let units: [String] = (try? fm.contentsOfDirectory(atPath: dir.path)) ?? []
        for unit in units where unit != "clips" && !unit.hasPrefix(".") {
            let unitDir = dir.appendingPathComponent(unit)
            let files: [String] = (try? fm.contentsOfDirectory(atPath: unitDir.path)) ?? []
            for name in files where name.lowercased().hasSuffix(".md") {
                guard let text = try? String(contentsOf: unitDir.appendingPathComponent(name), encoding: .utf8),
                      let l = lesson(text, classFolder: classFolder, folderUnit: unit) else { continue }
                let clipName: String = (l.clip as NSString).lastPathComponent
                if here.contains(clipName) { out.append(l) }
            }
        }
        return sorted(out)
    }

    /// by unit, then order, then title
    public static func sorted(_ list: [Lesson]) -> [Lesson] {
        list.sorted { (a: Lesson, b: Lesson) -> Bool in
            if a.unit != b.unit { return a.unit.compare(b.unit, options: .numeric) == .orderedAscending }
            if a.order != b.order { return a.order < b.order }
            return a.title < b.title
        }
    }

    /// a unit's lessons with a clip ("R3.2", "r3.2" alike)
    public static func of(_ list: [Lesson], unit: String) -> [Lesson] {
        var out: [Lesson] = []
        for l in list where l.unit.caseInsensitiveCompare(unit) == .orderedSame { out.append(l) }
        return out
    }

    /// the units that have a lesson with a clip
    public static func units(_ list: [Lesson]) -> Set<String> {
        var out: Set<String> = []
        for l in list { out.insert(l.unit.uppercased()) }
        return out
    }
}
