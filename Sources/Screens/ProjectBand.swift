import SwiftUI
import NexusCore

/// What the band's buttons open (ProjectPanelView).
enum ProjectPanel: String, Identifiable { case brief, claude, details; var id: String { rawValue } }

/// The top of a side project's page, in its colour: what it is for, the next milestone, and its stages as a line with the day each
/// began. Another stage moves it there (Undo on the bar); the one it is at opens every stage, Paused included. Paused is no step of
/// the way: the line goes quiet and a Paused button stands by the milestone.
struct ProjectBand: View {
    let workstream: Workstream
    let standing: Projects.Standing
    let slim: Bool
    let panel: ProjectPanel?
    let editable: Bool
    let show: (ProjectPanel) -> Void

    @Environment(NexusStore.self) private var store
    @Environment(\.space) private var space
    @Environment(\.horizontalSizeClass) private var size
    @ScaledMetric(relativeTo: .subheadline) private var stepWidth: CGFloat = 126

    private var color: Color { store.color(workstream: workstream.id) }
    private var paused: Bool { standing.stage == ProjectStages.paused }

    var body: some View {
        Group {
            if Device.isPhone && size == .compact { onPhone } else { banded }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("project-standing")
    }

    private var banded: some View {
        VStack(alignment: .leading, spacing: space.partGap - 6) {
            if slim {
                VStack(alignment: .leading, spacing: 8) { what; acts }.padding(.horizontal, space.colPad)
            } else {
                HStack(alignment: .top, spacing: 16) { what; acts.fixedSize() }.padding(.horizontal, space.colPad)
            }
            line
        }
        .padding(.vertical, space.partGap - 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            LinearGradient(colors: [color.opacity(0.24), color.opacity(0.09)], startPoint: .topLeading, endPoint: .bottomTrailing).background(Kit.page)
        }
    }

    // MARK: the iPhone (Dec 30 2026)

    /// The goal, the next milestone on one line, and where it stands as the page's quiet line, which opens to the stages, the brief,
    /// its own Claude and the milestone's form.
    private var onPhone: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 2) {
                if let goal = standing.goal {
                    Text(written: goal).font(.nx(.headline)).foregroundStyle(Kit.ink).lineLimit(2)
                        .accessibilityIdentifier("project-goal")
                } else if editable {
                    ProjectQuietButton(title: "Say what it is for", id: "project-goal-add") { show(.details) }
                }
                if standing.next != nil {
                    milestone.font(.nx(.subheadline)).lineLimit(1).accessibilityIdentifier("project-next-line")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, phoneEdge)
            .padding(.top, 10)
            PhoneLine(page: "project", id: "stage") {
                Text(stands).font(.nx(.subheadline)).foregroundStyle(Kit.muted).lineLimit(1)
            } content: {
                VStack(alignment: .leading, spacing: 10) {
                    line
                    FlowRow(spacing: 8) {
                        act("Brief", "note.text", .brief)
                        act(standing.claudeProject == nil ? "Link its own Claude" : "Its own Claude", "sparkles", .claude)
                        if paused { pausedAt }
                        if editable {
                            ProjectQuietButton(title: "Goal and milestone", icon: "pencil", id: "project-edit-open") { show(.details) }
                                .padding(.horizontal, 4)
                        }
                    }
                    .padding(.horizontal, phoneEdge)
                }
                .padding(.top, 4)
                .padding(.bottom, 14)
            }
        }
    }

    /// "Building since 14 December", "Paused at Building"
    private var stands: String {
        guard let at = steps.first(where: { $0.at == .here || $0.at == .held }) else { return paused ? "Paused" : "No stage yet" }
        if paused { return "Paused at \(at.name)" }
        return [at.name, at.day].compactMap { $0 }.joined(separator: " ")
    }

    // MARK: the goal and the next milestone

    private var what: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let goal = standing.goal {
                Text(written: goal).font(.nx(.title3, .semibold)).foregroundStyle(Kit.ink).fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("project-goal")
            } else if editable {
                ProjectQuietButton(title: "Say what it is for", id: "project-goal-add") { show(.details) }
            }
            HStack(spacing: 4) {
                milestone.font(.nx(.callout)).fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("project-next-line")
                if editable {
                    Button { show(.details) } label: {
                        Image(systemName: "pencil").font(.nx(.callout)).foregroundStyle(Kit.muted)
                            .frame(width: 44, height: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Change its goal and next milestone")
                    .accessibilityIdentifier("project-edit-open")
                }
                if paused { pausedAt }
            }
            .frame(minHeight: 44)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var pausedAt: some View {
        Menu { everyStage } label: {
            Text("Paused").font(.nx(.subheadline, .semibold)).foregroundStyle(Kit.ink)
                .padding(.horizontal, 12).frame(minHeight: 32)
                .background(color.opacity(0.28), in: Capsule())
                .frame(minHeight: 44).contentShape(Rectangle())
        }
        .disabled(!editable)
        .accessibilityHint("Pick the stage it goes on from")
        .accessibilityIdentifier("project-stage")
    }

    private var milestone: Text {
        guard let next = standing.next else { return Text("No next milestone yet").foregroundStyle(Kit.muted) }
        let due = standing.nextDue.flatMap { Days.isIso($0) ? $0 : nil }
        let late = due.map { Days.between(store.today, $0) < 0 } ?? false
        return Text("Next: ").foregroundStyle(Kit.muted) + Text(written: next).foregroundStyle(Kit.ink)
            + Text(due.map { ", due " + Days.label($0) } ?? "").foregroundStyle(late ? Theme.soon : Kit.muted)
    }

    private var acts: some View {
        HStack(spacing: 8) {
            act("Brief", "note.text", .brief)
            act(standing.claudeProject == nil ? "Link its own Claude" : "Its own Claude", "sparkles", .claude)
        }
    }

    private func act(_ title: String, _ icon: String, _ p: ProjectPanel) -> some View {
        Button { show(p) } label: {
            HStack(spacing: 6) {
                Image(systemName: icon).imageScale(.small)
                Text(title).lineLimit(1)
            }
            .font(.nx(.subheadline, .medium)).foregroundStyle(Kit.ink)
            .padding(.horizontal, 12)
            .frame(minHeight: 44)
            .background(color.opacity(panel == p ? 0.34 : 0.18), in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(panel == p ? .isSelected : [])
        .accessibilityIdentifier("project-\(p.rawValue)-open")
    }

    // MARK: the stages

    private var steps: [ProjectStages.Step] { ProjectStages.steps(stage: standing.stage, dates: standing.stageDates, stages: standing.stages) }

    @ViewBuilder
    private var line: some View {
        let all = steps
        if slim {
            // it scrolls sideways, and opens with the stage it is at in the middle, its neighbours beside it
            ScrollViewReader { reader in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: 0) {
                        ForEach(all) { s in step(s, last: s.id == all.last?.id).frame(width: stepWidth).id(s.id) }
                    }
                    .padding(.horizontal, space.colPad)
                }
                .onAppear { center(reader, all) }
                .onChange(of: standing) { _, _ in withAnimation(Kit.spring) { center(reader, steps) } }
            }
        } else {
            HStack(alignment: .top, spacing: 0) {
                ForEach(all) { s in step(s, last: s.id == all.last?.id).frame(maxWidth: .infinity) }
            }
            .padding(.horizontal, space.colPad)
        }
    }

    private func center(_ reader: ScrollViewProxy, _ all: [ProjectStages.Step]) {
        if let at = all.first(where: { $0.at == .here || $0.at == .held }) { reader.scrollTo(at.id, anchor: .center) }
    }

    @ViewBuilder
    private func step(_ s: ProjectStages.Step, last: Bool) -> some View {
        let look = ProjectStepLook(step: s, last: last, color: color, quiet: paused)
        if s.at == .here {
            Menu { everyStage } label: { look }
                .buttonStyle(.plain)
                .disabled(!editable)
                .accessibilityLabel([s.name, s.day].compactMap { $0 }.joined(separator: ", "))
                .accessibilityHint("Change the stage, or pause it")
                .accessibilityAddTraits(.isSelected)
                .accessibilityIdentifier("project-stage")
        } else {
            Button { store.moveProject(workstream, to: s.stage) } label: { look }
                .buttonStyle(.plain)
                .disabled(!editable)
                .accessibilityLabel([s.name, s.day].compactMap { $0 }.joined(separator: ", "))
                .accessibilityHint("Move it to \(s.stage)")
                .accessibilityIdentifier("project-step-" + s.stage)
        }
    }

    @ViewBuilder
    private var everyStage: some View {
        ForEach(standing.stages, id: \.self) { s in
            Button { if s != standing.stage { store.moveProject(workstream, to: s) } } label: {
                if s == standing.stage { Label(ProjectStages.name(s), systemImage: "checkmark") } else { Text(ProjectStages.name(s)) }
            }
        }
    }
}

/// One stage of the line: its dot, the line on to the next, its name and its day.
private struct ProjectStepLook: View {
    let step: ProjectStages.Step
    let last: Bool
    let color: Color
    let quiet: Bool

    var body: some View {
        let reached = step.at != .ahead, here = step.at == .here
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 0) {
                Circle().fill(reached ? color : Kit.faint).frame(width: 11, height: 11)
                    .background { if here { Circle().fill(color.opacity(0.35)).frame(width: 21, height: 21) } }
                if last { Spacer(minLength: 0) } else {
                    Rectangle().fill(step.at == .past ? color : Kit.faint.opacity(0.45)).frame(height: 2)
                }
            }
            .frame(height: 22)
            .opacity(quiet ? 0.5 : 1)
            VStack(alignment: .leading, spacing: 1) {
                Text(step.name).font(.nx(.subheadline, here ? .semibold : .regular)).foregroundStyle(here ? Kit.ink : Kit.muted).lineLimit(1)
                // (its line is kept while no day is known, so the line of stages stands level)
                Text(step.day ?? " ").font(.nx(.caption)).foregroundStyle(here ? Kit.ink : Kit.muted).lineLimit(1).minimumScaleFactor(0.8)
            }
            .padding(.trailing, 6)
        }
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .topLeading)
        .contentShape(Rectangle())
    }
}
