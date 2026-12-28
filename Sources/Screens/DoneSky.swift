import NexusCore
import SwiftUI

/// A four-pointed star, the laptop's (nexus `desktop/src/screens/SkyStars.tsx`).
struct DoneStarShape: Shape {
    func path(in r: CGRect) -> Path {
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: r.minX + r.width * x / 24, y: r.minY + r.height * y / 24) }
        var s = Path()
        s.move(to: p(12, 0))
        s.addCurve(to: p(24, 12), control1: p(12.9, 7.6), control2: p(16.4, 11.1))
        s.addCurve(to: p(12, 24), control1: p(16.4, 12.9), control2: p(12.9, 16.4))
        s.addCurve(to: p(0, 12), control1: p(11.1, 16.4), control2: p(7.6, 12.9))
        s.addCurve(to: p(12, 0), control1: p(7.6, 11.1), control2: p(11.1, 7.6))
        s.closeSubpath()
        return s
    }
}

/// Things done as stars on the day's path (Dec 23 2026; the places are NexusCore's DoneStars.swift, the laptop's own). In the evening
/// a star pressed says its name; in a small sky of the week they are only drawn, the whole sky being the button.
struct SkyDoneStars: View {
    let stars: [DoneStars.Star]
    var to: Double = 0.97
    let night: Bool
    /// how wide a star is; more than 16 are drawn smaller
    var size: CGFloat = 19
    var press = true
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var out = false
    @State private var named: String?

    var body: some View {
        GeometryReader { g in
            let r = CGRect(origin: .zero, size: g.size)
            ZStack {
                ForEach(Array(stars.enumerated()), id: \.element.id) { i, s in
                    star(s, i).position(place(i, r))
                }
                if let i = stars.firstIndex(where: { $0.id == named }) { name(i, r) }
            }
        }
        .onAppear {
            guard !out else { return }
            if still { out = true } else { withAnimation { out = true } }
        }
        .allowsHitTesting(press)
        .accessibilityHidden(!press)
    }

    private func place(_ i: Int, _ r: CGRect) -> CGPoint {
        SkyWay.point(CGFloat(DoneStars.along(i, of: stars.count, to: to)), in: r)
    }

    /// every third star is a little smaller, so the row looks like a sky
    private func wide(_ i: Int) -> CGFloat {
        if stars.count >= DoneStars.manyFrom { return size * 0.63 }
        return i % 3 == 1 ? size * 0.79 : size
    }

    @ViewBuilder
    private func star(_ s: DoneStars.Star, _ i: Int) -> some View {
        if press {
            Button { withAnimation(still ? nil : Kit.snap) { named = named == s.id ? nil : s.id } } label: {
                shape(i, on: named == s.id).frame(width: 32, height: 40).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Done: \(s.title)")
            .accessibilityIdentifier("shutdown-star")
        } else {
            shape(i, on: false)
        }
    }

    private func shape(_ i: Int, on: Bool) -> some View {
        let w: CGFloat = wide(i)
        let light: Color = night ? .white : Color(uiColor: Theme.uiColor("#FFF6DC"))
        let glow: Color = night ? .white : Color(uiColor: Theme.uiColor("#FFF0C8"))
        let wait: Double = Double(min(i, 16)) * 0.03
        return DoneStarShape().fill(light)
            .frame(width: w, height: w)
            .shadow(color: glow.opacity(0.75), radius: w * 0.26)
            .scaleEffect(out ? (on ? 1.4 : 1) : 0.2)
            .opacity(out ? 1 : 0)
            .animation(still ? nil : Kit.spring.delay(on ? 0 : wait), value: out)
    }

    /// The pressed star's name, over it and inside the sky.
    private func name(_ i: Int, _ r: CGRect) -> some View {
        let p = place(i, r)
        let w: CGFloat = min(260, r.width * 0.8)
        let x: CGFloat = min(max(p.x, w / 2), max(w / 2, r.width - w / 2))
        let f: CGFloat = r.width > 0 ? p.x / r.width : 0.5
        let side: Alignment = f < 0.25 ? .leading : f > 0.75 ? .trailing : .center
        return Text(stars[i].title)
            .font(.nx(.footnote, .medium)).foregroundStyle(Kit.ink).lineLimit(1)
            .padding(.horizontal, 10).padding(.vertical, 5)
            .background(Kit.page, in: Capsule())
            .frame(width: w, alignment: side)
            .position(x: x, y: p.y - 28)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// What was done, in words: a tick in the subject's colour and the name, wrapped onto more lines; a press opens the task.
struct DoneNames: View {
    let items: [DoneStars.Star]
    let ink: Color
    let open: (String) -> Void
    @Environment(NexusStore.self) private var store

    var body: some View {
        FlowRow(spacing: 6) {
            ForEach(items) { s in
                Button { open(s.id) } label: { one(s) }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Done: \(s.title)")
                    .accessibilityHint("Opens the task")
                    .accessibilityIdentifier("done-name")
            }
        }
    }

    private func one(_ s: DoneStars.Star) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(store.color(workstream: s.workstream))
            Text(s.title).font(.nx(.subheadline, .medium)).foregroundStyle(ink).lineLimit(1)
        }
        .padding(.trailing, 12).padding(.vertical, 5)
        .contentShape(Rectangle())
    }
}

/// A task opened over a sheet.
struct TaskOver: Identifiable { let id: String }

/// One task still open from today or from a day that has passed: its circle ticks it, its words open it, and the buttons move it
/// (the laptop's `SlipRow.tsx`). On the iPhone, and in a column (`under`), the buttons go under the words.
struct SlipLine: View {
    enum Act { case today, tomorrow, pick, letGo }

    let task: NexusTask
    let today: String
    /// the day it was planned or due (nil: it is today's)
    var was: String?
    var late = false
    var acts: [Act]
    /// the buttons under the words, as in a column
    var under = false
    /// the id of each part: "tomorrow", "pick", "letgo", "today", "due"
    let id: (String) -> String
    let open: (String) -> Void
    /// after a move, so what is read once can be read again
    var moved: () -> Void = {}
    @Environment(NexusStore.self) private var store
    @Environment(\.space) private var space

    private var repeats: Bool { task.every != nil || task.everyRaw != nil }
    private var planned: Bool { task.plannedDays.contains(today) }
    /// the day a move takes it from
    private var from: String? { was != nil ? (late ? nil : was) : planned ? today : nil }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            TickRing(task: task, day: was == nil ? today : nil)
            if Device.isPhone || under {
                VStack(alignment: .leading, spacing: 6) { words; buttons }
            } else {
                HStack(alignment: .center, spacing: 10) { words; buttons }
            }
        }
        .padding(.vertical, 9)
        .accessibilityElement(children: .contain)
    }

    /// (the facts stand beside the button, not in it: a button swallows the ids of what it holds)
    private var words: some View {
        VStack(alignment: .leading, spacing: 3) {
            Button { open(task.id) } label: {
                Text(task.text).font(.nx(.callout)).foregroundStyle(Kit.ink).multilineTextAlignment(.leading).lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Opens the task")
            facts.contentShape(Rectangle()).onTapGesture { open(task.id) }
        }
    }

    private var facts: some View {
        let due: String? = late ? nil : ShutdownCarry.dueWords(task.due, today: today)
        let mins: Int = TodayPlan.minutes(task)
        let time: String? = was == nil ? task.time(on: today) : nil
        return FlowRow(spacing: 8) {
            if let was { fact("was \(late ? "due " : "")\(TodayView.weekday(was, short: true))", Theme.late) }
            HStack(spacing: 5) {
                SubjectDot(color: store.color(task))
                Text(store.workstreamName(task)).lineLimit(1)
            }
            if let time, let m = TodayPlan.clock(time) { fact(TimeWords.clockAp(m), Kit.muted) }
            if mins > 0 { fact(TimeWords.dur(mins), Kit.muted) }
            if let due {
                Text(due).fontWeight(.semibold).foregroundStyle(task.due == today ? Theme.late : Theme.soon)
                    .accessibilityIdentifier(id("due"))
            }
            if repeats && acts.contains(.tomorrow) { fact("repeats, so it comes back on its own", Kit.faint) }
        }
        .font(.nx(.caption)).foregroundStyle(Kit.muted)
    }

    private func fact(_ words: String, _ color: Color) -> some View { Text(words).foregroundStyle(color).lineLimit(1) }

    @ViewBuilder
    private var buttons: some View {
        let tomorrow: String = Days.add(today, 1)
        let there: Bool = task.plannedDays.contains(tomorrow)
        if store.canEdit(task) {
            HStack(spacing: 8) {
                if acts.contains(.today) {
                    button("Today", .tone, "today") { store.move(task, from: late ? nil : was, to: today) }
                }
                if acts.contains(.tomorrow) && there {
                    Text("planned tomorrow").font(.nx(.caption)).foregroundStyle(Kit.faint).fixedSize()
                } else if acts.contains(.tomorrow) && !repeats {
                    button("Tomorrow", .tone, "tomorrow") { store.move(task, from: from, to: tomorrow) }
                }
                if acts.contains(.pick) && !repeats {
                    DayPickMenu(today: today, from: 0, id: id("pick"), onDay: put) {
                        // (a menu's label takes no button style: the same look by hand)
                        Text("Pick").font(.nx(.subheadline, .medium)).foregroundStyle(Kit.ink).padding(.horizontal, 10).frame(minHeight: 30)
                            .background(Kit.hover, in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
                            .frame(minWidth: space.tap, minHeight: space.tap)
                            .contentShape(Rectangle())
                    }
                    .accessibilityLabel("Pick a day")
                }
                if acts.contains(.letGo), !repeats, let from {
                    // off today's plan, or off the day it missed; it stays in its list, unplanned
                    button(was == nil ? "Not today" : "Let go", .plain, "letgo") { store.unplan(task, from: from) }
                }
            }
            .fixedSize()
        }
    }

    private func put(_ day: String) {
        withAnimation(Kit.spring) { store.move(task, from: from, to: day) }
        moved()
    }

    private func button(_ words: String, _ kind: KitButtonStyle.Kind, _ part: String, _ run: @escaping () -> Void) -> some View {
        Button(words) {
            withAnimation(Kit.spring) { run() }
            moved()
        }
        .buttonStyle(KitTapStyle(kind: kind))
        .accessibilityIdentifier(id(part))
    }
}

extension View {
    /// A sheet with room for a sky and columns under it: nearly the whole window on the iPad (iOS 18 opens sheets small).
    @ViewBuilder
    func skySheet() -> some View {
        if #available(iOS 18.0, *), !Device.isPhone { presentationSizing(SkySheetSizing()) } else { self }
    }
}

/// (read from the window each time it is asked, so turning the iPad gives the sheet its new room)
@available(iOS 18.0, *)
private struct SkySheetSizing: PresentationSizing {
    func proposedSize(for root: PresentationSizingRoot, context: PresentationSizingContext) -> ProposedViewSize {
        let room: CGSize = MainActor.assumeIsolated {
            let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            let scene = scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
            return scene?.windows.first { $0.isKeyWindow }?.bounds.size ?? scene?.windows.first?.bounds.size ?? CGSize(width: 1024, height: 768)
        }
        return ProposedViewSize(width: min(1320, max(320, room.width - 48)), height: max(320, room.height - 40))
    }
}
