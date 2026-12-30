import SwiftUI
import NexusCore
import UserNotifications

/// What Settings knows as it opens, from what the app already holds: nothing here reads a file or asks the network.
@MainActor
enum SettingsFacts {
    static func now(store: NexusStore, sync: SyncService, calendar: CalendarStore, reminders: ReminderCenter, clashes: Int?) -> SettingsNeeds.Facts {
        if let made = seeded { return made }
        let s = store.snapshot
        let account = ClaudeAccount.shared
        var f = SettingsNeeds.Facts()
        f.device = Device.name
        f.folderFound = s.isDataFolder
        f.readOnly = s.readOnlyReason
        f.fileProblems = s.problems.count
        f.sync = state(sync.status)
        f.waiting = sync.waitingHere
        f.conflicts = sync.conflictCopies.count
        f.notSynced = sync.problems.count
        f.lastSynced = sync.lastSynced
        f.calendars = calendar.canRead ? .allowed : calendar.notAsked ? .notAsked : .refused
        f.remindersOn = reminders.settings.on
        f.notices = access(reminders.allowed)
        f.claudeOnKey = account.mode == .api
        f.hasKey = account.hasKey
        f.hubSet = !sync.hubAddress.isEmpty && !sync.token.isEmpty
        f.installUntil = ThisInstall.expiry
        f.shortcutClashes = clashes
        return f
    }

    private static func state(_ s: SyncService.Status) -> SettingsNeeds.Sync {
        switch s {
        case .off: return .off
        case .notSetUp: return .notSetUp
        case .connecting, .syncing: return .working
        case .upToDate: return .inSync
        case .offline: return .offline
        case .problem(let why): return .problem(why)
        case .paused(let paths): return .held(paths.count)
        case .choose: return .choose
        case .notDataFolder: return .noFolder
        case .hubEmpty: return .hubEmpty
        }
    }

    private static func access(_ a: UNAuthorizationStatus) -> SettingsNeeds.Access {
        switch a {
        case .denied: return .refused
        case .authorized, .provisional, .ephemeral: return .allowed
        // (the app asks for this one by itself, so not asked yet says nothing)
        default: return .unknown
        }
    }

    /// `-NexusTestSettings needs|well|stopped` (UITests/SettingsLookTests): made-up facts, since a simulator can't be offline for two days.
    private static let seeded: SettingsNeeds.Facts? = {
        let args: [String] = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "-NexusTestSettings"), i + 1 < args.count else { return nil }
        var f = SettingsNeeds.Facts()
        f.device = Device.name
        f.calendars = .allowed
        f.notices = .allowed
        f.claudeOnKey = true
        f.hasKey = true
        f.sync = .inSync
        f.lastSynced = Date()
        f.shortcutClashes = 0
        if args[i + 1] == "needs" {
            f.notices = .refused
            f.conflicts = 2
            f.hasKey = false
        }
        // (the sections that say their own need first)
        if args[i + 1] == "stopped" {
            f.calendars = .refused
            f.sync = .problem("The hub has no room left.")
        }
        return f
    }()
}

/// The facts, from any part of Settings: the list, Needs you, and a section that says its own need first.
struct SettingsLook: DynamicProperty {
    @Environment(NexusStore.self) private var store
    @Environment(SyncService.self) private var sync
    @Environment(CalendarStore.self) private var cal
    @Environment(ReminderCenter.self) private var reminders

    @MainActor func facts(clashes: Int? = nil) -> SettingsNeeds.Facts {
        SettingsFacts.now(store: store, sync: sync, calendar: cal, reminders: reminders, clashes: clashes)
    }

    @MainActor func first(on section: String) -> [SettingsNeeds.Need] {
        let f = facts()
        return SettingsNeeds.first(on: section, f, needs: SettingsNeeds.needs(f, now: Date()))
    }
}

/// An open page's name and, under it, where it shows or what it is for.
struct SettingsTitle: View {
    let name: String
    let about: String?
    @Environment(\.horizontalSizeClass) private var across

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            // (the iPhone's bar has the name)
            if !(Device.isPhone && across == .compact) {
                Text(name).font(.nx(.title2, .semibold)).foregroundStyle(Kit.ink)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("settings-title")
            }
            if let about {
                Text(about).font(.nx(.subheadline)).foregroundStyle(Kit.muted)
                    .accessibilityIdentifier("settings-about-line")
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct SettingsTitledKey: EnvironmentKey { static let defaultValue: String? = nil }

extension EnvironmentValues {
    /// the section whose name stands as the page's title
    var settingsTitled: String? {
        get { self[SettingsTitledKey.self] }
        set { self[SettingsTitledKey.self] = newValue }
    }
}

/// A section's own heading: left out under the page's title, which says it already; there when sections stand together (Find).
struct SettingsHeading: View {
    let name: String
    let key: String
    @Environment(\.settingsTitled) private var titled

    init(_ name: String, key: String) { self.name = name; self.key = key }

    var body: some View {
        if titled != key { Text(name) }
    }
}

/// Needs you: each thing with its press. When the last one is met while he is here, it says that all is well.
struct SettingsNeedsList: View {
    let needs: [SettingsNeeds.Need]
    let line: String
    /// a section opens beside the list (`open`), not as a page
    let wide: Bool
    let open: (String) -> Void
    @Environment(\.space) private var space

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: space.partGap / 2) {
                SettingsTitle(name: "Needs you", about: needs.isEmpty ? nil : "Each with the press that fixes it.")
                    .padding(.bottom, space.partGap / 2)
                ForEach(needs) { SettingsNeedRow(need: $0, wide: wide, open: open) }
                if needs.isEmpty {
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Image(systemName: "checkmark.circle").foregroundStyle(Theme.planned).accessibilityHidden(true)
                        Text(line).foregroundStyle(Kit.ink)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("settings-line")
                    }
                    .font(.nx(.body))
                }
            }
            // (a form's words start 20 points into its row, 40 in all: beside the list the title stays put from page to page. Not a form
            // itself: a row there takes every link in it for its own)
            .frame(maxWidth: 820)
            .padding(.horizontal, wide ? 40 : space.colPad).padding(.top, wide ? space.partGap : 4).padding(.bottom, space.partGap)
            .frame(maxWidth: .infinity)
        }
        .accessibilityIdentifier("settings-needs")
    }
}

/// Needs you on a page of its own (the iPhone, a narrow window). It reads the facts itself, so a need met while it is open goes.
struct SettingsNeedsPage: View {
    @State var clashes: Int?
    private let look = SettingsLook()
    @Environment(\.horizontalSizeClass) private var across

    var body: some View {
        let facts = look.facts(clashes: clashes)
        let needs = SettingsNeeds.needs(facts, now: Date())
        SettingsNeedsList(needs: needs, line: SettingsNeeds.line(facts, needs: needs), wide: false) { _ in }
            .background(Kit.page)
            .navigationTitle("Needs you")
            .navigationBarTitleDisplayMode(.inline)
            .titleOnScroll("Needs you", on: !(Device.isPhone && across == .compact))
            .phoneName("Needs you", wordsId: "settings-title", taken: 24)
            .task { clashes = ShortcutConflicts.errorCount(ShortcutConflicts.compute(ShortcutCenter.shared.ipad)) }
    }
}

/// The needs a section's page says before its settings (which: SettingsNeeds.first).
struct SettingsNeedsHere: View {
    let section: String
    private let look = SettingsLook()

    init(_ section: String) { self.section = section }

    var body: some View {
        let needs = look.first(on: section)
        if !needs.isEmpty {
            Section {
                ForEach(needs) { SettingsNeedRow(need: $0, wide: true, here: true) { _ in } }
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }
        }
    }
}

/// One thing that needs him, on a soft card: what it is, why it matters, and the press.
struct SettingsNeedRow: View {
    let need: SettingsNeeds.Need
    let wide: Bool
    /// on its section's own page: a press that would only open that page is left out
    var here = false
    let open: (String) -> Void
    @Environment(\.space) private var space
    @Environment(SyncService.self) private var sync
    @Environment(CalendarStore.self) private var cal
    @Environment(\.openURL) private var openURL
    @Environment(\.dynamicTypeSize) private var type
    @State private var addingKey = false

    var body: some View {
        let big = type.isAccessibilitySize
        let layout = big ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10)) : AnyLayout(HStackLayout(alignment: .center, spacing: 12))
        layout {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Image(systemName: "exclamationmark.triangle").font(.nx(.subheadline)).foregroundStyle(need.bad ? Theme.late : Theme.soon)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(need.text).font(.nx(.body, .semibold)).foregroundStyle(Kit.ink)
                    Text(need.sub).font(.nx(.subheadline)).foregroundStyle(Kit.muted)
                }
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("settings-need-" + need.id)
            }
            if !big { Spacer(minLength: 0) }
            if !(here && need.press == .page) { press }
        }
        .padding(.horizontal, space.colPad).padding(.vertical, 10)
        .frame(minHeight: space.row2)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Kit.warnWash, in: RoundedRectangle(cornerRadius: Kit.surfaceRadius, style: .continuous))
        .sheet(isPresented: $addingKey) {
            ClaudeKeyForm { addingKey = false }
                .padding(24)
                .presentationDetents([.height(280)])
        }
    }

    private var word: some View {
        Text(need.button).font(.nx(.subheadline, .semibold)).lineLimit(1).fixedSize().frame(minHeight: 30)
    }

    /// (a page is pushed by a link, never by state: a page this screen adds itself doesn't survive the path stack, ci-lessons Dec 2)
    @ViewBuilder private var press: some View {
        Group {
            if need.press == .shortcuts {
                NavigationLink { ShortcutsView() } label: { word }
            } else if need.press == .page && !wide {
                NavigationLink { SettingsPage(key: need.section) } label: { word }
            } else {
                Button { act() } label: { word }
            }
        }
        .softButton()
        .accessibilityLabel("\(need.button), \(need.text)")
        .accessibilityIdentifier("settings-fix-" + need.id)
    }

    private func act() {
        switch need.press {
        case .page, .shortcuts: open(need.section)
        case .syncNow: sync.syncNow()
        case .askCalendars: Task { await cal.requestAccess() }
        case .appSettings: if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
        case .noticeSettings: if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) }
        case .addKey: addingKey = true
        }
    }
}

/// Needs you while something does, then the sections in their groups. With `pick` a press chooses one (the list beside the section); without it each row opens a page.
struct SettingsList: View {
    let groups: [SettingsGroups.Group]
    let marks: [String: SettingsNeeds.Mark]
    /// how many things need him; none, no row
    let needs: Int
    /// for the page Needs you opens (counted by SettingsView)
    var clashes: Int?
    let open: String?
    let pick: ((String) -> Void)?
    @Environment(\.space) private var space
    @Environment(\.horizontalSizeClass) private var across
    /// the iPhone's parts, kept as he left them (a search shows what it finds without them: SettingsView)
    private let folds = PhoneFolds("settings")
    private var phone: Bool { pick == nil && Device.isPhonePage(across) }

    var body: some View {
        VStack(alignment: .leading, spacing: phone ? 8 : space.partGap) {
            if needs > 0 { needsRow }
            ForEach(groups) { g in
                VStack(alignment: .leading, spacing: 2) {
                    if phone {
                        // shut, it still says that something in it needs him
                        let asks: Int = g.keys.filter { marks[$0]?.needs == true }.count
                        let held: Binding<Bool> = folds(g.name)
                        FoldHead(g.name, count: held.wrappedValue || asks == 0 ? "\(g.keys.count)" : "\(asks) needs you", id: "settings-part-" + g.name, held: held)
                        if held.wrappedValue { rows(g) }
                    } else {
                        Text(g.name).font(.nx(pick == nil ? .headline : .footnote, pick == nil ? .semibold : .medium))
                            .foregroundStyle(pick == nil ? Kit.ink : Kit.muted)
                            .padding(.horizontal, pick == nil ? 0 : 12).padding(.bottom, 4)
                            .accessibilityAddTraits(.isHeader)
                            .accessibilityIdentifier("settings-part-" + g.name)
                        rows(g)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func rows(_ g: SettingsGroups.Group) -> some View {
        ForEach(g.keys, id: \.self) { key in
            row(key)
            if pick == nil && key != g.keys.last {
                Rectangle().fill(Kit.line).frame(height: 1).padding(.leading, 38)
            }
        }
    }

    private var needsRow: some View {
        Group {
            if let pick {
                Button { pick(SettingsGroups.needsYou) } label: { needsLabel }
            } else {
                NavigationLink { SettingsNeedsPage(clashes: clashes) } label: { needsLabel }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Needs you")
        .accessibilityValue("\(needs)")
        .accessibilityAddTraits(open == SettingsGroups.needsYou ? .isSelected : [])
        .accessibilityIdentifier("settings-section-" + SettingsGroups.needsYou)
    }

    private var needsLabel: some View {
        SettingsRowLabel(name: "Needs you", icon: "exclamationmark.triangle", mark: .init("\(needs)", needs: true), leaves: pick == nil,
                         on: open == SettingsGroups.needsYou, list: pick != nil)
    }

    private func row(_ key: String) -> some View {
        link(key)
            .buttonStyle(.plain)
            .accessibilityAddTraits(open == key ? .isSelected : [])
            .accessibilityIdentifier("settings-section-" + key)
    }

    @ViewBuilder private func link(_ key: String) -> some View {
        switch key {
        case "smarthome": NavigationLink { SmartHomeView() } label: { label(key, leaves: true) }
        case "shortcuts": NavigationLink { ShortcutsView() } label: { label(key, leaves: true) }
        case "voice": VoiceSettingsLink { label(key, leaves: true) }
        case "duet": NavigationLink { ActionsView(start: .claude) } label: { label(key, leaves: true) }
        default:
            if let pick {
                Button { pick(key) } label: { label(key, leaves: false) }
            } else {
                NavigationLink { SettingsPage(key: key) } label: { label(key, leaves: true) }
            }
        }
    }

    private func label(_ key: String, leaves: Bool) -> some View {
        SettingsRowLabel(name: SettingsFind.name(of: key), icon: Self.icons[key] ?? "gearshape", mark: marks[key], leaves: leaves,
                         on: open == key, list: pick != nil)
    }

    private static let icons: [String: String] = [
        "calendar": "calendar", "reminders": "bell", "live": "timer", "widgets": "square.grid.2x2",
        "sync": "arrow.triangle.2.circlepath", "laptop": "laptopcomputer", "share": "square.and.arrow.up", "smarthome": "lightbulb",
        "claude": "sparkle", "chat": "bubble.left", "tutor": "graduationcap", "recordings": "waveform", "usage": "chart.bar",
        "voice": "text.quote", "duet": "clock.arrow.circlepath", "look": "circle.lefthalf.filled", "notes": "note.text", "shortcuts": "keyboard",
        "folder": "folder", "about": "info.circle",
    ]
}

/// To My writing voice. On the iPad a page of the stack's path, so Cmd+click opens it in a new tab (as StudyPageRow's link).
struct VoiceSettingsLink<L: View>: View {
    @Environment(\.pushPage) private var pushPage
    @ViewBuilder let label: () -> L

    var body: some View {
        if pushPage != nil, !Device.isPhone {
            NavigationLink(value: Screen.voice, label: label)
        } else {
            NavigationLink(destination: { MyVoiceView() }, label: label)
        }
    }
}

/// A section's row: its name, a word when one is known, and an arrow when it opens a page.
struct SettingsRowLabel: View {
    let name: String
    let icon: String
    let mark: SettingsNeeds.Mark?
    let leaves: Bool
    let on: Bool
    /// in the list beside a section (tighter, washed when it is the open one)
    let list: Bool
    @Environment(\.space) private var space

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon).font(.system(size: list ? 15 : 17, weight: .regular)).foregroundStyle(on ? Kit.ink : Kit.muted)
                .frame(width: 26)
                .accessibilityHidden(true)
            // the word goes under the name when both don't fit
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { title.lineLimit(1); Spacer(minLength: 8); word }
                VStack(alignment: .leading, spacing: 2) { title; word }.frame(maxWidth: .infinity, alignment: .leading)
            }
            if leaves {
                Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold)).foregroundStyle(Kit.faint).accessibilityHidden(true)
            }
        }
        .padding(.horizontal, list ? 12 : 0).padding(.vertical, 6)
        .frame(minHeight: space.row)
        .background(on ? Kit.selected : Color.clear, in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
        .contentShape(Rectangle())
    }

    private var title: some View {
        Text(name).font(.nx(list ? .subheadline : .body, on ? .semibold : .regular)).foregroundStyle(Kit.ink)
    }

    @ViewBuilder private var word: some View {
        if let mark {
            Text(mark.word).font(.nx(list ? .footnote : .subheadline)).foregroundStyle(mark.needs ? Theme.soon : Kit.muted).lineLimit(1)
        }
    }
}
