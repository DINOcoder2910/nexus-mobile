import SwiftUI
import NexusCore

/// "Claude read it again" on a filed recording (the laptop's UpdateCard, Recordings.tsx): Claude's new notes after the words or
/// the notes changed (`proposal-update.json`), the summary when it changed, what was newly decided, the new tasks (ticked) and
/// what others newly promised under **New in Waiting on others** (unticked: a ticked one becomes a task waiting on them). Use
/// takes them and Keep the old ones puts them away, both through the laptop's own `recordingUpdate` (NexusCore RecordingUpdate
/// finds what is new). On a core without that command the card says so and leaves them for the laptop.
struct ReadAgainSection: View {
    let path: String
    let old: JSONValue
    let new: JSONValue
    /// this device's core has recordingUpdate
    let can: Bool
    let done: () -> Void
    @Environment(NexusStore.self) private var store
    @State private var take: Set<Int>
    @State private var wait: Set<Int> = []
    @State private var busy = false

    init(path: String, old: JSONValue, new: JSONValue, can: Bool, done: @escaping () -> Void) {
        self.path = path
        self.old = old
        self.new = new
        self.can = can
        self.done = done
        _take = State(initialValue: Set(RecordingUpdate.freshTasks(old: old, new: new)))
    }

    var body: some View {
        let fresh: [Int] = RecordingUpdate.freshTasks(old: old, new: new)
        let freshWait: [Int] = RecordingUpdate.freshWaiting(old: old, new: new)
        let decided: [String] = RecordingUpdate.newlyDecided(old: old, new: new)
        let changed: Bool = RecordingUpdate.summaryChanged(old: old, new: new)
        let tasks: [JSONValue] = new["tasks"]?.array ?? []
        let waits: [JSONValue] = new["waiting"]?.array ?? []
        Section {
            if changed {
                Text(LocalizedStringKey(new["summary"]?.string ?? "")).fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("rec-update-summary")
            }
            ForEach(decided, id: \.self) { d in Label(d, systemImage: "checkmark.seal") }
            if !fresh.isEmpty {
                Text("New tasks").font(.nx(.caption, .semibold)).foregroundStyle(Kit.muted)
            }
            ForEach(fresh, id: \.self) { i in
                if i < tasks.count {
                    tick(tasks[i]["title"]?.string ?? "", on: take.contains(i), id: "rec-update-task-\(i)") {
                        let had: Bool = take.contains(i)
                        if had { _ = take.remove(i) } else { _ = take.insert(i) }
                    }
                }
            }
            if !freshWait.isEmpty {
                Text("New in Waiting on others: tick one to wait on them").font(.nx(.caption, .semibold)).foregroundStyle(Kit.muted)
            }
            ForEach(freshWait, id: \.self) { i in
                if i < waits.count {
                    tick(waitWords(waits[i]), on: wait.contains(i), id: "rec-update-wait-\(i)") {
                        let had: Bool = wait.contains(i)
                        if had { _ = wait.remove(i) } else { _ = wait.insert(i) }
                    }
                }
            }
            if !changed && decided.isEmpty && fresh.isEmpty && freshWait.isEmpty {
                Text("Nothing new: the notes say the same as before.").foregroundStyle(.secondary)
            }
            if can && store.snapshot.readOnlyReason == nil {
                Button(RecordingUpdate.useLabel(take.count + wait.count)) { run(use: true) }
                    .fontWeight(.semibold)
                    .disabled(busy)
                    .accessibilityIdentifier("rec-update-use")
                Button("Keep the old ones") { run(use: false) }
                    .disabled(busy)
                    .accessibilityIdentifier("rec-update-keep")
            } else {
                Text("Use them on the laptop: this \(Device.name)'s Nexus takes Claude's new notes once the app is updated.")
                    .font(.nx(.caption)).foregroundStyle(Kit.muted)
                    .accessibilityIdentifier("rec-update-older-core")
            }
        } header: {
            Label("Claude read it again", systemImage: "sparkles")
        } footer: {
            Text("With the changed words and the notes added since.")
        }
    }

    private func waitWords(_ w: JSONValue) -> String {
        let who: String = w["who"]?.string ?? ""
        let what: String = w["title"]?.string ?? ""
        if let due = w["due"]?.string, !due.isEmpty { return "\(who): \(what), by \(Days.label(due))" }
        return "\(who): \(what)"
    }

    private func tick(_ words: String, on: Bool, id: String, _ press: @escaping () -> Void) -> some View {
        Button(action: press) {
            HStack(spacing: 10) {
                Image(systemName: on ? "checkmark.circle.fill" : "circle").foregroundStyle(on ? Theme.accent : Kit.faint)
                Text(words).foregroundStyle(Kit.ink)
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
        .accessibilityValue(on ? "ticked" : "not ticked")
    }

    /// recordingUpdate {path, use, take, wait} off the main thread; Undo on the bar puts the recording's files back (the backend's
    /// own undo isn't kept here: the bar's says what was done).
    private func run(use: Bool) {
        busy = true
        let folder = store.folder
        var args: [(String, JSONValue)] = [("path", .string(path)), ("use", .bool(use))]
        if use {
            var t: [JSONValue] = []
            for i in take.sorted() { t.append(.number(Double(i))) }
            var w: [JSONValue] = []
            for i in wait.sorted() { w.append(.number(Double(i))) }
            args.append(("take", .array(t)))
            args.append(("wait", .array(w)))
        }
        let sent: [(String, JSONValue)] = args
        Task { @MainActor in
            do {
                let v: JSONValue = try await Task.detached(priority: .userInitiated) { () throws -> JSONValue in
                    try SharedBackend.shared.call("recordingUpdate", sent, folder: folder)
                }.value
                store.reload()
                store.didWrite(listChanged: true)
                let fallback: String = use ? "Took Claude's new notes" : "Kept the notes as they were"
                store.toast = .init(message: v["message"]?.string ?? fallback)
            } catch {
                store.toast = .init(message: (error as? SharedBackend.Failure)?.description ?? error.localizedDescription)
            }
            busy = false
            done()
        }
    }
}
