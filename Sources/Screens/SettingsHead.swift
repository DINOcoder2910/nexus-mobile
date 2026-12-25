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

    /// `-NexusTestSettings needs|well` (UITests/SettingsLookTests): made-up facts, since a simulator can't be offline for two days.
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
        return f
    }()
}

/// The top of Settings: how things stand in one line, then each thing that needs him with its press.
struct SettingsHead: View {
    let needs: [SettingsNeeds.Need]
    let line: String
    /// how many show before "Show all"
    let most: Int
    /// a section opens beside the list (`open`), not as a page
    let wide: Bool
    let open: (String) -> Void
    @State private var all = false

    var body: some View {
        // (one more than fits shows as itself: "Show 1 more" takes the same room)
        let shown = all || needs.count <= most + 1 ? needs : Array(needs.prefix(most))
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Circle().fill(tone).frame(width: 9, height: 9).alignmentGuide(.firstTextBaseline) { $0[.bottom] + 3 }
                    .accessibilityHidden(true)
                Text(line).font(.nx(needs.isEmpty ? .title3 : .title2, .semibold)).foregroundStyle(Kit.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("settings-line")
            }
            .padding(.bottom, needs.isEmpty ? 4 : 10)
            ForEach(shown) { n in
                Rectangle().fill(Kit.line).frame(height: 1)
                SettingsNeedRow(need: n, wide: wide, open: open)
            }
            if shown.count < needs.count {
                Rectangle().fill(Kit.line).frame(height: 1)
                Button { withAnimation(Kit.snap) { all = true } } label: {
                    Text("Show \(needs.count - shown.count) more").font(.nx(.subheadline, .medium)).foregroundStyle(Kit.muted)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("settings-needs-more")
            }
            if !needs.isEmpty { Rectangle().fill(Kit.line).frame(height: 1) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var tone: Color {
        if needs.isEmpty { return Theme.planned }
        return needs.contains(where: \.bad) ? Theme.late : Theme.soon
    }
}

/// One thing that needs him: what it is, why it matters, and the press.
struct SettingsNeedRow: View {
    let need: SettingsNeeds.Need
    let wide: Bool
    let open: (String) -> Void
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
                Circle().fill(need.bad ? Theme.late : Theme.soon).frame(width: 7, height: 7)
                    .alignmentGuide(.firstTextBaseline) { $0[.bottom] + 2 }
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
            press
        }
        .padding(.vertical, 10)
        .frame(minHeight: 60)
        .frame(maxWidth: .infinity, alignment: .leading)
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

/// The sections in their groups. With `pick` a press chooses one (the list beside the section); without it each row opens a page.
struct SettingsList: View {
    let groups: [SettingsGroups.Group]
    let marks: [String: SettingsNeeds.Mark]
    let open: String?
    let pick: ((String) -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: pick == nil ? 26 : 18) {
            ForEach(groups) { g in
                VStack(alignment: .leading, spacing: 2) {
                    Text(g.name).font(.nx(pick == nil ? .headline : .footnote, pick == nil ? .semibold : .medium))
                        .foregroundStyle(pick == nil ? Kit.ink : Kit.muted)
                        .padding(.horizontal, pick == nil ? 0 : 12).padding(.bottom, 4)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("settings-part-" + g.name)
                    ForEach(g.keys, id: \.self) { key in
                        row(key)
                        if pick == nil && key != g.keys.last {
                            Rectangle().fill(Kit.line).frame(height: 1).padding(.leading, 38)
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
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
        .frame(minHeight: list ? 44 : 52)
        .background(on ? Kit.selected : Color.clear, in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
        .contentShape(Rectangle())
    }

    private var title: some View {
        Text(name).font(.nx(list ? .subheadline : .body, on ? .semibold : .regular)).foregroundStyle(Kit.ink)
    }

    @ViewBuilder private var word: some View {
        if let mark {
            HStack(spacing: 6) {
                if mark.needs { Circle().fill(Theme.soon).frame(width: 6, height: 6) }
                Text(mark.word).font(.nx(list ? .footnote : .subheadline)).foregroundStyle(mark.needs ? Theme.soon : Kit.muted).lineLimit(1)
            }
        }
    }
}
