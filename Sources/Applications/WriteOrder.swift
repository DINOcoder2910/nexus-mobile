import NexusCore
import SwiftUI

/// What to write next and the order after it, with the hours a day he gives it, beside the essays (a sheet where there is no room). A
/// suggestion: nothing is planned until he accepts.
struct WriteOrder: View {
    let model: AppsModel
    /// opens a task
    let task: (String) -> Void
    @Environment(NexusStore.self) private var store
    @Environment(\.space) private var space
    @State private var hours: Double?
    @State private var all = false
    /// its rows before "6 more"
    private static let few = 8

    var body: some View {
        let sg = model.suggestion(hoursPerDay: hours)
        ScrollView {
            VStack(alignment: .leading, spacing: space.partGap - 6) {
                Text("Write order").font(.nx(.headline, .semibold)).foregroundStyle(Kit.ink).accessibilityAddTraits(.isHeader)
                if model.ordered.isEmpty {
                    Text("No open work with a date or an estimate.").font(.nx(.subheadline)).foregroundStyle(Kit.muted)
                } else {
                    pace(sg)
                    rows(sg.schedule)
                    accept(sg)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, space.colPad)
            .padding(.top, 14).padding(.bottom, Device.isPhone ? 20 : 72)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("apps-order")
    }

    private func pace(_ sg: (hoursPerDay: Double, schedule: Schedule)) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Stepper(value: Binding(get: { sg.hoursPerDay }, set: { hours = max(0.25, $0) }), in: 0.25...12, step: 0.25) {
                Text("\(Apps.dur(sg.hoursPerDay)) a day").font(.nx(.subheadline, .medium)).foregroundStyle(Kit.ink)
            }
            .accessibilityIdentifier("apps-hours")
            if let p = model.pace {
                Text("\(Apps.dur(p.hoursPerDay)) a day finishes what is due by \(Apps.short(p.forDate))").font(.nx(.footnote)).foregroundStyle(Kit.muted)
            }
        }
    }

    private func rows(_ plan: Schedule) -> some View {
        let list = all ? model.ordered : Array(model.ordered.prefix(Self.few))
        return VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(list.enumerated()), id: \.element.id) { i, it in row(i, it, plan) }
            if model.ordered.count > list.count {
                Button("\(model.ordered.count - list.count) more") { all = true }
                    .buttonStyle(KitButtonStyle(kind: .plain, small: true))
                    .accessibilityIdentifier("apps-order-more")
            }
        }
    }

    private func row(_ i: Int, _ it: WorkItem, _ plan: Schedule) -> some View {
        let first = i == 0
        return Button { if store.snapshot.tasks[it.id] != nil { task(it.id) } } label: {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                if !first { Text("\(i + 1)").font(.nx(.footnote)).foregroundStyle(Kit.muted).monospacedDigit().frame(width: 18, alignment: .leading) }
                VStack(alignment: .leading, spacing: 2) {
                    if first { Text("Write next").font(.nx(.footnote, .medium)).foregroundStyle(Theme.accent) }
                    Text(it.title).font(.nx(first ? .headline : .subheadline, first ? .semibold : .regular)).foregroundStyle(Kit.ink).lineLimit(2)
                    Text(why(it)).font(.nx(.footnote)).foregroundStyle(it.overdue ? Theme.late : Kit.muted).lineLimit(1)
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                Text(when(it, plan)).font(.nx(.footnote)).foregroundStyle(plan.late.contains(it.id) ? Theme.late : Kit.muted).lineLimit(1).fixedSize()
            }
            .padding(.vertical, first ? 12 : 8).padding(.horizontal, first ? 14 : 0)
            .frame(minHeight: space.row2)
            .background { if first { RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Kit.accentWash) } }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.bottom, first ? 8 : 0)
        .accessibilityHint(it.why)
        .accessibilityIdentifier(first ? "apps-order-first" : "apps-order-row")
    }

    /// "Harlow · 1h 45m · due 3 Jan"
    private func why(_ it: WorkItem) -> String {
        let tag = AppsSeason.tag(it.schoolName, it.title)
        return [tag, it.hours > 0 ? Apps.dur(it.hours) : "", it.due.map { "due \(Apps.short($0))" } ?? "no date yet"].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    /// its day: the one he planned, else the one Accept would give it
    private func when(_ it: WorkItem, _ plan: Schedule) -> String {
        if let d = it.plan.first { return "planned \(near(d))" }
        if let d = plan.byItem[it.id]?.first { return near(d) }
        return it.hours > 0 ? "" : "no estimate"
    }

    private func near(_ d: String) -> String {
        let n = Days.between(model.today, d)
        return n == 0 ? "today" : n == 1 ? "tomorrow" : Apps.short(d)
    }

    @ViewBuilder private func accept(_ sg: (hoursPerDay: Double, schedule: Schedule)) -> some View {
        let days = sg.schedule.days, n = sg.schedule.byItem.count
        if n > 0, let first = days.first, let last = days.last {
            VStack(alignment: .leading, spacing: 8) {
                Button { accept(sg.schedule, sg.hoursPerDay) } label: { Text("Accept: plan \(n) task\(n == 1 ? "" : "s")") }
                    .softButton()
                    .disabled(store.snapshot.readOnlyReason != nil)
                    .accessibilityIdentifier("apps-accept")
                Text(span(first, last) + late(sg.schedule.late.count)).font(.nx(.footnote)).foregroundStyle(Kit.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.top, 6)
        }
    }

    private func span(_ first: String, _ last: String) -> String {
        "Nothing is planned until you do. " + (first == last ? "All on \(Apps.short(first))." : "From \(Apps.short(first)) to \(Apps.short(last)).")
    }
    private func late(_ n: Int) -> String { n == 0 ? "" : " \(n) would finish late." }

    private func accept(_ plan: Schedule, _ perDay: Double) {
        AppsData.shared.edit(store) { e, m in try e.acceptSchedule(m, schedule: plan, hoursPerDay: perDay, snapshot: store.snapshot) }
    }
}
