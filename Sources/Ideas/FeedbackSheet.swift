import SwiftUI
import NexusCore

/// App feedback (Dec 5 2026; the laptop's dock button, nexus desktop/src/screens/Feedback.tsx): an issue or a wish about Nexus, typed
/// (or said with the keyboard's microphone), sent to Ideas under "App feedback" with the screen it was sent from and this device, so
/// Claude can work through them later (the connector's `ideas {feedback: true}`). The small speech-bubble button over every screen
/// opens it (FeedbackButton); Undo on the bar takes it back.
struct FeedbackSheet: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let start: NexusStore.FeedbackStart
    @State private var text = ""
    @FocusState private var focused: Bool

    private var words: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("An app issue or a wish", text: $text, axis: .vertical)
                        .lineLimit(3...8)
                        .focused($focused)
                        .accessibilityIdentifier("feedback-input")
                } footer: {
                    Text("Goes to Ideas › App feedback, from \(start.screen) on this \(Device.name). Claude works through them when you ask.")
                        .accessibilityIdentifier("feedback-where")
                }
            }
            .navigationTitle("App feedback")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Send") { send() }
                        .disabled(words.isEmpty)
                        .accessibilityIdentifier("feedback-send")
                }
            }
            .onAppear { focused = true }
        }
        .presentationDetents([.medium, .large])
    }

    private func send() {
        if IdeasFile.add(words, store: store, screen: start.screen, undo: "Sent to Ideas › " + Ideas.feedbackTopic) { dismiss() }
    }
}

/// The small round button that opens the feedback sheet: over every screen on the iPad, above the + on the iPhone.
struct FeedbackButton: View {
    let size: CGFloat
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            Image(systemName: "bubble.left")
                .font(.system(size: size * 0.4, weight: .semibold))
                .foregroundStyle(Kit.muted)
                .frame(width: size, height: size)
                .background(.regularMaterial, in: Circle())
                .shadow(color: .black.opacity(0.15), radius: 6, y: 2)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("App feedback")
        .accessibilityIdentifier("feedback-button")
    }
}

extension Screen {
    /// The screen's name for app feedback ("Planner", "Chemistry HL › Study").
    @MainActor
    func feedbackName(_ store: NexusStore) -> String {
        func ws(_ id: String) -> String { store.workstream(id)?.name ?? id }
        switch self {
        case .today: return "Today"
        case .planner: return "Planner"
        case .calendar: return "Calendar"
        case .tasks: return "Tasks"
        case .someday: return "Someday"
        case .inbox: return "Inbox"
        case .workstream(let w), .subject(let w): return ws(w)
        case .boards, .boardSearch: return "Notebooks"
        case .settings: return "Settings"
        case .study: return "Study"
        case .ideas: return "Ideas"
        case .time: return "Time"
        case .home: return "Home"
        case .guide: return "How Nexus works"
        case .files(let p): return p.isEmpty ? "Files" : "Files › " + p
        case .claude: return "Claude"
        case .notebook(let p): return "Notebook › " + (p as NSString).lastPathComponent
        case .applications: return "Applications"
        case .school(let w): return "Applications › " + ws(w)
        case .recordings: return "Recordings"
        case .drop: return "Drop"
        case .mail: return "Mail"
        case .youtube: return "YouTube"
        case .habits: return "Habits"
        case .library: return "Research library"
        case .browser: return "Browser"
        case .studyPage(let w): return ws(w) + " › Study"
        case .oralPage(let w): return ws(w) + " › Oral"
        case .studyTheme(let w, _), .studyUnit(let w, _): return ws(w) + " › Study"
        case .bankQuestion(let w, _, _), .bank(let w, _): return ws(w) + " › Question bank"
        case .learn(let w, _): return ws(w) + " › Learn"
        // (screens other branches add, until they name themselves here)
        default: return "Nexus"
        }
    }
}
