import SwiftUI
import NexusCore

/// Study with friends on the iPad and iPhone (the laptop's Study with friends, nexus desktop/src/friends): study groups are Messages
/// groups (NexusCore StudyFold reads them), each with who studies now, a leaderboard for today, this week or this month, a shared
/// session to join, and the group's chat. This device shares its own timer with its groups (StudyShare), as the laptop does.
struct StudyMember: Identifiable {
    var id: String
    var name: String
    var me: Bool
    var tally: StudyFold.Tally?
    var live: StudyFold.Live?
    /// days in a row with half an hour studied, and the last of them
    var row: StudyRoom.Row?
    /// inside the group's session: they count as studying, timer or not
    var inSession = false

    var studying: Bool { inSession || (live != nil && live?.brk == nil) }

    /// my own time has the running timer in it already; a friend's has what theirs added since their last total
    func time(_ range: String, today: String, now: Double) -> Double {
        StudyRoom.time(tally, live: me ? nil : live, range: range, today: today, now: now)
    }
}

struct StudyGroup: Identifiable {
    var id: String
    var title: String
    var goal: Int
    var members: [StudyMember]
    var session: StudyFold.Session?
    var unread = 0

    var studying: Int { members.filter(\.studying).count }
}

extension MessagesService {
    /// every study group, with each member's tally and live status (mine from this device's timer)
    func studyGroups(at: Date = Date()) -> [StudyGroup] {
        let now: Double = at.timeIntervalSince1970 * 1000
        var unread: [String: Int]?
        var out: [StudyGroup] = []
        for c in convs {
            let ls = lines(of: c.id)
            guard let goal = StudyFold.goal(ls) else { continue }
            let ts = StudyFold.tallies(ls)
            let inARow = StudyRoom.inARow(ls)
            let session = StudyFold.session(ls, now: now)
            var members: [StudyMember] = []
            for p in c.members {
                let inIt: Bool = session?.going.contains(p) == true
                if p == me {
                    members.append(StudyMember(id: p, name: "You", me: true, tally: StudyShare.myTally(now: at), live: StudyShare.timer(), row: inARow[p], inSession: inIt))
                } else {
                    var live = studying[p]
                    if let l = live, now - l.at > StudyFold.staleMs { live = nil }
                    // in the session with no timer of their own: they study in it, on its title and clock
                    if live == nil, inIt, let s = session { live = StudyFold.Live(what: s.title, since: s.until - Double(s.mins) * 60_000, at: now) }
                    members.append(StudyMember(id: p, name: name(p), me: false, tally: ts[p], live: live, row: inARow[p], inSession: inIt))
                }
            }
            if unread == nil { unread = Dictionary(rows.map { ($0.id, $0.unread) }, uniquingKeysWith: { a, _ in a }) }
            out.append(StudyGroup(id: c.id, title: title(c), goal: goal, members: members, session: session, unread: unread?[c.id] ?? 0))
        }
        return out
    }

    func newStudyGroup(_ members: [String], title: String, goal: Int) async throws -> String {
        let c = try await ask("POST", "conv", .object([("kind", .string("group")), ("members", msgStrings(members))]))
        try await refresh()
        let id = c["id"]?.string ?? ""
        let name = title.trimmingCharacters(in: .whitespaces)
        try await post(id, .object([("t", .string("meta")), ("title", .string(name.isEmpty ? "Study group" : name))]))
        try await post(id, .object([("t", .string("studycfg")), ("on", .bool(true)), ("goal", .number(Double(goal)))]))
        await StudyShare.shared.send(force: true)
        return id
    }

    func startSession(_ conv: String, mins: Int, title: String) async throws {
        let until: Double = Date().timeIntervalSince1970 * 1000 + Double(mins) * 60_000
        try await post(conv, .object([("t", .string("session")), ("title", .string(title)), ("mins", .number(Double(mins))), ("until", .number(until)), ("video", .bool(false))]))
    }
}

/// This device's timer, shared with its study groups: live status when it changes and every 2 minutes while it runs, the tally
/// every 30 minutes (Settings: `studyShare` off shares nothing). Called after each Messages pull.
@MainActor
final class StudyShare {
    static let shared = StudyShare()
    static var on: Bool { UserDefaults.standard.object(forKey: "studyShare") as? Bool ?? true }
    private var lastKey = ""
    private var lastLive = Date.distantPast
    private var lastTally = Date.distantPast

    /// this device's timer as my own lamp shows it, whether or not it is shared: what runs, or the break it stopped for
    static func timer() -> StudyFold.Live? {
        let now: Double = Date().timeIntervalSince1970 * 1000
        if let e = TimeTracker.shared.current, let s = e.startDate {
            return StudyFold.Live(what: e.title, since: s.timeIntervalSince1970 * 1000, at: now)
        }
        guard let b = TimeTracker.shared.onBreak else { return nil }
        let since: Double = b.since.timeIntervalSince1970 * 1000
        return StudyFold.Live(what: b.entry.title, since: since, brk: since, at: now)
    }

    static func mine() -> StudyFold.Live? {
        guard on, let e = TimeTracker.shared.current, let s = e.startDate else { return nil }
        let until: Double? = e.goalEnd.map { $0.timeIntervalSince1970 * 1000 }
        return StudyFold.Live(what: e.title, since: s.timeIntervalSince1970 * 1000, until: until, at: Date().timeIntervalSince1970 * 1000)
    }

    /// today, this week and this month from every device's time files
    static func myTally(now: Date = Date()) -> StudyFold.Tally {
        var t = StudyFold.Tally()
        let today = Days.today(now: now)
        t.day = today
        t.week = StudyFold.monday(today)
        t.month = String(today.prefix(7))
        let dayStart: Date = TimeLog.dayRange(today)?.0 ?? now
        let weekStart: Date = TimeLog.dayRange(t.week)?.0 ?? now
        let monthStart: Date = TimeLog.dayRange(t.month + "-01")?.0 ?? now
        for e in TimeTracker.shared.entries {
            guard let s = e.startDate else { continue }
            let ms: Double = e.seconds(now: now) * 1000
            if s >= dayStart { t.ms += ms }
            if s >= weekStart { t.wms += ms }
            if s >= monthStart { t.mms += ms }
        }
        return t
    }

    func send(force: Bool = false) async {
        let msg = MessagesService.shared
        guard msg.setUp, Self.on else { return }
        let groups = msg.studyGroups().map(\.id)
        guard !groups.isEmpty else { return }
        let live = Self.mine()
        let key = live.map { "\($0.what)|\($0.since)" } ?? "off"
        let now = Date()
        let changed = key != lastKey
        let liveDue = force || changed || (live != nil && now.timeIntervalSince(lastLive) > 120)
        let tallyDue = force || changed || now.timeIntervalSince(lastTally) > 1800
        guard liveDue || tallyDue else { return }
        lastKey = key
        if liveDue { lastLive = now }
        if tallyDue { lastTally = now }
        for g in groups {
            if liveDue { _ = try? await msg.post(g, StudyFold.liveBody(live), eph: true) }
            if tallyDue { _ = try? await msg.post(g, StudyFold.tallyBody(Self.myTally())) }
        }
    }
}

/// My own timer in a group's session, the one the Time screen shows: a timer already running becomes a focus to the session's end,
/// else one starts on `subject` (nil: words only).
@MainActor
enum StudySessionTimer {
    static func join(_ s: MsgSession, subject: String?, store: NexusStore) {
        let now: Double = Date().timeIntervalSince1970 * 1000
        if let e = TimeTracker.shared.current {
            let since: Double = (e.startDate?.timeIntervalSince1970).map { $0 * 1000 } ?? now
            TimeTracker.shared.setFocus(s.focusMinutes(now: now, since: since), store: store)
        } else {
            TimeTracker.shared.start(title: s.title, goal: s.joinMinutes(now: now), subject: subject, store: store)
        }
    }
}

/// Study with friends, a page of its own (Screen.studyFriends) since Dec 28 2026: the groups in the bar, one at a time; the room, its
/// session and the leaderboard (StudyRoomView.swift); the group's chat at the side, or the new group's form.
struct StudyFriendsView: View {
    private enum Side: Hashable { case chat(String), new }

    @State private var msg = MessagesService.shared
    @State private var pick: String?
    /// both nil until he opens or closes them: each stands there by itself where there is room (the form only with no group yet)
    @State private var chat: Bool?
    @State private var making: Bool?
    @State private var width: CGFloat = 0
    /// the lamps' clocks, and a friend unheard for six minutes: looked at again every ten seconds
    @State private var now = Date()
    @Environment(\.horizontalSizeClass) private var size
    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.space) private var space

    private var slim: Bool { Device.isPhone || size == .compact }
    private var wide: Bool { !slim && width >= PanesPlan.wide }

    var body: some View {
        let groups: [StudyGroup] = msg.setUp ? msg.studyGroups(at: now) : []
        let g: StudyGroup? = groups.first { $0.id == pick } ?? groups.first
        // (the iPhone froze here on Dec 30 2026, drawn over and over: what changed each time goes into the freeze report)
        let _ = Self.note("friends: width \(width), version \(msg.version), now \(now.timeIntervalSince1970), \(g?.id ?? "none"), chat \(String(describing: chat)), making \(String(describing: making))")
        Panes(picked: side(g)) {
            page(g)
        } side: { s in
            switch s {
            case .chat(let id): StudyChat(conv: id) { chat = false }
            case .new: NewStudyGroup(onClose: { made in
                making = false
                if let made { pick = made }
            })
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .navigationTitle(slim && g != nil ? "" : "Study with friends")
        .navigationBarTitleDisplayMode(.inline)
        .modifier(FriendsHead(phone: phone, title: g?.title, said: g.map { Self.words($0, open: true) }) { groupChoices(groups, g) })
        .toolbar { bar(groups, g) }
        .task {
            msg.start()
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(10))
                now = Date()
            }
        }
        .onChange(of: msg.version) { _, _ in now = Date() }
        .preferredColorScheme(ProcessInfo.processInfo.arguments.contains("-NexusTestDark") ? .dark : nil)
    }

    private static func note(_ s: String) { if MessagesService.test { HangWatch.note(s) } }

    private func side(_ g: StudyGroup?) -> Binding<Side?> {
        var s: Side?
        if msg.setUp && (making ?? (g == nil && wide)) { s = .new } else if let g, chat ?? wide { s = .chat(g.id) }
        return Binding(get: { s }, set: { v in
            guard v == nil else { return }
            if s == .new { making = false } else { chat = false }
        })
    }

    @ViewBuilder private func page(_ g: StudyGroup?) -> some View {
        if let g {
            StudyGroupPage(g: g, now: now).id(g.id)
        } else {
            ScrollView {
                VStack(spacing: space.partGap) {
                    if msg.setUp {
                        EmptyNote(title: "No study groups yet", detail: "See who is studying, race on the leaderboard and study on camera with friends who use Nexus.", icon: "person.2")
                            .accessibilityIdentifier("friends-none")
                        if making != true && !(making == nil && wide) {
                            Button("New study group") { making = true }.mainButton().accessibilityIdentifier("friends-new-btn")
                        }
                    } else {
                        EmptyNote(title: "Study with friends works through Messages", detail: "Set up Messages (your own server, or an invite from a friend), then make a study group here.", icon: "person.2")
                            .accessibilityIdentifier("friends-setup")
                        Button("Set up Messages") { PagePushes.ask(.messages) }.mainButton().accessibilityIdentifier("friends-to-messages")
                    }
                }
                .padding(space.colPad)
            }
        }
    }

    // MARK: the bar

    /// (names too long for the room beside the bar's buttons, or the largest text: one menu there too)
    private func asTabs(_ groups: [StudyGroup]) -> Bool {
        guard !slim, width >= 760, !type.isAccessibilitySize else { return false }
        let letters: Int = groups.reduce(0) { $0 + $1.title.count + 5 }
        return letters <= (width >= 1000 ? 60 : 38)
    }

    private var phone: Bool { Device.isPhone && size == .compact }

    @ToolbarContentBuilder private func bar(_ groups: [StudyGroup], _ g: StudyGroup?) -> some ToolbarContent {
        if let g {
            if !phone { ToolbarItem(placement: .principal) {
                HStack(spacing: 8) {
                    if width >= 1100 { Text("Study with friends").font(.nx(.headline, .semibold)).foregroundStyle(Kit.ink).padding(.trailing, 6) }
                    if asTabs(groups) {
                        StudyGroupTabs(groups: groups, picked: g.id) { choose($0) }
                        Button { making = true } label: { Image(systemName: "plus").frame(minWidth: space.tap, minHeight: space.tap).contentShape(Rectangle()) }
                            .accessibilityLabel("New study group").accessibilityIdentifier("friends-new-btn")
                    } else {
                        groupMenu(groups, g)
                    }
                }
            } }
            ToolbarItem(placement: .topBarTrailing) { chatButton(g) }
            ToolbarItem(placement: .topBarTrailing) { roomButton(g) }
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button { making = true } label: { Label("New study group", systemImage: "plus") }.accessibilityIdentifier("friends-menu-new")
                    Button { PagePushes.ask(.time) } label: { Label("Your time", systemImage: "timer") }.accessibilityIdentifier("friends-time")
                } label: { Image(systemName: "ellipsis") }
                    .accessibilityLabel("More").accessibilityIdentifier("friends-more")
            }
        }
    }

    private func choose(_ id: String) { pick = id; making = false }

    @ViewBuilder private func groupChoices(_ groups: [StudyGroup], _ g: StudyGroup?) -> some View {
        Picker("Study group", selection: Binding(get: { g?.id ?? "" }, set: { choose($0) })) {
            ForEach(groups) { x in Text(Self.words(x, open: x.id == g?.id)).tag(x.id) }
        }
        Button { making = true } label: { Label("New study group", systemImage: "plus") }
    }

    private func groupMenu(_ groups: [StudyGroup], _ g: StudyGroup) -> some View {
        Menu { groupChoices(groups, g) } label: {
            HStack(spacing: 5) {
                Text(g.title).font(.nx(.headline, .semibold)).lineLimit(1)
                if g.studying > 0 { Text("\(g.studying)").font(.nx(.subheadline)).foregroundStyle(Kit.muted) }
                Image(systemName: "chevron.down").font(.nx(.caption2, .semibold))
            }
            .foregroundStyle(Kit.ink)
            .frame(minHeight: space.tap)
        }
        .accessibilityLabel(Self.words(g, open: true))
        .accessibilityIdentifier("friends-groups")
    }

    /// "Evening group, 3 studying now, 2 unread"
    static func words(_ g: StudyGroup, open: Bool) -> String {
        g.title + (g.studying > 0 ? ", \(g.studying) studying now" : "") + (!open && g.unread > 0 ? ", \(g.unread) unread" : "")
    }

    private func chatButton(_ g: StudyGroup) -> some View {
        let shown: Bool = making != true && (chat ?? wide)
        let unread: Bool = !shown && g.unread > 0
        return Button { making = false; chat = !shown } label: {
            Label("Chat", systemImage: unread ? "bubble.left.fill" : "bubble.left").modifier(BarWords(on: width >= 1000))
        }
        .accessibilityLabel(shown ? "Hide the chat" : unread ? "Chat, \(g.unread) unread" : "Chat")
        .accessibilityIdentifier("friends-open-chat")
    }

    private func roomButton(_ g: StudyGroup) -> some View {
        let state = msg.studyRoom(g.id)
        let words: String = state == .mine ? "In the study room" : state == .open ? "Join the study room" : "Open a study room"
        return Button { CallWeb.shared.studyRoom(g.id, title: g.title) } label: {
            Label(words, systemImage: state == .none ? "video" : "video.fill").modifier(BarWords(on: width >= 1000))
        }
        .disabled(state == .mine)
        .accessibilityLabel(words)
        .accessibilityIdentifier("friends-room")
    }
}

/// a bar button says its words where the bar has room for them
private struct BarWords: ViewModifier {
    let on: Bool
    func body(content: Content) -> some View {
        if on { content.labelStyle(.titleAndIcon) } else { content.labelStyle(.iconOnly) }
    }
}

/// The groups in the bar: who is on now beside each name, and a dot for words not read yet.
private struct StudyGroupTabs: View {
    let groups: [StudyGroup]
    let picked: String
    let choose: (String) -> Void

    var body: some View {
        HStack(spacing: 2) {
            ForEach(groups) { g in
                let on: Bool = g.id == picked
                Button { choose(g.id) } label: {
                    HStack(spacing: 6) {
                        Text(g.title).font(.nx(.subheadline, on ? .semibold : .regular)).foregroundStyle(on ? Kit.ink : Kit.muted).lineLimit(1)
                        if g.studying > 0 { Text("\(g.studying)").font(.nx(.subheadline)).foregroundStyle(Kit.muted) }
                        if !on && g.unread > 0 { Circle().fill(Theme.accent).frame(width: 6, height: 6) }
                    }
                    .fixedSize()
                    .padding(.horizontal, 12)
                    .frame(minHeight: 32)
                    .background(on ? Kit.page : .clear, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(StudyFriendsView.words(g, open: on))
                .accessibilityAddTraits(on ? .isSelected : [])
                .accessibilityIdentifier("friends-group")
            }
        }
        .padding(2)
        .background(Kit.hover, in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
    }
}

/// The group's chat, the one Messages has: with a head of its own at the side, with the bar's on a page.
private struct StudyChat: View {
    let conv: String
    let close: () -> Void
    @Environment(\.detailPushed) private var pushed

    var body: some View {
        if pushed { MsgChat(conv: conv) } else { MsgChat(conv: conv, beside: close).ownFoot() }
    }
}

struct NewStudyGroup: View {
    /// closed, with the group's id when one was made
    var onClose: (String?) -> Void
    @State private var msg = MessagesService.shared
    @State private var picked: Set<String> = []
    @State private var name = ""
    @State private var hours = 3
    @State private var error: String?
    @State private var busy = false
    @Environment(\.space) private var space

    var body: some View {
        Detail("New study group", id: "new", onClose: { onClose(nil) }) {
            TextField("Name (IB grind, Physics squad…)", text: $name).textFieldStyle(.kit).accessibilityIdentifier("friends-new-name")
            DetailPart("Who") {
                if msg.others.isEmpty {
                    Text("Nobody on your Messages server yet: invite friends from Messages first.").font(.nx(.subheadline)).foregroundStyle(Kit.muted)
                }
                VStack(spacing: 0) { ForEach(msg.others) { p in person(p.id, p.name) } }
            }
            DetailPart("Daily goal for everyone") {
                Stepper("\(hours) hours a day", value: $hours, in: 0...16).frame(minHeight: space.tap)
            }
            Text("Everyone in it sees when you study, what on, and your time today, this week and this month.")
                .font(.nx(.footnote)).foregroundStyle(Kit.muted)
            if let error { Text(error).font(.nx(.footnote)).foregroundStyle(Theme.late) }
        } head: {
            EmptyView()
        } foot: {
            Button("Make it") { make() }.mainButton().disabled(picked.isEmpty || busy).accessibilityIdentifier("friends-new-make")
        }
    }

    private func person(_ id: String, _ name: String) -> some View {
        let on: Bool = picked.contains(id)
        return Button {
            if on { picked.remove(id) } else { picked.insert(id) }
        } label: {
            HStack(spacing: 10) {
                MsgAvatar(name: name)
                Text(name).foregroundStyle(Kit.ink)
                Spacer()
                if on { Image(systemName: "checkmark").foregroundStyle(Theme.accent) }
            }
            .frame(minHeight: space.row)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier("friends-new-person")
    }

    private func make() {
        busy = true
        Task {
            do { onClose(try await msg.newStudyGroup(Array(picked), title: name, goal: hours * 60)) }
            catch { self.error = (error as? MessagesService.Failure)?.words ?? error.localizedDescription }
            busy = false
        }
    }
}

/// The iPhone's bar: the open group, whose menu has the others; the page's own name while there is none.
private struct FriendsHead<Choices: View>: ViewModifier {
    let phone: Bool
    let title: String?
    let said: String?
    @ViewBuilder let choices: () -> Choices

    @ViewBuilder
    func body(content: Content) -> some View {
        if !phone {
            content
        } else if let title {
            content.phoneHead(title, id: "friends-groups", hint: said, taken: 156) { choices() }
        } else {
            content.phoneHead("Study with friends")
        }
    }
}
