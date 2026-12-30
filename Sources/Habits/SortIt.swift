import SwiftUI
import NexusCore

/// Sort it on the iPhone and iPad (the laptop's Capture › Sort it, nexus `desktop/src/brain/sortit.ts`), used by the one Capture box
/// (CaptureSheet), which every way in opens since Dec 10 2026: the +, Go's Capture and Photo, Go anywhere, Control Center, the
/// Action button's Capture anything, the Brain and a meeting's page. The thing is kept in the Brain first (`brainCapture`, a photo
/// always stays there), Claude reads it (`captureSort`, a job, through this app's Claude), and the backend files each part
/// (`captureApply`): a task under its class with its day, an event, an idea, a project's log, a class's Files, a change or a job for
/// Claude, or a note kept in the Brain. One Undo takes it all back (`captureUndo`). With -NexusClaudeDemo the plan is a made-up one
/// and Claude is never called.
enum SortIt {
    /// What one Sort it did, for the Capture box (CaptureSheet), which sorts every line by default.
    struct Outcome {
        var keptId: String?
        var say = ""
        var filed: [String] = []
        var undo: JSONValue?
        /// changes to what is there already, for Claude (kept in the Brain meanwhile)
        var rest = ""
        var problem: String?
        /// why Claude couldn't, in its own words
        var why: String?
        /// Claude sorted it (false: kept in the Brain only, or not even that)
        var sorted = false
        /// Claude said they are a paper's photos: they all went to the question bank (`more` with them)
        var papers = false
        /// each filed part as the backend says it (kind, title, where, item: its plan item), and Claude's plan as filed (Move it)
        var done: [JSONValue] = []
        var plan: JSONValue?
    }

    /// Where Move it can put one part (the laptop's filed.tsx Target).
    enum Target: Equatable {
        case task(String)
        case idea
        case brain
        case project(String)
        case build
    }

    /// A part Move it can re-file (a change to what is there already, or a meeting's notes, stays as it is).
    static func movable(_ d: JSONValue) -> Bool {
        ["task", "idea", "event", "project", "build", "brain", "file"].contains(d["kind"]?.string ?? "") && d["item"]?.number != nil
    }

    /// One plan item's own words, whatever place it was for.
    static func words(_ x: JSONValue, fallback: String) -> String {
        let str = { (k: String) -> String in (x[k]?.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }
        if str("place") == "event" {
            return [str("title"), str("day").isEmpty ? "" : "on \(str("day"))", str("start")].filter { !$0.isEmpty }.joined(separator: " ")
        }
        for k in ["line", "text", "title"] where !str(k).isEmpty { return str(k) }
        return fallback
    }

    /// The plan with item `i` filed somewhere else instead, its words kept.
    static func moved(_ plan: JSONValue, item i: Int, to: Target, fallback: String) -> JSONValue {
        let items: [JSONValue] = (plan["items"]?.array ?? []).enumerated().map { k, x in
            if k != i { return x }
            let w: JSONValue = .string(words(x, fallback: fallback))
            switch to {
            case .task(let s): return .object([("place", .string("task")), ("line", w), ("subject", .string(s))])
            case .idea: return .object([("place", .string("idea")), ("text", w)])
            case .project(let s): return .object([("place", .string("project")), ("subject", .string(s)), ("text", w)])
            case .build: return .object([("place", .string("build")), ("text", w)])
            case .brain: return .object([("place", .string("brain")), ("title", w), ("topics", x["topics"] ?? .array([]))])
            }
        }
        return plan.setting("items", .array(items))
    }

    /// The Claude field's words and what "it" and "here" are, as captureApply words them (nexus sortit.rs)
    static func askLine(_ ask: String, _ done: [JSONValue]) -> String {
        let made: [String] = done.filter { ["task", "idea"].contains($0["kind"]?.string ?? "") }.map {
            "the \($0["kind"]?.string ?? "") “\($0["title"]?.string ?? "")” (id \($0["id"]?.string ?? ""), in \($0["where"]?.string ?? ""))"
        }
        return made.isEmpty ? ask : "\(ask)\n(“It” and “here” mean what the same capture just made: \(made.joined(separator: "; ")).)"
    }

    /// File a plan (the backend's captureApply) and say what came of it.
    static func apply(id: String?, plan: String, folder: URL, recording: String?, photos: [JSONValue] = [], ask: String = "") async throws -> Outcome {
        var a: [(String, JSONValue)] = [("plan", .string(plan))]
        if !ask.isEmpty { a.append(("ask", .string(ask))) }
        if let id { a.append(("id", .string(id))) }
        if let recording { a.append(("recording", .string(recording))) }
        if !photos.isEmpty { a.append(("photos", .array(photos))) }
        let args = a
        let r = try await Task.detached(priority: .userInitiated) { try SharedBackend.shared.call("captureApply", args, folder: folder) }.value
        var out = Outcome()
        out.keptId = id
        out.say = r["say"]?.string ?? ""
        out.done = r["done"]?.array ?? []
        out.filed = out.done.map(Self.line)
        out.undo = r["undo"]
        out.papers = out.done.contains { $0["kind"]?.string == "papers" }
        out.rest = r["rest"]?.string ?? ""
        out.plan = r["plan"]
        out.sorted = true
        return out
    }

    private static func undo(_ o: Outcome, folder: URL) async throws {
        guard let u = o.undo else { return }
        _ = try await Task.detached(priority: .userInitiated) { try SharedBackend.shared.call("captureUndo", [("undo", u)], folder: folder) }.value
    }

    /// Move it: Undo, then file it again with one part somewhere else (no new call to Claude).
    static func move(_ o: Outcome, item: Int, to: Target, words: String, folder: URL, recording: String?) async throws -> Outcome {
        guard let plan = o.plan else { throw SortFailure(errorDescription: "Nothing to move") }
        try await undo(o, folder: folder)
        return try await apply(id: o.keptId, plan: moved(plan, item: item, to: to, fallback: words).text, folder: folder, recording: recording)
    }

    /// Not what I meant: Undo, then Claude sorts it again the way he says (captureSort {fix, did}).
    static func again(_ o: Outcome, fix: String, words: String, folder: URL, recording: String?) async throws -> Outcome {
        guard let id = o.keptId else { throw SortFailure(errorDescription: "Nothing to sort again") }
        try await undo(o, folder: folder)
        let plan = try await Self.plan(id: id, words: words, folder: folder, recording: recording, fix: fix, did: o.filed.joined(separator: " · "))
        return try await apply(id: id, plan: plan, folder: folder, recording: recording)
    }

    /// Keep it in the Brain, let Claude sort it, file each part; the photo always stays in the Brain.
    /// The one sorter (Dec 10, flow map pick 7): the Capture box, Say it (SayItSheet) and Siri all come through here. `wait`: how
    /// many seconds Claude gets (Siri's Add to Nexus can't wait three minutes). `demo`: the UI check's plan (-NexusClaudeDemo).
    /// `more`: the photos after the first (a paper's pages): Claude sees the first and knows how many came; they go with it only to
    /// the question bank (papers from photos), so the caller keeps them elsewhere otherwise.
    /// `ask`: the Capture box's Claude field, his words for Claude about what this capture makes (never sorted; captureApply `ask`)
    /// `file`: a picture already moved into brain/files (Drop's Sort it), instead of `photo`
    static func run(words: String, photo: UIImage?, more: [UIImage] = [], file: String? = nil, voice: Bool, folder: URL, recording: String? = nil, wait: Int = 180, demo: String? = nil, ask: String = "") async -> Outcome {
        var out = Outcome()
        // whoever calls this looks for "add to wallet" first; a way in that forgot still sends none of it to the Brain or Claude
        if case .yes = WalletCatch.read(words) { out.problem = "That is for the Wallet, so it wasn’t kept here. Add it from Capture."; return out }
        var keep: [(String, JSONValue)] = [("from", .string(Device.isPhone ? "iphone" : "ipad"))]
        if !words.isEmpty { keep.append(("text", .string(words))) }
        if let file {
            keep.append(("file", .string(file)))
            keep.append(("place", .string("Drop")))
        } else if let photo, let data = jpeg(photo) {
            keep.append(("photo", .string(data.base64EncodedString())))
        } else if voice {
            keep.append(("kind", .string("voice")))
        }
        let kept: JSONValue
        do {
            let k = keep
            kept = try await Task.detached(priority: .userInitiated) { try SharedBackend.shared.call("brainCapture", k, folder: folder) }.value
        } catch {
            out.problem = "Couldn't keep it: \(error.localizedDescription)"
            return out
        }
        guard let id = kept["id"]?.string else { out.problem = "Couldn't keep it."; return out }
        out.keptId = id
        let keptLine = "Kept: \(kept["title"]?.string ?? "in your Brain")"
        do {
            let plan: String
            if ClaudeDemo.active, let demo { plan = demo } else { plan = try await Self.plan(id: id, words: words, folder: folder, recording: recording, more: more.count, wait: wait) }
            let photos: [JSONValue] = more.compactMap { jpeg($0) }.map { .object([("name", .string("Photo")), ("data", .string($0.base64EncodedString()))]) }
            out = try await apply(id: id, plan: plan, folder: folder, recording: recording, photos: photos, ask: ask)
            if out.filed.isEmpty { out.filed = [keptLine] }
        } catch {
            out.filed = [keptLine]
            out.why = error.localizedDescription
            out.problem = "Kept in your Brain; Claude couldn't sort it just now (\(error.localizedDescription))."
        }
        return out
    }

    /// Claude's plan for the kept thing: the backend's captureSort job, asked after every second until it is done.
    /// `more`: how many more photos came with it; `fix`, `did`: Not what I meant (what he says it should be, and what it did the first time).
    static func plan(id: String, words: String, folder: URL, recording: String? = nil, more: Int = 0, wait: Int = 180, fix: String? = nil, did: String? = nil) async throws -> String {
        if ClaudeDemo.active {
            // (sorted again: what he said becomes an idea, so the UI test sees the second sort)
            if let fix {
                let q = fix.replacingOccurrences(of: "\\", with: "").replacingOccurrences(of: "\"", with: "")
                return "{\"say\": \"An idea.\", \"items\": [{\"place\": \"idea\", \"text\": \"\(q)\"}]}"
            }
            let line = words.isEmpty ? "Worksheet by fri" : words
            let quoted = line.replacingOccurrences(of: "\\", with: "").replacingOccurrences(of: "\"", with: "")
            return "{\"say\": \"One thing to do.\", \"items\": [{\"place\": \"task\", \"line\": \"\(quoted)\", \"subject\": \"\"}]}"
        }
        BackendClaude.install()
        var ask: [(String, JSONValue)] = [("id", .string(id))]
        if let recording { ask.append(("recording", .string(recording))) }
        if let fix { ask.append(("fix", .string(fix))); ask.append(("did", .string(did ?? ""))) }
        if more > 0 { ask.append(("more", .number(Double(more)))) }
        let sortArgs = ask
        let started = try await Task.detached(priority: .userInitiated) { try SharedBackend.shared.call("captureSort", sortArgs, folder: folder) }.value
        guard let job = started["job"] else { return started["text"]?.string ?? "" }
        for _ in 0..<max(1, wait) {
            try await Task.sleep(for: .seconds(1))
            let v = try await Task.detached(priority: .userInitiated) { try SharedBackend.shared.call("claudeJob", [("job", job)], folder: folder) }.value
            if v["done"]?.bool == true { return v["value"]?["text"]?.string ?? "" }
        }
        throw SortFailure(errorDescription: "Claude took too long")
    }

    /// The icon for one filed line (Say it's list).
    static func icon(_ line: String) -> String {
        if line.hasPrefix("Task") { return "checkmark.circle" }
        if line.hasPrefix("Idea") { return "lightbulb" }
        if line.hasPrefix("Event") { return "calendar" }
        if line.hasPrefix("For Claude") { return "sparkles" }
        if line.hasPrefix("Kept with") { return "waveform" }
        if line.contains("question bank") { return "graduationcap" }
        if line.hasPrefix("Kept") { return "brain" }
        return "folder"
    }

    /// One filed part in words, as the laptop's toast says it.
    static func line(_ d: JSONValue) -> String {
        let title = d["title"]?.string ?? ""
        let place = d["where"]?.string ?? ""
        switch d["kind"]?.string ?? "" {
        case "task": return place.isEmpty ? "Task: \(title)" : "Task: \(title) (\(place))"
        case "idea": return "Idea: \(title)"
        case "file", "project": return "\(title) into \(place)"
        case "event": return place.isEmpty ? "Event: \(title)" : "Event: \(title) (\(place))"
        case "change": return "For Claude: \(title)"
        case "build": return "For Claude Code: \(title)"
        case "meeting": return "Kept with \(place)"
        case "do": return place.isEmpty ? "Done: \(title)" : "Done: \(title) (\(place))"
        case "papers": return "\(title) for \(place): Claude sorts them (Running now shows how far)"
        default: return "Kept: \(title)"
        }
    }

    /// Scanned pages as one picture, one under the other (the first four; jpeg() makes it small enough to send).
    static func stitch(_ pages: [UIImage]) -> UIImage? {
        let some = Array(pages.prefix(4))
        guard let first = some.first else { return nil }
        if some.count == 1 { return first }
        let width: CGFloat = first.size.width
        var height: CGFloat = 0
        for p in some {
            let h: CGFloat = p.size.height * width / max(p.size.width, 1)
            height += h
        }
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: width, height: height), format: format).image { _ in
            var y: CGFloat = 0
            for p in some {
                let h: CGFloat = p.size.height * width / max(p.size.width, 1)
                p.draw(in: CGRect(x: 0, y: y, width: width, height: h))
                y += h
            }
        }
    }

    /// The photo as a JPEG no wider or taller than 2000 points (enough for Claude to read a handout).
    static func jpeg(_ image: UIImage) -> Data? {
        let side: CGFloat = max(image.size.width, image.size.height)
        let scale: CGFloat = side > 2000 ? 2000 / side : 1
        if scale >= 1 { return image.jpegData(compressionQuality: 0.8) }
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        let small = UIGraphicsImageRenderer(size: size, format: format).image { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
        return small.jpegData(compressionQuality: 0.8)
    }
}

/// Sorting gave up (Claude took too long).
struct SortFailure: LocalizedError {
    var errorDescription: String?
}
