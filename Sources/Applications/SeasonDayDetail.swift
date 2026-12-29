import NexusCore
import SwiftUI

/// A deadline picked on the season, in the side (the laptop's `DayDetail`): whose it is and the work due by it, the soonest first, each
/// ticked or opened there. `gate` with no date is the open work with none.
struct SeasonDayDetail: View {
    let gate: Gate
    let model: AppsModel
    let pick: (AppsPick) -> Void
    let close: () -> Void
    @Environment(NexusStore.self) private var store
    @Environment(\.space) private var space

    private var schools: [String] { gate.deadlineOf + gate.internalOf.filter { !gate.deadlineOf.contains($0) } }

    var body: some View {
        Detail(gate.date == nil ? "Work with no date" : gate.label, id: gate.id, onClose: close) {
            Text(sum).font(.nx(.subheadline)).foregroundStyle(Kit.muted)
                .accessibilityIdentifier("season-gate")
            if !gate.items.isEmpty {
                VStack(alignment: .leading, spacing: 4) { ForEach(gate.items) { it in work(it) } }
            }
            if !schools.isEmpty {
                DetailPart("Schools") {
                    VStack(spacing: 0) { ForEach(schools, id: \.self) { id in if let s = model.school(id) { school(s) } } }
                }
            }
        } head: {
            if let d = gate.date {
                Text("\(Days.label(d)), \(AppsSeason.inDays(gate.days))").font(.nx(.footnote, .medium))
                    .foregroundStyle(gate.days < 0 ? Theme.late : gate.days <= 7 ? Theme.soon : Kit.muted)
            }
        }
    }

    private var sum: String {
        var out = gate.items.isEmpty ? "No tasks left" : SchoolGroups.work(gate.items)
        if gate.binding { out += ", binding" }
        return out
    }

    @ViewBuilder private func work(_ it: WorkItem) -> some View {
        if let t = store.snapshot.tasks[it.id] { TaskRow(task: t) } else { Text(it.title).font(.nx(.subheadline)) }
    }

    private func school(_ s: School) -> some View {
        Button { pick(.school(s.id)) } label: {
            HStack(spacing: 10) {
                Circle().fill(store.schoolColor(s.id)).frame(width: 8, height: 8)
                Text(s.short).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                Text(gate.deadlineOf.contains(s.id) ? "\(s.round.map { s.roundLabel($0) } ?? "") deadline" : "own date").foregroundStyle(Kit.muted).lineLimit(1)
            }
            .frame(minHeight: max(36, space.tap))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("season-gate-school-\(s.id)")
    }
}
