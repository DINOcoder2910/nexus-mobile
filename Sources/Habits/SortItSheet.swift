import SwiftUI
import PhotosUI
import NexusCore

/// Capture anything on the iPhone and iPad (the laptop's Capture › Sort it, nexus `desktop/src/brain/sortit.ts`): take a photo, say
/// or type anything, press Sort it, and Nexus files it. The thing is kept in the Brain first (`brainCapture`, the photo always stays
/// there), Claude reads it (`captureSort`, a job, through this app's Claude), and the backend files each part (`captureApply`): a
/// task under its class with its day, an idea, the photo into a class's Files, a project's log, an event on the calendar, a job for
/// Claude Code on the Roadmap, a change for Claude (kept in the Brain), or a note kept in the Brain. One Undo takes it all
/// back (`captureUndo`). Opened from the iPhone's camera button over the +, Go anywhere, and the "Capture anything in Nexus"
/// shortcut (the Action button). With -NexusClaudeDemo the plan is a made-up one and Claude is never called.
struct SortItSheet: View {
    var camera = false
    /// a meeting's or class's Capture: the recording it is kept with too (nexus sortit.rs `recording`)
    var recording: String? = nil
    var recordingTitle: String = ""
    @Environment(NexusStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var said = ""
    @State private var photo: UIImage?
    @State private var picked: PhotosPickerItem?
    @State private var snapping = false
    @State private var listener: Listener?
    @State private var listening = false
    @State private var spoke = false
    @State private var working = false
    @State private var filed: [String] = []
    @State private var say = ""
    @State private var undo: JSONValue?
    @State private var undone = false
    @State private var problem: String?
    @State private var opened = false
    @FocusState private var typing: Bool

    var body: some View {
        NavigationStack {
            List {
                Section {
                    if let photo {
                        HStack(alignment: .top) {
                            Image(uiImage: photo).resizable().scaledToFit().frame(maxHeight: 220).clipShape(RoundedRectangle(cornerRadius: 10))
                            Spacer(minLength: 0)
                            Button { self.photo = nil } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Kit.muted) }
                                .buttonStyle(.borderless)
                                .accessibilityLabel("Take the photo off")
                        }
                    }
                    TextField("Say or type anything (or nothing, for a photo)", text: $said, axis: .vertical)
                        .lineLimit(2...8)
                        .font(.nx(.body))
                        .focused($typing)
                        .accessibilityIdentifier("sortit-field")
                    HStack(spacing: 10) {
                        if UIImagePickerController.isSourceTypeAvailable(.camera) {
                            Button { snapping = true } label: { Label("Photo", systemImage: "camera.fill") }
                                .buttonStyle(.bordered)
                                .accessibilityIdentifier("sortit-camera")
                        }
                        if ScanCamera.isSupported {
                            Button {
                                typing = false
                                ScanCamera.present(from: nil) { pages in if let page = Self.stitch(pages) { photo = page } }
                            } label: { Label("Scan", systemImage: "doc.viewfinder") }
                                .buttonStyle(.bordered)
                                .accessibilityIdentifier("sortit-scan")
                        }
                        PhotosPicker(selection: $picked, matching: .images) { Label("Library", systemImage: "photo") }
                            .buttonStyle(.bordered)
                            .accessibilityIdentifier("sortit-library")
                        Button { Task { await toggleMic() } } label: {
                            Label(listening ? "Stop" : "Talk", systemImage: listening ? "stop.circle.fill" : "mic.fill")
                        }
                        .buttonStyle(.bordered)
                        .tint(listening ? Theme.late : Theme.accent)
                        .accessibilityIdentifier("sortit-mic")
                    }
                    .font(.nx(.callout, .semibold))
                    HStack {
                        if working {
                            ProgressView().controlSize(.small)
                            Text("Sorting it…").font(.nx(.callout)).foregroundStyle(Kit.muted)
                        }
                        Spacer()
                        Button("Sort it") { Task { await sort() } }
                            .buttonStyle(.borderedProminent)
                            .disabled(working || listening || (photo == nil && said.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty))
                            .accessibilityIdentifier("sortit-go")
                    }
                } footer: {
                    Text(recording == nil ? footerWords : footerWords + " It is kept with “\(recordingTitle)” too, so its page shows it and Claude reads it with the recording.")
                        .accessibilityIdentifier(recording == nil ? "sortit-footer" : "sortit-meeting")
                }
                if let problem {
                    Section { Text(problem).foregroundStyle(Theme.late).accessibilityIdentifier("sortit-problem") }
                }
                if !filed.isEmpty {
                    Section {
                        if !say.isEmpty { Text(say).font(.nx(.callout)).foregroundStyle(Kit.muted) }
                        ForEach(filed, id: \.self) { line in
                            Label(line, systemImage: Self.icon(line)).font(.nx(.body))
                                .accessibilityIdentifier("sortit-filed")
                        }
                        if undo != nil && !undone {
                            Button("Undo all of it") { Task { await takeBack() } }
                                .accessibilityIdentifier("sortit-undo")
                        }
                        if undone { Text("Taken back.").foregroundStyle(Kit.muted).accessibilityIdentifier("sortit-undone") }
                    } header: { SectionTitle(title: undone ? "Taken back" : "Filed") }
                }
            }
            .navigationTitle(recording == nil ? "Capture anything" : "Capture for \(recordingTitle)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(filed.isEmpty ? "Cancel" : "Done") { stopMic(); dismiss() }
                }
                if !filed.isEmpty {
                    ToolbarItem(placement: .primaryAction) {
                        Button("Another") { reset() }.accessibilityIdentifier("sortit-another")
                    }
                }
            }
        }
        .fullScreenCover(isPresented: $snapping) {
            SnapCamera { image in
                snapping = false
                if let image { photo = image }
            }
            .ignoresSafeArea()
        }
        .onChange(of: picked) { _, item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) { photo = image }
                picked = nil
            }
        }
        .onAppear {
            // the camera button and the shortcut open straight on the camera
            if camera && !opened && UIImagePickerController.isSourceTypeAvailable(.camera) { snapping = true }
            opened = true
        }
        .onDisappear { stopMic() }
    }

    static func icon(_ line: String) -> String {
        if line.hasPrefix("Task") { return "checkmark.circle" }
        if line.hasPrefix("Idea") { return "lightbulb" }
        if line.hasPrefix("Event") { return "calendar" }
        if line.hasPrefix("For Claude") { return "sparkles" }
        if line.hasPrefix("Kept with") { return "waveform" }
        if line.hasPrefix("Kept") { return "brain" }
        return "folder"
    }

    private func reset() {
        said = ""; photo = nil; filed = []; say = ""; undo = nil; undone = false; problem = nil; spoke = false
    }

    // MARK: listening

    private func toggleMic() async {
        if listening {
            guard let l = listener else { return }
            listening = false
            let text = await l.stop()
            if !text.isEmpty { said = text }
            return
        }
        if let why = await Listener.ask() { problem = why; return }
        let l = Listener()
        let before = said.trimmingCharacters(in: .whitespacesAndNewlines)
        l.onPartial = { t in said = before.isEmpty ? t : before + " " + t }
        if let why = l.start() { problem = why; return }
        listener = l
        listening = true
        spoke = true
        problem = nil
    }

    private func stopMic() {
        if listening { listener?.cancel() }
        listening = false
    }

    // MARK: sorting

    private func sort() async {
        let words = said.trimmingCharacters(in: .whitespacesAndNewlines)
        // the keyboard goes, so what was filed shows
        typing = false
        working = true
        problem = nil
        defer { working = false }
        let r = await Self.run(words: words, photo: photo, voice: spoke, folder: store.folder, recording: recording)
        store.reload()
        say = r.say
        filed = r.filed
        undo = r.undo
        problem = r.problem
    }

    /// What one Sort it did: shared by this sheet and the Add sheet (CaptureSheet), which sorts every line by default.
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
    }

    /// Keep it in the Brain, let Claude sort it, file each part; the photo always stays in the Brain. The one sorter (Dec 10, flow map
    /// pick 7): the Add sheet, this sheet and Say it (SayItSheet) all come through here. `demo`: the UI check's plan (-NexusClaudeDemo).
    static func run(words: String, photo: UIImage?, voice: Bool, folder: URL, recording: String? = nil, demo: String? = nil) async -> Outcome {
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
            if ClaudeDemo.active, let demo { plan = demo } else { plan = try await Self.plan(id: id, words: words, folder: folder, recording: recording) }
            var apply: [(String, JSONValue)] = [("id", .string(id)), ("plan", .string(plan))]
            if let recording { apply.append(("recording", .string(recording))) }
            let args = apply
            let r = try await Task.detached(priority: .userInitiated) {
                try SharedBackend.shared.call("captureApply", args, folder: folder)
            }.value
            out.say = r["say"]?.string ?? ""
            out.filed = (r["done"]?.array ?? []).map(Self.line)
            if out.filed.isEmpty { out.filed = [keptLine] }
            out.undo = r["undo"]
            out.rest = r["rest"]?.string ?? ""
            out.sorted = true
        } catch {
            out.filed = [keptLine]
            out.problem = "Kept in your Brain; Claude couldn't sort it just now (\(error.localizedDescription))."
        }
        return out
    }

    private func takeBack() async {
        guard let u = undo else { return }
        let folder = store.folder
        let r = try? await Task.detached(priority: .userInitiated) { try SharedBackend.shared.call("captureUndo", [("undo", u)], folder: folder) }.value
        let failed = (r?["failed"]?.array ?? []).compactMap(\.string)
        if !failed.isEmpty { problem = "Some of it couldn't be taken back (\(failed.joined(separator: "; ")))." }
        undone = true
        store.reload()
    }

    /// Claude's plan for the kept thing: the backend's captureSort job, asked after every second until it is done.
    static func plan(id: String, words: String, folder: URL, recording: String? = nil) async throws -> String {
        if ClaudeDemo.active {
            let line = words.isEmpty ? "Worksheet by fri" : words
            let quoted = line.replacingOccurrences(of: "\\", with: "").replacingOccurrences(of: "\"", with: "")
            return "{\"say\": \"One thing to do.\", \"items\": [{\"place\": \"task\", \"line\": \"\(quoted)\", \"subject\": \"\"}]}"
        }
        BackendClaude.install()
        var ask: [(String, JSONValue)] = [("id", .string(id))]
        if let recording { ask.append(("recording", .string(recording))) }
        let sortArgs = ask
        let started = try await Task.detached(priority: .userInitiated) { try SharedBackend.shared.call("captureSort", sortArgs, folder: folder) }.value
        guard let job = started["job"] else { return started["text"]?.string ?? "" }
        for _ in 0..<180 {
            try await Task.sleep(for: .seconds(1))
            let v = try await Task.detached(priority: .userInitiated) { try SharedBackend.shared.call("claudeJob", [("job", job)], folder: folder) }.value
            if v["done"]?.bool == true { return v["value"]?["text"]?.string ?? "" }
        }
        throw SortFailure(errorDescription: "Claude took too long")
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
        default: return "Kept: \(title)"
        }
    }

    private var footerWords: String {
        "Claude reads it and files each part: a task, an event, an idea, a class's Files, a project's log, a job for Claude Code, or your Brain. A photo always stays in your Brain too."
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
