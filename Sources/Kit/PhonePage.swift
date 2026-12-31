import NexusCore
import SwiftUI

// The parts every iPhone screen is made of (Dec 30 2026, "so crowded and nothing is collapsible"): one bar with the page's name in
// it, sections that fold and stay as he left them, one quiet line under the bar, the week as a strip, and a foot that steps aside
// while he reads down. What they decide without drawing is NexusCore's PhonePage. The iPad doesn't use them.

// MARK: the bar

/// Its one child at its own width, but no wider than `width` (a long name would push the buttons off). It says that width whatever it
/// is offered: iOS 26's bar asks an item how small it can be, and a name that answered was cut to "…".
private struct AtMost: Layout {
    let width: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let s = subviews.first else { return .zero }
        let whole: CGSize = s.sizeThatFits(.unspecified)
        return CGSize(width: min(whole.width.rounded(.up), width), height: whole.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let s = subviews.first else { return }
        // (one that fits is asked for its own size, so nothing in it can give way; only a longer one gets a width to shrink into)
        let fits: Bool = s.sizeThatFits(.unspecified).width <= width
        s.place(at: bounds.origin, proposal: fits ? .unspecified : ProposedViewSize(width: width, height: nil))
    }
}

private struct PhoneHead<Choices: View>: ViewModifier {
    let title: String
    /// the colour it goes by, before the name (a subject's, a project's)
    var dot: Color?
    var id: String?
    var wordsId: String?
    var hint: String?
    /// The room the buttons at the right take.
    let taken: CGFloat
    var press: (() -> Void)?
    var step: ((Int) -> Void)?
    var choices: Choices?
    @Environment(\.isPresented) private var pushed
    /// (read so the room is counted again when the iPhone is turned)
    @Environment(\.verticalSizeClass) private var tall

    private var room: CGFloat {
        _ = tall
        return PhonePage.nameRoom(width: UIScreen.main.bounds.width, pushed: pushed, taken: taken)
    }

    func body(content: Content) -> some View {
        content
            // (the page's navigationTitle still names it for Back and VoiceOver; the bar doesn't draw it a second time)
            .titleOnPage()
            .toolbar {
                if #available(iOS 26.0, *) {
                    ToolbarItem(placement: .topBarLeading) { head }.sharedBackgroundVisibility(.hidden)
                } else {
                    ToolbarItem(placement: .topBarLeading) { head }
                }
            }
    }

    private var head: some View {
        AtMost(width: room) { pressable }
            .fixedSize()
            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }

    @ViewBuilder
    private var pressable: some View {
        if let press {
            Button(action: press) { words(chevron: true) }
                .buttonStyle(.plain)
                .accessibilityHint(hint ?? "")
                .accessibilityIdentifier(id ?? "phone-head")
                .modifier(StepActions(step: step))
        } else if let choices {
            Menu { choices } label: { words(chevron: true) }
                .buttonStyle(.plain)
                .accessibilityHint(hint ?? "")
                .accessibilityIdentifier(id ?? "phone-head")
        } else {
            words(chevron: false).accessibilityAddTraits(.isHeader)
        }
    }

    private func words(chevron: Bool) -> some View {
        HStack(spacing: 6) {
            if let dot { Circle().fill(dot).frame(width: 10, height: 10).padding(.trailing, 3).accessibilityHidden(true) }
            Text(title).font(.nx(size: 24, .bold, display: true)).foregroundStyle(Kit.ink)
                .lineLimit(1).minimumScaleFactor(0.6)
                .accessibilityIdentifier(wordsId ?? "phone-head-words")
            if chevron {
                Image(systemName: "chevron.down").font(.system(size: 12, weight: .semibold)).foregroundStyle(Kit.muted)
                    .accessibilityHidden(true)
            }
        }
        .frame(minHeight: 44)
        .contentShape(Rectangle())
    }
}

/// VoiceOver's way to go a day or a week on, where a finger swipes.
private struct StepActions: ViewModifier {
    let step: ((Int) -> Void)?
    func body(content: Content) -> some View {
        if let step {
            content.accessibilityAction(named: "Earlier") { step(-1) }.accessibilityAction(named: "Later") { step(1) }
        } else {
            content
        }
    }
}

extension View {
    /// The page's name, large, in the bar's own row (after Back). With `press` it is a button with a small chevron. Beside
    /// `.navigationTitle`. `dot`: the colour it goes by, before the name. `taken`: the width of the buttons at the right (two icons unless said; one 60, three 166, 60 more for each after), which the name never pushes off: a point too few and iOS puts them all behind a ⋯ of its own (`PhonePage.nameRoom`).
    func phoneHead(_ title: String, dot: Color? = nil, id: String? = nil, wordsId: String? = nil, hint: String? = nil, taken: CGFloat = 112,
                   step: ((Int) -> Void)? = nil, press: (() -> Void)? = nil) -> some View {
        modifier(PhoneHead<EmptyView>(title: title, dot: dot, id: id, wordsId: wordsId, hint: hint, taken: taken, press: press, step: step))
    }

    /// The same, opening a menu.
    func phoneHead<Choices: View>(_ title: String, id: String? = nil, hint: String? = nil, taken: CGFloat = 112,
                                  @ViewBuilder menu: () -> Choices) -> some View {
        modifier(PhoneHead(title: title, id: id, hint: hint, taken: taken, choices: menu()))
    }
}

// MARK: what folds

/// A section with its heading, which folds it and says when shut how much is in it. It stays as he left it, on every start. In a List
/// the heading and what is under it are rows of their own, in a VStack they follow each other.
struct PhoneFold<Trail: View, Content: View>: View {
    let title: String
    let id: String
    var count: String?
    var tint: Color?
    /// The name's own colour (today's, what is late).
    var ink: Color
    /// What VoiceOver says for the heading, where the name and the count are too short for it.
    var said: String?
    /// The page keeps itself whether it is open (a day of the Planner, whose key would pile up); nil: kept by its id.
    var held: Binding<Bool>?
    /// The heading's identifier where the page had one before it folded; nil: "fold-" and its id.
    var named: String?
    @ViewBuilder let trail: Trail
    @ViewBuilder let content: () -> Content
    @AppStorage private var kept: Bool

    private var open: Bool { held?.wrappedValue ?? kept }
    private func toggle() { if let held { held.wrappedValue.toggle() } else { kept.toggle() } }

    init(_ title: String, page: String, id: String, count: String? = nil, tint: Color? = nil, ink: Color = Kit.ink, said: String? = nil,
         startsOpen: Bool = true, held: Binding<Bool>? = nil, named: String? = nil, @ViewBuilder trail: () -> Trail, @ViewBuilder content: @escaping () -> Content) {
        self.title = title
        self.id = id
        self.count = count
        self.tint = tint
        self.ink = ink
        self.said = said
        self.held = held
        self.named = named
        self.trail = trail()
        self.content = content
        _kept = AppStorage(wrappedValue: startsOpen, PhonePage.foldKey(page, id))
    }

    var body: some View {
        HStack(spacing: 8) {
            Button { withAnimation(.snappy(duration: 0.25)) { toggle() } } label: {
                HStack(spacing: 8) {
                    if let tint { RoundedRectangle(cornerRadius: 3).fill(tint).frame(width: 10, height: 10) }
                    words
                    Spacer(minLength: 8)
                    if Trail.self == EmptyView.self { FoldChevron(open: open) }
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(said ?? [title, count].compactMap { $0 }.joined(separator: ", "))
            .accessibilityAddTraits(.isHeader)
            .accessibilityValue(open ? "Open" : "Closed")
            .accessibilityIdentifier(named ?? "fold-\(id)")
            // the arrow is the last thing at the right edge: past the heading's own buttons it takes a press of its own, beside
            // theirs and never over them (VoiceOver has the name)
            if Trail.self != EmptyView.self {
                trail
                Button { withAnimation(.snappy(duration: 0.25)) { toggle() } } label: {
                    FoldChevron(open: open).frame(width: 36, height: 44, alignment: .trailing).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.leading, -8)
                .accessibilityHidden(true)
            }
        }
        if open { content() }
    }

    /// The name and the quiet word after it. Beside buttons that word goes when it has no room: "playi…" says nothing.
    @ViewBuilder private var words: some View {
        if Trail.self == EmptyView.self {
            name
            note.layoutPriority(-1)
        } else {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { name; note }
                name
            }
        }
    }
    private var name: some View { Text(title).font(.nx(.headline, .semibold)).foregroundStyle(ink).lineLimit(1) }
    @ViewBuilder private var note: some View {
        if let count { Text(count).font(.nx(.subheadline)).foregroundStyle(Kit.muted).lineLimit(1) }
    }
}

extension PhoneFold where Trail == EmptyView {
    init(_ title: String, page: String, id: String, count: String? = nil, tint: Color? = nil, ink: Color = Kit.ink, said: String? = nil,
         startsOpen: Bool = true, held: Binding<Bool>? = nil, named: String? = nil, @ViewBuilder content: @escaping () -> Content) {
        self.init(title, page: page, id: id, count: count, tint: tint, ink: ink, said: said, startsOpen: startsOpen, held: held, named: named, trail: { EmptyView() }, content: content)
    }
}

struct FoldChevron: View {
    let open: Bool
    var body: some View {
        Image(systemName: "chevron.down").font(.system(size: 12, weight: .semibold)).foregroundStyle(Kit.muted)
            .rotationEffect(.degrees(open ? 180 : 0))
            .accessibilityHidden(true)
    }
}

/// The one quiet line under the bar: a few words that open to what they stand for, and stay as he left them. Shut unless said.
struct PhoneLine<Lead: View, Content: View>: View {
    let id: String
    /// What the line says while it is open (else its own words stay).
    var openTitle: String?
    @ViewBuilder let lead: Lead
    @ViewBuilder let content: () -> Content
    @AppStorage private var open: Bool
    @Environment(\.space) private var space

    init(page: String, id: String, openTitle: String? = nil, startsOpen: Bool = false,
         @ViewBuilder lead: () -> Lead, @ViewBuilder content: @escaping () -> Content) {
        self.id = id
        self.openTitle = openTitle
        self.lead = lead()
        self.content = content
        _open = AppStorage(wrappedValue: startsOpen, PhonePage.foldKey(page, id))
    }

    var body: some View {
        VStack(spacing: 0) {
            Button { withAnimation(.snappy(duration: 0.25)) { open.toggle() } } label: {
                HStack(spacing: 8) {
                    if open, let openTitle {
                        Text(openTitle).font(.nx(.subheadline)).foregroundStyle(Kit.muted).lineLimit(1)
                    } else {
                        lead
                    }
                    Spacer(minLength: 8)
                    FoldChevron(open: open)
                }
                .padding(.horizontal, 18)
                .frame(minHeight: max(44, space.row))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isButton)
            .accessibilityValue(open ? "Open" : "Closed")
            .accessibilityIdentifier("line-\(id)")
            if open { content() }
            Rectangle().fill(Kit.line).frame(height: 1).accessibilityHidden(true)
        }
    }
}

/// The quiet line where there is nothing to open: the words, and at the right what can be done about them (`PhoneNoteButton`).
struct PhoneNote<Lead: View, Acts: View>: View {
    @ViewBuilder let lead: Lead
    @ViewBuilder let acts: Acts
    @Environment(\.space) private var space

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                lead.font(.nx(.subheadline)).frame(maxWidth: .infinity, alignment: .leading)
                acts
            }
            .padding(.horizontal, 18)
            .frame(minHeight: max(44, space.row))
            Rectangle().fill(Kit.line).frame(height: 1).accessibilityHidden(true)
        }
    }
}

/// A press at the end of a `PhoneNote`, in the accent.
struct PhoneNoteButton: View {
    let title: String
    let id: String
    var said: String?
    var hint: String?
    let press: () -> Void

    var body: some View {
        Button(action: press) {
            Text(title).font(.nx(.subheadline, .medium)).foregroundStyle(Theme.accent).lineLimit(1).fixedSize()
                .frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(said ?? title)
        .accessibilityHint(hint ?? "")
        .accessibilityIdentifier(id)
    }
}

/// As tall as what it holds, up to `most`; from there it scrolls.
struct UpTo<Content: View>: View {
    let most: CGFloat
    @ViewBuilder let content: Content
    @State private var height: CGFloat = 0

    var body: some View {
        ScrollView(.vertical) {
            content.onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(height: min(most, max(44, height)))
    }
}

// MARK: the views

/// A page's views as one slim row under the bar (Day, 3 days, Week…): even widths, 34 points to see and 44 to press. A name too long
/// for its part gets smaller, it never breaks. `id` is the row's own, with the picked view's name as its label.
struct PhoneSwitch<T: Hashable>: View {
    struct Item {
        let value: T
        let title: String
        let id: String
    }
    let items: [Item]
    @Binding var selection: T
    let id: String

    var body: some View {
        HStack(spacing: 0) {
            ForEach(items, id: \.value) { item in
                let on: Bool = item.value == selection
                Button { withAnimation(.snappy(duration: 0.25)) { selection = item.value } } label: {
                    Text(item.title).font(.nx(.subheadline, on ? .semibold : .medium)).foregroundStyle(on ? Kit.ink : Kit.muted)
                        .lineLimit(1).minimumScaleFactor(0.6)
                        .padding(.horizontal, 4)
                        .frame(maxWidth: .infinity, minHeight: 28, maxHeight: 28)
                        .background(on ? Kit.ink.opacity(0.14) : Color.clear, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .padding(.horizontal, 3)
                        .frame(height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
                .accessibilityIdentifier(item.id)
            }
        }
        .background { RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous).fill(Kit.hover).padding(.vertical, 5) }
        .padding(.horizontal, 14)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(items.first { $0.value == selection }?.title ?? "")
        .accessibilityIdentifier(id)
    }
}

// MARK: the week

/// What a day of the strip does with a task dropped on it (the Planner's).
struct WeekStripDrop {
    /// the day a drag is over
    let hot: Binding<String?>
    let take: ([String], String) -> Bool
}

/// Seven days side by side: the letter, the number and how full the day is. A press picks one; a swipe goes a week on.
struct PhoneWeekStrip: View {
    let week: [String]
    let today: String
    let picked: Set<String>
    /// How full each day is (empty: not said).
    var loads: [String: WeekPlan.Day] = [:]
    /// A task can be dropped on a day.
    var drops: WeekStripDrop?
    /// The line under it (off where the page draws its own under what follows).
    var ruled = true
    let pick: (String) -> Void
    let turn: (Int) -> Void

    var body: some View {
        let scale: Int = DayShape.scale(week.compactMap { loads[$0] }.map { (load: $0.load, free: $0.free) })
        HStack(spacing: 0) {
            ForEach(week, id: \.self) { d in
                Button { withAnimation(.snappy) { pick(d) } } label: { day(d, scale) }
                    .buttonStyle(.plain)
                    .background(drops?.hot.wrappedValue == d ? Theme.accent.opacity(0.18) : Color.clear, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .modifier(DayDrop(enabled: drops != nil, day: d, hot: drops?.hot ?? .constant(nil)) { ids in drops?.take(ids, d) ?? false })
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(spoken(d))
                    .accessibilityAddTraits(picked.contains(d) ? [.isButton, .isSelected] : .isButton)
                    .accessibilityIdentifier("week-day-\(d)")
                    .modifier(StepActions(step: turn))
            }
        }
        .padding(.horizontal, 8).padding(.bottom, 6)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .contentShape(Rectangle())
        // (beside the press on a day: a drag this long is no press)
        .simultaneousGesture(DragGesture(minimumDistance: 24).onEnded { v in
            let dx = v.translation.width
            if abs(dx) > 50 && abs(dx) > abs(v.translation.height) * 1.5 { withAnimation(.snappy) { turn(dx < 0 ? 1 : -1) } }
        })
        .overlay(alignment: .bottom) { if ruled { Rectangle().fill(Kit.line).frame(height: 1).accessibilityHidden(true) } }
    }

    private func day(_ d: String, _ scale: Int) -> some View {
        let on = picked.contains(d), isToday = d == today
        return VStack(spacing: 2) {
            Text(String(TodayView.weekday(d, short: true).prefix(1))).font(.nx(size: 12, .medium))
                .foregroundStyle(isToday ? Theme.accent : Kit.muted)
            Text(String(Int(d.suffix(2)) ?? 0)).font(.nx(size: 17, .bold, display: true))
                .foregroundStyle(on ? Kit.onAccent : isToday ? Theme.accent : Kit.ink)
                .frame(width: 30, height: 30)
                .background(on ? Theme.accent : Color.clear, in: Circle())
            bar(d, scale).frame(width: 24, height: 3)
        }
        .frame(maxWidth: .infinity, minHeight: 50)
        .contentShape(Rectangle())
    }

    /// (a day gone by has only the track, as its head in the grid says nothing)
    @ViewBuilder
    private func bar(_ d: String, _ scale: Int) -> some View {
        if let load = loads[d] {
            if load.past { Capsule().fill(Kit.selected) } else { LoadBar(day: load, height: 3, scale: scale) }
        } else {
            Color.clear
        }
    }

    private func spoken(_ d: String) -> String {
        var out = Days.label(d) + (d == today ? ", today" : "")
        if let load = loads[d], !load.past { out += ", " + load.spoken }
        return out
    }
}

// MARK: the foot

/// The iPhone's foot: whether the tab bar has gone, with a round button for it at the left and the + at the right on one low line.
/// This is the only state of it: the system's own shrinking bar (`tabBarMinimizeBehavior`) goes by rules nothing can read, and the +
/// lay on the bar's Go. Read `low` in a small view of its own, never in RootView's body: it would draw the whole app again.
@MainActor @Observable
final class PhoneFootState {
    static let shared = PhoneFootState()
    private(set) var low = false
    /// The height the tab bar takes of a page (over the home indicator), as measured while it is there. A page keeps it free while the
    /// bar is gone, so nothing jumps and the page's end stays where it is.
    private(set) var barHeight: CGFloat = 49
    /// Counts the presses of the Calendar's + while the root draws it (on the low line); the Calendar watches it.
    var newEvents = 0
    /// The bar stays (FootHolds says why).
    @ObservationIgnored var held = false {
        didSet {
            if held != oldValue { NavTrace.note("foot held \(held)") }
            if held { reset() }
        }
    }
    @ObservationIgnored private var scroll = FootScroll()
    /// When the bar last went or came, and how long that takes with the page's own settling.
    @ObservationIgnored private var turned: CFTimeInterval = 0
    private static let settling: CFTimeInterval = 0.6
    /// Where the page was last while the bar went or came, and whether his finger took it anywhere in that time.
    private struct Late { var y: Double; var end: Double; var byHand: Bool }
    @ObservationIgnored private var late: Late?
    /// The scroll view his finger moved last: what another one does by itself says nothing.
    @ObservationIgnored private weak var mover: FootFinger?
    /// Goes up at every reset: a page still gliding from before it no longer counts, only a new touch does.
    @ObservationIgnored private(set) var round = 0

    func moved(to y: Double, end: Double, by finger: FootFinger) {
        guard !held, !TestSpeed.footStays else { return }
        let byHand: Bool = finger.moves && finger.round == round
        // while the bar goes or comes, the page's room changes under him, which takes the page along: at its end up a bar's height, at
        // its top for a moment back to the top. Only where it stands afterwards counts (from the top a fling to the end left the bar
        // there: it had come back on the way, and at the end there is no way down left that sends it off).
        if CACurrentMediaTime() - turned < Self.settling {
            guard byHand || mover === finger else { return }
            if mover !== finger {
                mover = finger
                scroll.moved(to: y, end: end, byHand: false)
            }
            late = Late(y: y, end: end, byHand: byHand || late?.byHand == true)
            return
        }
        late = nil
        if byHand && mover !== finger {
            mover = finger
            scroll.moved(to: y, end: end, byHand: false)
        } else if byHand || mover === finger {
            scroll.moved(to: y, end: end, byHand: byHand)
        }
        say()
    }

    /// For a UI test's failure (-NexusTestNavTrace): what his finger did, and whether the foot heeds it.
    func note(_ what: String, _ finger: FootFinger) {
        guard NavTrace.on else { return }
        NavTrace.note("\(what) \(finger.at) \(finger.round)=\(round)\(held ? " held" : "")\(mover === finger ? "" : " other")\(low ? " low" : "")")
    }

    /// The bar has gone or come: what the page did meanwhile counts now.
    private func settled(_ at: Int) {
        guard at == round, !held, let l = late, CACurrentMediaTime() - turned >= Self.settling else { return }
        late = nil
        scroll.moved(to: l.y, end: l.end, byHand: l.byHand)
        say()
    }

    /// The bar is back (another tab or page, the iPhone turned, its button pressed).
    func reset() {
        round += 1
        NavTrace.note("foot reset \(round)")
        late = nil
        mover = nil
        scroll.reset()
        say()
    }

    /// `foot`: what stands under a page while the bar is there, the home indicator's room with it.
    func measured(_ foot: CGFloat) {
        guard !low, !KeyboardWatch.shared.up else { return }
        let window = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first
        let bar: CGFloat = foot - (window?.safeAreaInsets.bottom ?? 0)
        if bar >= 40, bar <= 80, bar != barHeight { barHeight = bar }
    }

    private func say() {
        guard low != scroll.low else { return }
        turned = CACurrentMediaTime()
        NavTrace.note("foot low \(scroll.low)")
        withAnimation(.snappy) { low = scroll.low }
        let at: Int = round
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.settling + 0.05) { [weak self] in self?.settled(at) }
    }
}

/// Whether his finger moves a scroll view now (its glide after it too), and since which reset of the foot.
final class FootFinger {
    var moves = false
    var round = -1
    /// where the page is, for the trace
    var at = ""
}

private struct PhoneFootKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    /// This page stands over the iPhone's tab bar, so its scrolling moves the foot (not a page in a sheet, or beside a board).
    var overPhoneFoot: Bool {
        get { self[PhoneFootKey.self] }
        set { self[PhoneFootKey.self] = newValue }
    }
}

private struct FeedsFoot: ViewModifier {
    @Environment(\.overPhoneFoot) private var over
    @State private var finger = FootFinger()

    private struct At: Equatable { var y: Double; var end: Double }

    func body(content: Content) -> some View {
        // (what a scroll view does can be read from iOS 18 on; before, the bar stays)
        if #available(iOS 18.0, *) {
            content
                .onScrollPhaseChange { was, phase in
                    if phase == .interacting && !finger.moves { finger.round = PhoneFootState.shared.round }
                    finger.moves = phase == .interacting || phase == .decelerating
                    if over { PhoneFootState.shared.note("\(was)>\(phase)", finger) }
                }
                .onScrollGeometryChange(for: At.self) { g in
                    // (in steps of four points: this runs on every frame of a scroll)
                    let y: CGFloat = g.contentOffset.y + g.contentInsets.top
                    let end: CGFloat = g.contentSize.height + g.contentInsets.top + g.contentInsets.bottom - g.containerSize.height
                    return At(y: Double((y / 4).rounded() * 4), end: Double(end.rounded()))
                } action: { _, now in
                    finger.at = "\(Int(now.y))/\(Int(now.end))"
                    if over { PhoneFootState.shared.moved(to: now.y, end: now.end, by: finger) }
                }
        } else {
            content
        }
    }
}

extension View {
    /// The page's scroll view moves the foot. PhoneFoot does it for every page; one whose main scroll view isn't its first says it on that one.
    func feedsPhoneFoot() -> some View { modifier(FeedsFoot()) }
}

/// When the tab bar comes back and stays, for the whole tab view: another tab or page (`place`), the iPhone on its side (the timer and
/// the + stand beside the bar there), the keyboard, a page with a foot of its own, and the Undo bar, which would lie on the two low buttons.
struct FootHolds: ViewModifier {
    let place: [AnyHashable]
    @Environment(NexusStore.self) private var store
    @Environment(\.verticalSizeClass) private var tall

    func body(content: Content) -> some View {
        let holds: Bool = PhoneSideways.on(tall) || KeyboardWatch.shared.up || KeyboardWatch.shared.ownFoot || store.toast != nil
        content
            .onChange(of: holds, initial: true) { _, on in PhoneFootState.shared.held = on }
            .onChange(of: place) { _, _ in PhoneFootState.shared.reset() }
            .onChange(of: tall) { _, _ in PhoneFootState.shared.reset() }
    }
}

/// What floats at a page's foot (the timer, a recording, Nexus Live) stays where it is while the tab bar is gone: over the two low buttons.
struct OverLowFoot: ViewModifier {
    func body(content: Content) -> some View {
        content.padding(.bottom, PhoneFootState.shared.low ? PhoneFootState.shared.barHeight : 0)
    }
}

/// What stands in one of the foot's two places: over the tab bar (`low` false), or on the low line once the bar has gone. The one goes
/// down as the other comes from above, so it is seen as one + that moves.
struct FootPlace<Content: View>: View {
    let low: Bool
    @ViewBuilder let content: Content

    var body: some View {
        let on: Bool = PhoneFootState.shared.low == low
        ZStack {
            if on { content.transition(.offset(y: low ? -80 : 80).combined(with: .opacity)) }
        }
        .animation(.snappy, value: on)
    }
}

/// The tab bar while it has gone: the tab that shows, as a round button that brings the bar back.
struct PhoneTabsBack: View {
    let icon: String
    /// something waits on that tab (its badge, without the number)
    let waits: Bool

    var body: some View {
        Button { PhoneFootState.shared.reset() } label: {
            Image(systemName: icon)
                .font(.system(size: 20, weight: .medium))
                .foregroundStyle(Theme.accent)
                .frame(width: 56, height: 56)
                .modifier(RoundGlass())
                .overlay(alignment: .topTrailing) {
                    if waits { Circle().fill(Color(uiColor: .systemRed)).frame(width: 10, height: 10).padding(5) }
                }
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Show tabs")
        .accessibilityIdentifier("phone-tabs-back")
    }
}

private struct RoundGlass: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.glassEffect(.regular.interactive(), in: Circle())
        } else {
            content.background(.regularMaterial, in: Circle()).overlay { Circle().strokeBorder(Kit.line, lineWidth: 1) }
        }
    }
}

/// The floating +, the one look of it.
struct PhonePlus: View {
    let label: String
    let id: String
    let press: () -> Void

    /// What a page leaves free at its end, so its last row scrolls clear of the +: its size, the gap under it and a little air.
    static let room: CGFloat = 84

    var body: some View {
        Button(action: press) {
            Image(systemName: "plus")
                .font(.nx(.title2, .semibold))
                .foregroundStyle(Kit.onAccent)
                .frame(width: 56, height: 56)
                .background(Theme.accent, in: Circle())
                .shadow(color: .black.opacity(0.2), radius: 8, y: 3)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityIdentifier(id)
    }

    /// Whether something at this place on the screen would lie under the +, in either of its places.
    nonisolated static func covers(_ r: CGRect, on screen: CGSize) -> Bool {
        r.maxX > screen.width - 82 && r.maxY > screen.height - 165
    }
}
