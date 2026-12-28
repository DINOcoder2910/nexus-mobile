import NexusCore
import SwiftUI

/// Next week in the Weekly review: a line a day (its load against its free time, the hours, the first deadline and "+1"; amber with Even
/// out when more is planned than fits), what is still due this week, and the big deadlines with no time planned, each with Plan it.
struct ReviewNextWeek: View {
    let v: JSONValue
    let week: WeekPlan.Week
    let events: [Int]
    let open: (String) -> Void
    let plan: (String) -> Void
    @Environment(NexusStore.self) private var store
    @Environment(\.space) private var space
    @Environment(\.dynamicTypeSize) private var type
    /// the day whose free time and events are shown
    @State private var picked: String?

    var body: some View {
        let all: [WeekLook.Due] = (v["coming"]?.array ?? []).map(Self.due)
        let end: String = Days.add(week.start, -1)
        let next: [WeekLook.Due] = all.filter { $0.day > end }
        let now: [WeekLook.Due] = all.filter { $0.day <= end }
        let bare: [WeekLook.Due] = next.filter(\.bare)
        let lines: [WeekLook.Line] = WeekLook.lines(week.days.map { (day: $0.date, load: $0.load, free: $0.free) }, due: next)
        let load: Int = lines.reduce(0) { $0 + $1.load }
        ReviewPart("Next week", says: WeekLook.nextWords(deadlines: next.count, planned: load > 0 ? TimeWords.about(load) : ""), id: "review-next") {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(Array(lines.enumerated()), id: \.element.id) { i, l in day(l, events: i < events.count ? events[i] : 0) }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("review-days")
        }
        if !now.isEmpty {
            ReviewPart("Still due this week", says: "\(now.count)", id: "review-coming-now") { ForEach(now) { d in deadline(d) } }
        }
        if !bare.isEmpty {
            ReviewPart("Due next week, not planned yet", id: "review-coming") { ForEach(bare) { d in deadline(d) } }
        }
    }

    static func due(_ c: JSONValue) -> WeekLook.Due {
        WeekLook.Due(id: c["id"]?.string ?? "", title: c["title"]?.string ?? "", day: String((c["due"]?.string ?? "").prefix(10)), workstream: c["ws"]?["id"]?.string,
                     key: c["key"]?.bool == true, exam: c["exam"]?.bool == true, planned: c["planned"]?.bool != false, minutes: c["est"]?.number ?? 0)
    }

    // MARK: a day

    private func free(_ l: WeekLook.Line, _ events: Int) -> String {
        "\(TimeWords.about(l.free)) free" + (events > 0 ? ", " + DayWords.plural(events, "event") : "")
    }

    private func day(_ l: WeekLook.Line, events: Int) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if type.isAccessibilitySize {
                load(l, events)
                if !l.due.isEmpty { deadlines(l) }
            } else {
                HStack(spacing: 10) {
                    load(l, events).frame(maxWidth: .infinity)
                    deadlines(l).frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            if picked == l.day {
                Text(free(l, events)).font(.nx(.caption)).foregroundStyle(Kit.muted).padding(.leading, 48).padding(.bottom, 6)
                    .accessibilityIdentifier("review-day-free")
            }
            if l.over { EvenOutButton(days: [l.day], tap: space.tap).padding(.leading, 48).padding(.bottom, 6) }
        }
        .accessibilityElement(children: .contain)
    }

    /// the day, its bar and its hours; a press says how much is free
    private func load(_ l: WeekLook.Line, _ events: Int) -> some View {
        let hours: String = l.load > 0 ? TimeWords.dur(l.load) : "–"
        return Button { withAnimation(Kit.spring) { picked = picked == l.day ? nil : l.day } } label: {
            HStack(spacing: 10) {
                Text(TodayView.weekday(l.day, short: true)).font(.nx(.subheadline, .medium)).foregroundStyle(Kit.ink).frame(minWidth: 38, alignment: .leading)
                bar(l)
                Text(hours).font(.nx(.subheadline)).foregroundStyle(l.over ? Theme.soon : Kit.ink).monospacedDigit().frame(minWidth: 56, alignment: .trailing)
            }
            .lineLimit(1)
            .frame(minHeight: max(space.tap, 36))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(TodayView.weekday(l.day)): \(l.load > 0 ? hours + " planned" : "nothing planned"), \(free(l, events))")
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("review-day")
    }

    private func bar(_ l: WeekLook.Line) -> some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(Kit.line)
                Capsule().fill(l.over ? Theme.soon : Kit.muted).frame(width: g.size.width * CGFloat(l.share))
            }
        }
        .frame(height: 6)
    }

    @ViewBuilder
    private func deadlines(_ l: WeekLook.Line) -> some View {
        HStack(spacing: 4) {
            if let d = l.due.first {
                Button { open(d.id) } label: {
                    Text(d.title).font(.nx(.footnote)).foregroundStyle(Kit.muted).lineLimit(1)
                        .frame(maxWidth: .infinity, minHeight: space.tap, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Due \(TodayView.weekday(l.day)): \(d.title)")
                .accessibilityIdentifier("review-day-due")
            }
            if l.more > 0 {
                Menu {
                    Section("Due \(TodayView.weekday(l.day))") {
                        ForEach(l.due) { d in Button(d.title) { open(d.id) } }
                    }
                } label: {
                    Text("+\(l.more)").font(.nx(.footnote, .medium)).foregroundStyle(Kit.muted)
                        .frame(minWidth: space.tap, minHeight: space.tap).contentShape(Rectangle())
                }
                .accessibilityLabel("\(l.more) more due \(TodayView.weekday(l.day))")
                .accessibilityIdentifier("review-day-more")
            }
        }
    }

    // MARK: a deadline

    private func deadline(_ d: WeekLook.Due) -> some View {
        HStack(spacing: 8) {
            SubjectDot(color: store.color(workstream: d.workstream))
            Button { open(d.id) } label: {
                Text(d.title).font(.nx(.callout)).foregroundStyle(Kit.ink).multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, minHeight: space.tap, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if d.bare && store.snapshot.readOnlyReason == nil {
                Button("Plan it") { plan(d.id) }
                    .buttonStyle(KitTapStyle(kind: .plain))
                    .accessibilityHint("Plans it on the day with the most room before it")
                    .accessibilityIdentifier("review-plan-it")
            }
            Text(DayWords.day(d.day)).font(.nx(.caption)).foregroundStyle(Kit.muted).fixedSize()
        }
        .frame(minHeight: max(space.tap, 40))
    }
}
