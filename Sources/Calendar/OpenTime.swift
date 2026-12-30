import SwiftUI
import UIKit
import NexusCore

// The Calendar's days as the laptop draws them since Dec 23 2026 (NexusCore OpenDay): the open time is lit and says what fits it,
// each day's ribbon says the whole day in one line, and events are filled while planned work is an outline.

extension CalThing {
    /// The time it takes on its day, for the day's sums.
    var seg: OpenDay.Seg {
        OpenDay.Seg(id: id, start: start, end: end, task: task != nil, done: day.flatMap { task?.isDone(on: $0) } ?? false)
    }
}

/// The Calendar's colours: open time is green, an event is filled in its calendar's colour, and what is over is quiet.
enum CalPaint {
    /// The open time in the hours; the page shows through.
    static let open = Theme.accent.opacity(0.06)
    /// The open time in a ribbon.
    static let ribbon = Theme.accent.opacity(0.2)

    /// Words on an event's fill: its colour, deepened towards the page's ink until they read.
    static func words(_ color: Color) -> Color {
        Color(uiColor: UIColor { look in
            let own = parts(UIColor(color).resolvedColor(with: look)), ink = parts(Kit.ui.ink.resolvedColor(with: look))
            return UIColor(red: own.r * 0.45 + ink.r * 0.55, green: own.g * 0.45 + ink.g * 0.55, blue: own.b * 0.45 + ink.b * 0.55, alpha: 1)
        })
    }

    private static func parts(_ c: UIColor) -> (r: CGFloat, g: CGFloat, b: CGFloat) {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        c.getRed(&r, green: &g, blue: &b, alpha: &a)
        return (r, g, b)
    }
}

/// The whole day in one line: events filled in their colour, planned work as an outline, the open time lit, the time gone today grey
/// and now a mark.
struct DayRibbon: View {
    let things: [CalThing]
    /// Minutes, on today.
    var now: Int?
    var past = false
    var height: CGFloat = 10

    var body: some View {
        let line: OpenDay.Ribbon = OpenDay.ribbon(things.map(\.seg), now: now)
        let colors: [String: Color] = Dictionary(things.map { ($0.id, $0.color) }, uniquingKeysWith: { a, _ in a })
        let quiet = past
        Canvas { ctx, size in
            let all = CGRect(origin: .zero, size: size)
            ctx.fill(Path(all), with: .color(quiet ? Kit.selected : CalPaint.ribbon))
            if line.gone > 0 {
                let gone = CGRect(x: 0, y: 0, width: size.width * line.gone, height: size.height)
                ctx.fill(Path(gone), with: .color(Kit.page))
                ctx.fill(Path(gone), with: .color(Kit.selected))
            }
            for bit in line.bits {
                let color: Color = colors[bit.id] ?? Kit.faint
                let box = CGRect(x: size.width * bit.at, y: 0, width: max(3, size.width * bit.width - 1), height: size.height)
                let strength: Double = quiet ? 0.45 : bit.done ? 0.5 : 1
                if bit.task {
                    ctx.fill(Path(roundedRect: box, cornerRadius: 2), with: .color(Kit.page))
                    let inner = box.insetBy(dx: 0.75, dy: 0.75)
                    ctx.stroke(Path(roundedRect: inner, cornerRadius: 1.5), with: .color(color.opacity(strength)), lineWidth: 1.5)
                } else {
                    ctx.fill(Path(roundedRect: box, cornerRadius: 2), with: .color(color.opacity(strength)))
                }
            }
            if let at = line.now {
                ctx.fill(Path(CGRect(x: max(0, size.width * at - 1), y: 0, width: 2, height: size.height)), with: .color(Theme.late))
            }
        }
        .frame(height: height)
        .clipShape(RoundedRectangle(cornerRadius: 3))
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(words)
        .accessibilityIdentifier("cal-ribbon")
    }

    private var words: String {
        let events = things.filter { $0.task == nil }.count, tasks = things.count - events
        let open: Int = past ? 0 : OpenDay.open(things.map(\.seg), after: now ?? 0).reduce(0) { $0 + $1.minutes }
        var out: [String] = []
        if events > 0 { out.append("\(events) event\(events == 1 ? "" : "s")") }
        if tasks > 0 { out.append("\(tasks) task\(tasks == 1 ? "" : "s") at a time") }
        if open > 0 { out.append("\(TimeWords.dur(open)) open") }
        return out.isEmpty ? "Nothing at a time" : out.joined(separator: ", ")
    }
}

/// An open stretch in the hours: lit, with its length in its corner from two hours up (a shorter one's corner takes the press all the
/// same). A press on that says what fits; the rest of it is the grid's own (a double tap makes an event there, a task drops on it).
struct OpenStretch: View {
    let day: String
    let open: OpenDay.Open
    /// "2h" alone, where the day is narrow.
    let short: Bool
    let height: CGFloat
    /// The iPhone's: a short one says its length too, and the words are never under the +.
    var phone = false
    let newEvent: (Int) -> Void
    @State private var asking = false

    var body: some View {
        let screen: CGSize = phone ? UIScreen.main.bounds.size : .zero
        let slide: CGFloat = max(0, height - 26)
        let tall: CGFloat = min(44, height)
        // (clear, not faded out: what has no opacity takes no press)
        let said: Color = phone || open.minutes >= 120 ? Theme.accent : Color.clear
        // (half an hour is about as high as its words: they stand in its middle)
        let air: CGFloat = phone ? max(0, min(4, (height - 16) / 2)) : 4
        RoundedRectangle(cornerRadius: 7).fill(CalPaint.open)
            .allowsHitTesting(false)
            .overlay(alignment: .topTrailing) {
                Button { asking = true } label: {
                    Text(TimeWords.dur(open.minutes) + (short ? "" : " open"))
                        .font(.nx(size: short ? 11 : 12, .medium)).foregroundStyle(said)
                        .lineLimit(1).minimumScaleFactor(0.7)
                        .padding(.horizontal, short ? 3 : 7).padding(.top, air)
                        .frame(minWidth: 44, minHeight: tall, maxHeight: tall, alignment: .topTrailing)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(TimeWords.dur(open.minutes)) open, from \(TimeWords.clockAp(open.start)) to \(TimeWords.clockAp(open.end))")
                .accessibilityHint("Shows what fits here")
                .accessibilityIdentifier("cal-open")
                .modifier(OpenTimeAsk(asking: $asking, day: day, open: open, newEvent: newEvent))
                // its words stay in sight while a long stretch goes by
                .visualEffect { [phone] words, g in
                    let down: CGFloat = max(0, min(-g.frame(in: .scrollView(axis: .vertical)).minY, slide))
                    let under: Bool = phone && PhonePlus.covers(g.frame(in: .global).offsetBy(dx: 0, dy: down), on: screen)
                    return words.offset(y: down).opacity(under ? 0 : 1)
                }
            }
            .frame(height: height)
    }
}

/// An open stretch as a line of the list.
struct OpenLine: View {
    let day: String
    let open: OpenDay.Open
    let newEvent: (Int) -> Void
    @State private var asking = false

    var body: some View {
        Button { asking = true } label: {
            HStack(spacing: 8) {
                RoundedRectangle(cornerRadius: 2).fill(CalPaint.ribbon).frame(width: 4, height: 30)
                VStack(alignment: .leading, spacing: 1) {
                    Text("\(TimeWords.dur(open.minutes)) open").font(.nx(.body, .medium)).foregroundStyle(Theme.accent)
                    Text("\(TimeWords.clockAp(open.start)) to \(TimeWords.clockAp(open.end))").font(.nx(.caption)).foregroundStyle(Kit.muted)
                }
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Shows what fits here")
        .accessibilityIdentifier("cal-agenda-open")
        .modifier(OpenTimeAsk(asking: $asking, day: day, open: open, newEvent: newEvent))
    }
}

/// What fits an open stretch, beside it on the iPad and from the bottom on the iPhone.
private struct OpenTimeAsk: ViewModifier {
    @Binding var asking: Bool
    let day: String
    let open: OpenDay.Open
    let newEvent: (Int) -> Void
    /// The new event waits until this has gone: two sheets can't change places at once.
    @State private var event: Int?

    func body(content: Content) -> some View {
        content.popover(isPresented: $asking) {
            OpenTimeList(day: day, open: open, close: { asking = false }, newEvent: { event = $0; asking = false })
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
                .onDisappear {
                    guard let at = event else { return }
                    event = nil
                    newEvent(at)
                }
        }
    }
}

/// The tasks that fit an open stretch: the day's own untimed ones, then work on no day yet. A press puts one at its start, with the
/// bar's Undo (the laptop's OpenTime, FindTime.tsx).
struct OpenTimeList: View {
    @Environment(NexusStore.self) private var store
    let day: String
    let open: OpenDay.Open
    let close: () -> Void
    let newEvent: (Int) -> Void

    private var fits: [OpenDay.Fit] {
        let p = store.planning
        let rows = p.dayRows(on: day).filter { store.canEdit($0) }
        let bank = p.bank.filter { $0.waitingOn == nil && $0.everyRaw == nil && store.canEdit($0) }
        return OpenDay.fits(open.minutes, on: day, rows: rows, bank: bank)
    }

    var body: some View {
        let list = fits
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text("\(TimeWords.dur(open.minutes)) open").font(.nx(size: 20, .bold, display: true)).foregroundStyle(Kit.ink)
                Text("\(Days.label(day)), \(TimeWords.clockAp(open.start)) to \(TimeWords.clockAp(open.end))")
                    .font(.nx(.subheadline)).foregroundStyle(Kit.muted)
                    .padding(.bottom, 8)
                if list.isEmpty {
                    Text("No untimed task fits this.").font(.nx(.subheadline)).foregroundStyle(Kit.muted).padding(.vertical, 10)
                }
                ForEach(list) { row($0) }
                Divider().padding(.vertical, 4)
                Button { newEvent(open.start) } label: {
                    Label("New event at \(TimeWords.clockAp(open.start))", systemImage: "plus")
                        .font(.nx(.subheadline, .medium)).foregroundStyle(Theme.accent)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("cal-open-event")
            }
            .padding(.horizontal, 18).padding(.top, Device.isPhone ? 26 : 16).padding(.bottom, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(minWidth: 320, idealWidth: 340, idealHeight: 150 + CGFloat(max(1, list.count)) * 54)
        .background(Kit.page)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("cal-open-pop")
    }

    private func row(_ f: OpenDay.Fit) -> some View {
        Button { put(f.task) } label: {
            HStack(spacing: 10) {
                Circle().strokeBorder(store.color(f.task), lineWidth: 1.75).frame(width: 15, height: 15)
                VStack(alignment: .leading, spacing: 1) {
                    (Text(f.task.key ? "★ " : "").foregroundColor(Theme.soon) + Text(f.task.text)).font(.nx(.subheadline, .medium)).foregroundStyle(Kit.ink)
                        .lineLimit(2).multilineTextAlignment(.leading)
                    Text(TimeWords.dur(OpenDay.minutes(f.task)) + (f.planned ? "" : ", not on a day")).font(.nx(.caption)).foregroundStyle(Kit.muted)
                }
                Spacer(minLength: 0)
            }
            .frame(minHeight: 50)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Plans it at \(TimeWords.clockAp(open.start))")
        .accessibilityIdentifier("cal-open-fit")
    }

    private func put(_ t: NexusTask) {
        close()
        withAnimation(.snappy) { store.setTime(t, on: day, TimeWords.hm(open.start)) }
    }
}

/// The hours folded away at one end of the day: a line that opens them, by a press or by holding something dragged over it.
struct HourFold: View {
    let words: String
    let opened: Bool
    let id: String
    let toggle: () -> Void
    @State private var hold: Task<Void, Never>?

    var body: some View {
        Button(action: toggle) {
            HStack(spacing: 6) {
                Image(systemName: opened ? "chevron.up" : "chevron.down").font(.system(size: 10, weight: .semibold))
                Text(words).font(.nx(.caption))
                Spacer(minLength: 0)
            }
            .foregroundStyle(Kit.muted)
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background(Kit.hover)
        .dropDestination(for: String.self) { _, _ in false } isTargeted: { on in
            hold?.cancel()
            guard on, !opened else { return }
            hold = Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(400))
                if !Task.isCancelled { toggle() }
            }
        }
        .accessibilityIdentifier(id)
    }
}
