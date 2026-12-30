import NexusCore
import SwiftUI

// "Working on" (Dec 22 2026, the laptop's desktop/src/screens/Stretches.tsx; his "in this week or this date to this date i wanna work on
// and do math ia … instead of having to add daily tasks for that"): one bar across the days in the Planner and the Calendar, a line on
// Today while it is on. One owner for every screen: `StretchBoard` reads and saves (the shared backend's `stretches`, `stretchSave`,
// `stretchRemove`, `stretchRead`), `StretchStrip` is the row over a week's columns, `StretchMonthRow` and `StretchRoom` the bars over a
// month's week, `StretchLines` the lines, `StretchEditor` the sheet. The fingers are StretchTouch.swift, the sums NexusCore Stretches.

/// The bars a screen shows, the one being dragged, and the one open in the editor. Each screen has its own.
@MainActor
@Observable
final class StretchBoard {
    struct Hold {
        var way: Stretches.Drag
        var row: Stretch?
        var at: String
        var over: String
        var moved: Bool
        var span: StretchSpan { Stretches.dragged(way, row?.span, at: at, over: over) }
    }
    struct Edit: Identifiable {
        let id = UUID()
        /// nil: a new one
        var row: Stretch?
        var span: StretchSpan
    }
    struct Put {
        var id: String
        var span: StretchSpan
    }

    /// As the folder has them.
    private(set) var base: [Stretch] = []
    var hold: Hold?
    /// A bar let go of stays where it was put until the folder has been read again.
    private var put: Put?
    var edit: Edit?
    /// The days of the new one in the editor: lit in the screen.
    var planned: StretchSpan?

    @ObservationIgnored private let grounds = NSHashTable<StretchTouchView>.weakObjects()
    @ObservationIgnored private var last: Task<Void, Never>?
    /// The days last read, and how many reads were asked for: the newest one is shown.
    @ObservationIgnored private var days: (from: String, to: String)?
    @ObservationIgnored private var reads = 0

    // MARK: what shows

    /// The bars as drawn: the held one where the finger has it.
    func rows(_ show: PlannerShow) -> [Stretch] {
        var id: String?
        var span: StretchSpan?
        if let h = hold, let r = h.row { id = r.id; span = h.span } else if let p = put { id = p.id; span = p.span }
        var out: [Stretch] = []
        for r in base where show.shows(r) {
            var r = r
            if r.id == id, let span { r.from = span.from; r.to = span.to }
            out.append(r)
        }
        return out
    }

    /// The bars where they were before a drag: the views that take the fingers stay put while a bar moves under one.
    func still(_ show: PlannerShow) -> [Stretch] { base.filter { show.shows($0) } }

    /// The days being dragged over, or in the editor of a new one.
    var mark: StretchSpan? {
        if let h = hold { return h.way == .new ? h.span : nil }
        guard let e = edit, e.row == nil else { return nil }
        return planned ?? e.span
    }

    // MARK: the fingers

    /// A row of days on the screen (StretchTouch).
    func ground(_ v: StretchTouchView) { if !grounds.contains(v) { grounds.add(v) } }

    /// The day under a point of the window: of the row it is in, else of the nearest one above or below.
    func day(at point: CGPoint) -> String? {
        var best: StretchTouchView?
        var far: CGFloat = .infinity
        for g in grounds.allObjects where g.window != nil && !g.days.isEmpty {
            let box: CGRect = g.convert(g.bounds, to: g.window)
            var off: CGFloat = 0
            if point.y < box.minY { off = box.minY - point.y } else if point.y > box.maxY { off = point.y - box.maxY }
            if off < far { far = off; best = g }
        }
        guard let best else { return nil }
        return best.day(best.convert(point, from: best.window).x)
    }

    func begin(_ way: Stretches.Drag, _ row: Stretch?, at day: String) {
        hold = Hold(way: way, row: row, at: day, over: day, moved: false)
    }

    func over(_ point: CGPoint) {
        guard var h = hold, let day = day(at: point), day != h.over else { return }
        h.over = day
        h.moved = true
        hold = h
        UISelectionFeedbackGenerator().selectionChanged()
    }

    /// Let go: a new one opens in the editor with its days; a moved bar is saved; a bar held and not moved opens.
    func letGo(_ store: NexusStore) {
        guard let h = hold else { return }
        hold = nil
        let span: StretchSpan = h.span
        guard let row = h.row else { start(span); return }
        if !h.moved { open(row); return }
        if span == row.span { return }
        put = Put(id: row.id, span: span)
        save([("id", .string(row.id)), ("from", .string(span.from)), ("to", .string(span.to))], store)
    }

    func open(_ row: Stretch) { planned = nil; edit = Edit(row: row, span: row.span) }

    /// The editor for a new one.
    func start(_ span: StretchSpan) { planned = nil; edit = Edit(row: nil, span: span) }
    func start(from day: String) { start(Stretches.fresh(from: day)) }

    // MARK: reading and saving

    /// The bars touching these days, read off the main thread. The newest read counts, cancelled or not: a read dropped because its
    /// view's task was cancelled left the bars as they were before an Undo (StretchPhoneTests, Dec 24).
    func load(_ store: NexusStore, from: String, to: String) async {
        days = (from, to)
        reads += 1
        let mine = reads
        guard store.snapshot.isDataFolder else { base = []; return }
        // it tells the backend what this app and sync write, so a bar's class and what is due there are today's
        _ = DayLibrary.shared
        let folder = store.folder
        let args: [(String, JSONValue)] = [("from", .string(from)), ("to", .string(to))]
        let v: JSONValue? = try? await Task.detached(priority: .userInitiated) { () throws -> JSONValue in
            try SharedBackend.shared.call("stretches", args, folder: folder)
        }.value
        if mine != reads { return }
        base = v.map { Stretches.rows($0) } ?? []
        put = nil
    }

    /// The same days again, once an Undo has put a bar back.
    private func again(_ store: NexusStore) {
        guard let days else { return }
        Task { await load(store, from: days.from, to: days.to) }
    }

    /// A change, after the ones before it.
    func save(_ args: [(String, JSONValue)], _ store: NexusStore) { send("stretchSave", args, store) }
    func remove(_ id: String, _ store: NexusStore) { send("stretchRemove", [("id", .string(id))], store) }

    private func send(_ cmd: String, _ args: [(String, JSONValue)], _ store: NexusStore) {
        let before = last
        // the bar moves at once and the write may wait for the backend: an Undo still up is the change before's
        if store.toast?.action != nil { store.toast = nil }
        last = Task {
            await before?.value
            let done: Bool = await Self.write(cmd, args, store, undone: { [weak self] in self?.again(store) })
            if !done { put = nil }
        }
    }

    /// One command, with what it did and Undo on the bar (Actions' own, `actionUndo`, which puts the file's line back as it was).
    static func write(_ cmd: String, _ args: [(String, JSONValue)], _ store: NexusStore, undone: @escaping @MainActor () -> Void = {}) async -> Bool {
        if let why = store.snapshot.readOnlyReason { store.toast = .init(message: why); return false }
        let folder = store.folder
        do {
            let r: JSONValue = try await Task.detached(priority: .userInitiated) { () throws -> JSONValue in
                try SharedBackend.shared.call(cmd, args, folder: folder)
            }.value
            store.reload()
            store.didWrite(touched: [Stretches.file, NexusStore.actionsFile])
            store.offerUndo(r, after: undone)
            return true
        } catch {
            store.toast = .init(message: (error as? SharedBackend.Failure)?.description ?? error.localizedDescription)
            return false
        }
    }

    /// What words say (`stretchRead`). `place`: the class or project picked by hand (null for none), else found from the words.
    static func read(_ text: String, place: JSONValue?, _ store: NexusStore) async -> StretchRead? {
        let folder = store.folder
        var args: [(String, JSONValue)] = [("text", .string(text))]
        if let place { args.append(("ws", place)) }
        let sent = args
        let v: JSONValue? = try? await Task.detached(priority: .userInitiated) { () throws -> JSONValue in
            try SharedBackend.shared.call("stretchRead", sent, folder: folder)
        }.value
        return v.map { StretchRead($0) }
    }

    /// A typed line that plans days ("work on math ia next week"), read for the capture boxes; nil for any other.
    static func line(_ text: String, _ store: NexusStore) async -> StretchLine? {
        guard store.snapshot.isDataFolder, text.count >= 5 else { return nil }
        let folder = store.folder
        let v: JSONValue? = try? await Task.detached(priority: .userInitiated) { () throws -> JSONValue in
            try SharedBackend.shared.call("captureAim", [("text", .string(text))], folder: folder)
        }.value
        return StretchLine(aim: v)
    }

    /// Plans what a capture line said; its class or project is found from its words, as the laptop's capture does.
    static func plan(_ line: StretchLine, _ store: NexusStore) async -> Bool {
        await write("stretchSave", [("title", .string(line.title)), ("from", .string(line.span.from)), ("to", .string(line.span.to))], store)
    }
}

/// Reads a screen's bars, again whenever the folder does (an edit, an Undo, sync), and has their editor.
private struct StretchHost: ViewModifier {
    @Environment(NexusStore.self) private var store
    let board: StretchBoard
    let from: String
    let to: String

    private var key: String { "\(from) \(to) \(store.today) \(store.folder.path) \(store.snapshot.loadedAt.timeIntervalSince1970)" }

    func body(content: Content) -> some View {
        content
            .task(id: key) { await board.load(store, from: from, to: to) }
            .sheet(item: Binding(get: { board.edit }, set: { board.edit = $0 })) { e in StretchEditor(board: board, start: e) }
    }
}

extension View {
    func stretchHost(_ board: StretchBoard, from: String, to: String) -> some View { modifier(StretchHost(board: board, from: from, to: to)) }
}

// MARK: the bars

/// The sizes of the bars where they are drawn.
struct StretchLook: Equatable {
    var bar: CGFloat
    var gap: CGFloat
    var font: CGFloat
    var inset: CGFloat
    var radius: CGFloat
    /// Its ends can be dragged.
    var grips = true
    /// Round at both ends though it goes on past the days shown (one day alone).
    var whole = false

    /// Over a week's columns.
    static let strip = StretchLook(bar: 28, gap: 4, font: 12.5, inset: 4, radius: 8)
    /// The iPhone's seven narrow columns.
    static let slim = StretchLook(bar: 24, gap: 4, font: 11, inset: 1.5, radius: 6)
    /// The iPhone's Day, and its 3 days.
    static let day = StretchLook(bar: 27, gap: 3, font: 13, inset: 3, radius: 7, whole: true)
    static let days = StretchLook(bar: 27, gap: 3, font: 13, inset: 3, radius: 7)
    /// In a month's week.
    static let month = StretchLook(bar: 20, gap: 3, font: 11.5, inset: 4, radius: 6)
    /// In the iPhone's month.
    static let thin = StretchLook(bar: 14, gap: 3, font: 9, inset: 2, radius: 4, grips: false)

    func room(_ depth: Int) -> CGFloat { CGFloat(depth) * (bar + gap) }
}

/// One bar, drawn: its name and how it stands, flat at an end that goes on past the days shown, a grip at an end that doesn't.
private struct StretchFace: View {
    @Environment(NexusStore.self) private var store
    let row: Stretch
    let cutFrom: Bool
    let cutTo: Bool
    let held: Bool
    let over: Bool
    let look: StretchLook
    let width: CGFloat
    /// Room its words leave at the end, for the "+3" that stands there.
    var tail: CGFloat = 0

    private var shape: UnevenRoundedRectangle {
        let a: CGFloat = cutFrom && !look.whole ? 0 : look.radius
        let b: CGFloat = cutTo && !look.whole ? 0 : look.radius
        return UnevenRoundedRectangle(topLeadingRadius: a, bottomLeadingRadius: a, bottomTrailingRadius: b, topTrailingRadius: b, style: .continuous)
    }

    private var note: String? {
        if held { return Stretches.words(row.span) }
        return cutTo ? "until \(Stretches.day(row.to))" : nil
    }

    private var side: CGFloat { look.grips ? 10 : 3 }

    var body: some View {
        let color: Color = row.place == nil ? Theme.accent : store.color(workstream: row.place?.id)
        words
            .font(.nx(size: look.font))
            .foregroundStyle(Kit.ink)
            .padding(.leading, side).padding(.trailing, side + tail)
            .frame(width: width, height: look.bar, alignment: .leading)
            .background { shape.fill(color.opacity(row.done ? 0.10 : 0.24)) }
            .background { shape.fill(Kit.page) }
            .overlay(alignment: .leading) { if look.grips && !cutFrom { grip(color) } }
            .overlay(alignment: .trailing) { if look.grips && !cutTo { grip(color) } }
            .clipShape(shape)
            .opacity(row.done || over ? 0.65 : 1)
            .shadow(color: .black.opacity(held ? 0.18 : 0), radius: 6, y: 2)
    }

    private func grip(_ color: Color) -> some View {
        Capsule().fill(color.opacity(0.7)).frame(width: 2.5, height: look.bar - 12).padding(.horizontal, 3)
    }

    @ViewBuilder
    private var words: some View {
        if look.grips {
            HStack(spacing: 5) {
                if row.done { Image(systemName: "checkmark").font(.system(size: look.font - 2, weight: .bold)) }
                if held && width < 130 {
                    Text(note ?? "").fontWeight(.medium).lineLimit(1).minimumScaleFactor(0.6)
                } else {
                    Text(row.title).fontWeight(.semibold).lineLimit(1)
                    if let note, width - tail >= 130 { Text(note).lineLimit(1).fixedSize().foregroundStyle(Kit.muted) }
                }
            }
        } else {
            // the iPhone's month: the name when it fits, else the colour alone
            ViewThatFits(in: .horizontal) {
                Text(row.title).fontWeight(.semibold).lineLimit(1).fixedSize()
                Color.clear.frame(width: 1, height: 1)
            }
        }
    }
}

/// The bars over a row of days: drawn where they are now, with the views that take the fingers where they were when a drag began.
private struct StretchBars: View {
    let board: StretchBoard
    let days: [String]
    let today: String
    let show: PlannerShow
    let look: StretchLook
    let width: CGFloat
    var gap: CGFloat = 0
    var top: CGFloat = 0
    /// Only this many lanes; a bar held is drawn whichever lane it comes to.
    var most: Int?
    var tail: CGFloat = 0

    private var from: String { days.first ?? "" }
    private var to: String { days.last ?? "" }

    var body: some View {
        let drawn: [Stretches.Laned] = Stretches.lanes(board.rows(show), from: from, to: to)
        let still: [Stretches.Laned] = Stretches.lanes(board.still(show), from: from, to: to)
        ZStack(alignment: .topLeading) {
            ForEach(drawn.filter { shows($0) || board.hold?.row?.id == $0.id }) { b in face(b) }
            ForEach(still.filter { shows($0) }) { b in touch(b, still) }
        }
    }

    private func shows(_ b: Stretches.Laned) -> Bool { b.lane < most ?? .max }

    /// Where a bar is in the row.
    private func box(_ b: Stretches.Laned) -> CGRect {
        let each: CGFloat = (width + gap) / CGFloat(max(1, days.count))
        let cols: ClosedRange<Int> = Stretches.columns(b.row, from: from, count: days.count)
        let insetFrom: CGFloat = b.row.from < from && !look.whole ? 0 : look.inset
        let insetTo: CGFloat = b.row.to > to && !look.whole ? 0 : look.inset
        let left: CGFloat = CGFloat(cols.lowerBound) * each + insetFrom
        let right: CGFloat = CGFloat(cols.upperBound + 1) * each - gap - insetTo
        let y: CGFloat = top + CGFloat(min(b.lane, (most ?? .max) - 1)) * (look.bar + look.gap)
        return CGRect(x: left, y: y, width: max(8, right - left), height: look.bar)
    }

    private func face(_ b: Stretches.Laned) -> some View {
        let r: CGRect = box(b)
        let held: Bool = board.hold?.row?.id == b.id
        let ends: Bool = tail > 0 && b.lane == (most ?? 0) - 1 && b.row.to >= to
        return StretchFace(row: b.row, cutFrom: b.row.from < from, cutTo: b.row.to > to, held: held, over: b.row.to < today, look: look, width: r.width, tail: ends ? tail : 0)
            .offset(x: r.minX, y: r.minY)
            .zIndex(held ? 1 : 0)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    /// About 40 points at each end that can be dragged: some of it past the end, unless another bar starts there.
    private func touch(_ b: Stretches.Laned, _ all: [Stretches.Laned]) -> some View {
        let r: CGRect = box(b)
        let before: Bool = all.contains { $0.lane == b.lane && Days.add($0.row.to, 1) == b.row.from }
        let after: Bool = all.contains { $0.lane == b.lane && Days.add(b.row.to, 1) == $0.row.from }
        let inside: CGFloat = min(26, r.width / 3)
        let canFrom: Bool = look.grips && b.row.from >= from
        let canTo: Bool = look.grips && b.row.to <= to
        let outFrom: CGFloat = canFrom && !before ? 14 : 0
        let outTo: CGFloat = canTo && !after ? 14 : 0
        let up: CGFloat = b.lane == 0 && top > 0 ? 4 : look.gap / 2
        let down: CGFloat = look.gap / 2 + 2
        return StretchTouch(board: board, row: b.row, gripFrom: canFrom ? inside + outFrom : 0, gripTo: canTo ? inside + outTo : 0)
            .frame(width: r.width + outFrom + outTo, height: r.height + up + down)
            .offset(x: r.minX - outFrom, y: r.minY - up)
    }
}

/// The row over a week's columns, one column a day. Tap an empty day for a new one from it to the end of its week; hold and drag
/// across days for those.
struct StretchStrip: View {
    let board: StretchBoard
    let days: [String]
    let today: String
    var show = PlannerShow()
    var look: StretchLook = .strip
    /// The lines between the days and today's wash (off where the screen has its own).
    var ruled = true
    /// In a lane of the Planner: the cards come right under the bars.
    var laned = false
    /// The iPhone's rows over the hours: the bars alone with no room round them, this many lanes, `tail` left free at the last one's end.
    var most: Int?
    var tail: CGFloat = 0

    var body: some View {
        let from: String = days.first ?? "", to: String = days.last ?? ""
        let depth: Int = Stretches.depth(Stretches.lanes(board.rows(show), from: from, to: to))
        // a little room is left under the bars, to plan a new one
        let under: CGFloat = laned ? 2 : depth > 0 ? 16 : 6
        let top: CGFloat = most == nil ? 4 : 0
        let height: CGFloat = most.map { look.room($0) } ?? (top + look.room(max(1, depth)) + under)
        GeometryReader { g in
            ZStack(alignment: .topLeading) {
                HStack(spacing: 0) { ForEach(days, id: \.self) { d in column(d) } }
                StretchTouch(board: board, days: days, spoken: "Plan what you will work on", tapDay: { day in board.start(from: day) })
                if depth == 0 { hint.frame(width: g.size.width, height: height, alignment: .leading) }
                StretchBars(board: board, days: days, today: today, show: show, look: look, width: g.size.width, top: top, most: most, tail: tail)
            }
        }
        .frame(height: height)
    }

    private func wash(_ day: String) -> Color {
        if let m = board.mark, m.holds(day) { return Theme.accent.opacity(0.18) }
        return ruled && day == today ? Kit.accentWash.opacity(0.7) : Color.clear
    }

    private func column(_ day: String) -> some View {
        Rectangle().fill(wash(day))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay(alignment: .leading) {
                if ruled && day != days.first { Rectangle().fill(Kit.ink.opacity(0.05)).frame(width: 1) }
            }
    }

    private var hint: some View {
        Text(board.mark.map { Stretches.words($0) } ?? "Hold and drag across the days you want to work on something")
            .font(.nx(size: 12)).foregroundStyle(Kit.faint)
            .lineLimit(1).minimumScaleFactor(0.7)
            .padding(.horizontal, 8)
            .allowsHitTesting(false)
            .accessibilityIdentifier("stretch-hint")
    }
}

/// "+": the editor for a new one from today.
struct StretchAdd: View {
    let board: StretchBoard
    let today: String

    var body: some View {
        Button { board.start(from: today) } label: {
            Image(systemName: "plus").font(.system(size: 13, weight: .medium)).foregroundStyle(Kit.muted)
                .frame(width: 30, height: 30).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Work on something over some days")
        .accessibilityIdentifier("stretch-add")
    }
}

/// The same as a row of a menu.
struct StretchAddItem: View {
    let board: StretchBoard
    let today: String

    var body: some View {
        Button { board.start(from: today) } label: { Label("Work on something over some days", systemImage: "plus") }
            .accessibilityIdentifier("stretch-add-item")
    }
}

// MARK: a month

/// Where the room for the bars is in a month's cell, so the bars over the row stand in it. (NexusCore has an `Anchor` of its own.)
struct StretchRoomKey: PreferenceKey {
    static var defaultValue: SwiftUI.Anchor<CGRect>? { nil }
    static func reduce(value: inout SwiftUI.Anchor<CGRect>?, nextValue: () -> SwiftUI.Anchor<CGRect>?) { if value == nil { value = nextValue() } }
}

/// The room a month's cell keeps for its week's bars: the same in all seven.
struct StretchRoom: View {
    let board: StretchBoard
    /// The seven days of the cell's row.
    let week: [String]
    var show = PlannerShow()
    let look: StretchLook
    /// Only this many lines (the iPhone's month, whose weeks have a set height).
    var most: Int?

    var body: some View {
        let depth: Int = min(Self.depth(board, week, show), most ?? .max)
        if depth > 0 {
            Color.clear.frame(height: look.room(depth) - look.gap)
                .frame(maxWidth: .infinity)
                .anchorPreference(key: StretchRoomKey.self, value: .bounds) { $0 }
        }
    }

    /// The classes and projects with a bar over these days (PlannerShow's keys), in the bars' order.
    static func places(_ board: StretchBoard, _ days: [String], _ show: PlannerShow) -> [String] {
        var out: [String] = []
        for r in Stretches.lanes(board.rows(show), from: days.first ?? "", to: days.last ?? "") {
            let k = PlannerShow.key(r.row.place?.id)
            if !out.contains(k) { out.append(k) }
        }
        return out
    }

    static func depth(_ board: StretchBoard, _ week: [String], _ show: PlannerShow = PlannerShow()) -> Int {
        Stretches.depth(Stretches.lanes(board.rows(show), from: week.first ?? "", to: week.last ?? ""))
    }
}

/// A month's day while days are dragged over or being planned: it is lit.
struct StretchMark: View {
    let board: StretchBoard
    let day: String
    var body: some View {
        let on: Bool = board.mark?.holds(day) ?? false
        Rectangle().fill(on ? Theme.accent.opacity(0.18) : Color.clear).allowsHitTesting(false)
    }
}

/// A month's week with its bars over it, so they run across the cells. `tapDay`: the days take taps and holds here (hold and drag
/// plans); without it only the bars do, and what is in the cells keeps its own.
struct StretchWeek: ViewModifier {
    let board: StretchBoard?
    let week: [String]
    let today: String
    var show = PlannerShow()
    let look: StretchLook
    var gap: CGFloat = 0
    /// Only this many lines of bars, and how many bars that leaves out, said at the end of the last one.
    var most: Int?
    var more = 0
    var tapDay: ((String) -> Void)?

    func body(content: Content) -> some View {
        content.overlayPreferenceValue(StretchRoomKey.self) { anchor in
            if let board {
                GeometryReader { g in bars(board, g.size.width, anchor.map { g[$0].minY } ?? 0) }
            }
        }
    }

    private func bars(_ board: StretchBoard, _ width: CGFloat, _ top: CGFloat) -> some View {
        ZStack(alignment: .topLeading) {
            StretchTouch(board: board, days: week, gap: gap, listens: tapDay != nil, claims: false, tapDay: tapDay)
                .allowsHitTesting(tapDay != nil)
            // (with no line in all there is nowhere for a bar: the "+3" stands alone)
            if most != 0 {
                StretchBars(board: board, days: week, today: today, show: show, look: look, width: width, gap: gap, top: top, most: most, tail: more > 0 ? 20 : 0)
            }
            if more > 0, let most, most > 0 {
                Text("+\(more)").font(.system(size: 10, weight: .semibold)).foregroundStyle(Kit.ink)
                    .frame(width: 20, height: look.bar)
                    .offset(x: width - 20, y: top + CGFloat(most - 1) * (look.bar + look.gap))
                    .allowsHitTesting(false)
                    .accessibilityLabel("\(more) more you are working on")
                    .accessibilityIdentifier("cal-month-more")
            }
        }
    }
}

// MARK: the lines

/// What is on, a line each: its name, how far in it is, what is due there next; Done, and (once it is over) more days.
struct StretchLines: View {
    @Environment(NexusStore.self) private var store
    let board: StretchBoard
    let rows: [Stretch]
    let today: String
    /// rows on the page under the day (Today), rather than on a surface
    var open = false
    /// under Also today, whose button names it
    var bare = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if bare {
                EmptyView()
            } else if open {
                SectionHead(title: "Working on").padding(.bottom, 8)
                Rectangle().fill(Kit.line).frame(height: 1)
            } else {
                Text("Working on").font(.nx(.subheadline, .medium)).foregroundStyle(Kit.muted).padding(.bottom, 4)
            }
            ForEach(rows) { r in
                if r.id != rows.first?.id { Rectangle().fill(Kit.line).frame(height: 1) }
                line(r)
            }
        }
        .padding(.horizontal, open || bare ? 0 : 16).padding(.vertical, open || bare ? 0 : 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .kitSurface(open || bare ? .clear : Kit.rests)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("working-on")
    }

    private func line(_ r: Stretch) -> some View {
        let over: Bool = r.state(today: today) == .over
        return HStack(alignment: .center, spacing: 10) {
            SubjectDot(color: r.place == nil ? Theme.accent : store.color(workstream: r.place?.id))
            VStack(alignment: .leading, spacing: 2) {
                Button { if let p = r.place { Self.go(p.id) } else { board.open(r) } } label: {
                    Text(r.title).font(.nx(.body, .semibold)).foregroundStyle(r.done ? Kit.faint : Kit.ink)
                        .lineLimit(2).multilineTextAlignment(.leading).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("working-on-open")
                Text(Stretches.standing(r, today: today)).font(.nx(.subheadline)).foregroundStyle(Kit.muted)
                    .accessibilityIdentifier("working-on-when")
                if let n = r.next, !over, !r.done {
                    Text("\(n.title), due \(Days.label(n.due))").font(.nx(.footnote))
                        .foregroundStyle(n.due <= r.to ? Theme.soon : Kit.faint).lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            Button(over && !r.done ? "More days" : "Change") { board.open(r) }
                .buttonStyle(KitButtonStyle(kind: .plain, small: true))
                .accessibilityIdentifier("working-on-change")
            if !r.done {
                Button("Done") { board.save([("id", .string(r.id)), ("done", .bool(true))], store) }
                    .buttonStyle(KitButtonStyle(kind: .tone, small: true))
                    .accessibilityIdentifier("working-on-done")
            }
        }
        .padding(.vertical, 8)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("working-on-row")
    }

    /// Opens its class or project.
    static func go(_ place: String) { WindowRouter.shared.link = URL(string: "nexus://subject/\(place)") }
}

// MARK: the editor

/// Plan one, or change one: what (its class or project is found from the words), and its days. A new one waits for Plan it; a change
/// is kept as it is made, with Undo.
struct StretchEditor: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let board: StretchBoard
    let start: StretchBoard.Edit

    @State private var title: String
    @State private var place: String?
    /// The place chosen by hand (or kept): the words don't move it any more.
    @State private var picked: Bool
    @State private var span: StretchSpan
    /// The days picked by hand since the words last changed: they stand, whatever days the words hold.
    @State private var byHand = false
    @State private var next: Stretch.Next?
    /// The name as it was last kept.
    @State private var kept: String
    @State private var said: String?
    @State private var busy = false
    @FocusState private var typing: Bool

    init(board: StretchBoard, start: StretchBoard.Edit) {
        self.board = board
        self.start = start
        _title = State(initialValue: start.row?.title ?? "")
        _place = State(initialValue: start.row?.place?.id)
        _picked = State(initialValue: start.row != nil)
        _span = State(initialValue: start.span)
        _next = State(initialValue: start.row?.next)
        _kept = State(initialValue: start.row?.title ?? "")
    }

    private var id: String? { start.row?.id }
    /// The one being changed as the folder has it now (nil once it is out of the days shown).
    private var now: Stretch? { board.base.first { $0.id == id } }
    private var isDone: Bool { now?.done ?? start.row?.done ?? false }
    private var words: String { title.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var placeArg: JSONValue? {
        guard picked else { return nil }
        return place.map { JSONValue.string($0) } ?? JSONValue.null
    }

    var body: some View {
        NavigationStack {
            page
            .background(Kit.page)
            .modifier(SheetUndoBar())
            .navigationTitle("Working on")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(id == nil ? "Cancel" : "Close") { dismiss() }.accessibilityIdentifier("stretch-close")
                }
                if id == nil {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Plan it") { plan() }.disabled(busy).accessibilityIdentifier("stretch-plan")
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .task(id: "\(title)|\(place ?? "")|\(picked)") { await readWords() }
        .onAppear { if id == nil { typing = true } }
        .onDisappear { rename(); board.planned = nil }
        .onChange(of: title) { byHand = false; said = nil }
        .onChange(of: typing) { _, on in if !on { rename() } }
        .onChange(of: span) { if id == nil { board.planned = span } }
        // an Undo, or the other device, changed it while it is open
        .onChange(of: now) { _, r in if let r { take(r) } }
    }

    // MARK: its parts

    private var page: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                TextField("What will you work on?", text: $title)
                    .textFieldStyle(.kit)
                    .font(.nx(.body, .medium))
                    .focused($typing)
                    .submitLabel(.done)
                    .onSubmit { enter() }
                    .accessibilityIdentifier("stretch-title")
                placeMenu
                daysRow
                if id == nil { quick }
                if let next { due(next) }
                if let said { Text(said).font(.nx(.footnote)).foregroundStyle(Theme.soon) }
                if id != nil { foot }
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var placeMenu: some View {
        Menu {
            Picker("Class or project", selection: Binding(get: { place }, set: { pick($0) })) {
                Text("No class or project").tag(String?.none)
                ForEach(store.snapshot.groups) { g in
                    Section(g.label) {
                        ForEach(store.snapshot.workstreams(in: g).filter { !$0.finished || $0.id == place }) { w in
                            Text(w.name).tag(Optional(w.id))
                        }
                    }
                }
            }
        } label: {
            HStack(spacing: 8) {
                if place != nil { SubjectDot(color: store.color(workstream: place)) }
                Text(store.workstream(place)?.name ?? "No class or project").lineLimit(1)
                Image(systemName: "chevron.up.chevron.down").imageScale(.small).foregroundStyle(Kit.faint)
            }
        }
        .buttonStyle(KitButtonStyle(kind: .tone, small: true))
        .accessibilityLabel(store.workstream(place)?.name ?? "No class or project")
        .accessibilityIdentifier("stretch-place")
    }

    private var daysRow: some View {
        let first: Date = Days.date(span.from) ?? Date()
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                DatePicker("From", selection: Binding(get: { first }, set: { setDays(Stretches.startingOn(Days.iso($0), span)) }), displayedComponents: .date)
                    .labelsHidden().accessibilityIdentifier("stretch-from")
                Text("to").foregroundStyle(Kit.muted)
                DatePicker("To", selection: Binding(get: { Days.date(span.to) ?? first }, set: { setDays(StretchSpan(from: span.from, to: Days.iso($0))) }),
                           in: first..., displayedComponents: .date)
                    .labelsHidden().accessibilityIdentifier("stretch-to")
            }
            Text(Stretches.count(span)).font(.nx(.footnote)).foregroundStyle(Kit.muted)
                .accessibilityIdentifier("stretch-count")
        }
    }

    private var quick: some View {
        FlowRow(spacing: 6) {
            ForEach(Stretches.quick(today: store.today)) { q in
                Button(q.name) { setDays(q.span) }
                    .buttonStyle(KitButtonStyle(kind: q.span == span ? .tone : .plain, small: true))
                    .accessibilityAddTraits(q.span == span ? .isSelected : [])
            }
        }
    }

    private func due(_ n: Stretch.Next) -> some View {
        let d = Stretches.due(n, ending: span.to)
        return HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: "flag").imageScale(.small)
            Text(d.words)
        }
        .font(.nx(.footnote)).foregroundStyle(d.soon ? Theme.soon : Kit.muted)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(d.words)
        .accessibilityIdentifier("stretch-due")
    }

    private var foot: some View {
        HStack(spacing: 8) {
            Button { set([("done", .bool(!isDone))]); dismiss() } label: { Label(isDone ? "Not done" : "Done", systemImage: "checkmark") }
                .buttonStyle(KitButtonStyle(kind: .tone, small: true))
                .accessibilityIdentifier("stretch-done")
            if let w = store.workstream(place) {
                Button("Open \(w.name)") { dismiss(); StretchLines.go(w.id) }
                    .lineLimit(1)
                    .buttonStyle(KitButtonStyle(kind: .plain, small: true))
                    .accessibilityIdentifier("stretch-open")
            }
            Spacer(minLength: 4)
            Button { takeOff() } label: { Image(systemName: "trash").frame(width: 32, height: 32).contentShape(Rectangle()) }
                .buttonStyle(.plain).foregroundStyle(Theme.late)
                .accessibilityLabel("Take it off")
                .accessibilityIdentifier("stretch-remove")
        }
    }

    // MARK: what it does

    private func set(_ args: [(String, JSONValue)]) {
        guard let id else { return }
        board.save([("id", JSONValue.string(id))] + args, store)
    }

    private func pick(_ to: String?) {
        guard to != place else { return }
        picked = true
        place = to
        set([("ws", to.map { JSONValue.string($0) } ?? JSONValue.null)])
    }

    private func setDays(_ s: StretchSpan) {
        guard s != span, s.from <= s.to else { return }
        byHand = true
        span = s
        set([("from", .string(s.from)), ("to", .string(s.to))])
    }

    private func rename() {
        guard id != nil, !words.isEmpty, words != kept else { return }
        kept = words
        set([("title", .string(words))])
    }

    private func takeOff() {
        guard let id else { return }
        // the name goes with it: nothing to keep as this closes
        kept = words
        dismiss()
        board.remove(id, store)
    }

    private func take(_ r: Stretch) {
        span = r.span
        place = r.place?.id
        next = r.next
        if !typing { title = r.title; kept = r.title }
    }

    /// The words read as he types: the class or project they name, and any days in them ("math ia 28 dec to 5 jan").
    private func readWords() async {
        if let row = start.row, place == row.place?.id { return }
        try? await Task.sleep(for: .milliseconds(160))
        if Task.isCancelled { return }
        guard let r = await StretchBoard.read(title, place: placeArg, store), !Task.isCancelled else { return }
        if !picked { place = r.place?.id }
        if id == nil, !byHand, let s = r.span { span = s }
        next = r.next
    }

    private func enter() {
        if id == nil { plan() } else { rename(); dismiss() }
    }

    /// The words are read once more, so Plan it right after typing keeps their days and place too.
    private func plan() {
        guard !busy else { return }
        guard !words.isEmpty || place != nil else { said = "What will you work on?"; return }
        busy = true
        Task {
            let r: StretchRead? = words.isEmpty ? nil : await StretchBoard.read(title, place: placeArg, store)
            var days: StretchSpan = span
            if !byHand, let s = r?.span { days = s }
            let to: String? = r == nil ? place : r?.place?.id
            var name: String = words
            if let t = r?.title, !t.isEmpty { name = t }
            let args: [(String, JSONValue)] = [("title", .string(name)), ("ws", to.map { JSONValue.string($0) } ?? JSONValue.null),
                                               ("from", .string(days.from)), ("to", .string(days.to))]
            let done: Bool = await StretchBoard.write("stretchSave", args, store)
            busy = false
            if done { dismiss() }
        }
    }
}
