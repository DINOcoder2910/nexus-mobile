import SwiftUI
import NexusCore

/// What mode is on now, read by the screen: an empty place in the bar would still be drawn, so the bar has to know.
@MainActor @Observable
final class TimeQuiet {
    private(set) var id = ""
    private(set) var name = ""
    private(set) var why = ""

    /// a command (nil: only read), then what is on now
    func set(_ cmd: String?, _ args: [(String, JSONValue)], store: NexusStore) async {
        do {
            let v = try await Task.detached(priority: .userInitiated) { [folder = store.folder] in
                // the timer was just written by this app (TimeTracker), not the backend: it reads the time files again first
                SharedBackend.shared.changed(["time/"])
                return try SharedBackend.shared.call(cmd ?? "focusModes", args, folder: folder)
            }.value
            id = v["now"]?["id"]?.string ?? ""
            name = v["now"]?["name"]?.string ?? ""
            why = v["now"]?["why"]?.string ?? ""
            if cmd != nil { store.didWrite() }
        } catch {
            if cmd != nil { store.problem = "\(error)" }
        }
    }
}

/// Which focus mode is on, in Time's bar while a timer runs or a mode is on (the laptop's time/QuietButton.tsx). Any timer turns Study
/// on (Dec 16 2026, his ask); the menu says what waits, turns Study off until this timer stops or back on (still ending with it:
/// `focusOn {id: study, auto}`), offers the class's Practise now, and makes a focus a plain timer again.
struct TimeQuietButton: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.pushPage) private var pushPage
    /// no room for its words
    let slim: Bool
    let quiet: TimeQuiet
    private var nowId: String { quiet.id }
    private var tracker: TimeTracker { .shared }

    private var says: String {
        if nowId.isEmpty { return "Notices come as usual until this timer stops" }
        return nowId == "study" ? "WhatsApp (but the chats you follow), mail, Drop and deadlines wait until the timer stops"
            : "What it doesn’t let through waits in Notifications"
    }

    var body: some View {
        let run: TimeLog.Entry? = tracker.current
        let words: String = nowId.isEmpty ? "Study is off" : "\(quiet.name) is on"
        Menu {
            Section(says) {
                // a mode that is only on by its weekly schedule (Sleep at night) doesn't hide the toggle: Study comes first when it is on again
                if nowId.isEmpty || nowId == "study" || quiet.why == "schedule" {
                    Button { toggle(auto: run != nil) } label: {
                        Label(nowId == "study" ? "Turn Study off" : "Turn Study on", systemImage: "graduationcap")
                    }
                    .accessibilityIdentifier("time-study-toggle")
                }
                if let run, run.goal != nil { focus(run) }
            }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "graduationcap").foregroundStyle(nowId.isEmpty ? Kit.muted : Theme.accent)
                if !slim {
                    Text(words).font(.nx(.subheadline, .medium)).lineLimit(1).fixedSize()
                    Image(systemName: "chevron.down").font(.nx(.caption2, .semibold)).foregroundStyle(Kit.muted)
                }
            }
            .foregroundStyle(Kit.ink)
        }
        .accessibilityLabel(words)
        .accessibilityIdentifier("time-quiet")
    }

    @ViewBuilder
    private func focus(_ run: TimeLog.Entry) -> some View {
        if let id = TimeLook.place(run, store), let pushPage, StudyLibrary.shared.study(id) != nil {
            Button { pushPage(.studyPage(id)) } label: { Label("Practise now", systemImage: "rectangle.on.rectangle") }
                .accessibilityIdentifier("time-practise")
        }
        Button { tracker.setFocus(0, store: store) } label: { Label("Make it a plain timer", systemImage: "clock") }
            .accessibilityIdentifier("focus-off")
    }

    private func toggle(auto: Bool) {
        let on: Bool = nowId != "study"
        let args: [(String, JSONValue)] = on ? [("id", .string("study"))] + (auto ? [("auto", .bool(true))] : []) : []
        Task { await quiet.set(on ? "focusOn" : "focusOff", args, store: store) }
    }
}
