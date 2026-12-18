import SwiftUI
import NexusCore

/// One meeting recorded on several devices (Dec 17 2026, his ask: the phone's voice memo, the laptop's screen recording and the
/// iPad's call of the same counsellor meeting): a recording made at the same time as others offers **Join into one**, and a joined
/// one lists its devices with **Split them again**. The work is the shared core's (nexus `recordingJoin` / `recordingUnjoin`,
/// core joined.rs): the one that heard the most plays, the others fill what it missed, and each is kept whole in its `sources/`.
struct SameMeetingSection: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let path: String
    let meta: Recordings.Meta
    /// the page reads its files again
    var onDone: () -> Void = {}
    @State private var busy = false

    private var sources: [JSONValue] { meta.raw?["sources"]?.array ?? [] }
    /// whether this device's core joins (an older one answers "unknown command"): asked once, it refuses empty args without writing
    @MainActor private static var joins: Bool?
    private var canJoin: Bool {
        if let j = Self.joins { return j }
        let j = SharedBackend.shared.knows("recordingJoin", folder: store.folder)
        Self.joins = j
        return j
    }

    var body: some View {
        let all = Recordings.list(store.folder)
        let same = sources.isEmpty && canJoin ? Recordings.sameTime(as: path, in: all) : []
        if !sources.isEmpty && canJoin {
            Section {
                Label { Text(meta.device.isEmpty ? "This one" : meta.device).bold() + Text("  plays: it heard the most").foregroundColor(.secondary) } icon: { Image(systemName: "mic") }
                    .accessibilityIdentifier("rec-source-lead")
                ForEach(Array(sources.enumerated()), id: \.offset) { _, s in
                    Label {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(s["device"]?.string ?? "Another device").bold()
                            Text(line(s)).font(.caption).foregroundStyle(.secondary)
                        }
                    } icon: { Image(systemName: s["video"]?.string != nil ? "video" : "mic") }
                    .accessibilityIdentifier("rec-source")
                }
                Button("Split them again", systemImage: "arrow.triangle.branch") { unjoin() }
                    .disabled(busy).accessibilityIdentifier("rec-unjoin")
            } header: { Text("Recorded on \(sources.count + 1) devices") }
        } else if !same.isEmpty {
            Section {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Recorded at the same time on " + same.map { $0.meta.device.isEmpty ? $0.meta.title : $0.meta.device }.joined(separator: ", ")).bold()
                    Text("Join them into one meeting: the one that heard the most plays, the others fill what it missed, and Claude reads it all as one.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Button("Join into one", systemImage: "link") { join(same.map { $0.path }) }
                    .disabled(busy || same.contains { $0.status == .transcribing || $0.status == .recording || $0.status == .failed })
                    .accessibilityIdentifier("rec-join")
            }
        }
    }

    private func line(_ s: JSONValue) -> String {
        let off = s["offset"]?.number ?? 0
        let when = abs(off) < 2 ? "started at the same moment" : (off > 0 ? "started \(Recordings.clock(off)) in" : "started \(Recordings.clock(-off)) before")
        let added = Int(s["added"]?.number ?? 0)
        return [when, added > 0 ? "filled \(added) stretch\(added == 1 ? "" : "es") this one missed" : "nothing new to add"].joined(separator: " · ")
    }

    private func join(_ others: [String]) {
        let folder = store.folder
        let paths: [JSONValue] = ([path] + others).map { .string($0) }
        busy = true
        Task {
            defer { busy = false }
            do {
                let j = try await Task.detached(priority: .userInitiated) { try SharedBackend.shared.call("recordingJoin", [("paths", .array(paths))], folder: folder) }.value
                let lead = j["path"]?.string ?? path
                RecordingService.shared.changed(); onDone()
                store.toast = .init(message: j["message"]?.string ?? "Joined them into one", action: .init(label: "Undo", testId: "rec-join-undo", run: {
                    Task {
                        _ = try? await Task.detached(priority: .userInitiated) { try SharedBackend.shared.call("recordingUnjoin", [("path", .string(lead))], folder: folder) }.value
                        RecordingService.shared.changed()
                    }
                }))
                // the one that plays may be another recording: open it (this one now lives inside it)
                // (back to the list first: the list's own destination doesn't open over a page pushed from a row, so the joined page
                // never showed its devices, CI train 18 run 5)
                if lead != path {
                    dismiss()
                    try? await Task.sleep(nanoseconds: 700_000_000)
                    store.recordingOpen = lead
                }
            } catch {
                store.toast = .init(message: "Couldn't join them: \(error.localizedDescription)")
            }
        }
    }

    private func unjoin() {
        let folder = store.folder
        let p = path
        busy = true
        Task {
            defer { busy = false }
            do {
                let u = try await Task.detached(priority: .userInitiated) { try SharedBackend.shared.call("recordingUnjoin", [("path", .string(p))], folder: folder) }.value
                RecordingService.shared.changed(); onDone()
                let back = u["paths"]?.array ?? []
                store.toast = .init(message: u["message"]?.string ?? "Split them again", action: .init(label: "Undo", testId: "rec-unjoin-undo", run: {
                    Task {
                        _ = try? await Task.detached(priority: .userInitiated) { try SharedBackend.shared.call("recordingJoin", [("paths", .array(back))], folder: folder) }.value
                        RecordingService.shared.changed()
                    }
                }))
            } catch {
                store.toast = .init(message: "Couldn't split them: \(error.localizedDescription)")
            }
        }
    }
}
