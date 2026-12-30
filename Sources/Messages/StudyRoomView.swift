import SwiftUI
import NexusCore

/// One study group: the room (a lamp a person), the session under it, the leaderboard (the laptop's GroupPage in
/// friends/StudyFriends.tsx). How many lamps in a row, the rings and the days in a row: NexusCore StudyRoom.
struct StudyGroupPage: View {
    let g: StudyGroup
    let now: Date
    @State private var error: String?

    var body: some View {
        // (the width it is given, never its own: a page measured by what is in it, which is laid out by that measure, can go round for good)
        GeometryReader { geo in page(geo.size.width) }
    }

    private func page(_ width: CGFloat) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                StudyLamps(g: g, now: now, width: width)
                StudySessionBand(g: g) { error = $0 }
                if let error { StudyProblem(words: error) }
                StudyBoard(g: g, now: now, slim: width < 560)
            }
            .frame(width: width)
        }
        .scrollIndicators(.hidden)
    }
}

private struct StudyProblem: View {
    let words: String
    @Environment(\.space) private var space
    var body: some View {
        Text(words).font(.nx(.footnote)).foregroundStyle(Theme.late).padding(.horizontal, space.colPad).padding(.top, space.partGap / 2)
    }
}

/// A person's colour: mine is the app's accent.
private struct StudyColours {
    private let names: [String: String]
    init(_ g: StudyGroup) { names = StudyRoom.colours(g.members.filter { !$0.me }.map(\.id)) }
    func of(_ m: StudyMember) -> Color { m.me ? Theme.accent : Theme.workstream(names[m.id], key: m.id) }
}

// MARK: the room

/// A dim place that the people studying light up: dark in light mode too.
private struct StudyLamps: View {
    let g: StudyGroup
    let now: Date
    let width: CGFloat
    @Environment(\.space) private var space
    /// the least a lamp's words need: more with larger text, so fewer stand in a row
    @ScaledMetric(relativeTo: .footnote) private var least: CGFloat = 104

    private var gap: CGFloat { 12 }

    var body: some View {
        let inner: CGFloat = max(0, width - space.colPad * 2)
        let per: Int = StudyRoom.perRow(people: g.members.count, width: Double(inner), least: Double(least), gap: Double(gap))
        // (whole points, so a row of them is never a hair wider than the page)
        let cell: CGFloat = min(220, max(60, ((inner - gap * CGFloat(per - 1)) / CGFloat(per)).rounded(.down)))
        let rows: [Range<Int>] = StudyRoom.rows(people: g.members.count, perRow: per)
        let lamp: CGFloat = min(cell * 0.78, space.row * (rows.count > 1 ? 1.9 : 2.5))
        VStack(alignment: .leading, spacing: space.partGap * 1.4) {
            VStack(alignment: .leading, spacing: 2) {
                Text(g.studying > 0 ? "\(g.studying) studying now" : "Nobody is studying right now")
                    .font(.nx(.title3, .semibold)).foregroundStyle(Kit.ink)
                    .accessibilityAddTraits(.isHeader).accessibilityIdentifier("friends-sum")
                Text(StudyRoom.goalWords(g.goal)).font(.nx(.subheadline)).foregroundStyle(Kit.muted)
            }
            if width > 0 {
                VStack(spacing: space.partGap * 1.2) {
                    ForEach(rows, id: \.lowerBound) { r in
                        HStack(alignment: .top, spacing: gap) {
                            ForEach(Array(g.members[r])) { m in
                                StudyLamp(face: face(m), size: lamp).frame(width: cell)
                            }
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
            }
        }
        .padding(.horizontal, space.colPad)
        .padding(.top, space.partGap).padding(.bottom, space.partGap * 1.4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background { StudyDusk() }
        .clipped()
        .environment(\.colorScheme, .dark)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("friends-now")
    }

    private func face(_ m: StudyMember) -> StudyLampFace {
        let today: String = Days.today(now: now)
        let ms: Double = now.timeIntervalSince1970 * 1000
        let goal: Double = Double(g.goal) * 60_000
        let most: Double = g.members.map { $0.time("day", today: today, now: ms) }.max() ?? 0
        let mine: Double = m.time("day", today: today, now: ms)
        return StudyLampFace(m: m, colour: StudyColours(g).of(m), today: mine, ring: StudyRoom.ring(ms: mine, goalMs: goal, most: most), goal: goal, day: today, now: ms)
    }
}

/// The room with nobody in it: blue dusk over a green dark, the same in light mode.
private struct StudyDusk: View {
    var body: some View {
        ZStack {
            Kit.page
            LinearGradient(colors: [Theme.workstream("blue", key: "").opacity(0.10), Theme.accent.opacity(0.06)],
                           startPoint: .topLeading, endPoint: UnitPoint(x: 0.7, y: 1))
        }
    }
}

/// What a lamp says of someone.
private struct StudyLampFace {
    let m: StudyMember
    let colour: Color
    /// today's time (ms), the ring's share of it, the group's goal (ms)
    let today: Double
    let ring: Double
    let goal: Double
    let day: String
    let now: Double

    var lit: Bool { m.studying }

    /// what they are on, or that they aren't
    var line: String {
        if lit { return m.live?.what ?? "In the session" }
        if m.live?.brk != nil { return "On a break" }
        if goal > 0 && today >= goal { return "Done for today" }
        if today > 0, !m.me, let t = m.tally, t.day == day, t.at > 0 {
            return "Away since " + Date(timeIntervalSince1970: t.at / 1000).formatted(date: .omitted, time: .shortened)
        }
        return "Not studying"
    }

    /// for how long, and today's time
    var facts: String {
        let total: String = TimeLog.spentShort(today / 1000)
        if lit {
            guard let live = m.live else { return total.isEmpty ? "" : total + " today" }
            let ago: String = StudyRoom.spell(max(0, now - live.since))
            return today >= 60_000 ? "\(ago), \(total) today" : ago
        }
        if let brk = m.live?.brk {
            let ago: String = now - brk < 60_000 ? "just now" : StudyRoom.spell(now - brk)
            return "\(ago), \(TimeLog.spentOrZero(today / 1000)) today"
        }
        if goal > 0 && today >= goal { return total }
        return total.isEmpty ? "Nothing yet today" : total + " today"
    }

    var ringWords: String {
        let total: String = today > 0 ? TimeLog.spentShort(today / 1000) : "Nothing"
        return goal > 0 ? "\(total) of \(TimeLog.spent(goal / 1000)) today" : "\(total) today"
    }

    @MainActor var initials: String {
        let name: String = m.me ? MessagesService.shared.name(m.id) : m.name
        return String(name.split(separator: " ").prefix(2).compactMap(\.first)).uppercased()
    }
}

private struct StudyLamp: View {
    let face: StudyLampFace
    let size: CGFloat
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        VStack(spacing: 2) {
            ring.padding(.bottom, 8)
            Text(face.m.name).font(.nx(.body, .medium)).foregroundStyle(face.lit ? Kit.ink : Kit.muted).lineLimit(1)
                .accessibilityIdentifier("friends-member")
            Text(face.line).lineLimit(2).accessibilityIdentifier("friends-member-what")
            Text(face.facts).monospacedDigit().lineLimit(2).accessibilityIdentifier("friends-member-clock")
        }
        .font(.nx(.footnote))
        .foregroundStyle(Kit.muted)
        .multilineTextAlignment(.center)
        // (behind the words, still: a glow that breathes pulls at the eye all evening)
        .background(alignment: .top) { if face.lit { glow } }
        .accessibilityElement(children: .contain)
    }

    private var glow: some View {
        let across: CGFloat = size * 2.5
        return Circle()
            .fill(RadialGradient(colors: [face.colour.opacity(0.38), face.colour.opacity(0.14), .clear], center: .center, startRadius: 0, endRadius: across / 2))
            .frame(width: across, height: across)
            .offset(y: (size - across) / 2)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    private var ring: some View {
        let line: CGFloat = max(4, size * 0.055)
        return ZStack {
            Circle().stroke(Kit.ink.opacity(0.13), lineWidth: line)
            if face.ring > 0 {
                Circle().trim(from: 0, to: max(0.002, face.ring))
                    .stroke(face.colour, style: StrokeStyle(lineWidth: line, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .opacity(face.lit ? 1 : 0.5)
                    .animation(still ? nil : Kit.spring, value: face.ring)
            }
            Text(face.initials).font(.system(size: size * 0.27, weight: .bold)).foregroundStyle(face.lit ? face.colour : Kit.muted)
        }
        .padding(line / 2)
        .frame(width: size, height: size)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(face.ringWords)
    }
}

// MARK: the session

/// The session someone started: the time left, who is in, Join them; with none, starting one for everyone. Either way my own timer
/// goes with it (StudySessionTimer, the Time screen's), asked first which subject it counts toward when none runs.
private struct StudySessionBand: View {
    let g: StudyGroup
    let problem: (String?) -> Void
    @State private var msg = MessagesService.shared
    /// what a subject is asked for: 0 to join, else the minutes to start
    @State private var asking: Int?
    @State private var subjects: [Workstream] = []
    @Environment(NexusStore.self) private var store
    @Environment(\.space) private var space

    private var isIn: Bool { g.session?.going.contains(msg.me) == true }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let s = g.session { going(s) } else { starting }
            if let asking, asking > 0 || (g.session != nil && !isIn) {
                CountsToward(subjects: subjects) { go(asking, $0) }
            }
        }
        .padding(.horizontal, space.colPad).padding(.vertical, space.partGap * 0.7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(g.session == nil ? Color.clear : Kit.accentWash)
        .overlay(alignment: .bottom) { if g.session == nil { Kit.line.frame(height: 1) } }
        .onChange(of: g.session?.id) { _, _ in asking = nil }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("friends-band")
    }

    private func going(_ s: StudyFold.Session) -> some View {
        StudyWrap(gap: space.partGap) {
            TimelineView(.periodic(from: .now, by: 1)) { ctx in
                Text(TimeLog.clock(max(0, s.until / 1000 - ctx.date.timeIntervalSince1970)))
                    .font(.nx(.title, .bold)).monospacedDigit().foregroundStyle(Theme.accent).fixedSize()
                    .accessibilityIdentifier("friends-session-left")
            }
        } words: {
            Text(s.title).font(.nx(.body, .semibold)).foregroundStyle(Kit.ink).accessibilityIdentifier("friends-session")
            Text(who(s)).font(.nx(.footnote)).foregroundStyle(Kit.muted).accessibilityIdentifier("friends-session-who")
        } trailing: {
            if isIn {
                Label("You're in", systemImage: "checkmark").font(.nx(.footnote, .semibold)).foregroundStyle(Theme.accent).fixedSize()
                    .accessibilityIdentifier("friends-session-in")
            } else {
                Button("Join them") { press(0) }.mainButton().fixedSize().accessibilityIdentifier("friends-session-join")
            }
        }
    }

    private func who(_ s: StudyFold.Session) -> String {
        StudyRoom.sessionWords(by: s.by == msg.me ? "You" : msg.name(s.by), mins: s.mins, going: s.going.map { $0 == msg.me ? "you" : msg.name($0) })
    }

    private var starting: some View {
        StudyWrap(gap: space.partGap) {
            EmptyView()
        } words: {
            Text("Study together").font(.nx(.body, .semibold)).foregroundStyle(Kit.ink)
            Text("One countdown for everyone who joins").font(.nx(.footnote)).foregroundStyle(Kit.muted)
        } trailing: {
            HStack(spacing: 8) {
                ForEach([25, 50, 90], id: \.self) { m in
                    Button("\(m) min") { press(m) }.softButton().fixedSize()
                        .accessibilityIdentifier("friends-session-\(m)")
                }
            }
        }
    }

    /// a running timer becomes the session's focus; with none, which subject first
    private func press(_ mins: Int) {
        if TimeTracker.shared.current != nil { go(mins, nil); return }
        if asking == mins { asking = nil; return }
        subjects = TimeLog.sessionSubjects(store.snapshot, entries: TimeTracker.shared.entries)
        asking = mins
    }

    private func go(_ mins: Int, _ subject: String?) {
        asking = nil
        let group: String = g.id
        let title: String = mins > 0 ? TimeTracker.shared.current?.title ?? "Study session" : g.session?.title ?? ""
        let until: Double = mins > 0 ? Date().timeIntervalSince1970 * 1000 + Double(mins) * 60_000 : g.session?.until ?? 0
        let id: String? = mins > 0 ? nil : g.session?.id
        Task {
            do {
                if let id { try await msg.rsvp(group, id, true) } else { try await msg.startSession(group, mins: mins, title: title) }
                StudySessionTimer.join(MsgSession(title: title, mins: mins, until: until, video: false, going: []), subject: subject, store: store)
                problem(nil)
            } catch { problem((error as? MessagesService.Failure)?.words ?? error.localizedDescription) }
        }
    }
}

/// A band's three parts on one line, its buttons under the words where they don't fit (the iPhone, large text).
private struct StudyWrap<Lead: View, Words: View, Trail: View>: View {
    let gap: CGFloat
    @ViewBuilder let lead: Lead
    @ViewBuilder let words: Words
    @ViewBuilder let trailing: Trail

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: gap) {
                lead
                VStack(alignment: .leading, spacing: 2) { words }.frame(minWidth: 200, maxWidth: .infinity, alignment: .leading)
                trailing
            }
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: gap) {
                    lead
                    VStack(alignment: .leading, spacing: 2) { words }.frame(maxWidth: .infinity, alignment: .leading)
                }
                trailing
            }
        }
    }
}

// MARK: the leaderboard

private struct StudyBoard: View {
    let g: StudyGroup
    let now: Date
    /// no room for the bar between the name and the time: it goes under them
    let slim: Bool
    @State private var range = "week"
    @Environment(\.space) private var space
    @Environment(\.dynamicTypeSize) private var type
    @ScaledMetric(relativeTo: .body) private var nameWidth: CGFloat = 96
    @ScaledMetric(relativeTo: .body) private var timeWidth: CGFloat = 92
    @ScaledMetric(relativeTo: .footnote) private var daysWidth: CGFloat = 104

    private struct Line: Identifiable { let m: StudyMember; let ms: Double; let days: Int?; var id: String { m.id } }

    private var lines: [Line] {
        let today: String = Days.today(now: now), ms: Double = now.timeIntervalSince1970 * 1000
        var out: [Line] = []
        for m in g.members { out.append(Line(m: m, ms: m.time(range, today: today, now: ms), days: StudyRoom.daysInARow(m.row, today: today))) }
        return out.sorted { $0.ms > $1.ms }
    }

    var body: some View {
        let rows = lines
        let goal: Double = range == "day" ? Double(g.goal) * 60_000 : 0
        // (never under an hour, so a first few minutes don't fill a bar)
        let top: Double = max(3_600_000, rows.first?.ms ?? 0, goal)
        let colours = StudyColours(g)
        VStack(alignment: .leading, spacing: 8) {
            head
            ForEach(Array(rows.enumerated()), id: \.element.id) { i, r in
                line(i + 1, r, colours.of(r.m), top: top, goal: goal)
            }
        }
        .padding(.horizontal, space.colPad)
        .padding(.top, space.partGap)
        // (the feedback button floats over an iPad page's corner: the last line scrolls clear of it)
        .padding(.bottom, space.partGap + 56)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("friends-board")
    }

    private var head: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) { title; Spacer(minLength: 12); picker.frame(width: 260) }
            VStack(alignment: .leading, spacing: 8) { title; picker }
        }
    }

    private var title: some View {
        Text(range == "day" ? "Today" : range == "week" ? "This week" : "This month")
            .font(.nx(.title3, .semibold)).foregroundStyle(Kit.ink).fixedSize().accessibilityAddTraits(.isHeader)
    }

    private var picker: some View {
        Picker("Leaderboard for", selection: $range) {
            Text("Today").tag("day")
            Text("Week").tag("week")
            Text("Month").tag("month")
        }
        .pickerStyle(.segmented)
        .accessibilityIdentifier("friends-range")
    }

    @ViewBuilder private func line(_ rank: Int, _ r: Line, _ colour: Color, top: Double, goal: Double) -> some View {
        let stacked: Bool = slim || type.isAccessibilitySize
        let bar = StudyBar(share: r.ms / top, goal: goal > 0 && goal < top ? goal / top : nil, colour: colour)
        Group {
            if stacked {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 10) { number(rank); name(r); Spacer(minLength: 8); time(r) }
                    bar
                    if let d = r.days { days(d) }
                }
                .padding(.vertical, 6)
            } else {
                HStack(spacing: 14) {
                    number(rank)
                    name(r).frame(width: nameWidth, alignment: .leading)
                    bar
                    time(r).frame(width: timeWidth, alignment: .trailing)
                    Group { if let d = r.days { days(d) } else { Color.clear.frame(height: 1) } }.frame(width: daysWidth, alignment: .trailing)
                }
            }
        }
        .frame(minHeight: space.row)
        .accessibilityElement(children: .contain)
    }

    private func number(_ n: Int) -> some View {
        Text("\(n)").font(.nx(.subheadline)).monospacedDigit().foregroundStyle(Kit.faint).frame(minWidth: 18, alignment: .leading)
    }
    private func name(_ r: Line) -> some View {
        Text(r.m.name).font(.nx(.body, r.m.me ? .semibold : .regular)).foregroundStyle(Kit.ink).lineLimit(1).accessibilityIdentifier("friends-board-row")
    }
    private func time(_ r: Line) -> some View {
        Text(TimeLog.spentOrZero(r.ms / 1000)).font(.nx(.body)).monospacedDigit().foregroundStyle(Kit.ink).lineLimit(1).minimumScaleFactor(0.8)
            .accessibilityIdentifier("friends-board-time")
    }
    private func days(_ d: Int) -> some View {
        Text("\(d) days in a row").font(.nx(.footnote)).foregroundStyle(Kit.muted).lineLimit(1).accessibilityIdentifier("friends-days")
    }
}

/// A person's bar, with the group's goal as a mark across it.
private struct StudyBar: View {
    let share: Double
    let goal: Double?
    let colour: Color

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Kit.ink.opacity(0.07))
                if share > 0 { Capsule().fill(colour).frame(width: max(8, geo.size.width * min(1, share))) }
                if let goal { Rectangle().fill(Kit.muted).frame(width: 1.5, height: 16).offset(x: geo.size.width * goal) }
            }
        }
        .frame(height: 8)
        .accessibilityHidden(true)
    }
}
