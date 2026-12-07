import Foundation

/// A notebook entry (an FTC team's engineering notebook page) typed on the iPad or iPhone, as the laptop's log box writes one
/// (nexus desktop/backend/src/notebook.rs `projLog` with kind `notebook`): the template's sections, a Team · Hours · Area line and
/// photos, each a JPEG the backend files in the project's `files/`.
public enum ProjectNotebook {
    /// The template's sections: the key `projLog`'s `entry` takes, the box's label (notebook.rs `SECTIONS`).
    public static let sections: [(key: String, label: String)] = [
        ("goal", "Goal"), ("did", "What we did"), ("results", "Results and tests"), ("decisions", "Decisions and why"), ("next", "Next"),
    ]
    /// The areas an entry can be in (notebook.rs `AREAS`).
    public static let areas = ["Design", "Build", "Programming", "Testing", "Outreach", "Business"]
    /// At most this many photos an entry (notebook.rs `PHOTOS_MAX`).
    public static let photosMax = 12

    /// `projLog`'s arguments for the entry, or nil when it says nothing and has no photo. Empty boxes are left out.
    public static func args(project: String, fields: [String: String], team: String = "", hours: String = "", area: String = "",
                            photos: [Data] = []) -> [(String, JSONValue)]? {
        var entry: [(String, JSONValue)] = []
        for s in sections {
            let t = (fields[s.key] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if !t.isEmpty { entry.append((s.key, .string(t))) }
        }
        let said = !entry.isEmpty
        for (k, v) in [("team", team), ("hours", hours), ("area", area)] {
            let t = v.trimmingCharacters(in: .whitespacesAndNewlines)
            if !t.isEmpty { entry.append((k, .string(t))) }
        }
        if !said && photos.isEmpty { return nil }
        var out: [(String, JSONValue)] = [("id", .string(project)), ("kind", .string("notebook")), ("entry", .object(entry))]
        var pics: [JSONValue] = []
        for (i, p) in photos.prefix(photosMax).enumerated() {
            pics.append(.object([("name", .string("Photo \(i + 1).jpg")), ("data", .string(p.base64EncodedString()))]))
        }
        if !pics.isEmpty { out.append(("photos", .array(pics))) }
        return out
    }
}
