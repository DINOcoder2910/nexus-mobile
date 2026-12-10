import SwiftUI
import NexusCore

/// Close the day on the iPad and iPhone (Dec 4 2026, the laptop's evening shutdown, desktop Shutdown.tsx): what got done today,
/// what is still open from today's plan (each to tomorrow, ticked, or let go), tomorrow at a glance, a line for what's on your mind
/// (into the Inbox), then Shut down. Opened from Today's Tomorrow card, and from the evening line on Today after 9 pm until the day
/// is closed on this device (`shutdown.day` in this device's settings; the laptop keeps its own). The evening check-in
/// (EveningCheckIn.swift) sits under what's still open.
struct ShutdownSheet: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let v: TodayPlan.Day
    @State private var mind = ""
    @State private var kept: [String] = []
    /// Shut down moves what's still open to tomorrow in the same press (on by default), as the laptop's
    @State private var carry = true
    /// the Weekly review (PlanTools.swift), as the laptop's shutdown offers it
    @State private var reviewing = false

    static let closedKey = "shutdown.day"

    /// The evening line shows on Today from 9 pm until the day is closed here.
    static func due(today: String, now: Date = Date()) -> Bool {
        let hour = Calendar.current.component(.hour, from: now)
        return hour >= 21 && UserDefaults.standard.string(forKey: closedKey) != today
    }

    var body: some View {
        // read again from the folder, so a tick, Tomorrow or Let go here shows at once
        let now: [NexusTask] = v.list.compactMap { store.task($0.id) }
        let planned: [NexusTask] = now.filter { !$0.done && $0.hasId && $0.plannedDays.contains(v.today) }
        // the ones due today first; carrying the rest leaves them on today (NexusCore ShutdownCarry, as the laptop's)
        let open: [NexusTask] = ShutdownCarry.dueFirst(planned, today: v.today) { $0.due }
        let moving: [NexusTask] = ShutdownCarry.carried(open, today: v.today)
        let staying: Int = open.count - moving.count
        let done: [NexusTask] = ShutdownSheet.doneToday(v.done, now)
        let t = v.tomorrow
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    HStack(alignment: .firstTextBaseline) {
                        Text("One calm look back, then the day is closed.").font(.nx(.callout)).foregroundStyle(Kit.muted)
                            .accessibilityIdentifier("shutdown-intro")
                        Spacer(minLength: 8)
                        Button { reviewing = true } label: { Label("Weekly review", systemImage: "calendar") }
                            .font(.nx(.caption, .semibold)).buttonStyle(.borderless)
                            .accessibilityIdentifier("shutdown-review")
                    }
                    section("Done today", note: done.isEmpty ? "nothing ticked yet" : "\(done.count)") {
                        if done.isEmpty {
                            Text("Nothing ticked off today. That's all right.").font(.nx(.callout)).foregroundStyle(Kit.faint)
                        } else {
                            DoneChips(items: done.map(\.text))
                        }
                    }
                    .accessibilityIdentifier("shutdown-done")
                    section("Still open from today", note: open.isEmpty ? "nothing" : "\(open.count)") {
                        if open.isEmpty {
                            Text("Everything planned today is done.").font(.nx(.callout)).foregroundStyle(Kit.faint)
                        }
                        ForEach(open, id: \.id) { task in openRow(task) }
                        if !moving.isEmpty {
                            Toggle(ShutdownCarry.toggleWords(moving.count, whenShuttingDown: true), isOn: $carry)
                                .font(.nx(.subheadline)).tint(Theme.accent)
                                .accessibilityIdentifier("shutdown-carry")
                        }
                        if let note = ShutdownCarry.stayNote(staying) {
                            Text(note).font(.nx(.footnote)).foregroundStyle(Kit.muted)
                                .accessibilityIdentifier("shutdown-stays")
                        }
                    }
                    .accessibilityIdentifier("shutdown-open-list")
                    // the evening check-in (the laptop's, on its shutdown page): talk or type about the day, Claude writes it down
                    EveningCheckIn(day: v.today, left: open.map(\.text))
                    section("Tomorrow", note: TodayView.weekday(t.date)) {
                        let first = t.list.first { $0.hasId }
                        Text(t.list.isEmpty ? "Nothing planned yet." : "\(t.list.count) planned, about \(TimeWords.about(t.planned)) of \(TimeWords.about(t.free)) free.")
                            .font(.nx(.callout)).foregroundStyle(Kit.ink)
                        if let first { Text("First up: \(first.text)").font(.nx(.footnote)).foregroundStyle(Kit.muted) }
                        TomorrowClasses()
                    }
                    .accessibilityIdentifier("shutdown-tomorrow")
                    section("On your mind", note: "into the Inbox") {
                        HStack(spacing: 8) {
                            TextField("Anything still in your head", text: $mind)
                                .font(.nx(.subheadline)).submitLabel(.done).onSubmit(keep)
                                .padding(.horizontal, 12).frame(height: 38)
                                .background(Kit.rests, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                .accessibilityIdentifier("shutdown-mind")
                            Button("Keep", action: keep).buttonStyle(KitButtonStyle(kind: .tone, small: true))
                                .disabled(mind.trimmingCharacters(in: .whitespaces).isEmpty)
                        }
                        ForEach(kept, id: \.self) { k in
                            Label(k, systemImage: "tray").font(.nx(.footnote)).foregroundStyle(Kit.muted)
                        }
                    }
                }
                .padding(20)
                .frame(maxWidth: 680, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
            .background(Kit.page)
            .sheet(isPresented: $reviewing) { WeeklyReviewSheet() }
            .navigationTitle("Evening shutdown")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Not yet") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Shut down") {
                        if !mind.trimmingCharacters(in: .whitespaces).isEmpty { keep() }
                        let carrying: Bool = carry && store.snapshot.readOnlyReason == nil
                        let moved: [NexusTask] = carrying ? moving : []
                        for task in moved { store.move(task, from: v.today, to: t.date) }
                        UserDefaults.standard.set(v.today, forKey: Self.closedKey)
                        store.toast = .init(message: ShutdownCarry.closedMessage(moved: moved.count, kept: carrying ? staying : 0))
                        dismiss()
                    }
                    .fontWeight(.semibold)
                    .accessibilityIdentifier("shutdown-close")
                }
            }
        }
    }

    /// Today's done tasks, with the ones ticked since the sheet opened.
    static func doneToday(_ before: [NexusTask], _ now: [NexusTask]) -> [NexusTask] {
        var out: [NexusTask] = before
        let ids: Set<String> = Set(before.map(\.id))
        for t in now where t.done && !ids.contains(t.id) { out.append(t) }
        return out
    }

    private func section<C: View>(_ title: String, note: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHead(title: title, note: note)
            VStack(alignment: .leading, spacing: 8) { content() }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .kitSurface(Kit.rests, radius: 14)
        }
        .accessibilityElement(children: .contain)
    }

    private func openRow(_ task: NexusTask) -> some View {
        let tomorrow = Days.add(v.today, 1)
        return HStack(spacing: 10) {
            TickRing(task: task, day: v.today)
            Text(task.text).font(.nx(size: 14.5)).foregroundStyle(Kit.ink).lineLimit(1)
            if let words = ShutdownCarry.dueWords(task.due, today: v.today) {
                Text(words).font(.nx(.caption, .semibold)).foregroundStyle(task.due == v.today ? Theme.late : Theme.soon)
                    .fixedSize()
                    .accessibilityIdentifier("shutdown-due-\(task.id)")
            }
            Spacer(minLength: 6)
            if store.canEdit(task) {
                Button("Tomorrow") { withAnimation(Kit.spring) { store.move(task, from: v.today, to: tomorrow) } }
                    .buttonStyle(KitButtonStyle(kind: .tone, small: true))
                    .accessibilityIdentifier("shutdown-tomorrow-\(task.id)")
                Button("Let go") { withAnimation(Kit.spring) { store.unplan(task, from: v.today) } }
                    .buttonStyle(KitButtonStyle(kind: .plain, small: true))
                    .accessibilityIdentifier("shutdown-letgo-\(task.id)")
            }
        }
    }

    private func keep() {
        let m = mind.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !m.isEmpty else { return }
        mind = ""
        if store.add(title: m, workstream: QuickAdd.home(m, store: store)) != nil { kept.append(m) }
    }
}

/// Short chips that wrap onto more lines (the shutdown's done list).
struct DoneChips: View {
    let items: [String]
    var body: some View {
        DoneWrap(spacing: 6) {
            ForEach(Array(items.enumerated()), id: \.offset) { _, s in
                Label(s, systemImage: "checkmark").font(.nx(.footnote)).foregroundStyle(Kit.ink).lineLimit(1)
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .background(Kit.page, in: Capsule())
            }
        }
    }
}

/// Lays its views out in rows, wrapping when a row is full.
private struct DoneWrap: Layout {
    var spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width: CGFloat = proposal.width ?? 600
        var x: CGFloat = 0
        var y: CGFloat = 0
        var row: CGFloat = 0
        for v in subviews {
            let s: CGSize = v.sizeThatFits(.unspecified)
            if x > 0 && x + s.width > width { x = 0; y += row + spacing; row = 0 }
            x += s.width + spacing
            row = Swift.max(row, s.height)
        }
        return CGSize(width: width, height: y + row)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x: CGFloat = bounds.minX
        var y: CGFloat = bounds.minY
        var row: CGFloat = 0
        for v in subviews {
            let s: CGSize = v.sizeThatFits(.unspecified)
            if x > bounds.minX && x + s.width > bounds.maxX { x = bounds.minX; y += row + spacing; row = 0 }
            v.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(s))
            x += s.width + spacing
            row = Swift.max(row, s.height)
        }
    }
}
