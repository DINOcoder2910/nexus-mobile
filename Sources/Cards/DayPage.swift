import SwiftUI
import NexusCore

/// A day's page (`.dayPage(day)`, nexus desktop/src/brain/DayPage.tsx): his own words for the day, and beside them, or under them where it
/// is narrow, what the day already holds (DayHeld.swift). The arrows, Today and the month go from day to day in place, so Back leaves the page.
struct DayPage: View {
    let day: String
    let go: (Screen) -> Void
    /// In a pane beside a board on the iPad, which has no bar: its ⋯ stands in the page's head.
    var barless = false
    @Environment(NexusStore.self) private var store
    @State private var shown: String?
    @State private var width: CGFloat = 0
    @State private var pages: Set<String> = []
    @State private var picking = false

    private var at: String { shown ?? day }
    private var wide: Bool { !Device.isPhone && width >= 820 }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                head
                // (one layout or the other, so the text editor stays the same one as the page's width changes)
                let row = wide ? AnyLayout(HStackLayout(alignment: .top, spacing: 48)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 30))
                row {
                    DayPageBody(day: at).id(at).frame(maxWidth: 760, alignment: .leading)
                    VStack(alignment: .leading, spacing: 26) {
                        if wide { DayMonth(day: at, today: store.today, pages: pages, pick: turn) }
                        DayHeld(day: at, go: go).id(at)
                    }
                    .frame(maxWidth: wide ? 310 : .infinity, alignment: .leading)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, Device.isPhone ? phoneEdge : wide ? 44 : 28)
            .padding(.top, 12)
            .padding(.bottom, 100)
        }
        .scrollDismissesKeyboard(.interactively)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .accessibilityIdentifier("day-page")
        .background(Kit.page)
        .navigationTitle("Day")
        .modifier(NameOnPage())
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { if !barless { ToolbarItem(placement: .primaryAction) { menu } } }
        .preferredColorScheme(ProcessInfo.processInfo.arguments.contains("-NexusTestDark") ? .dark : nil)
        .task { await readPages() }
        .onReceive(NotificationCenter.default.publisher(for: NexusStore.wrote)) { heard($0) }
        .onReceive(NotificationCenter.default.publisher(for: NexusStore.readAgain)) { heard($0) }
        // a link to the day this page was opened on, pressed after he went on to another: the page is on top already
        .onReceive(NotificationCenter.default.publisher(for: PagePushes.name)) { n in
            if case .dayPage(let d)? = n.userInfo?["screen"] as? Screen, d == day { shown = nil }
        }
    }

    private func turn(_ d: String) {
        picking = false
        shown = d
    }

    // MARK: the head

    private var near: String {
        switch Days.between(store.today, at) {
        case 0: return "Today"
        case 1: return "Tomorrow"
        case -1: return "Yesterday"
        default: return ""
        }
    }

    private var head: some View {
        HStack(alignment: .center, spacing: 4) {
            VStack(alignment: .leading, spacing: 2) {
                Text(near.isEmpty ? TodayView.weekday(at) : "\(near), \(TodayView.weekday(at))").font(.nx(.subheadline, .medium)).foregroundStyle(Kit.muted)
                Text(TodayView.dayMonth(at) + (at.prefix(4) == store.today.prefix(4) ? "" : " " + at.prefix(4)))
                    .font(.nx(size: wide ? 34 : 26, .bold, display: true)).foregroundStyle(Kit.ink)
                    .lineLimit(1).minimumScaleFactor(0.7)
                    .accessibilityIdentifier("day-title")
            }
            Spacer(minLength: 4)
            arrow("chevron.left", "The day before", "day-prev") { turn(Days.add(at, -1)) }
            Button("Today") { turn(store.today) }
                .buttonStyle(.plain).font(.nx(.subheadline, .medium)).lineLimit(1).fixedSize()
                .foregroundStyle(at == store.today ? Kit.faint : Theme.accent)
                .disabled(at == store.today)
                .frame(minHeight: 44)
                .accessibilityIdentifier("day-today")
            arrow("chevron.right", "The day after", "day-next") { turn(Days.add(at, 1)) }
            if !wide {
                arrow("calendar", "Another day", "day-month-open") { picking = true }
                    .cardPop($picking) { DayMonth(day: at, today: store.today, pages: pages, pick: turn) }
            }
            if barless { menu.frame(width: 44, height: 44).foregroundStyle(Kit.muted) }
        }
    }

    private func arrow(_ icon: String, _ says: String, _ id: String, press: @escaping () -> Void) -> some View {
        Button(action: press) { Image(systemName: icon).frame(width: 44, height: 44).contentShape(Rectangle()) }
            .buttonStyle(.plain).foregroundStyle(Kit.muted)
            .accessibilityLabel(says).accessibilityIdentifier(id)
    }

    private var menu: some View {
        Menu {
            Button {
                store.calendarDay = at
                go(.calendar)
            } label: { Label("Open in the Calendar", systemImage: "calendar") }.accessibilityIdentifier("day-calendar")
            Button {
                UIPasteboard.general.string = DayPageFile.link(at)
                store.toast = .init(message: "Link copied: paste it in any note or board")
            } label: { Label("Copy a link to it", systemImage: "link") }.accessibilityIdentifier("day-copy-link")
        } label: { Image(systemName: "ellipsis.circle") }
            .accessibilityLabel("More").accessibilityIdentifier("day-more")
    }

    // MARK: the days with a page

    private func heard(_ n: Notification) {
        if let touched = n.userInfo?["touched"] as? [String], !touched.contains(where: { $0.hasPrefix("journal") }) { return }
        Task { await readPages() }
    }
    private func readPages() async {
        let folder = store.folder
        let v = try? await Task.detached(priority: .utility) { try SharedBackend.shared.call("dayPages", [], folder: folder) }.value
        if let v { pages = DayPageFile.days(v) }
    }
}

/// The day's words, in the app's own editor.
private struct DayPageBody: View {
    let day: String
    @Environment(NexusStore.self) private var store
    @State private var model: DayPageModel?

    var body: some View {
        Group {
            if let model {
                switch model.state {
                case .reading: LoadingNote(what: "the day’s page")
                case .failed(let why): ProblemNote(what: "This day didn’t open", details: why, id: "day-problem") { Task { await model.read() } }
                case .open: written(model)
                }
            } else { Color.clear.frame(height: 220) }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .task {
            let m = DayPageModel.of(day, store)
            model = m
            await m.read()
            m.save() // (words an earlier save couldn't write)
        }
        .onReceive(NotificationCenter.default.publisher(for: NexusStore.wrote)) { model?.heard($0) }
        .onReceive(NotificationCenter.default.publisher(for: NexusStore.readAgain)) { model?.heard($0) }
        // (the app's own word for it: beside a board the page has no scene to read a phase from)
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willResignActiveNotification)) { _ in model?.save() }
        .onDisappear { model?.save() }
    }

    private func written(_ m: DayPageModel) -> some View {
        @Bindable var m = m
        return RichTextField(text: $m.text, placeholder: "Write here. / for blocks, @ to mention a card", minHeight: 260, size: 17,
                             editable: store.snapshot.readOnlyReason == nil, id: "day-words", focus: $m.writing)
            .onChange(of: m.writing) { _, on in if !on { m.save() } }
    }
}

/// A small month: a dot under each day with a page; a day pressed is gone to.
struct DayMonth: View {
    let day: String
    let today: String
    let pages: Set<String>
    let pick: (String) -> Void
    /// a month turned to by its arrows
    @State private var turned: String?

    private var month: String { turned ?? DayLayout.monthStart(day) }

    var body: some View {
        let grid = DayLayout.monthGrid(month)
        VStack(spacing: 2) {
            HStack(spacing: 0) {
                Text(name).font(.nx(.headline, .semibold)).foregroundStyle(Kit.ink).accessibilityIdentifier("day-month-name")
                Spacer(minLength: 8)
                step("chevron.left", "The month before", -1)
                step("chevron.right", "The month after", 1)
            }
            HStack(spacing: 0) {
                ForEach(Array(["M", "T", "W", "T", "F", "S", "S"].enumerated()), id: \.offset) { _, d in
                    Text(d).font(.nx(.caption)).foregroundStyle(Kit.faint).frame(maxWidth: .infinity)
                }
            }
            .accessibilityHidden(true)
            ForEach(0..<6, id: \.self) { w in
                let week = Array(grid[(w * 7)..<(w * 7 + 7)])
                if week.contains(where: { $0.prefix(7) == month.prefix(7) }) {
                    HStack(spacing: 0) { ForEach(week, id: \.self) { d in cell(d) } }
                }
            }
        }
        .onChange(of: day) { _, _ in turned = nil }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("day-month")
    }

    private var name: String {
        guard let d = Days.date(month) else { return month }
        return d.formatted(.dateTime.month(.wide).year())
    }

    private func step(_ icon: String, _ says: String, _ n: Int) -> some View {
        Button { turned = DayLayout.addMonths(month, n) } label: { Image(systemName: icon).font(.system(size: 14, weight: .medium)).frame(width: 44, height: 44).contentShape(Rectangle()) }
            .buttonStyle(.plain).foregroundStyle(Kit.muted).accessibilityLabel(says)
    }

    private func cell(_ d: String) -> some View {
        let on = d == day, inside = d.prefix(7) == month.prefix(7), has = pages.contains(d)
        let ink: Color = on ? Color.white : d == today ? Theme.accent : inside ? Kit.ink : Kit.faint
        return Button { pick(d) } label: {
            VStack(spacing: 1) {
                Text(String(Int(d.suffix(2)) ?? 0)).font(.nx(.footnote, on || d == today ? .semibold : .regular)).foregroundStyle(ink)
                    .frame(width: 28, height: 28)
                    .background(on ? Theme.accent : Color.clear, in: Circle())
                Circle().fill(has ? Theme.accent : Color.clear).frame(width: 4, height: 4)
            }
            .frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(TodayView.dayMonth(d))\(has ? ", has a page" : "")")
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier("day-cell-" + d)
    }
}
