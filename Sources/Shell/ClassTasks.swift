import SwiftUI
import NexusCore

/// A class's Tasks (Dec 28 2026, the laptop's ClassPage.tsx with Tasks.tsx `subject`): the Tasks screen's own list of this one class,
/// under the class's bar, with the class's notes at its end. SubjectPage has the bar and its + (a new task already in this class).
struct ClassTasks: View {
    let workstream: Workstream
    var body: some View {
        // (another class starts afresh: nothing typed in Find, no steps open)
        TasksView(subject: workstream.id, end: AnyView(ClassTasksEnd(workstream: workstream))).id(workstream.id)
    }
}

/// What the class's folder has besides tasks, quiet at the end of the list: its notes.md, written here, and a Spanish class's own study.
struct ClassTasksEnd: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.space) private var space
    let workstream: Workstream
    @State private var notes = ""
    @State private var editing: String?

    private var bare: Bool { notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    private var editable: Bool { store.snapshot.readOnlyReason == nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            spanish
            if !bare { written } else if editable { add }
        }
        .padding(.horizontal, space.colPad)
        .padding(.top, space.partGap)
        .frame(maxWidth: .infinity, alignment: .leading)
        .task(id: "\(workstream.id)|\(store.snapshot.loadedAt.timeIntervalSince1970)") { load() }
        .workstreamNotes(workstream, editing: $editing, saved: load)
    }

    private func load() {
        StudyLibrary.shared.refreshIfChanged(store)
        notes = DataFolder.text(store.folder, workstream.folder + "/notes.md") ?? ""
    }

    private var written: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("Notes").font(.nx(.subheadline, .medium)).foregroundStyle(Kit.muted).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 8)
                if editable {
                    Button("Edit") { editing = notes }
                        .font(.nx(.subheadline)).foregroundStyle(Kit.muted).buttonStyle(.plain)
                        .frame(minWidth: 44, minHeight: 44, alignment: .trailing).contentShape(Rectangle())
                        .accessibilityLabel("Edit the notes")
                        .accessibilityIdentifier("ws-notes-edit")
                }
            }
            NoteText(text: notes).font(.nx(.callout)).foregroundStyle(Kit.ink)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("class-notes")
        }
    }

    private var add: some View {
        Button { editing = notes } label: { line("square.and.pencil", "Add notes") }
            .buttonStyle(.plain)
            .accessibilityIdentifier("ws-notes-add")
    }

    @ViewBuilder
    private var spanish: some View {
        if SpanishLibrary.shared.workstream(workstream.id) != nil {
            NavigationLink { SpanishHome(workstreamId: workstream.id) } label: { line("character.bubble", "Spanish: check, tutor, writing, skills") }
                .buttonStyle(.plain)
                .accessibilityIdentifier("workstream-spanish")
        }
    }

    private func line(_ icon: String, _ words: String) -> some View {
        HStack(spacing: FramedLine.gap) {
            Image(systemName: icon).font(.nx(.subheadline)).frame(width: FramedLine.mark)
            Text(words).font(.nx(.subheadline))
        }
        .foregroundStyle(Kit.muted)
        .frame(maxWidth: .infinity, minHeight: space.row, alignment: .leading)
        .contentShape(Rectangle())
    }
}
