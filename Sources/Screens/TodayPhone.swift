import SwiftUI
import NexusCore

// The iPhone's Today (Dec 30 2026, "so crowded and nothing is collapsible"): what its page has that the iPad's hasn't. The page itself
// is TodayView's `phonePage`: the date in the bar's own row, the key dates as one line, the class as one calm card, and the day as
// sections that fold (Sources/Kit/PhonePage.swift).

/// "Physics HW sheet 2 days, +2", which opens to the list of them, each opening its task; the finals open Exams.
struct TodayKeyLine: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.space) private var space
    let keys: [TodayPlan.KeyDate]
    let today: String
    var go: (Screen) -> Void

    var body: some View {
        let finals: Int? = DayLibrary.shared.finals.first.map { $0["days"]?.int ?? 0 }
        if let first = keys.first {
            let more: Int = keys.count - 1 + (finals == nil ? 0 : 1)
            PhoneLine(page: "today", id: "keys", openTitle: "Key dates") {
                HStack(spacing: 7) {
                    Image(systemName: "star").font(.nx(.caption)).foregroundStyle(Theme.key).accessibilityHidden(true)
                    Text(first.task.text).foregroundStyle(Kit.muted)
                    left(first.days).layoutPriority(1)
                    if more > 0 { Text("+\(more)").foregroundStyle(Kit.faint).layoutPriority(1) }
                }
                .font(.nx(.subheadline)).lineLimit(1)
            } content: {
                VStack(spacing: 0) {
                    ForEach(keys, id: \.task.id) { k in
                        Button { store.open(k.task) } label: { row("star", Theme.key, k.task.text, Days.label(k.task.due ?? ""), k.days) }
                            .buttonStyle(.plain)
                            .contextMenu { TaskMenu(task: k.task, day: today) }
                            .accessibilityIdentifier("key-date")
                    }
                    if let finals {
                        Button { go(.exams) } label: { row("graduationcap", Kit.muted, "Finals", nil, finals) }
                            .buttonStyle(.plain)
                            .accessibilityHint("Opens Exams")
                            .accessibilityIdentifier("today-keys-finals")
                    }
                }
                .padding(.bottom, 6)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("today-keys")
            }
        }
    }

    private func row(_ icon: String, _ tint: Color, _ name: String, _ day: String?, _ days: Int) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon).font(.nx(.footnote)).foregroundStyle(tint).frame(width: 20).accessibilityHidden(true)
            Text(name).font(.nx(.callout)).foregroundStyle(Kit.ink).lineLimit(2).multilineTextAlignment(.leading)
            Spacer(minLength: 8)
            // (Today and Tomorrow say the day themselves)
            if let day, days != 0 && days != 1 { Text(day).font(.nx(.footnote)).foregroundStyle(Kit.faint).lineLimit(1).fixedSize() }
            left(days).font(.nx(.subheadline)).lineLimit(1).fixedSize()
        }
        .padding(.horizontal, 18)
        .frame(minHeight: max(44, space.row))
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private func left(_ n: Int) -> some View {
        Text(KeyDatesLine.days(n)).fontWeight(.semibold).foregroundStyle(n < 0 ? Theme.late : n <= 3 ? Theme.soon : Kit.ink)
    }
}

/// Files that couldn't be read, as one line which opens to what is wrong with each.
struct TodayProblemsLine: View {
    @Environment(NexusStore.self) private var store
    @State private var open = false

    var body: some View {
        let problems = store.snapshot.problems
        if !problems.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Button { withAnimation(Kit.snap) { open.toggle() } } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "exclamationmark.triangle").foregroundStyle(Theme.soon)
                        Text(problems.count == 1 ? "1 thing to check" : "\(problems.count) things to check").font(.nx(.subheadline)).foregroundStyle(Kit.ink).lineLimit(1)
                        Spacer(minLength: 8)
                        Image(systemName: "chevron.down").font(.system(size: 11, weight: .semibold)).foregroundStyle(Kit.muted)
                            .rotationEffect(.degrees(open ? 180 : 0)).accessibilityHidden(true)
                    }
                    .frame(minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityValue(open ? "Open" : "Closed")
                .accessibilityIdentifier("today-problems")
                if open {
                    ForEach(problems) { p in
                        Text("\(p.file): \(p.message)").font(.nx(.footnote)).foregroundStyle(Kit.muted).fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.bottom, 8)
                }
            }
            .padding(.horizontal, 14)
            .background(Kit.rests, in: RoundedRectangle(cornerRadius: 14))
        }
    }
}

/// The page's name in the bar on the iPhone, nothing anywhere else.
struct PhoneHeadWhere: ViewModifier {
    let on: Bool
    let title: String
    let wordsId: String
    var taken: CGFloat = 168

    func body(content: Content) -> some View {
        if on { content.phoneHead(title, wordsId: wordsId, taken: taken) } else { content }
    }
}
