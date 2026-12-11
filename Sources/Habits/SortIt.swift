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
        /// Claude sorted it (false: kept in the Brain only, or not even that)
        var sorted = false
        /// Claude said they are a paper's photos: they all went to the question bank (`more` with them)
        var papers = false
    }

    /// Keep it in the Brain, let Claude sort it, file each part; the photo always stays in the Brain.
    /// The one sorter (Dec 10, flow map pick 7): the Capture box, Say it (SayItSheet) and Siri all come through here. `wait`: how
    /// many seconds Claude gets (Siri's Add to Nexus can't wait three minutes). `demo`: the UI check's plan (-NexusClaudeDemo).
    /// `more`: the photos after the first (a paper's pages): Claude sees the first and knows how many came; they go with it only to
    /// the question bank (papers from photos), so the caller keeps them elsewhere otherwise.
    static func run(words: String, photo: UIImage?, more: [UIImage] = [], voice: Bool, folder: URL, recording: String? = nil, wait: Int = 180, demo: String? = nil) async -> Outcome {
        var out = Outcome()
        var keep: [(String, JSONValue)] = [("from", .string(Device.isPhone ? "iphone" : "ipad"))]
        if !words.isEmpty { keep.append(("text", .string(words))) }
        if let photo, let data = jpeg(photo) {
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
            var apply: [(String, JSONValue)] = [("id", .string(id)), ("plan", .string(plan))]
            if let recording { apply.append(("recording", .string(recording))) }
            if !more.isEmpty {
                apply.append(("photos", .array(more.compactMap { jpeg($0) }.map { .object([("name", .string("Photo")), ("data", .string($0.base64EncodedString()))]) })))
            }
            let args = apply
            let r = try await Task.detached(priority: .userInitiated) {
                try SharedBackend.shared.call("captureApply", args, folder: folder)
            }.value
            out.say = r["say"]?.string ?? ""
            out.filed = (r["done"]?.array ?? []).map(Self.line)
            if out.filed.isEmpty { out.filed = [keptLine] }
            out.undo = r["undo"]
            out.papers = (r["done"]?.array ?? []).contains { $0["kind"]?.string == "papers" }
            out.rest = r["rest"]?.string ?? ""
            out.sorted = true
        } catch {
            out.filed = [keptLine]
            out.problem = "Kept in your Brain; Claude couldn't sort it just now (\(error.localizedDescription))."
        }
        return out
    }

    /// Claude's plan for the kept thing: the backend's captureSort job, asked after every second until it is done.
    static func plan(id: String, words: String, folder: URL, recording: String? = nil, more: Int = 0, wait: Int = 180) async throws -> String {
        if ClaudeDemo.active {
            let line = words.isEmpty ? "Worksheet by fri" : words
            let quoted = line.replacingOccurrences(of: "\\", with: "").replacingOccurrences(of: "\"", with: "")
            return "{\"say\": \"One thing to do.\", \"items\": [{\"place\": \"task\", \"line\": \"\(quoted)\", \"subject\": \"\"}]}"
        }
        BackendClaude.install()
        var ask: [(String, JSONValue)] = [("id", .string(id))]
        if let recording { ask.append(("recording", .string(recording))) }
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
