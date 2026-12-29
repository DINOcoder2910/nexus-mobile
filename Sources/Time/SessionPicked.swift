import SwiftUI
import NexusCore

/// The session picked in Time's Sessions tab (the laptop's `Picked`): its class, day, times and what got done, changed in place and
/// kept with Save (one change, with Undo); and at its foot Resume, its task or class, and Remove. The one being timed now has no end
/// to set and can't be removed: Stop stands where Resume does.
struct SessionPicked: View {
    let entry: TimeLog.Entry
    /// another id: the same session after its start moved; nil: closed
    let pick: (String?) -> Void

    @Environment(NexusStore.self) private var store
    @Environment(\.space) private var space
    @State private var times: SessionTimes
    @State private var note: String
    @State private var writing = false
    private var tracker: TimeTracker { .shared }

    init(entry: TimeLog.Entry, pick: @escaping (String?) -> Void) {
        self.entry = entry
        self.pick = pick
        _times = State(initialValue: Self.times(entry))
        _note = State(initialValue: entry.note ?? "")
    }

    private static func times(_ e: TimeLog.Entry) -> SessionTimes { SessionTimes(start: e.startDate ?? Date(), end: e.endDate) }

    private var place: Workstream? { store.workstream(TimeTracker.place(entry, in: store.snapshot)) }
    private var task: NexusTask? { store.task(entry.task) }
    private var changed: Bool { times.moved || note.trimmingCharacters(in: .whitespacesAndNewlines) != (entry.note ?? "") }

    var body: some View {
        Detail(WrittenLine.plain(tracker.title(entry, in: store.snapshot)), id: entry.id, onClose: { pick(nil) }) {
            DetailFacts(facts)
            DetailPart("When") { when }
            DetailPart("What you got done") {
                WrittenField(text: $note, placeholder: "Q1–5, notes on R3.2, a past paper…", oneLine: false, minHeight: 84, boxed: true,
                             id: "session-note-box", focus: $writing)
            }
        } head: {
            HStack(spacing: 8) {
                Circle().fill(SessionRow.color(entry, store)).frame(width: 8, height: 8)
                Text(place?.name ?? "No class").font(.nx(.subheadline)).foregroundStyle(Kit.muted).lineLimit(1)
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("session-class")
        } foot: {
            // (Save stands in the foot, where the keyboard can't cover it)
            if changed { saving } else {
                ViewThatFits(in: .horizontal) {
                    foot(words: true)
                    foot(words: false)
                }
            }
        }
        // (changed on another device, or put back by Undo, while nothing is half changed here)
        .onChange(of: entry) { old, now in
            let mine = note.trimmingCharacters(in: .whitespacesAndNewlines) != (old.note ?? "")
            if !mine { note = now.note ?? "" }
            if !times.moved || old.end != now.end { times = Self.times(now) }
        }
    }

    private var facts: [DetailFact] {
        [
            DetailFact("Day") {
                DatePicker("Day", selection: $times.day, in: ...Date(), displayedComponents: .date)
                    .labelsHidden().datePickerStyle(.compact)
                    .accessibilityIdentifier("session-day")
                    // (a date picker's own first line is its top edge, which left "Day" standing above it)
                    .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 5 }
            },
            DetailFact("How long") {
                if entry.running { TimerClock(entry: entry).foregroundStyle(Theme.accent) } else {
                    Text(long).monospacedDigit().accessibilityIdentifier("session-long")
                }
            },
            DetailFact("Focus", entry.goal.map { "\($0) minutes" }),
            DetailFact("Timed on", entry.device == TimeTracker.device ? nil : TimeLog.deviceName(entry.device)),
            DetailFact("Task", task == nil && !entry.task.hasPrefix(TimeTracker.study) ? "No longer there" : nil),
        ]
    }

    /// as the times stand here, before Save too
    private var long: String {
        guard let end = times.end, end > times.start else { return "–" }
        return TimeLog.spentOrZero(end.timeIntervalSince(times.start))
    }

    @ViewBuilder private var when: some View {
        HStack(spacing: 10) {
            DatePicker("Started", selection: $times.fromDate, displayedComponents: .hourAndMinute)
                .labelsHidden().accessibilityIdentifier("session-from")
            if entry.running {
                Text("until now").foregroundStyle(Kit.muted)
            } else {
                Text("to").foregroundStyle(Kit.muted)
                DatePicker("Ended", selection: $times.toDate, displayedComponents: .hourAndMinute)
                    .labelsHidden().accessibilityIdentifier("session-to")
            }
        }
        .datePickerStyle(.compact)
        if times.overnight { Text("It ends on a later day.").font(.nx(.footnote)).foregroundStyle(Kit.muted) }
        if times.moved, let p = times.problem() {
            Text(p).font(.nx(.footnote)).foregroundStyle(Theme.late).accessibilityIdentifier("session-problem")
        }
    }

    private var saving: some View {
        HStack(spacing: 8) {
            Button("Save", action: save).mainButton()
                .disabled(times.moved && times.problem() != nil)
                .accessibilityIdentifier("session-save")
            Button("Cancel") { times = Self.times(entry); note = entry.note ?? ""; writing = false }.softButton()
                .accessibilityIdentifier("session-cancel")
        }
        .controlSize(.small)
    }

    private func save() {
        writing = false
        guard let id = tracker.amend(entry, times: times, note: note, store: store) else { return }
        if id != entry.id { pick(id) } else if let now = tracker.entries.first(where: { $0.id == id }) {
            times = Self.times(now)
            note = now.note ?? ""
        }
    }

    private func foot(words: Bool) -> some View {
        HStack(spacing: 8) {
            if entry.running {
                Button { tracker.stop(store: store) } label: { Label("Stop", systemImage: "stop.fill") }.mainButton()
                    .accessibilityIdentifier("session-stop")
            } else if tracker.canResume(entry, store: store) {
                Button { tracker.resume(entry, store: store) } label: { Label("Resume", systemImage: "play.fill") }.mainButton()
                    .accessibilityIdentifier("session-resume")
            }
            if let task {
                Button("Open the task") { store.open(task) }.softButton().accessibilityIdentifier("session-open")
            } else if entry.task.hasPrefix(TimeTracker.study), let w = place {
                // (a page over Time, so Back comes back to the session)
                Button(w.kind == "class" ? "Open Study" : "Open \(w.kind)") { PagePushes.ask(w.kind == "class" ? .studyPage(w.id) : .workstream(w.id)) }
                    .softButton().accessibilityIdentifier("session-open")
            }
            Spacer(minLength: 0)
            if !entry.running {
                Button(role: .destructive) { tracker.remove(entry, store: store) } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "trash")
                        if words { Text("Remove") }
                    }
                    .font(.nx(.subheadline)).foregroundStyle(Theme.late)
                    .frame(minWidth: space.tap, minHeight: space.tap).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Remove")
                .accessibilityIdentifier("session-remove")
            }
        }
        .lineLimit(1)
        .controlSize(.small)
    }
}
