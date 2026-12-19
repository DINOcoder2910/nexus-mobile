import Foundation

/// A picture the G14 found by what is in it (Dec 17 2026, Roadmap i6517sg3): read from the hub's /v1/search answer (its
/// `pictures`, asked with `pictures: true`) as the laptop reads it (nexus desktop/backend/src/meaning.rs `picture`): the line under
/// its title says the class it was taken in, or where it is in its recording; a recording's picture plays the recording from that
/// moment, a board's picture opens its board, any other opens on its own.
public struct PictureFound: Equatable, Sendable {
    public enum Opens: Equatable, Sendable {
        case file(String)
        case board(String)
        case recording(String, Double)
    }

    /// the picture's data-folder path
    public let file: String
    public let title: String
    /// "Taken in Chemistry HL, 16 Dec 2026, 10:20", "At 12:34 in the recording", or ""
    public let line: String
    /// "Chemistry HL · Drop": where it is, its subject first
    public let place: String
    public let opens: Opens

    /// the pictures in the hub's answer, best first; a path out of the data folder is left out
    public static func read(_ v: JSONValue?) -> [PictureFound] {
        var out: [PictureFound] = []
        for x in v?["pictures"]?.array ?? [] {
            guard let file = x["file"]?.string, !file.isEmpty, !file.contains(".."), !file.hasPrefix("/") else { continue }
            let path: String = x["path"]?.string ?? file
            if path.contains("..") || path.hasPrefix("/") { continue }
            let moment = x["kind"]?.string == "moment"
            let seconds: Int? = moment ? Int(x["anchor"]?.string ?? "") : nil
            let opens: Opens
            if moment { opens = .recording(path, Double(seconds ?? 0)) } else if path != file { opens = .board(path) } else { opens = .file(file) }
            out.append(PictureFound(file: file, title: x["title"]?.string ?? (file as NSString).lastPathComponent,
                                    line: line(taken: x["taken"]?.string, inClass: x["class"]?.string, seconds: seconds),
                                    place: x["place"]?.string ?? "", opens: opens))
        }
        return out
    }

    private static let months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]

    /// the line under a picture's title (`taken` as "YYYY-MM-DDTHH:MM")
    public static func line(taken: String?, inClass: String?, seconds: Int?) -> String {
        if let s = seconds { return "At \(s / 60):\(String(format: "%02d", s % 60)) in the recording" }
        var when: String? = nil
        if let t = taken, t.count >= 16 {
            let c = Array(t)
            let m = min(max(Int(String(c[5...6])) ?? 1, 1), 12)
            let day = String(Int(String(c[8...9])) ?? 1)
            when = "\(day) \(months[m - 1]) \(String(c[0...3])), \(String(c[11...15]))"
        }
        switch (inClass, when) {
        case let (c?, w?): return "Taken in \(c), \(w)"
        case let (c?, nil): return "Taken in \(c)"
        case let (nil, w?): return "Taken \(w)"
        default: return ""
        }
    }
}
