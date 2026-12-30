import NexusCore
import SwiftUI

// The evening shutdown's parts (ShutdownSheet.swift): its sky, the box on it, a task with its choice, and tomorrow.

// MARK: the sky

/// The day's end as Home's sky and the sheet's head: dusk until he closes the day, then night with Home's moon where the sun stood.
/// `ground` lies on its lower part.
struct EveningSky<Ground: View>: View {
    let e: Evening
    let width: CGFloat
    /// he checked in today already
    let talked: Bool
    /// what the evening moved, in words
    let moved: String?
    let talk: () -> Void
    let close: () -> Void
    let reopen: () -> Void
    let undo: () -> Void
    @ViewBuilder let ground: () -> Ground
    @Environment(\.colorScheme) private var scheme
    @Environment(\.space) private var space

    private var phone: Bool { width < 500 }

    var body: some View {
        let colours = SkyColours.at(e.closed ? .night : .dusk, dark: scheme == .dark)
        VStack(alignment: .leading, spacing: 0) {
            up(colours)
            ground()
                .padding(.horizontal, space.colPad).padding(.vertical, phone ? 10 : 14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background { groundLight(colours) }
                .overlay(alignment: .top) { Rectangle().fill(colours.words.opacity(0.22)).frame(height: 1).allowsHitTesting(false) }
        }
        .coordinateSpace(.named(SkyAir.card))
        .background(colours.air[2])
        .clipped()
        // both skies are dark: what stands on them takes the dark theme's colours, whichever theme Nexus is in
        .environment(\.colorScheme, .dark)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("shutdown-sky")
    }

    /// SkyGround's 190 points of light, no larger than the card: on the iPhone the ground is lower than that, and what went on past it,
    /// unseen (the card clips it), lay over "Still open", whose heading couldn't be found by touch in VoiceOver or a test (as HomeSky's glow).
    private func groundLight(_ colours: SkyColours) -> some View {
        GeometryReader { g in
            LinearGradient(colors: [colours.ground.opacity(colours.groundShare), colours.floor], startPoint: .top,
                           endPoint: UnitPoint(x: 0.5, y: 190 / max(1, g.size.height)))
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func up(_ colours: SkyColours) -> some View {
        // (on the iPhone only as much sky as the stars and the sun need: it filled half the screen before what is still open)
        VStack(alignment: .leading, spacing: phone ? 8 : 10) {
            top(colours)
            ZStack {
                // a new sky, so the moon comes up where the sun went down
                SkyAir(at: DoneStars.sun, night: e.closed, colours: colours, reach: phone ? 190 : 380).id(e.closed)
                SkyDoneStars(stars: e.done, to: DoneStars.eveningTo, night: e.closed)
            }
            .frame(height: phone ? 40 : 136)
        }
        .padding(.horizontal, space.colPad)
        .padding(.top, phone ? 4 : space.partGap)
        .background { SkyBack(colours: colours, stars: e.closed) }
    }

    @ViewBuilder
    private func top(_ colours: SkyColours) -> some View {
        if width >= 620 {
            HStack(alignment: .top, spacing: 28) {
                words(colours).frame(maxWidth: .infinity, alignment: .leading)
                acts(colours, side: .trailing)
            }
        } else {
            VStack(alignment: .leading, spacing: 10) {
                words(colours)
                acts(colours, side: .leading)
            }
        }
    }

    private func words(_ colours: SkyColours) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("\(TodayView.weekday(e.today)) \(TodayView.dayMonth(e.today))").font(.nx(.subheadline, .medium)).foregroundStyle(colours.words.opacity(0.78))
            Text(e.closed ? "The day is closed" : "Evening shutdown")
                .font(.nx(size: phone ? 29 : 34, .bold, display: true, relativeTo: .largeTitle))
                .foregroundStyle(colours.words)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("shutdown-title")
            sentence(colours)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("shutdown-intro")
        }
    }

    private func sentence(_ colours: SkyColours) -> Text {
        var out = Text("")
        for b in DoneStars.sentence(done: e.done.count, open: e.left.count, closed: e.closed, tomorrow: e.starts) {
            let bit: Text = Text(b.text).font(.nx(phone ? .subheadline : .body, b.bold ? .semibold : .regular))
                .foregroundColor(colours.words.opacity(b.bold ? 1 : 0.86))
            out = out + bit
        }
        return out
    }

    private func acts(_ colours: SkyColours, side: HorizontalAlignment) -> some View {
        VStack(alignment: side, spacing: 8) {
            FlowOrRow {
                Button(action: talk) { Label(talked ? "Talk again" : "Talk it through", systemImage: "mic").frame(minHeight: space.tap) }
                    .buttonStyle(KitButtonStyle(kind: .tone))
                    .accessibilityHint("Talk about your day for a minute. Claude writes it down, ticks the habits you kept and adds what you said you'd do.")
                    .accessibilityIdentifier("checkin-start")
                if e.closed {
                    Button(action: reopen) { Text("Open it again").frame(minHeight: space.tap) }
                        .buttonStyle(KitButtonStyle(kind: .tone))
                        .accessibilityIdentifier("shutdown-reopen")
                } else {
                    Button(action: close) { Label("Close the day", systemImage: "moon").frame(minHeight: space.tap) }
                        .buttonStyle(KitButtonStyle(kind: .primary))
                        .accessibilityIdentifier("shutdown-close")
                }
            }
            if e.closed {
                night(colours)
            } else if !e.readOnly, (e.left + e.slipped).contains(where: \.movable) {
                said("What's open goes where you put it below", colours).accessibilityIdentifier("shutdown-says")
            }
        }
    }

    @ViewBuilder
    private func night(_ colours: SkyColours) -> some View {
        let at: String = e.closedAt.map { " at " + TimeWords.clockAp($0) } ?? ""
        said("Closed\(at). No more nudges tonight.", colours).accessibilityIdentifier("shutdown-closed")
        if let moved { MovedLine(said: moved, ink: colours.words, undo: undo) }
    }

    private func said(_ words: String, _ colours: SkyColours) -> some View {
        Text(words).font(.nx(.footnote)).foregroundStyle(colours.words.opacity(0.86)).fixedSize(horizontal: false, vertical: true)
    }
}

/// Two buttons beside each other, or under each other when the words are too large for that.
private struct FlowOrRow<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) { content() }
            VStack(alignment: .leading, spacing: 8) { content() }
        }
    }
}

/// "3 tasks moved to tomorrow.", with its Undo.
struct MovedLine: View {
    let said: String
    let ink: Color
    let undo: () -> Void
    @Environment(\.space) private var space

    var body: some View {
        HStack(spacing: 8) {
            Text("\(said).").font(.nx(.footnote)).foregroundStyle(ink)
            Button(action: undo) { Text("Undo").font(.nx(.footnote, .semibold)).frame(minWidth: space.tap, minHeight: space.tap).contentShape(Rectangle()) }
                .buttonStyle(.borderless)
                .accessibilityIdentifier("shutdown-undo")
        }
    }
}

/// On your mind?, on the sky's ground: a line kept as a task, and under it what was kept tonight.
struct EveningMind: View {
    @Binding var text: String
    let kept: [String]
    /// its name over the box, where it is narrow
    let stacked: Bool
    let keep: () -> Void
    @Environment(\.space) private var space
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if stacked || type.isAccessibilitySize { name }
            HStack(spacing: 12) {
                if !stacked && !type.isAccessibilitySize { name }
                WrittenField(text: $text, placeholder: "Email the teacher about the lab, buy graph paper…", size: 16, id: "shutdown-mind", staysOpen: true, onSubmit: keep)
                    .frame(minHeight: space.tap)
                Button(action: keep) { Text("Keep it").frame(minHeight: space.tap) }
                    .buttonStyle(KitButtonStyle(kind: .tone, small: true))
                    .disabled(text.trimmingCharacters(in: .whitespaces).isEmpty)
                    .accessibilityIdentifier("shutdown-keep")
            }
            .padding(.leading, 14).padding(.trailing, 8).padding(.vertical, 6)
            .background(Kit.page.opacity(0.5), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            ForEach(Array(kept.enumerated()), id: \.offset) { _, k in
                Label(k, systemImage: "tray").font(.nx(.footnote)).foregroundStyle(Kit.muted)
            }
        }
    }

    private var name: some View { Text("On your mind?").font(.nx(.callout, .semibold)).foregroundStyle(Kit.ink).fixedSize() }
}

// MARK: a task and its choice

/// One task still open: its circle ticks it, its words open it, and Today, Tomorrow or Pick says where it goes when the day closes.
/// The choice stands beside the words, or under them where it is narrow (the iPhone) or the words are large.
struct EveningRow: View {
    let row: EveningPlan.Row
    let today: String
    let put: DayPut
    let beside: Bool
    let readOnly: Bool
    let onPut: (DayPut) -> Void
    let open: (String) -> Void
    @Environment(NexusStore.self) private var store
    @Environment(\.space) private var space
    @Environment(\.dynamicTypeSize) private var type

    private var task: NexusTask { row.task }

    var body: some View {
        let wide: Bool = beside && !type.isAccessibilitySize
        HStack(alignment: wide ? .center : .top, spacing: 12) {
            TickRing(task: task, day: row.was == nil ? today : nil)
            if wide {
                words
                choice(fill: false)
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    words
                    choice(fill: true)
                }
            }
        }
        .padding(.vertical, 8)
        .frame(minHeight: space.row2)
        .accessibilityElement(children: .contain)
    }

    /// (the facts stand beside the button, not in it: a button swallows the ids of what it holds)
    private var words: some View {
        VStack(alignment: .leading, spacing: 2) {
            Button { open(task.id) } label: {
                Text(task.text).font(.nx(.callout)).foregroundStyle(Kit.ink).multilineTextAlignment(.leading).lineLimit(3)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Opens the task")
            facts.contentShape(Rectangle()).onTapGesture { open(task.id) }
        }
        .frame(minHeight: space.tap)
    }

    private var facts: some View {
        let due: String? = row.late ? nil : ShutdownCarry.dueWords(task.due, today: today)
        let mins: Int = TodayPlan.minutes(task)
        let time: String? = row.was == nil ? task.time(on: today) : nil
        return FlowRow(spacing: 8) {
            if let was = row.was {
                Text("was \(row.late ? "due " : "")\(TodayView.weekday(was, short: true))").foregroundStyle(row.late ? Theme.soon : Kit.muted)
            }
            if let due { Text(due).foregroundStyle(Theme.soon).accessibilityIdentifier("shutdown-due-\(task.id)") }
            if let m = TodayPlan.clock(time) { Text(TimeWords.clockAp(m)) }
            Text(store.workstreamName(task)).lineLimit(1)
            if mins > 0 { Text(TimeWords.dur(mins)) }
        }
        .font(.nx(.footnote)).foregroundStyle(Kit.muted)
    }

    @ViewBuilder
    private func choice(fill: Bool) -> some View {
        if row.repeats {
            Text("comes back on its own").font(.nx(.footnote)).foregroundStyle(Kit.muted)
                .accessibilityIdentifier("shutdown-repeats-\(task.id)")
        } else if row.movable && !readOnly {
            EveningChoice(row: row, today: today, put: put, fill: fill, onPut: onPut)
        }
    }
}

/// Today, Tomorrow, Pick: one is always set (the laptop's `DayChoice` in SlipRow.tsx).
struct EveningChoice: View {
    let row: EveningPlan.Row
    let today: String
    let put: DayPut
    /// as wide as the row (under the words)
    let fill: Bool
    let onPut: (DayPut) -> Void
    @Environment(\.space) private var space
    @Environment(\.dynamicTypeSize) private var type

    private var at: DayPut.Choice { put.choice(today: today) }
    private var picked: String? { if case .day(let d) = put, at == .pick { return d } else { return nil } }

    var body: some View {
        Group {
            if type.isAccessibilitySize {
                VStack(spacing: 2) { parts }
            } else {
                HStack(spacing: 2) { parts }
            }
        }
        .padding(2)
        .background(Kit.rests, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        .fixedSize(horizontal: !fill, vertical: false)
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder
    private var parts: some View {
        button("Today", .today, .day(today), "today")
        button("Tomorrow", .tomorrow, .day(Days.add(today, 1)), "tomorrow")
        pick
    }

    private func button(_ words: String, _ choice: DayPut.Choice, _ to: DayPut, _ id: String) -> some View {
        Button { onPut(to) } label: { label(words, on: at == choice) }
            .buttonStyle(.plain)
            .accessibilityLabel("\(words): \(row.task.text)")
            .accessibilityAddTraits(at == choice ? .isSelected : [])
            .accessibilityIdentifier("shutdown-put-\(id)-\(row.id)")
    }

    private var pick: some View {
        DayPickMenu(today: today, on: picked, id: "shutdown-put-pick-\(row.id)", onDay: { onPut(.day($0)) }) {
            label(put.pickWords(today: today), on: at == .pick)
        } more: {
            if row.was != nil {
                Button { onPut(.stay) } label: { choiceWords("Leave it where it is", on: put == .stay, icon: "clock") }
                    .accessibilityIdentifier("pick-stay")
            }
            if row.from != nil {
                Button { onPut(.none) } label: { choiceWords("Let go: no day", on: put == DayPut.none, icon: "xmark") }
                    .accessibilityIdentifier("pick-none")
            }
        }
        .accessibilityLabel(at == .pick ? "\(put.pickWords(today: today)), picked: \(row.task.text)" : "Pick a day: \(row.task.text)")
        .accessibilityAddTraits(at == .pick ? .isSelected : [])
    }

    private func choiceWords(_ words: String, on: Bool, icon: String) -> some View {
        Label(words, systemImage: on ? "checkmark" : icon)
    }

    private func label(_ words: String, on: Bool) -> some View {
        Text(words).font(.nx(.subheadline, on ? .semibold : .regular)).foregroundStyle(on ? Kit.ink : Kit.muted)
            .lineLimit(1)
            .padding(.horizontal, 10)
            .frame(minWidth: 62, maxWidth: fill ? .infinity : nil, minHeight: space.tap)
            .background { if on { chosen } }
            .contentShape(Rectangle())
    }

    private var chosen: some View {
        RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Kit.page)
            .overlay { RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Kit.line, lineWidth: 1) }
    }
}

// MARK: tomorrow

/// Tomorrow in its order: classes, events and timed work by the clock, then what has no time, and what tonight's choices send there.
struct EveningTomorrow: View {
    let e: Evening
    let open: (String) -> Void
    @Environment(NexusStore.self) private var store
    @Environment(\.space) private var space
    @Environment(\.dynamicTypeSize) private var type
    @State private var all = false
    @ScaledMetric(relativeTo: .subheadline) private var clock: CGFloat = 62

    var body: some View {
        let shown: [EveningPlan.Slot] = all ? e.slots : EveningPlan.first(e.slots)
        VStack(alignment: .leading, spacing: 4) {
            PagePart("Tomorrow", page: "shutdown", id: "tomorrow", count: e.head.isEmpty ? nil : e.head, startsOpen: true, gap: 4) { heading } content: { inside(shown) }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("shutdown-tomorrow")
    }

    @ViewBuilder private func inside(_ shown: [EveningPlan.Slot]) -> some View {
            if e.slots.isEmpty {
                Text("Nothing planned yet. The morning plan can draft it.").font(.nx(.callout)).foregroundStyle(Kit.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            VStack(alignment: .leading, spacing: 0) {
                ForEach(shown) { s in line(s) }
            }
            if shown.count < e.slots.count {
                Button { withAnimation(Kit.spring) { all = true } } label: {
                    Text("\(e.slots.count - shown.count) more").foregroundStyle(Kit.muted).frame(minHeight: space.tap)
                }
                .buttonStyle(KitButtonStyle(kind: .plain, small: true))
                .accessibilityLabel("\(e.slots.count - shown.count) more tomorrow")
                .accessibilityIdentifier("shutdown-more")
            }
    }

    /// (its words go under its name where they don't fit beside it)
    private var heading: some View {
        FlowRow(spacing: 8) {
            Text("Tomorrow").font(.nx(.headline, .semibold)).foregroundStyle(Kit.ink).accessibilityAddTraits(.isHeader)
            if !e.head.isEmpty {
                Text(e.head).font(.nx(.subheadline)).foregroundStyle(Kit.muted).accessibilityIdentifier("shutdown-tomorrow-head")
            }
        }
        .frame(minHeight: space.tap)
    }

    @ViewBuilder
    private func line(_ s: EveningPlan.Slot) -> some View {
        if case .task(let id) = s.what {
            Button { open(id) } label: { words(s) }
                .buttonStyle(.plain)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(said(s))
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { open(id) }
                .accessibilityHint("Opens the task")
                .accessibilityIdentifier("shutdown-slot-\(id)")
        } else {
            words(s)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(said(s))
                .accessibilityIdentifier("shutdown-slot-\(s.id)")
        }
    }

    private func time(_ s: EveningPlan.Slot) -> String { s.start.map { TimeWords.clockAp($0) } ?? "any time" }

    private func said(_ s: EveningPlan.Slot) -> String { [time(s), s.title, s.says].filter { !$0.isEmpty }.joined(separator: ", ") }

    private func color(_ s: EveningPlan.Slot) -> Color {
        switch s.what {
        case .lesson(let ws): return store.color(workstream: ws)
        case .event(let i): return i < e.eventColors.count ? e.eventColors[i] : Kit.muted
        case .task(let id): return store.task(id).map { store.color($0) } ?? Kit.muted
        }
    }

    private func words(_ s: EveningPlan.Slot) -> some View {
        let large: Bool = type.isAccessibilitySize
        return HStack(alignment: .firstTextBaseline, spacing: 8) {
            if !large { at(s).frame(width: clock, alignment: .leading) }
            SubjectDot(color: color(s))
            VStack(alignment: .leading, spacing: 2) {
                if large { at(s) }
                Text(s.title).font(.nx(.callout)).foregroundStyle(Kit.ink).multilineTextAlignment(.leading).lineLimit(large ? 4 : 2)
                if large { says(s) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if !large { says(s).multilineTextAlignment(.trailing).frame(maxWidth: 170, alignment: .trailing).fixedSize(horizontal: s.says.count < 16, vertical: false) }
        }
        .padding(.vertical, 5)
        .frame(minHeight: space.row)
        .contentShape(Rectangle())
    }

    private func at(_ s: EveningPlan.Slot) -> some View { Text(time(s)).font(.nx(.subheadline)).foregroundStyle(Kit.muted).monospacedDigit().lineLimit(1) }

    private func says(_ s: EveningPlan.Slot) -> some View {
        Text(s.says).font(.nx(.footnote)).foregroundStyle(s.due ? Theme.soon : Kit.muted).lineLimit(2)
    }
}
