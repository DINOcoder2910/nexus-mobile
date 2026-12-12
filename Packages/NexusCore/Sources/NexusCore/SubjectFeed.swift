import Foundation

/// A class's Home on the iPad and iPhone (nexus "Rethink the subject pages", Dec 9 2026, his pick "A: Class home"): what its
/// teachers sent (backend subjectfeed.rs `subjectFeed`: Gmail, school mail and followed WhatsApp lines of the last 30 days) and its
/// files in his school Drive (drive.rs `driveFiles`). Both are read on the G14 through the hub (its Gmail cache, its Drive
/// sign-in), as Mail is; these read the answers.
public enum SubjectFeed {
    public struct Item: Identifiable, Equatable, Sendable {
        /// gmail, school or whatsapp
        public var kind: String
        public var key: String
        public var from: String
        public var title: String
        public var text: String
        /// ms since 1970, when known
        public var at: Double?
        public var when: String
        public var unread: Bool
        public var id: String { kind + ":" + key }
    }

    public static func items(_ v: JSONValue) -> [Item] {
        (v["items"]?.array ?? []).map { x in
            Item(kind: x["kind"]?.string ?? "gmail", key: x["id"]?.string ?? "", from: x["from"]?.string ?? "",
                 title: x["title"]?.string ?? "", text: x["text"]?.string ?? "", at: x["at"]?.number,
                 when: x["when"]?.string ?? "", unread: x["unread"]?.bool ?? false)
        }
    }

    /// "5 min", "3 h", "2 d" (the laptop's row), else the time the row came with
    public static func ago(_ at: Double?, when: String, now: Date = Date()) -> String {
        guard let at else { return when }
        let m = Int(((now.timeIntervalSince1970 * 1000 - at) / 60000).rounded())
        return m < 60 ? "\(max(m, 1)) min" : m < 1440 ? "\(Int((Double(m) / 60).rounded())) h" : "\(Int((Double(m) / 1440).rounded())) d"
    }

    public struct DriveFile: Identifiable, Equatable, Sendable {
        public var id: String
        public var name: String
        public var kind: String
        public var modified: String
        public var link: String
        public var owner: String
        public var why: String
    }
    public struct DriveFolder: Identifiable, Equatable, Sendable {
        public var id: String
        public var name: String
        public var link: String
    }
    public struct Drive: Equatable, Sendable {
        public var connected: Bool
        public var files: [DriveFile]
        public var folders: [DriveFolder]
        public var total: Int
        public var error: String?
    }

    public static func drive(_ v: JSONValue) -> Drive {
        Drive(connected: v["connected"]?.bool ?? false,
              files: (v["files"]?.array ?? []).map { f in
                  DriveFile(id: f["id"]?.string ?? "", name: f["name"]?.string ?? "", kind: f["kind"]?.string ?? "file",
                            modified: f["modified"]?.string ?? "", link: f["link"]?.string ?? "", owner: f["owner"]?.string ?? "",
                            why: f["why"]?.string ?? "")
              },
              folders: (v["folders"]?.array ?? []).map { d in
                  DriveFolder(id: d["id"]?.string ?? "", name: d["name"]?.string ?? "", link: d["link"]?.string ?? "")
              },
              total: Int(v["total"]?.number ?? 0), error: v["error"]?.string)
    }

    /// what a Drive file is, in a word (the laptop's KIND_WORD)
    public static let kindWord: [String: String] = ["doc": "Doc", "word": "Word", "slides": "Slides", "powerpoint": "PowerPoint", "sheet": "Sheet",
                                                    "excel": "Excel", "pdf": "PDF", "image": "Picture", "video": "Video", "form": "Form", "file": "File"]
    /// its SF Symbol
    public static func kindIcon(_ k: String) -> String {
        switch k {
        case "slides", "powerpoint": return "rectangle.on.rectangle"
        case "sheet", "excel": return "tablecells"
        case "pdf": return "doc.richtext"
        case "image": return "photo"
        case "video": return "play.rectangle"
        case "form": return "list.bullet.rectangle"
        default: return "doc.text"
        }
    }
}
