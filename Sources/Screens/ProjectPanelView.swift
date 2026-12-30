import SwiftUI
import NexusCore

/// What the band's buttons open beside the log (ProjectPage): the brief, its own Claude (what the Claudes say to each other and the
/// link), and the form for its goal and next milestone.
struct ProjectPanelView: View {
    let panel: ProjectPanel
    let workstream: Workstream
    let standing: Projects.Standing
    let notes: String
    let messages: [JSONValue]
    let close: () -> Void

    @Environment(NexusStore.self) private var store
    @State private var changing = false
    // the form, filled once from the page
    @State private var goal = ""
    @State private var next = ""
    @State private var hasDay = false
    @State private var due = Date()
    @State private var filled = false

    private var editable: Bool { store.snapshot.readOnlyReason == nil }

    var body: some View {
        switch panel {
        case .brief: brief
        case .claude:
            Detail("Its own Claude", id: "claude", onClose: close) {
                if !messages.isEmpty { ProjectMessages(messages: messages) }
                ProjectLinkCard(name: workstream.name, claudeProject: standing.claudeProject)
            }
        case .details: details
        }
    }

    private var brief: some View {
        let words = ProjectLog.brief(notes)
        return Detail("Brief", id: "brief", onClose: close) {
            if words.isEmpty {
                Text("No brief yet: what it is, how it works, the parts and what is still open.").font(.nx(.callout)).foregroundStyle(Kit.muted)
            } else {
                MarkdownView(text: words)
            }
        } head: { EmptyView() } foot: {
            if editable {
                Button("Change") { changing = true }.mainButton().frame(minHeight: 44).accessibilityIdentifier("project-brief-change")
            }
        }
        .sheet(isPresented: $changing) {
            NotesEditor(title: "Brief", text: notes) { new in
                store.writeText(workstream.folder + "/notes.md", new, base: notes, message: "Brief saved")
            }
        }
    }

    private var details: some View {
        Detail("Goal and next milestone", id: "details", onClose: close) {
            DetailPart("What it is for") {
                WrittenField(text: $goal, placeholder: "In a line", oneLine: false, minHeight: 24, boxed: true, id: "project-goal-field")
            }
            DetailPart("Next milestone") {
                WrittenField(text: $next, placeholder: "What comes next", oneLine: false, minHeight: 24, boxed: true, id: "project-next-field")
            }
            Toggle("Has a day", isOn: $hasDay).font(.nx(.callout)).frame(minHeight: 44).accessibilityIdentifier("project-due-on")
            if hasDay {
                DatePicker("Due", selection: $due, displayedComponents: .date).font(.nx(.callout)).frame(minHeight: 44)
                    .accessibilityIdentifier("project-due")
            }
        } head: { EmptyView() } foot: {
            Button("Save") {
                if store.setMilestone(workstream, goal: goal, next: next, due: hasDay ? Days.iso(due) : nil) { close() }
            }
            .mainButton().frame(minHeight: 44).disabled(!editable).accessibilityIdentifier("project-details-save")
        }
        .onAppear {
            guard !filled else { return }
            filled = true
            goal = standing.goal ?? ""
            next = standing.next ?? ""
            if let day = standing.nextDue.flatMap(Days.date) { hasDay = true; due = day }
        }
    }
}
