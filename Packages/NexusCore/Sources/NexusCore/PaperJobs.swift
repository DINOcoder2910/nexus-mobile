import Foundation

/// Papers from photos (nexus `desktop/backend/src/paperphotos.rs`, Dec 11 2026): photos of a paper and its markscheme go to
/// `Capture/papers/<id>/` with a `job.json`; the computer that reads on its own (the G14) has Claude group them into papers, make a
/// PDF of each and file its questions in the subject's question bank. Every device reads the job files to say how far it got:
/// the laptop's Running now row (`desktop/src/shell/RunningRow.tsx` paperWords) and this app's Running now rows.
public struct PaperJob: Equatable, Sendable {
    public var id: String
    /// "snip": one question snipped off the screen, not photos of papers (Dec 24 2026)
    public var kind: String
    /// queued, reading, done or failed
    public var status: String
    public var subject: String
    public var subjectName: String
    public var photos: Int
    public var papers: Int
    public var papersDone: Int
    public var questions: Int
    /// the first paper's PDF, once filed (the question bank opens on it)
    public var firstPath: String?
    public var error: String
    public var added: Date?
    public var finished: Date?

    public init(id: String, kind: String = "", status: String, subject: String = "", subjectName: String = "", photos: Int = 0, papers: Int = 0,
                papersDone: Int = 0, questions: Int = 0, firstPath: String? = nil, error: String = "", added: Date? = nil, finished: Date? = nil) {
        self.id = id; self.kind = kind; self.status = status; self.subject = subject; self.subjectName = subjectName; self.photos = photos
        self.papers = papers; self.papersDone = papersDone; self.questions = questions; self.firstPath = firstPath; self.error = error
        self.added = added; self.finished = finished
    }

    public static let folder = "Capture/papers"

    public var going: Bool { status == "queued" || status == "reading" }

    public var isSnip: Bool { kind == "snip" }

    private var into: String { subjectName.isEmpty ? "the question bank" : "\(subjectName)'s question bank" }
    private static func n(_ k: Int, _ w: String) -> String { k == 1 ? "1 \(w)" : "\(k) \(w)s" }

    /// The row's words, as the laptop's: "3 photos waiting for Claude", "2 of 3 papers sorted", "3 papers filed", …
    public var label: String {
        if isSnip {
            switch status {
            case "queued": return "Snipped question waiting for Claude"
            case "reading": return "Reading your snipped question"
            case "done": return "\(Self.n(questions, "question")) filed"
            default: return "Couldn't file the snipped question"
            }
        }
        switch status {
        case "queued": return "\(Self.n(photos, "photo")) waiting for Claude"
        case "reading": return papers == 0 ? "Claude is reading \(Self.n(photos, "photo"))" : "\(papersDone) of \(papers) papers sorted"
        case "done": return "\(Self.n(papers, "paper")) filed"
        default: return "Couldn't sort the photos"
        }
    }

    public var detail: String {
        if isSnip {
            switch status {
            case "queued", "reading": return "For \(into)"
            case "done": return subjectName.isEmpty ? "Question bank" : "\(subjectName)'s question bank"
            default: return error.isEmpty ? "Snip it again to try once more" : error
            }
        }
        switch status {
        case "queued": return "For \(into)"
        case "reading": return papers == 0 ? "For \(into)" : "Claude, into \(into)"
        case "done": return "\(subjectName.isEmpty ? "Question bank" : "\(subjectName)'s question bank") · \(Self.n(questions, "question"))"
        default: return error.isEmpty ? "Tap to see the photos" : error
        }
    }

    /// One job.json read (nil when it isn't one).
    public static func parse(_ data: Data) -> PaperJob? {
        guard let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let id = o["id"] as? String, !id.isEmpty else { return nil }
        let papers = o["papers"] as? [[String: Any]] ?? []
        return PaperJob(
            id: id, kind: o["kind"] as? String ?? "", status: o["status"] as? String ?? "", subject: o["subject"] as? String ?? "", subjectName: o["subjectName"] as? String ?? "",
            photos: (o["photos"] as? [Any])?.count ?? 0, papers: papers.count,
            papersDone: papers.filter { $0["done"] as? Bool == true }.count,
            questions: papers.reduce(0) { $0 + (($1["questions"] as? NSNumber)?.intValue ?? 0) },
            firstPath: papers.compactMap { $0["path"] as? String }.first,
            error: o["error"] as? String ?? "",
            added: (o["added"] as? String).flatMap(DropFolder.date), finished: (o["finished"] as? String).flatMap(DropFolder.date))
    }

    /// The jobs of the last 14 days in the data folder, newest first.
    public static func list(_ folder: URL, now: Date = Date()) -> [PaperJob] {
        let dir = folder.appendingPathComponent(Self.folder, isDirectory: true)
        let names = (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []
        let since = now.addingTimeInterval(-14 * 86_400)
        return names.compactMap { name -> PaperJob? in
            guard let d = try? Data(contentsOf: dir.appendingPathComponent(name).appendingPathComponent("job.json")) else { return nil }
            return parse(d)
        }
        .filter { ($0.added ?? .distantPast) >= since }
        .sorted { ($0.added ?? .distantPast) > ($1.added ?? .distantPast) }
    }

    /// Running now's jobs: the ones going, and the ones that ended in the last six hours until you look (as the laptop's).
    public static func shown(_ jobs: [PaperJob], seen: Set<String>, now: Date = Date()) -> [PaperJob] {
        jobs.filter { j in
            j.going || (!seen.contains(j.id) && (j.finished ?? j.added ?? .distantPast) > now.addingTimeInterval(-6 * 3600))
        }
    }

    /// Drop's "Question bank (3 photos)…": the photos sent with this one, pictures from the same device that came within 15
    /// minutes of it (a paper's pages, its markscheme), oldest first; just this one when it isn't among them.
    public static func sentWith<T>(_ i: T, _ all: [T], path: (T) -> String, from: (T) -> String, at: (T) -> Date, isImage: (T) -> Bool) -> [T] {
        let pics = all.filter { isImage($0) && from($0) == from(i) && abs(at($0).timeIntervalSince(at(i))) <= 15 * 60 }
        guard pics.contains(where: { path($0) == path(i) }) else { return [i] }
        return pics.sorted { at($0) != at($1) ? at($0) < at($1) : path($0) < path($1) }
    }
}
