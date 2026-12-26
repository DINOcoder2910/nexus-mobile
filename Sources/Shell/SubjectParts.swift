import NexusCore
import SwiftUI

/// Parts of a subject's Overview that another page shows too (a client's overview shows its project's, ClientOverviewView):
/// one view each, so both places look and work the same.

/// A part's name, with a link at its right.
struct SubjectCardHead: View {
    let title: String
    var link: String?
    var action: (() -> Void)?

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(.nx(.title3, .semibold)).foregroundStyle(Kit.ink)
            Spacer()
            if let link, let action {
                Button(link, action: action).font(.nx(.subheadline, .medium)).foregroundStyle(Theme.accent).buttonStyle(.borderless)
            }
        }
    }
}

/// The subject's next tasks: planned soonest, then due soonest, then the file's order.
struct SubjectNextUp: View {
    @Environment(NexusStore.self) private var store
    let workstream: Workstream
    var most = 3
    /// a line under the tasks that opens the Capture box on this subject (a page whose bar has no + for it)
    var adds = false
    let all: () -> Void

    private var next: [NexusTask] {
        let open = store.planning.open.filter { $0.shows(in: workstream.id) }
        func when(_ t: NexusTask) -> String { ([t.plannedDays.min(), t.due].compactMap { $0 }.min()) ?? "9999" }
        return Array(open.sorted { (when($0), $0.order) < (when($1), $1.order) }.prefix(most))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SubjectCardHead(title: "Next up", link: "All", action: all)
            let list = next
            VStack(spacing: 0) {
                if list.isEmpty {
                    Text("Nothing open here.").font(.nx(.callout)).foregroundStyle(Kit.muted).frame(maxWidth: .infinity, alignment: .leading).padding(16)
                }
                ForEach(Array(list.enumerated()), id: \.element.id) { i, t in
                    if i > 0 { Kit.line.frame(height: 1).padding(.leading, 52) }
                    TaskRow(task: t, showWorkstream: false, tickId: "next-up-tick-\(t.id)")
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .contentShape(Rectangle())
                        .onTapGesture { store.openTaskId = t.id }
                }
                if adds {
                    Kit.line.frame(height: 1)
                    Button { store.capture = .init(workstream: workstream.id, parent: nil, plan: nil) } label: {
                        Label("Add a task", systemImage: "plus")
                            .font(.nx(.callout, .medium)).foregroundStyle(Kit.muted)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 14).padding(.vertical, 12)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(store.snapshot.readOnlyReason != nil)
                    .accessibilityIdentifier("next-up-add")
                }
            }
            .kitSurface()
        }
    }
}

/// The subject's folder.
struct SubjectFilesCard: View {
    let workstream: Workstream
    let open: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SubjectCardHead(title: "Files", link: "All", action: open)
            Button(action: open) {
                HStack(spacing: 12) {
                    Image(systemName: "folder").font(.system(size: 18)).foregroundStyle(Kit.muted)
                        .frame(width: 38, height: 38).background(Kit.hover, in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(workstream.folder.components(separatedBy: "/").last ?? workstream.folder).font(.nx(.callout, .medium)).foregroundStyle(Kit.ink)
                        Text(workstream.folder).font(.nx(.caption)).foregroundStyle(Kit.muted)
                    }
                    Spacer()
                    Image(systemName: "chevron.right").font(.nx(.caption, .semibold)).foregroundStyle(Kit.faint)
                }
                .padding(12)
                .kitSurface()
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("subject-files")
        }
    }
}

/// The start of a project's brief (its notes.md), as the laptop's project page has it; its decisions are DecisionsCard's.
struct ProjectBriefCard: View {
    @Environment(NexusStore.self) private var store
    let workstream: Workstream
    @State private var lines: [String] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SubjectCardHead(title: "Brief")
            Group {
                if lines.isEmpty {
                    Text("No brief yet: what it is, how it works, the parts and what is still open.").font(.nx(.callout)).foregroundStyle(Kit.muted)
                } else {
                    MarkdownView(text: lines.joined(separator: "\n"))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .kitSurface()
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("project-brief")
        .task(id: "\(workstream.id)|\(store.snapshot.loadedAt.timeIntervalSince1970)") {
            lines = Projects.briefStart(DataFolder.text(store.folder, workstream.folder + "/notes.md") ?? "")
        }
    }
}
