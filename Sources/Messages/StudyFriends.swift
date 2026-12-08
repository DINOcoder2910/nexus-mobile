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
}

struct StudyGroup: Identifiable {
    var id: String
    var title: String
    var goal: Int
    var members: [StudyMember]
    var session: StudyFold.Session?
}

extension MessagesService {
    /// every study group, with each member's tally and live status (mine from this device's timer)
    var studyGroups: [StudyGroup] {
        let now: Double = Date().timeIntervalSince1970 * 1000
        var out: [StudyGroup] = []
        for c in convs {
            let ls = lines(of: c.id)
            guard let goal = StudyFold.goal(ls) else { continue }
            let ts = StudyFold.tallies(ls)
            var members: [StudyMember] = []
            for p in c.members {
                if p == me {
                    members.append(StudyMember(id: p, name: "You", me: true, tally: StudyShare.myTally(), live: StudyShare.mine()))
                } else {
                    var live = studying[p]
                    if let l = live, now - l.at > StudyFold.staleMs { live = nil }
                    members.append(StudyMember(id: p, name: name(p), me: false, tally: ts[p], live: live))
                }
            }
            out.append(StudyGroup(id: c.id, title: title(c), goal: goal, members: members, session: StudyFold.session(ls, now: now)))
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
        let groups = msg.studyGroups.map(\.id)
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

/// "1:05:09" since a time in ms
func studyClock(_ sinceMs: Double, now: Date) -> String {
    let secs = max(0, Int(now.timeIntervalSince1970 - sinceMs / 1000))
    let h = secs / 3600
    let m = (secs % 3600) / 60
    let s = secs % 60
    return h > 0 ? "\(h):" + String(format: "%02d:%02d", m, s) : "\(m):" + String(format: "%02d", s)
}

struct StudyFriendsView: View {
    @State private var msg = MessagesService.shared
    @State private var making = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                let groups = msg.studyGroups
                if groups.isEmpty {
                    Text("Make a study group with friends from Messages: you'll see who's studying now, a leaderboard and shared sessions.")
                        .font(.nx(.subheadline)).foregroundStyle(Kit.muted)
                }
                ForEach(groups) { g in
                    NavigationLink { StudyGroupPage(id: g.id) } label: { groupRow(g) }
                }
            }
            .navigationTitle("Study with friends")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } }
                ToolbarItem(placement: .primaryAction) {
                    Button { making = true } label: { Label("New study group", systemImage: "plus") }.accessibilityIdentifier("friends-new-btn")
                }
            }
            .sheet(isPresented: $making) { NewStudyGroup() }
        }
    }

    private func groupRow(_ g: StudyGroup) -> some View {
        let on = g.members.filter { !$0.me && $0.live != nil }.count
        return HStack(spacing: 12) {
            MsgAvatar(name: g.title)
            VStack(alignment: .leading, spacing: 2) {
                Text(g.title).font(.nx(.body, .semibold)).foregroundStyle(Kit.ink).accessibilityIdentifier("friends-group-row")
                Text(on > 0 ? "\(g.members.count) people · \(on) studying" : "\(g.members.count) people").font(.nx(.footnote)).foregroundStyle(on > 0 ? Theme.accent : Kit.muted)
            }
        }
        .accessibilityElement(children: .contain)
    }
}

struct StudyGroupPage: View {
    var id: String
    @State private var msg = MessagesService.shared
    @State private var range = "day"
    @State private var error: String?

    var body: some View {
        let g = msg.studyGroups.first { $0.id == id }
        ScrollView {
            if let g {
                VStack(alignment: .leading, spacing: 18) {
                    Text(sub(g))
                        .font(.nx(.subheadline)).foregroundStyle(Kit.muted)
                    session(g)
                    nowCard(g)
                    board(g)
                    NavigationLink { MsgChat(conv: g.id) } label: {
                        Label("The group's chat", systemImage: "bubble.left.and.bubble.right").font(.nx(.subheadline, .semibold))
                    }
                    .accessibilityIdentifier("friends-open-chat")
                    if let error { Text(error).font(.nx(.footnote)).foregroundStyle(Theme.late) }
                }
                .padding(20)
            }
        }
        .scrollIndicators(.hidden)
        .navigationTitle(g?.title ?? "Study group")
    }

    private func sub(_ g: StudyGroup) -> String {
        let goal: Double = Double(g.goal) * 60
        return g.goal > 0 ? "\(g.members.count) people · goal \(TimeLog.spent(goal)) a day" : "\(g.members.count) people"
    }

    @ViewBuilder private func session(_ g: StudyGroup) -> some View {
        if let s = g.session {
            TimelineView(.periodic(from: .now, by: 1)) { ctx in
                HStack(spacing: 14) {
                    Text(left(s.until, ctx.date)).font(.system(size: 30, weight: .bold).monospacedDigit()).foregroundStyle(Theme.accent)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(s.title).font(.nx(.body, .semibold)).foregroundStyle(Kit.ink).accessibilityIdentifier("friends-session")
                        Text("\(s.mins) min · \(s.going.count) in").font(.nx(.footnote)).foregroundStyle(Kit.muted)
                    }
                    Spacer()
                    if s.going.contains(msg.me) {
                        Label("You're in", systemImage: "checkmark").font(.nx(.footnote, .semibold)).foregroundStyle(Theme.accent).accessibilityIdentifier("friends-session-in")
                    } else {
                        Button("Join") { act { try await msg.rsvp(g.id, s.id, true) } }.buttonStyle(.borderedProminent).accessibilityIdentifier("friends-session-join")
                    }
                }
                .padding(14)
                .background(Theme.accent.opacity(0.08), in: RoundedRectangle(cornerRadius: 14))
                .accessibilityElement(children: .contain)
            }
        } else {
            HStack(spacing: 8) {
                Text("Study together").font(.nx(.subheadline, .semibold)).foregroundStyle(Kit.ink)
                Spacer()
                ForEach([25, 50, 90], id: \.self) { m in
                    Button("\(m) min") { act { try await msg.startSession(g.id, mins: m, title: StudyShare.mine()?.what ?? "Study session") } }
                        .buttonStyle(.bordered).accessibilityIdentifier("friends-session-\(m)")
                }
            }
            .accessibilityElement(children: .contain)
        }
    }

    private func left(_ until: Double, _ now: Date) -> String {
        let secs = max(0, Int(until / 1000 - now.timeIntervalSince1970))
        return "\(secs / 60):" + String(format: "%02d", secs % 60)
    }

    @ViewBuilder private func nowCard(_ g: StudyGroup) -> some View {
        let on = g.members.filter { $0.live != nil }
        VStack(alignment: .leading, spacing: 8) {
            Text("Studying now").font(.nx(.headline)).foregroundStyle(Kit.ink)
            if on.isEmpty { Text("Nobody right now.").font(.nx(.subheadline)).foregroundStyle(Kit.muted) }
            TimelineView(.periodic(from: .now, by: 1)) { ctx in
                VStack(spacing: 8) {
                    ForEach(on) { p in
                        HStack(spacing: 10) {
                            MsgAvatar(name: p.me ? "Me" : p.name)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(p.name).font(.nx(.subheadline, .semibold)).foregroundStyle(Kit.ink).accessibilityIdentifier("friends-member")
                                Text(p.live?.what ?? "").font(.nx(.footnote)).foregroundStyle(Kit.muted).lineLimit(1)
                            }
                            Spacer()
                            Text(studyClock(p.live?.since ?? 0, now: ctx.date)).font(.nx(.body, .semibold).monospacedDigit()).foregroundStyle(Kit.ink)
                        }
                        .padding(10)
                        .background(Theme.accent.opacity(0.1), in: RoundedRectangle(cornerRadius: 12))
                    }
                }
            }
        }
    }

    @ViewBuilder private func board(_ g: StudyGroup) -> some View {
        let today = Days.today()
        let rows: [(StudyMember, Double)] = ranked(g.members, today)
        let top: Double = max(rows.first?.1 ?? 0, 1)
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Leaderboard").font(.nx(.headline)).foregroundStyle(Kit.ink)
                Spacer()
                Picker("When", selection: $range) {
                    Text("Today").tag("day")
                    Text("This week").tag("week")
                    Text("This month").tag("month")
                }
                .pickerStyle(.segmented).frame(maxWidth: 280).accessibilityIdentifier("friends-range")
            }
            ForEach(Array(rows.enumerated()), id: \.offset) { pair in
                let i = pair.offset
                let r = pair.element
                HStack(spacing: 10) {
                    Text("\(i + 1)").font(.nx(.subheadline, .semibold)).foregroundStyle(Kit.muted).frame(width: 20)
                    Text(r.0.name).font(.nx(.subheadline, .semibold)).foregroundStyle(Kit.ink).frame(width: 90, alignment: .leading).accessibilityIdentifier("friends-board-row")
                    ProgressView(value: r.1 / top).tint(Theme.accent)
                    Text(r.1 > 0 ? TimeLog.spent(r.1 / 1000) : "–").font(.nx(.footnote)).foregroundStyle(Kit.muted).frame(width: 90, alignment: .trailing)
                }
            }
        }
    }

    private func ranked(_ members: [StudyMember], _ today: String) -> [(StudyMember, Double)] {
        var out: [(StudyMember, Double)] = []
        for m in members { out.append((m, StudyFold.spent(m.tally, range: range, today: today))) }
        out.sort { a, b in a.1 > b.1 }
        return out
    }

    private func act(_ f: @escaping () async throws -> Void) {
        Task {
            do { try await f(); error = nil }
            catch { self.error = (error as? MessagesService.Failure)?.words ?? error.localizedDescription }
        }
    }
}

struct NewStudyGroup: View {
    @State private var msg = MessagesService.shared
    @State private var picked: Set<String> = []
    @State private var name = ""
    @State private var hours = 3
    @State private var error: String?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section("Who") {
                    ForEach(msg.others) { p in
                        Button {
                            if picked.contains(p.id) { picked.remove(p.id) } else { picked.insert(p.id) }
                        } label: {
                            HStack {
                                MsgAvatar(name: p.name)
                                Text(p.name).foregroundStyle(Kit.ink)
                                Spacer()
                                if picked.contains(p.id) { Image(systemName: "checkmark").foregroundStyle(Theme.accent) }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("friends-new-person")
                    }
                }
                Section("Name") { TextField("IB grind", text: $name).accessibilityIdentifier("friends-new-name") }
                Section("Daily goal") { Stepper("\(hours) hours a day", value: $hours, in: 0...16) }
                if let error { Text(error).foregroundStyle(Theme.late) }
            }
            .navigationTitle("New study group")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Make it") {
                        Task {
                            do { _ = try await msg.newStudyGroup(Array(picked), title: name, goal: hours * 60); dismiss() }
                            catch { self.error = (error as? MessagesService.Failure)?.words ?? error.localizedDescription }
                        }
                    }
                    .disabled(picked.isEmpty)
                    .accessibilityIdentifier("friends-new-make")
                }
            }
        }
    }
}
