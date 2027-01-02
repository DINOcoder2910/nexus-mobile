import SwiftUI
import NexusCore

/// A task's words and its chips (Dec 27 2026): on one line where both fit, else the chips under the words. One layout that measures
/// them once, not ViewThatFits, which would build every chip and its menu twice for each row of a long list.
private struct WordsThenChips: Layout {
    /// between the two lines
    var gap: CGFloat
    /// how much wider than the words the chips' own line may be
    var spill: CGFloat = 0
    private static let between: CGFloat = 12

    /// each one's size on a line of its own
    func makeCache(subviews: Subviews) -> [CGSize] { subviews.map { $0.sizeThatFits(.unspecified) } }

    private func oneLine(_ own: [CGSize], _ width: CGFloat?) -> Bool {
        guard own.count > 1, let width else { return true }
        return own[0].width + Self.between + own[1].width <= width + 0.5
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache own: inout [CGSize]) -> CGSize {
        guard let words = own.first else { return .zero }
        let line = CGSize(width: own.count > 1 ? words.width + Self.between + own[1].width : words.width, height: own.map(\.height).max() ?? 0)
        if oneLine(own, proposal.width), line.width <= (proposal.width ?? .infinity) { return line }
        let width: CGFloat = proposal.width ?? line.width
        let w = subviews[0].sizeThatFits(ProposedViewSize(width: width, height: nil))
        guard own.count > 1 else { return w }
        let c = subviews[1].sizeThatFits(ProposedViewSize(width: width + spill, height: nil))
        return CGSize(width: width, height: w.height + gap + c.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache own: inout [CGSize]) {
        guard !own.isEmpty else { return }
        if own.count > 1, oneLine(own, bounds.width) {
            let mid = bounds.midY
            subviews[0].place(at: CGPoint(x: bounds.minX, y: mid), anchor: .leading, proposal: ProposedViewSize(own[0]))
            subviews[1].place(at: CGPoint(x: bounds.minX + own[0].width + Self.between, y: mid), anchor: .leading, proposal: ProposedViewSize(own[1]))
            return
        }
        let wide = ProposedViewSize(width: bounds.width, height: nil)
        subviews[0].place(at: bounds.origin, proposal: wide)
        guard own.count > 1 else { return }
        let y = bounds.minY + subviews[0].sizeThatFits(wide).height + gap
        subviews[1].place(at: CGPoint(x: bounds.minX, y: y), proposal: ProposedViewSize(width: bounds.width + spill, height: nil))
    }
}

/// The one way Nexus shows a task (his ask Dec 19 2026, "one task row, everywhere"; the laptop's twin is nexus
/// `desktop/src/parts/TaskLine/TaskLine.tsx`). Today, Tasks (list and cards), the Planner, a subject, the drawer, search and
/// Look-alikes all draw this row, so a fix or a new way to act on a task reaches every list at once.
///   - the ring, in its subject's colour: done (Undo on the bar)
///   - the words: a tap opens the task where he chose (Open as, TaskOpen.swift: beside the screen, in the list, over the page,
///     full screen); in the list it opens under this row
///   - facts are chips, each its own small picker: subject (Move to), day, length, deadline, waiting; "3/5" opens the steps
///   - swipe right: done; swipe left: ⋯ (Open, Rename, Waiting on, Park, Move to, Delete with Undo); a long press has the same
///   - with a pointer, on hover: the timer, add a step, ⋯
///   - on the iPad the chips stand right after the words where both fit; else, and on the iPhone, under them
///   - sizes: row (Today, Tasks' list, a subject), card (Tasks' cards), lane (a Planner day)
///   - `calm` (the redrawn screens, Dec 28 2026): the words, the one fact (NexusCore TaskFact), and where and how long quietly, each
///     in its own column in a wide list, else on one line under the words; the rest is in its menu and in the opened task
struct TaskRow: View {
    enum Size { case row, card, lane }
    enum Swipes { case drag, none }
    /// a chip of the place's own before the rest (a slipped task's "was due thu")
    struct Note { var text: String; var tone: Color = Kit.faint }

    /// The calm row (the laptop's `cols`).
    struct Calm {
        /// the list says the day already; the wait is what the list is about
        var byDay = false
        var waits = false
        /// the list has room for columns (`Calm.columns`); else, and on the iPhone, the fact stands under the words
        var wide = false
        /// a wide list has a column of times before the rings (Today)
        var timed = false
        /// it is the one open beside the list
        var picked = false
        /// the air at its sides, where not the column's own (`space.colPad`)
        var inset: CGFloat? = nil
        /// under the words no more than two things: its time or its fact, and where (the iPhone's Today)
        var short = false
        /// where it lives under its words, and its fact (else how long) at the right (the iPhone's Tasks)
        var ends = false
        /// before it opens: its list takes the opened task (NexusStore.takeTaskColumn)
        var opening: (() -> Void)? = nil

        /// from this width of list on
        static let columns: CGFloat = 700
        /// how wide the column of times is
        static let times: CGFloat = 88
    }
    /// When a calm row is on today: before its ring in a wide list, else the first of the words under it. `take`: Claude suggests it,
    /// and this gives it that time.
    struct When { var text: String; var take: (() -> Void)? = nil }

    @Environment(NexusStore.self) private var store
    @Environment(\.space) private var space
    @Environment(\.dynamicTypeSize) private var type
    /// the calm columns grow with the text
    @ScaledMetric(relativeTo: .footnote) private var unit: CGFloat = 1
    let task: NexusTask
    var calm: Calm? = nil
    var when: When? = nil
    /// The day the row is shown on (Today, a Planner day): its time shows, a repeat is ticked for it, the menu can take it off it.
    var day: String? = nil
    var showWorkstream = true
    var showCrumb = true
    /// its time on `day` as a chip (Today shows it at the right instead)
    var showTime = true
    /// smaller words (a search hit, a calendar day, a subtask in a tree)
    var compact = false
    var size: Size = .row
    /// instead of opening the task where he chose, and of the ring's own tick: the drawer opens the task in itself and keeps a
    /// ticked row in place with Undo (Dec 19 2026)
    var onTap: (() -> Void)? = nil
    var onTick: (() -> Void)? = nil
    /// the ring's id for UI tests where a screen has several lists of rings ("drawer-tick")
    var tickId: String? = nil
    /// how far past the ring a press still counts (a sticky note's lines are close together: less there)
    var tickReach: CGFloat = 8
    /// Tasks' Done lens: "done today" instead of its day
    var doneLens = false
    var note: Note? = nil
    /// buttons of the place's own (a slipped task's Today / Tomorrow), always shown
    var acts: AnyView? = nil
    /// what always shows at the right (Today's time)
    var after: AnyView? = nil
    /// in place of its chips (the Inbox's quiet line)
    var under: AnyView? = nil
    /// the place's own lines at the end of the held row's menu
    var menuMore: AnyView? = nil
    /// under the row (its steps, opened in place)
    var below: AnyView? = nil
    /// "3/5": opens its steps under the row (Tasks); else it opens the task
    var onSteps: (() -> Void)? = nil
    var stepsOpen = false
    /// add a step (Tasks' cards): else it opens the task
    var onAddStep: (() -> Void)? = nil
    /// the Planner's Month: the words only
    var small = false
    /// a task that comes back every day or week, on a day of the Planner: its words in the muted tone
    var quiet = false
    /// the name at the start of a repeat's line across the Planner's days: two lines of words, a ring as big as the line's others
    var leads = false
    /// the width a lane's row has, where the days are narrow (nil: room enough): a smaller ring, and words no longer than it
    var column: CGFloat? = nil
    var swipes: Swipes = .drag
    /// a row's own id ("task-card", "task-row"); the subtasks count's ("card-subcount", "row-subcount")
    var testId: String? = nil
    var stepsId: String? = nil
    /// the hours its menu offers under Give it a time (Home's sky, whose drag this stands in for); none: no such menu
    var hours: [Int] = []
    /// Off where a hold is for dragging alone (the Planner's All on the iPhone): there the menu opened first, and a finger that went on
    /// to a day pressed what the menu had under it ("Done", Dec 24 2026).
    var menu = true

    @State private var asking: Ask?
    @State private var typed = ""
    @State private var more = false
    @State private var moving = false
    @State private var dx: CGFloat = 0
    @State private var hovering = false

    enum Ask: String, Identifiable { case rename, waiting, plan, due; var id: String { rawValue } }

    private var live: Bool { store.canEdit(task) }
    private var inline: Bool { store.taskOpenAs == .inline && store.inlineTaskId == task.id && onTap == nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            swiped(line)
            if let below, size != .card { below }
            if inline {
                TaskDetailView(taskId: task.id, onClose: { withAnimation(Kit.spring) { store.inlineTaskId = nil } }, place: .inline)
                    .padding(.top, 2)
                    .padding(.horizontal, calm != nil && size == .row ? sides : 0)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .confirmationDialog(task.text, isPresented: moreShown, titleVisibility: .visible) { moreChoices }
        .confirmationDialog("Move to", isPresented: $moving, titleVisibility: .visible) { moveChoices }
        .alert(askTitle, isPresented: Binding(get: { asking != nil }, set: { if !$0 { asking = nil } })) {
            TextField(askHint, text: $typed).accessibilityIdentifier("tl-ask-field")
            Button("Cancel", role: .cancel) { asking = nil }
            Button(asking == .rename ? "Save" : "Set") { submit() }.accessibilityIdentifier("tl-ask-set")
        } message: { Text(askMessage) }
    }

    // MARK: the line

    @ViewBuilder
    private var line: some View {
        let color = store.color(task)
        Group {
            if let calm { calmLine(calm) } else { switch size {
            case .card:
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .top, spacing: 10) {
                        ring
                        if Device.isPhone {
                            words(size: 16, weight: .medium, lines: 3).frame(maxWidth: .infinity, alignment: .leading)
                        } else {
                            // (on two lines the chips may run on under the add-a-step button)
                            WordsThenChips(gap: 6, spill: stepButtonShows ? 38 : 0) {
                                words(size: 16, weight: .medium, lines: 3)
                                chipRow
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .overlay(alignment: .topTrailing) { hoverActs }
                        }
                        if stepButtonShows { stepButton }
                    }
                    if Device.isPhone { chipRow.padding(.leading, 32) }
                    if let pr = store.planning.progress(task), !stepsOpen { stepsBar(pr) }
                    if let below { below }
                }
                .padding(.horizontal, 14).padding(.vertical, 12)
                .frame(maxWidth: .infinity, minHeight: 52, alignment: .topLeading)
                .background(Kit.page, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(inline ? color.opacity(0.45) : Kit.line, lineWidth: inline ? 1.5 : 1))
                .shadow(color: .black.opacity(0.04), radius: 2, y: 1)
            case .lane:
                VStack(alignment: .leading, spacing: 4) {
                    let tight = small || column != nil
                    HStack(alignment: .top, spacing: tight ? 5 : 7) {
                        TickRing(task: task, day: day, size: leads ? 17 : small ? 14 : tight ? 15 : 17, onTick: onTick, testId: tickId, reach: tickReach)
                        words(size: leads ? 12.5 : small ? 11.5 : laneSize, weight: quiet ? .regular : .medium, lines: leads ? 2 : small ? 1 : 3)
                        Spacer(minLength: 0)
                        // the words-only card of a task due that day: the Deadlines row leaves it out, so the card flags it
                        if small, let day, task.due == day, !task.isDone(on: day) {
                            Image(systemName: "flag.fill").font(.system(size: 9)).foregroundStyle(day < store.today ? Theme.late : Theme.soon)
                                .padding(.top, 2)
                                .accessibilityLabel("Due this day")
                                .accessibilityIdentifier("tl-due-here")
                        }
                    }
                    if !small { chipRow.padding(.leading, tight ? 20 : 24) }
                }
            case .row:
                HStack(alignment: .top, spacing: 10) {
                    ring
                    if Device.isPhone || under != nil {
                        VStack(alignment: .leading, spacing: 4) {
                            words(size: compact ? 14 : 15.5, weight: .regular, lines: compact ? 2 : 3)
                            if let under { under } else { chipRow }
                            // (beside the words they left the iPhone's title half the row)
                            if let acts, Device.isPhone { acts.padding(.top, 2) }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        if !Device.isPhone {
                            if let acts { acts.padding(.top, 1) }
                            hoverActs
                        }
                    } else {
                        WordsThenChips(gap: 4) {
                            words(size: compact ? 14 : 15.5, weight: .regular, lines: compact ? 2 : 3)
                            chipRow
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .overlay(alignment: .topTrailing) { hoverActs }
                        if let acts { acts.padding(.top, 1) }
                    }
                    if let after { after.padding(.top, 2) }
                }
                .padding(.vertical, compact ? 2 : 4)
                // one line is still a whole finger tall (a step's words alone stay as close as they were)
                .frame(minHeight: Device.isPhone || (compact && !hasChips) ? nil : 44)
            } }
        }
        .opacity(task.isDone(on: day ?? store.today) && size != .row ? 0.55 : 1)
        .contentShape(Rectangle())
        .onTapGesture { tap() }
        .onHover { h in withAnimation(.easeOut(duration: 0.12)) { hovering = h } }
        .modifier(HoldMenu(on: menu) {
            TaskMenu(task: task, day: day, rename: { ask(.rename) }, waiting: { ask(.waiting) }, hours: hours,
                     says: calm == nil ? nil : unsaid, stepsOpen: stepsOpen, steps: calm == nil ? nil : onSteps, addStep: calm == nil ? nil : onAddStep)
            if let menuMore { menuMore }
        })
        .draggable(task.id) {
            HStack(spacing: 7) { SubjectDot(color: color); Text(task.text).font(.nx(.subheadline, .medium)) }
                .padding(.horizontal, 12).padding(.vertical, 8)
                .background(Kit.page, in: RoundedRectangle(cornerRadius: 10))
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(testId ?? "")
    }

    // MARK: the calm row

    private var sides: CGFloat { calm?.inset ?? space.colPad }

    @ViewBuilder
    private func calmLine(_ c: Calm) -> some View {
        let fact = calmFact(c)
        if size == .card {
            calmCard(c, fact)
        } else if c.wide && !type.isAccessibilitySize {
            HStack(spacing: 0) {
                if c.timed { calmTime.frame(width: Calm.times * unit, alignment: .leading) }
                calmRing.padding(.trailing, FramedLine.gap)
                HStack(spacing: 10) { words(size: 15.5, weight: .regular, lines: 2); running }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .overlay(alignment: .trailing) { hoverActs }
                if let acts { acts.padding(.leading, 10) }
                HStack(spacing: 0) { if let note { calmNote(note) } else if let fact { calmChip(fact, presses: true) } }
                    .frame(width: 148 * unit, alignment: .trailing)
                calmPlace(presses: true)
                    .frame(width: 196 * unit, alignment: .trailing)
                if let after { after.padding(.leading, 14) }
            }
            .frame(minHeight: space.row)
            .modifier(CalmSides(sides: sides, picked: c.picked))
        } else {
            let ends = c.ends && !type.isAccessibilitySize
            let under = ends ? showWorkstream : note != nil || fact != nil || when != nil
            HStack(spacing: 0) {
                calmRing.padding(.trailing, FramedLine.gap)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 10) { words(size: 15.5, weight: .regular, lines: type.isAccessibilitySize ? 4 : 2); running }
                        .accessibilityHint(under ? "" : store.workstreamName(task))
                    if ends && under { calmPlace(presses: false, long: false).accessibilityElement(children: .contain).accessibilityIdentifier("tl-chips") } else if under { calmFacts(fact) }
                    if let acts { acts.padding(.top, 2) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .overlay(alignment: .trailing) { hoverActs }
                if let after { after.padding(.leading, 10) } else if ends { calmEnd(fact).padding(.leading, 10) }
            }
            .padding(.vertical, 7)
            .frame(minHeight: under ? space.row2 : space.row)
            .modifier(CalmSides(sides: sides, picked: c.picked))
        }
    }

    /// the one thing at the right: the note, the fact, else how long it takes
    @ViewBuilder
    private func calmEnd(_ fact: Fact?) -> some View {
        let long = TodayPlan.minutes(task)
        if let note { calmNote(note).fixedSize() } else if let fact {
            calmChip(fact, presses: false).frame(maxWidth: 130, alignment: .trailing).fixedSize(horizontal: true, vertical: false)
        } else if long > 0 {
            calmChip(Fact(kind: .est, text: TimeWords.dur(long)), presses: false).fixedSize()
        }
    }

    private func calmCard(_ c: Calm, _ fact: Fact?) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: FramedLine.gap) {
                calmRing
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 10) { words(size: 16, weight: .medium, lines: 3); running }
                    calmFacts(fact)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .overlay(alignment: .topTrailing) { hoverActs }
            }
            if let below { below }
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
        .frame(maxWidth: .infinity, minHeight: space.row2, alignment: .topLeading)
        .background(c.picked ? Kit.selected : Kit.page, in: RoundedRectangle(cornerRadius: Kit.menuRadius, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Kit.menuRadius, style: .continuous).strokeBorder(Kit.line))
    }

    /// a suggested one takes its time with a press
    @ViewBuilder
    private var calmTime: some View {
        if let when {
            if let take = when.take {
                Button(action: take) { calmWhen(when).frame(minHeight: space.tap).contentShape(Rectangle()) }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Suggested: \(when.text)")
                    .accessibilityHint("Gives it this time")
                    .accessibilityIdentifier("row-suggested")
            } else {
                calmWhen(when)
            }
        }
    }

    private func calmWhen(_ w: When) -> some View {
        HStack(spacing: 4) {
            if w.take != nil { Image(systemName: "sparkles").font(.nx(.caption2)) }
            Text(w.text).font(.nx(.footnote, .medium)).monospacedDigit().lineLimit(1)
        }
        .fixedSize()
        .foregroundStyle(w.take == nil ? Kit.ink : Theme.claude)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("row-time")
    }

    private var calmRing: some View {
        TickRing(task: task, day: day, size: 21, onTick: onTick, testId: tickId, reach: max(tickReach, (space.tap - 21) / 2))
            .frame(width: FramedLine.mark)
    }

    private func calmFact(_ c: Calm) -> Fact? {
        guard let f = TaskFact.of(task, today: store.today, byDay: c.byDay || day != nil, waits: c.waits, doneLens: doneLens) else { return nil }
        // (they answered: that is what there is to know about the wait, and it says more than a deadline that is still far off)
        if f.kind == .wait || f.tone == .quiet, let r = WaitReplies.shared.byTask[task.id] { return Fact(kind: .replied, text: "\(r.from) replied", fg: Theme.accent) }
        let tone: Color = switch f.tone { case .late: Theme.late; case .near: Theme.soon; case .wait: Theme.claude; case .quiet: Kit.muted }
        return Fact(kind: Fact.Kind(rawValue: f.kind.rawValue) ?? .done, text: f.text, fg: tone)
    }

    /// a running timer, and open steps (which fold here)
    @ViewBuilder
    private var running: some View {
        ForEach(facts().filter { $0.kind == .timer || ($0.kind == .steps && stepsOpen && onSteps != nil) }) { chip($0) }
    }

    /// what the row leaves out, for its menu
    private var unsaid: String {
        let said = calmFact(calm ?? Calm())
        let tracked = TimeTracker.shared.entries.isEmpty ? 0 : TimeTracker.shared.seconds(task.id, in: store.snapshot)
        return facts().compactMap { f -> String? in
            switch f.kind {
            case .steps: return "\(f.text) steps"
            case .est: return tracked >= 60 ? "\(f.text) tracked" : nil
            case .plan: return said?.kind == .plan ? nil : "planned \(f.text)"
            case .due, .wait: return said?.kind == f.kind ? nil : f.text
            case .missed: return said?.kind == .missed ? nil : f.text
            case .every, .tag, .by: return f.text
            default: return nil
            }
        }.joined(separator: " · ")
    }

    private func calmNote(_ n: Note) -> some View {
        Text(n.text).font(.nx(.footnote)).foregroundStyle(n.tone).lineLimit(1).accessibilityIdentifier("tl-note")
    }

    /// under the words: the fact, then where and how long
    private func calmFacts(_ fact: Fact?) -> some View {
        let said = note != nil || fact != nil
        return HStack(spacing: 5) {
            if let when { calmWhen(when).layoutPriority(1) }
            if when != nil && said { calmDot }
            if let note { calmNote(note).layoutPriority(1) } else if let fact { calmChip(fact, presses: false).layoutPriority(1) }
            if said || when != nil, showWorkstream || TodayPlan.minutes(task) > 0 { calmDot }
            // (a time and a deadline are enough on one line: how long is in The day and in the task)
            calmPlace(presses: false, long: !(said && when != nil && showWorkstream) && !(calm?.short == true && (said || when != nil) && showWorkstream))
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("tl-chips")
    }

    private var calmDot: some View { Text("·").font(.nx(.footnote)).foregroundStyle(Kit.faint).accessibilityHidden(true) }

    /// "Chemistry HL · 45m"
    private func calmPlace(presses: Bool, long shown: Bool = true) -> some View {
        let long = shown ? TodayPlan.minutes(task) : 0
        return HStack(spacing: 5) {
            if showWorkstream { calmChip(Fact(kind: .ws, text: store.workstreamName(task)), presses: presses) }
            if showWorkstream && long > 0 { calmDot }
            if long > 0 { calmChip(Fact(kind: .est, text: TimeWords.dur(long)), presses: presses).fixedSize() }
        }
    }

    /// a fact's words; in a column a press changes it (under the words it would be too low to press, and the row opens)
    @ViewBuilder
    private func calmChip(_ f: Fact, presses: Bool) -> some View {
        let label = Text(f.text).font(.nx(.footnote)).monospacedDigit().foregroundStyle(f.fg).lineLimit(1)
        if presses, live, [.ws, .plan, .est, .due, .wait].contains(f.kind) {
            Menu { picker(f.kind) } label: { label.frame(minHeight: space.tap).contentShape(Rectangle()) }
                .menuStyle(.button)
                .buttonStyle(.borderless)
                .accessibilityIdentifier("tl-chip-\(f.kind.rawValue)")
        } else {
            label.accessibilityIdentifier("tl-chip-\(f.kind.rawValue)")
        }
    }

    private var ring: some View {
        TickRing(task: task, day: day, size: size == .card ? 22 : compact ? 19 : 21, onTick: onTick, testId: tickId, reach: tickReach)
            .padding(.top, size == .card ? 0 : 1)
    }

    /// "Parent › ", ★ and the title
    /// A lane card's word size: 13, smaller where its longest word doesn't fit the day's width (it was broken in the middle:
    /// "calculation / s").
    private var laneSize: CGFloat {
        guard let column else { return 13 }
        let room: CGFloat = column - 15 - 10 - 1
        let words = task.text.split(separator: " ").map(String.init)
        let sizes: [CGFloat] = [13, 12.5, 12, 11.5, 11, 10.5]
        return sizes.first { size in
            let font = UIFont.nx(UIFontMetrics.default.scaledValue(for: size), .medium)
            return words.allSatisfy { ($0 as NSString).size(withAttributes: [.font: font]).width <= room }
        } ?? 10.5
    }

    private func words(size: CGFloat, weight: Font.Weight, lines: Int) -> some View {
        let done = task.isDone(on: day ?? store.today)
        let crumb = showCrumb ? store.planning.crumb(task) : nil
        return ((crumb.map { Text($0 + " › ").foregroundColor(Kit.faint) } ?? Text(""))
            + (task.key ? Text("★ ").foregroundColor(Theme.key) : Text(""))
            + Text(task.text).foregroundColor(done ? Kit.faint : quiet ? Kit.muted : Kit.ink).strikethrough(done, color: Kit.muted))
            .font(.nx(size: size, weight))
            .lineLimit(lines)
            .multilineTextAlignment(.leading)
    }

    private func tap() {
        if let onTap { onTap(); return }
        calm?.opening?()
        store.openFromRow(task)
    }

    private func stepsBar(_ pr: (done: Int, total: Int)) -> some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(Kit.selected)
                Capsule().fill(store.color(task)).frame(width: g.size.width * CGFloat(pr.done) / CGFloat(max(pr.total, 1)))
            }
        }
        .frame(height: 3)
        .padding(.leading, 32)
    }

    // MARK: the chips

    struct Fact: Identifiable {
        enum Kind: String { case time, ws, done, missed, plan, est, due, wait, replied, steps, every, tag, timer, by }
        var kind: Kind
        var text: String
        var icon: String? = nil
        var fg: Color = Kit.muted
        /// only what presses (late, due soon, over its time, waiting, a running timer) keeps a tint, so the eye finds it; the rest are
        /// words with a small mark (nil)
        var bg: Color? = nil
        var dot: Color? = nil
        var id: String { "\(kind.rawValue)-\(text)" }
    }

    /// what its chips say, in the laptop's order: its time on this day, its subject, then its day (or "done today"), length (or time
    /// tracked), deadline, wait, steps, repeat, tags
    private func facts() -> [Fact] {
        let today = store.today
        let p = store.planning
        var out: [Fact] = []
        let done = task.isDone(on: day ?? today)
        if showTime, let day, let time = task.time(on: day), let m = TodayPlan.clock(time) {
            out.append(Fact(kind: .time, text: TimeWords.clockAp(m), icon: "clock", fg: Theme.planned, bg: Theme.planned.opacity(0.12)))
        }
        if showWorkstream && size != .lane {
            let c = store.color(task)
            out.append(Fact(kind: .ws, text: store.workstreamName(task), dot: c))
        }
        if doneLens, let d = task.doneOn.map({ String($0.prefix(10)) }) {
            out.append(Fact(kind: .done, text: "done " + (d == today ? "today" : Days.label(d))))
        } else if day == nil, !done, let next = nextDay {
            // planned for its deadline's day: the deadline chip says that day already ("today" beside "due today" read twice,
            // Dec 20 2026); its menu changes the day too
            if !TaskWhen.plannedOnItsDeadline(next: next, due: task.due) {
                out.append(Fact(kind: .plan, text: TimeWords.dayName(next, today: today), icon: "calendar"))
            }
        } else if day == nil, !done, let st = task.sometime.flatMap({ Sometime.info($0, today: today) }) {
            let passed = st.state == "passed"
            out.append(Fact(kind: .plan, text: st.label.lowercased(), icon: "calendar", fg: passed ? Theme.soon : Kit.muted, bg: passed ? Kit.warnWash : nil))
        }
        let tracker = TimeTracker.shared
        if tracker.isRunning(task.id) {
            out.append(Fact(kind: .timer, text: "Timer on", icon: "timer", fg: Theme.accent, bg: Kit.accentWash))
        }
        let est = TodayPlan.minutes(task)
        let spent = tracker.entries.isEmpty ? 0 : tracker.seconds(task.id, in: store.snapshot)
        if spent >= 60 {
            let over = est > 0 && Double(spent) > Double(est * 60)
            out.append(Fact(kind: .est, text: TimeLog.spent(spent) + (est > 0 ? " of \(TimeWords.dur(est))" : ""), icon: "clock",
                            fg: over ? Theme.soon : Kit.muted, bg: over ? Kit.warnWash : nil))
        } else if est > 0 {
            out.append(Fact(kind: .est, text: TimeWords.dur(est), icon: "clock"))
        }
        if let due = task.due, !done, !(doneLens && task.doneOn != nil) {
            let w = TimeWords.due(due, today: today)
            let near = Days.between(today, due) <= 2
            out.append(Fact(kind: .due, text: w.text, icon: "flag", fg: w.late ? Theme.late : near ? Theme.soon : Kit.muted,
                            bg: w.late ? Kit.lateWash : near ? Kit.warnWash : nil))
        }
        if let w = task.waitingOn {
            let since = task.waitingSince.map { " · \(max(0, Days.between($0, today)))d" } ?? ""
            out.append(Fact(kind: .wait, text: "waiting on \(w)\(since)", fg: Theme.claude, bg: Theme.claude.opacity(0.12)))
            if let r = WaitReplies.shared.byTask[task.id] {
                out.append(Fact(kind: .replied, text: "\(r.from) replied", icon: r.kind == "mail" ? "envelope" : "bubble.left", fg: Theme.accent, bg: Kit.accentWash))
            }
        }
        if let pr = p.progress(task) { out.append(Fact(kind: .steps, text: "\(pr.done)/\(pr.total)", icon: "checklist")) }
        // (today's row only: a day ahead is not the missed one's)
        if day == nil || day == today, let missed = task.missedWords(today) {
            out.append(Fact(kind: .missed, text: missed, icon: "arrow.clockwise", fg: Theme.soon, bg: Kit.warnWash))
        }
        if let r = task.repeatWords { out.append(Fact(kind: .every, text: r, icon: "arrow.clockwise")) }
        for t in task.tags { out.append(Fact(kind: .tag, text: "#" + t, fg: Kit.faint)) }
        // a task a Claude added says so, and from which project (Dec 22 2026)
        if let by = task.by {
            out.append(Fact(kind: .by, text: size == .lane ? "Claude" : ClaudeAsks.addedBy(by), icon: "sparkles", fg: Theme.claude, bg: Theme.claude.opacity(0.12)))
        }
        return out
    }

    private var hasChips: Bool { note != nil || !facts().isEmpty }

    @ViewBuilder
    private var chipRow: some View {
        let items = facts()
        if !items.isEmpty || note != nil {
            FlowRow(spacing: 6) {
                if let note {
                    Text(note.text).font(.nx(size: 12)).foregroundStyle(note.tone).lineLimit(1).frame(height: 22).accessibilityIdentifier("tl-note")
                }
                ForEach(items) { chip($0) }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("tl-chips")
        }
    }

    private func chipLabel(_ f: Fact) -> some View {
        HStack(spacing: 4) {
            if let dot = f.dot { Circle().fill(dot).frame(width: 7, height: 7) } else if let i = f.icon { Image(systemName: i).font(.system(size: 10, weight: .medium)) }
            Text(f.text).lineLimit(1)
            if f.kind == .steps && onSteps != nil {
                Image(systemName: "chevron.down").font(.system(size: 8, weight: .bold)).rotationEffect(.degrees(stepsOpen ? 180 : 0))
            }
        }
        .font(.nx(size: size == .lane ? 11 : 12))
        .foregroundStyle(f.fg)
        .padding(.horizontal, f.bg == nil ? 2 : size == .lane ? 5 : 7)
        .frame(height: size == .lane ? 19 : 22)
        .background(f.bg ?? .clear, in: RoundedRectangle(cornerRadius: Kit.chipRadius - 1, style: .continuous))
        .contentShape(Rectangle())
    }

    /// each chip changes only itself
    @ViewBuilder
    private func chip(_ f: Fact) -> some View {
        let id = "tl-chip-\(f.kind.rawValue)"
        if f.kind == .steps {
            let pr = store.planning.progress(task)
            Button { if let onSteps { withAnimation(Kit.spring) { onSteps() } } else { tap() } } label: { chipLabel(f) }
                .buttonStyle(.borderless)
                .accessibilityLabel("\(pr?.done ?? 0) of \(pr?.total ?? 0) subtasks done")
                .accessibilityIdentifier(stepsId ?? id)
        } else if live, [.ws, .plan, .est, .due, .wait].contains(f.kind) {
            Menu { picker(f.kind) } label: { chipLabel(f) }
                .menuStyle(.button)
                .buttonStyle(.borderless)
                .accessibilityIdentifier(id)
        } else {
            chipLabel(f).accessibilityElement(children: .combine).accessibilityIdentifier(id)
        }
    }

    private var nextDay: String? { task.plannedDays.filter { Days.isIso($0) && $0 >= store.today }.min() }

    @ViewBuilder
    private func picker(_ k: Fact.Kind) -> some View {
        let today = store.today
        switch k {
        case .ws:
            Section("Move to") { moveChoices }
        case .plan:
            let tmr = Days.add(today, 1)
            Button { planDay(today) } label: { Label("Today", systemImage: nextDay == today ? "checkmark" : "sun.max") }
                .accessibilityIdentifier("tl-plan-today")
            Button { planDay(tmr) } label: { Label("Tomorrow", systemImage: nextDay == tmr ? "checkmark" : "sunrise") }
                .accessibilityIdentifier("tl-plan-tomorrow")
            Button { ask(.plan) } label: { Label("Another day…", systemImage: "pencil") }
            if let n = nextDay {
                Divider()
                Button { store.unplan(task, from: n) } label: { Label("No day", systemImage: "xmark") }.accessibilityIdentifier("tl-plan-none")
            } else if task.sometime != nil {
                Divider()
                Button { store.setSometime(task, nil) } label: { Label("No week or month", systemImage: "xmark") }
            }
        case .est:
            let cur = TodayPlan.minutes(task)
            Section("How long") {
                ForEach(TaskDetailView.estimates, id: \.self) { e in
                    let m = Self.minutes(e)
                    Button { store.setEstimate(task, cur == m ? nil : e) } label: {
                        if cur == m { Label(TimeWords.dur(m), systemImage: "checkmark") } else { Text(TimeWords.dur(m)) }
                    }
                }
            }
        case .due:
            Button { ask(.due) } label: { Label("Change the deadline…", systemImage: "flag") }.accessibilityIdentifier("tl-due-type")
            Button { store.setDue(task, nil) } label: { Label("No deadline", systemImage: "xmark") }.accessibilityIdentifier("tl-due-none")
            // planned on its deadline's day, so this chip stands for both (facts()): its day changes here too
            if TaskWhen.plannedOnItsDeadline(next: nextDay, due: task.due), !task.isDone(on: day ?? store.today) {
                Divider()
                Button { ask(.plan) } label: { Label("Plan it another day…", systemImage: "calendar") }.accessibilityIdentifier("tl-plan-type")
            }
        case .wait:
            Button { ask(.waiting) } label: { Label("Waiting on someone else…", systemImage: "pencil") }
            Button { store.setWaiting(task, on: nil, since: nil) } label: { Label("Stop waiting", systemImage: "xmark") }.accessibilityIdentifier("tl-wait-stop")
        default:
            EmptyView()
        }
    }

    /// "1h30m" as 90
    static func minutes(_ s: String) -> Int {
        let parts = s.lowercased().split(separator: "h", maxSplits: 1, omittingEmptySubsequences: false)
        if parts.count == 2 { return (Int(parts[0]) ?? 0) * 60 + (Int(parts[1].replacingOccurrences(of: "m", with: "")) ?? 0) }
        return Int(s.replacingOccurrences(of: "m", with: "")) ?? 0
    }

    /// its next day moves there (or it gets that day)
    private func planDay(_ d: String) {
        guard nextDay != d else { return }
        withAnimation(Kit.spring) { store.move(task, from: nextDay, to: d) }
    }

    // MARK: ⋯ and swipes

    private var moreShown: Binding<Bool> {
        Binding(get: { more || store.taskMenuId == task.id }, set: { if !$0 { more = false; if store.taskMenuId == task.id { store.taskMenuId = nil } } })
    }

    @ViewBuilder
    private var moreChoices: some View {
        Button("Open") { store.open(task) }
        if live {
            Button("Rename") { later { ask(.rename) } }
            Button("Waiting on…") { later { ask(.waiting) } }
            Button(task.ownSomeday ? "Back from someday" : "Park for someday") { store.setSomeday(task, !task.ownSomeday) }
            Button("Move to…") { later { moving = true } }
            Button("Delete", role: .destructive) { store.delete(task) }
        }
    }

    @ViewBuilder
    private var moveChoices: some View {
        let here = task.parent == nil ? task.workstream : "-"
        Button { store.moveTask(task, to: nil) } label: { Label("Inbox", systemImage: here == nil ? "checkmark" : "tray") }
        ForEach(store.snapshot.groups) { g in
            ForEach(store.snapshot.workstreams(in: g).filter { !$0.parked && !$0.finished }) { w in
                Button { store.moveTask(task, to: w.id) } label: {
                    if w.id == here { Label(w.name, systemImage: "checkmark") } else { Text(w.name) }
                }
            }
        }
    }

    /// a second dialog or an alert opens once the first has gone
    private func later(_ f: @escaping () -> Void) { DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: f) }

    /// swipe right: done; swipe left: ⋯ (a List's own swipe actions are `taskSwipes`)
    @ViewBuilder
    private func swiped<V: View>(_ v: V) -> some View {
        if swipes == .drag && live && onTap == nil {
            let color = store.color(task)
            v.offset(x: dx)
                .background(alignment: dx >= 0 ? .leading : .trailing) {
                    if dx != 0 {
                        Image(systemName: dx > 0 ? "checkmark" : "ellipsis")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(dx > 0 ? Color.white : Kit.ink)
                            .frame(width: abs(dx))
                            .frame(maxHeight: .infinity)
                            .background(dx > 0 ? color : Kit.selected, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .opacity(min(1, abs(dx) / 60))
                    }
                }
                .simultaneousGesture(
                    DragGesture(minimumDistance: 22)
                        .onChanged { g in
                            guard abs(g.translation.width) > abs(g.translation.height) * 1.6 else { return }
                            dx = max(-110, min(110, g.translation.width))
                        }
                        .onEnded { _ in
                            let w = dx
                            withAnimation(Kit.snap) { dx = 0 }
                            if w > 70 { withAnimation(.snappy) { store.toggleDone(task, on: day) } } else if w < -70 { more = true }
                        }
                )
        } else {
            v
        }
    }

    // with a pointer: the timer, add a step and ⋯, as the laptop shows on hover (a running timer is its chip). They stand over the end
    // of the line, so it doesn't break in two as the pointer passes.
    @ViewBuilder
    private var hoverActs: some View {
        if hovering && live && size != .lane {
            HStack(spacing: 2) {
                if !task.done && !TimeTracker.shared.isRunning(task.id) {
                    iconButton("play.fill", "Start a timer", "tl-start") { TimeTracker.shared.toggle(task, store: store) }
                }
                if calm != nil, !stepsOpen, onSteps != nil, let steps = facts().first(where: { $0.kind == .steps }) { chip(steps) }
                if !task.done && size == .card && !stepButtonShows { stepButton }
                iconButton("ellipsis", "More", "tl-more") { more = true }
            }
            .background(Kit.page, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .transition(.opacity)
        }
    }

    /// touch has no hover: a card keeps its add-a-step button
    private var stepButtonShows: Bool { calm == nil && size == .card && live && !task.done && onAddStep != nil }

    private var stepButton: some View {
        iconButton("checklist", "Add a subtask", "card-addsub") { if let onAddStep { withAnimation(Kit.snap) { onAddStep() } } else { tap() } }
    }

    private func iconButton(_ icon: String, _ label: String, _ id: String, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            Image(systemName: icon).font(.system(size: 13, weight: .medium)).foregroundStyle(Kit.faint).frame(width: 28, height: 26).contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(label)
        .accessibilityIdentifier(id)
    }

    // MARK: what is typed: its words, who it waits on, a day, a deadline

    private func ask(_ a: Ask) {
        typed = a == .rename ? task.title : a == .waiting ? (task.waitingOn ?? "") : ""
        asking = a
    }
    private var askTitle: String {
        switch asking {
        case .rename: return "Rename"
        case .waiting: return "Waiting on whom?"
        case .plan: return "Plan it for"
        case .due: return "Deadline"
        case nil: return ""
        }
    }
    private var askHint: String {
        switch asking {
        case .waiting: return "Ms K, Dad, the school…"
        case .plan: return "today, thu 4pm, next mon…"
        case .due: return "fri, 12 jan, next week…"
        default: return "Its words"
        }
    }
    private var askMessage: String {
        switch asking {
        case .waiting: return "The next move is theirs: it shows under Tasks › Waiting on."
        case .plan, .due: return "As capture reads it."
        default: return ""
        }
    }

    private func submit() {
        let text = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        let a = asking
        asking = nil
        switch a {
        case .rename: if !text.isEmpty && text != task.title { store.setTitle(task, text) }
        case .waiting: store.setWaiting(task, on: text.isEmpty ? nil : text, since: text.isEmpty ? nil : store.today)
        case .plan, .due:
            guard !text.isEmpty else { return }
            let p = CaptureParse.parseLine("x \(a == .due ? "by" : "on") \(text)", in: nil, today: store.today, commands: false)
            let d = p.kind == .task ? (a == .due ? p.facts.due : p.facts.plan.first) : nil
            guard let d else { store.toast = .init(message: "Nexus couldn't read “\(text)” as a day"); return }
            if a == .due { store.setDue(task, d) } else {
                let dayPart = String(d.prefix(10)), time = d.count > 11 ? String(d.dropFirst(11)) : nil
                if let n = nextDay, n != dayPart { store.move(task, from: n, to: dayPart) }
                if let time { store.plan(task, on: dayPart, time: time) } else if nextDay == nil { store.plan(task, on: dayPart) }
            }
        case nil: break
        }
    }
}

/// A calm row's sides, and its light while it is open beside the list.
private struct CalmSides: ViewModifier {
    let sides: CGFloat
    let picked: Bool

    func body(content: Content) -> some View {
        content
            .padding(.horizontal, sides)
            .background {
                RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous).fill(picked ? Kit.selected : .clear)
                    .padding(.horizontal, max(0, sides - 10))
            }
            .accessibilityAddTraits(picked ? .isSelected : [])
    }
}

/// The hairline between two calm rows: it starts at their words.
struct CalmHairline: View {
    @Environment(\.space) private var space
    @ScaledMetric(relativeTo: .footnote) private var unit: CGFloat = 1
    /// after a column of times
    var timed = false

    var body: some View {
        Rectangle().fill(Kit.line).frame(height: 1)
            .padding(.leading, space.colPad + (timed ? TaskRow.Calm.times * unit : 0) + FramedLine.mark + FramedLine.gap).padding(.trailing, space.colPad)
    }
}

/// A held row's menu, or none.
struct HoldMenu<M: View>: ViewModifier {
    let on: Bool
    @ViewBuilder let menu: () -> M

    @ViewBuilder
    func body(content: Content) -> some View {
        if on { content.contextMenu { menu() } } else { content }
    }
}

/// The ring: tap to tick (with its open subtasks) or untick. `day`: the day it is shown on (a Planner card's), which a repeat's
/// tick is for; today when nil.
struct TickRing: View {
    @Environment(NexusStore.self) private var store
    let task: NexusTask
    var day: String? = nil
    /// smaller on a chip or a calendar block (16)
    var size: CGFloat = 22
    /// instead of ticking it here (TaskRow's `onTick`)
    var onTick: (() -> Void)? = nil
    var testId: String? = nil
    /// a ring with no words beside it (a repeat's line in the Planner) says whose and which day's it is
    var said: String? = nil
    /// how far past the ring a press still counts
    var reach: CGFloat = 8

    var body: some View {
        let color = store.color(task)
        let done = task.isDone(on: day ?? store.today)
        Button {
            if let onTick { onTick() } else { withAnimation(.snappy) { store.toggleDone(task, on: day) } }
        } label: {
            ZStack {
                Circle().strokeBorder(color, lineWidth: 1.8)
                if done {
                    Circle().fill(color)
                    Image(systemName: "checkmark").font(.system(size: size * 0.5, weight: .bold)).foregroundStyle(.white)
                }
            }
            .frame(width: size, height: size)
            .padding(.top, size < 22 ? 0 : 1)
            .contentShape(Rectangle().inset(by: -reach))
        }
        .buttonStyle(.plain)
        .disabled(!store.canEdit(task))
        .accessibilityLabel((done ? "Mark not done" : "Mark done") + (said.map { ": " + $0 } ?? ""))
        .accessibilityIdentifier(testId ?? "")
    }
}

/// Long-press menu of a task, the laptop row's ⋯ and right-click menu.
struct TaskMenu: View {
    @Environment(NexusStore.self) private var store
    let task: NexusTask
    var day: String?
    /// the row's own asks (TaskRow): its words, who it waits on
    var rename: (() -> Void)? = nil
    var waiting: (() -> Void)? = nil
    /// Give it a time: these hours on `day` (Home's sky)
    var hours: [Int] = []
    /// The menu stands in a sheet (the one box): closes it, then does what opens a page or a sheet of its own.
    var leaving: ((@escaping @MainActor () -> Void) -> Void)? = nil
    /// what a calm row leaves out: said over the menu; and its steps opened under it, one added there
    var says: String? = nil
    var stepsOpen = false
    var steps: (() -> Void)? = nil
    var addStep: (() -> Void)? = nil

    private func out(_ f: @escaping @MainActor () -> Void) { if let leaving { leaving(f) } else { f() } }

    /// The hours still to come of a day that ends at 11 pm.
    static func hours(from now: Int) -> [Int] {
        let first = max(7, now / 60 + 1)
        return first > 22 ? [] : Array(first...22)
    }

    var body: some View {
        let today = store.today
        Section {
            Button { out { store.open(task) } } label: { Label("Open", systemImage: "arrow.up.right.square") }
            if let steps, store.planning.progress(task) != nil {
                Button { withAnimation(Kit.spring) { steps() } } label: { Label(stepsOpen ? "Hide the steps" : "Show the steps", systemImage: "checklist") }
                    .accessibilityIdentifier("tl-menu-steps")
            }
        } header: { if let says, !says.isEmpty { Text(says) } }
        if store.canEdit(task) {
            let doneThen = task.isDone(on: day ?? today)
            Button { store.toggleDone(task, on: day) } label: { Label(doneThen ? "Not done" : "Done", systemImage: doneThen ? "circle" : "checkmark.circle") }
            if let rename { Button(action: rename) { Label("Rename", systemImage: "pencil") } }
            if !task.done || TimeTracker.shared.isRunning(task.id) {
                let on = TimeTracker.shared.isRunning(task.id)
                Button { TimeTracker.shared.toggle(task, store: store) } label: { Label(on ? "Stop timer" : "Start timer", systemImage: on ? "stop.circle" : "timer") }
            }
            Divider()
            if let day, !hours.isEmpty { giveTime(day) }
            if !task.plannedDays.contains(today) {
                Button { store.plan(task, on: today) } label: { Label("Plan for today", systemImage: "sun.max") }
            }
            if !task.plannedDays.contains(Days.add(today, 1)) {
                Button { store.plan(task, on: Days.add(today, 1)) } label: { Label("Plan for tomorrow", systemImage: "sunrise") }
            }
            if let day, task.plannedDays.contains(day) {
                Button { store.unplan(task, from: day) } label: { Label("Take off \(day == today ? "today" : Days.label(day))", systemImage: "calendar.badge.minus") }
            }
            Button { store.setKey(task, !task.key) } label: { Label(task.key ? "Not a key date" : "Key date ★", systemImage: task.key ? "star.slash" : "star") }
            if let waiting { Button(action: waiting) { Label("Waiting on…", systemImage: "hourglass") } }
            Button { if let addStep { withAnimation(Kit.snap) { addStep() } } else { out { store.capture = .init(workstream: task.workstream, parent: task.id) } } } label: { Label("Add a subtask", systemImage: "plus") }
            Button { store.setSomeday(task, !task.ownSomeday) } label: { Label(task.ownSomeday ? "Back from Someday" : "Someday", systemImage: "moon.zzz") }
            Menu {
                Button { store.moveTask(task, to: nil) } label: { Text("Inbox") }
                ForEach(store.snapshot.groups) { g in
                    ForEach(store.snapshot.workstreams(in: g).filter { !$0.parked && !$0.finished }) { w in
                        Button { store.moveTask(task, to: w.id) } label: { Text(w.name) }
                    }
                }
            } label: { Label("Move to", systemImage: "arrow.right.square") }
            Divider()
            Button(role: .destructive) { store.delete(task) } label: { Label("Delete", systemImage: "trash") }
        }
    }

    @ViewBuilder
    private func giveTime(_ day: String) -> some View {
        Menu {
            ForEach(hours, id: \.self) { h in
                Button(TimeWords.clockAp(h * 60)) { store.setTime(task, on: day, TimeWords.hm(h * 60)) }
            }
        } label: { Label("Give it a time", systemImage: "clock") }
        if task.time(on: day) != nil {
            Button { store.setTime(task, on: day, nil) } label: { Label("Any time today", systemImage: "clock.badge.xmark") }
        }
    }
}

extension View {
    /// A List's own swipes for a task row: right, done; left, ⋯ (the row shows its choices) and Today (or take it off `day`).
    func taskSwipes(_ task: NexusTask, store: NexusStore, day: String? = nil) -> some View {
        self
            .swipeActions(edge: .leading, allowsFullSwipe: true) {
                if store.canEdit(task) {
                    Button { store.toggleDone(task) } label: { Label(task.isDone(on: store.today) ? "Not done" : "Done", systemImage: "checkmark") }.tint(store.color(task))
                }
            }
            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                if store.canEdit(task) {
                    Button { store.taskMenuId = task.id } label: { Label("More", systemImage: "ellipsis") }.tint(.gray)
                    if let day, task.plannedDays.contains(day) {
                        Button { store.unplan(task, from: day) } label: { Label("Off", systemImage: "calendar.badge.minus") }.tint(Theme.claude)
                    } else if !task.plannedDays.contains(store.today) {
                        Button { store.plan(task, on: store.today) } label: { Label("Today", systemImage: "sun.max") }.tint(Theme.planned)
                    }
                }
            }
    }
}
