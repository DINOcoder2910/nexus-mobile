import EventKit
import NexusCore
import SwiftUI

/// A person's page (Dec 23 2026, nexus desktop/src/brain/Person.tsx), on their People page and on their Brain page alike: where
/// things stand first (the next meeting, the last contact, what each owes the other, and one line for all that is empty), then one
/// timeline, newest first, of meetings, recordings, sessions, mail, chats, what is kept about them and their Log. What the files
/// hold shows at once; mail, recordings and chats come from the laptop's `person` command a moment later.
struct PersonOverview<Side: View>: View {
    @Environment(NexusStore.self) private var store
    @Environment(CalendarStore.self) private var cal
    let name: String
    var aliases: [String] = []
    var workstream: Workstream?
    var actions: WorkstreamActions?
    var go: ((Screen) -> Void)?
    /// what is kept about them, when the page already knows it (the Brain's); else the `person` command's
    var kept: [Brain.Item]?
    /// the page's other parts: beside the timeline on a wide iPad, under it elsewhere
    @ViewBuilder let side: () -> Side
    @State private var story = PersonStory()
    @State private var width: CGFloat = 0

    private var wide: Bool { !Device.isPhone && width >= 720 }

    init(name: String, aliases: [String] = [], workstream: Workstream? = nil, actions: WorkstreamActions? = nil,
         go: ((Screen) -> Void)? = nil, kept: [Brain.Item]? = nil, @ViewBuilder side: @escaping () -> Side) {
        self.name = name
        self.aliases = aliases
        self.workstream = workstream
        self.actions = actions
        self.go = go
        self.kept = kept
        self.side = side
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 26) {
            PersonStanding(name: name, workstream: workstream, story: story, wide: wide, openDay: openDay)
            if wide {
                HStack(alignment: .top, spacing: 32) {
                    timeline.frame(maxWidth: .infinity, alignment: .topLeading)
                    VStack(alignment: .leading, spacing: 24) { remember; side() }
                        .frame(width: min(380, width * 0.36), alignment: .topLeading)
                }
            } else {
                timeline
                remember
                side()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(GeometryReader { g in
            Color.clear
                .onAppear { width = g.size.width }
                .onChange(of: g.size.width) { _, w in width = w }
        })
        .task(id: loadKey) { await story.load(name: name, aliases: aliases, workstream: workstream, kept: kept, store: store, cal: cal) }
    }

    private var loadKey: String {
        "\(name)|\(workstream?.folder ?? "")|\(store.snapshot.loadedAt.timeIntervalSince1970)|\(cal.canRead)|\(cal.version)|\(kept?.count ?? -1)|\(story.asks)"
    }

    /// The Calendar on a meeting's day, where the page can go there.
    private var openDay: ((String) -> Void)? {
        guard let go else { return nil }
        return { day in store.calendarDay = day; go(.calendar) }
    }

    private var timeline: some View {
        PersonTimelineList(name: name, workstream: workstream, actions: actions, story: story, wide: wide, openDay: openDay)
    }

    /// What to remember about them (their Brain page's notes) and whether the tutor may learn from them.
    @ViewBuilder private var remember: some View {
        let notes: String = story.brain?.notes ?? ""
        if !notes.isEmpty || !story.names.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                if !notes.isEmpty {
                    Text("Remember").font(.nx(.title3, .semibold)).foregroundStyle(Kit.ink)
                    Text(CardChips.markdown(notes))
                        .font(.nx(.callout)).foregroundStyle(Kit.ink)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                        .accessibilityIdentifier("person-brain-notes")
                }
                if !story.names.isEmpty { PersonDates(name: name, workstream: workstream, story: story) }
                if !story.names.isEmpty { TutorLearns(name: name, also: Array(story.names.dropFirst())) }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Kit.rests, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
    }
}

/// What a person's page is made of, read once for both of its parts.
@MainActor @Observable
final class PersonStory {
    var names: [String] = []
    var brain: PersonPage.Brain?
    var role: String?
    var answer = PersonPage.Answer()
    var beats: [PersonPage.Beat] = []
    var lastDay: String?
    var lastHow = ""
    /// the next meeting: its day, its time ("" all day) and its title
    var next: (day: String, time: String, title: String)?
    /// their yearly dates, the soonest first
    var dates: [PeopleDates.Coming] = []
    /// who goes by which names, for what waits to be asked (AskNext); nil until it is read
    var book: AskNext.Book?
    /// goes up when something was written here, so the page is read again
    var asks = 0
    @ObservationIgnored private var person = ""

    func load(name: String, aliases: [String], workstream w: Workstream?, kept: [Brain.Item]?, store: NexusStore, cal: CalendarStore) async {
        let root = store.folder
        var sessions: [WorkstreamText.Session] = []
        var all: [String] = [name] + aliases
        if let w {
            let yaml = (try? FolderAccess.read(root.appendingPathComponent(w.folder + "/workstream.yaml"))).flatMap { try? TaskFile.settings($0) }
            all += TaskFile.list(yaml?["people"])
            let r = yaml.flatMap { TaskFile.string($0["role"]) }, c = yaml.flatMap { TaskFile.string($0["cadence"]) }
            let parts = [r, c].compactMap { $0 }
            role = parts.isEmpty ? nil : parts.joined(separator: " · ")
            let inFolder = (try? FileManager.default.contentsOfDirectory(atPath: root.appendingPathComponent(w.folder).path)) ?? []
            sessions = WorkstreamText.sessions(inFolder, folder: w.folder)
        }
        let dir = root.appendingPathComponent(PersonPage.topicsFolder, isDirectory: true)
        let files = (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []
        let found = PersonPage.findBrain(files, names: [name] + aliases) { f in try? FolderAccess.read(dir.appendingPathComponent(f)) }
        if let found { all += [found.name] + found.aliases }
        names = all
        brain = found
        let device = meetings(cal, today: store.today)
        if person != name { answer = PersonPage.Answer(); dates = []; person = name }
        show(sessions, kept, device, today: store.today)

        let asked = PersonDates.Files(store), today = store.today
        let (people, whose) = await Task.detached(priority: .userInitiated) { asked.both() }.value
        guard !Task.isCancelled else { return }
        book = whose
        dates = PeopleDates.find(people, ws: w?.id, name: brain?.name ?? name).map { PeopleDates.coming($0, today: today) } ?? []

        var args: [(String, JSONValue)] = [("name", .string(name))]
        if let w { args.append(("ws", .string(w.id))) }
        let ask = args
        let v = try? await Task.detached(priority: .userInitiated, operation: { try SharedBackend.shared.call("person", ask, folder: root) }).value
        guard let v, !Task.isCancelled else { return }
        answer = PersonPage.Answer(v)
        show(sessions, kept, device, today: store.today)
    }

    private struct Dated {
        var past: [PersonPage.Met] = []
        var next: (day: String, time: String, title: String)?
    }

    /// This device's calendars: two months back (when they last met) and two ahead (the next meeting).
    private func meetings(_ cal: CalendarStore, today: String) -> Dated {
        guard cal.canRead else { return Dated() }
        let list: [CalEvent] = cal.events(from: Days.add(today, -60), through: Days.add(today, 60))
        var all: [PersonPage.Meeting] = []
        // (their birthday is no meeting with them)
        for e in list where e.person == nil {
            let people: [String] = (e.event?.attendees ?? []).compactMap { $0.name }
            all.append(PersonPage.Meeting(title: e.title, people: people, start: e.start, end: e.end))
        }
        func time(_ e: CalEvent) -> String { e.allDay ? "" : e.start.formatted(date: .omitted, time: .shortened) }
        func day(_ e: CalEvent) -> String { e.days.first ?? Days.iso(e.start) }
        var out = Dated()
        let now = Date()
        for i in PersonPage.past(all, names: names, now: now) { out.past.append(PersonPage.Met(title: list[i].title, day: day(list[i]), time: time(list[i]))) }
        if let i = PersonPage.next(all, names: names, now: now) { out.next = (day(list[i]), time(list[i]), list[i].title) }
        return out
    }

    private func show(_ sessions: [WorkstreamText.Session], _ kept: [Brain.Item]?, _ device: Dated, today: String) {
        let mine: [PersonPage.Kept] = kept.map { k in k.map { PersonPage.Kept(id: $0.id, path: $0.path, title: $0.title, day: $0.day) } } ?? answer.kept
        beats = PersonPage.beats(answer, device: device.past, sessions: sessions, kept: mine, log: brain?.log ?? [])
        // the latest of what the laptop knows, a session here and a meeting in this device's calendar
        var last: (String, String)? = answer.lastDay.map { ($0, answer.lastHow) }
        if let s = sessions.first?.date, s > (last?.0 ?? "") { last = (s, "session") }
        if let m = device.past.map(\.day).max(), m > (last?.0 ?? "") { last = (m, "meeting") }
        lastDay = last?.0
        lastHow = last?.1 ?? ""
        next = device.next
        if let t = answer.nextTitle, answer.nextDay >= today, next.map({ answer.nextDay < $0.day }) ?? true { next = (answer.nextDay, answer.nextTime, t) }
    }

    /// A dated line in their Log (the laptop's `brainNote`, which makes the page when there is none).
    func add(_ line: String, name: String, store: NexusStore) async {
        let root = store.folder
        var args: [(String, JSONValue)] = [("topic", .string(brain?.name ?? name)), ("line", .string(line))]
        if brain == nil { args.append(("kind", .string("person"))) }
        let ask = args
        do {
            _ = try await Task.detached(priority: .userInitiated, operation: { try SharedBackend.shared.call("brainNote", ask, folder: root) }).value
            asks += 1
        } catch { store.toast = .init(message: error.localizedDescription) }
    }
}

/// Where things stand: the next meeting and the last contact large, then what each owes the other, then the empty parts in one line.
private struct PersonStanding: View {
    @Environment(NexusStore.self) private var store
    let name: String
    let workstream: Workstream?
    let story: PersonStory
    let wide: Bool
    let openDay: ((String) -> Void)?
    /// Ask next time was pressed with nothing waiting yet: its box is open
    @State private var asking = false

    var body: some View {
        let asks: [NexusTask] = story.book.map { AskNext.waiting(store.snapshot, $0, ws: workstream?.id, names: story.names) } ?? []
        // (one to ask them is said there only)
        let told: Set<String> = Set(asks.map(\.id))
        let they: [NexusTask] = PersonPage.theyOwe(Array(store.snapshot.tasks.values), names: story.names).filter { !told.contains($0.id) }
        let you: [PersonPage.Answer.Owed] = story.answer.youOwe.filter { $0.id.isEmpty || (store.task($0.id)?.done == false && !told.contains($0.id)) }
        VStack(alignment: .leading, spacing: 18) {
            if let role = story.role { Text(role).font(.nx(.subheadline)).foregroundStyle(Kit.muted) }
            if story.next != nil || story.lastDay != nil || nearDate != nil { facts }
            if !they.isEmpty || !you.isEmpty { owed(they, you) }
            if !asks.isEmpty || asking {
                AskNextList(who: workstream?.name ?? name, ws: workstream?.id, tasks: asks, heading: "Ask \(PersonPage.callThem(name)) next time",
                            typing: asking, onLeave: { asking = false }) { store.openTaskId = $0 }
            }
            foot(they, you, ask: asks.isEmpty && !asking && story.book != nil && store.snapshot.readOnlyReason == nil && store.snapshot.isDataFolder)
        }
        .padding(Device.isPhone ? 16 : 22)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(PersonWash())
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("ws-person")
    }

    private var facts: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: 40) { nextFact; dateFact; lastFact }
            VStack(alignment: .leading, spacing: 14) { nextFact; dateFact; lastFact }
        }
    }

    @ViewBuilder private var nextFact: some View {
        if let n = story.next {
            let when: String = n.time.isEmpty ? day(n.day) : "\(day(n.day)), \(n.time)"
            if let openDay {
                Button { openDay(n.day) } label: { fact("Next meeting", when, n.title).contentShape(Rectangle()) }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("person-next")
            } else {
                fact("Next meeting", when, n.title).accessibilityElement(children: .combine).accessibilityIdentifier("person-next")
            }
        }
    }

    /// the next birthday or other date, within about two months
    private var nearDate: PeopleDates.Coming? { story.dates.first { $0.days <= PeopleDates.near } }

    @ViewBuilder private var dateFact: some View {
        if let d = nearDate {
            Button { WindowRouter.shared.link = URL(string: "nexus://calendar/" + d.day) } label: {
                fact(d.what, day(d.day), d.soon).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Opens the Calendar on that day")
            .accessibilityIdentifier("person-date-next")
        }
    }

    @ViewBuilder private var lastFact: some View {
        if let last = story.lastDay {
            fact("Last contact", PersonPage.ago(last, today: store.today), story.lastHow.isEmpty ? "" : "by \(story.lastHow)")
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("person-last-contact")
        }
    }

    private func day(_ d: String) -> String {
        d == store.today ? "Today" : d == Days.add(store.today, 1) ? "Tomorrow" : Days.label(d)
    }

    private func fact(_ small: String, _ big: String, _ under: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(small).font(.nx(.footnote)).foregroundStyle(Kit.muted)
            Text(big).font(.nx(.title2, .bold)).foregroundStyle(Kit.ink)
            if !under.isEmpty { Text(under).font(.nx(.footnote)).foregroundStyle(Kit.muted).lineLimit(1) }
        }
    }

    @ViewBuilder private func owed(_ they: [NexusTask], _ you: [PersonPage.Answer.Owed]) -> some View {
        let row = wide ? AnyLayout(HStackLayout(alignment: .top, spacing: 32)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 16))
        row {
            if !they.isEmpty {
                VStack(alignment: .leading, spacing: 2) {
                    // the laptop's heading since round 5: "Waiting on Ms Rivera" (what they owe you), beside "You owe them"
                    Text(PersonPage.waitingHeading(name)).font(.nx(.subheadline, .semibold)).foregroundStyle(Kit.ink)
                        .accessibilityIdentifier("person-waiting-head")
                    ForEach(they, id: \.id) { t in
                        owedRow(t.title, t.waitingSince.map { "asked \(PersonPage.ago($0, today: store.today).lowercased())" } ?? "", id: "person-owes") { store.openTaskId = t.id }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .topLeading)
            }
            if !you.isEmpty {
                VStack(alignment: .leading, spacing: 2) {
                    Text("You owe them").font(.nx(.subheadline, .semibold)).foregroundStyle(Kit.ink)
                    ForEach(Array(you.prefix(8).enumerated()), id: \.offset) { _, t in
                        owedRow(t.title, t.due.isEmpty ? "" : "due \(Days.relative(t.due, today: store.today).lowercased())", id: "person-you-owe",
                                open: t.id.isEmpty ? nil : { store.openTaskId = t.id })
                    }
                }
                .frame(maxWidth: .infinity, alignment: .topLeading)
            }
        }
    }

    private func owedRow(_ title: String, _ end: String, id: String, open: (() -> Void)?) -> some View {
        Button { open?() } label: {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(title).font(.nx(.callout)).foregroundStyle(Kit.ink).lineLimit(2).multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                if !end.isEmpty { Text(end).font(.nx(.footnote)).foregroundStyle(Kit.muted).lineLimit(1) }
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .allowsHitTesting(open != nil)
        .accessibilityIdentifier(id)
    }

    /// `ask`: nothing waits for them yet, so a button starts it. On the iPhone the words have a line of their own over the buttons.
    private func foot(_ they: [NexusTask], _ you: [PersonPage.Answer.Owed], ask: Bool) -> some View {
        let row = ask && !wide ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(alignment: .center, spacing: 12))
        return row {
            if let line = PersonPage.emptyLine(name, theyOwe: !they.isEmpty, youOwe: !you.isEmpty, last: story.lastDay != nil, next: story.next != nil) {
                Text(line).font(.nx(.footnote)).foregroundStyle(Kit.muted).fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("person-empty")
            }
            HStack(spacing: 18) {
            if wide || !ask { Spacer(minLength: 0) }
            if ask {
                Button { asking = true } label: {
                    Label("Ask next time", systemImage: "bubble.left").font(.nx(.subheadline, .medium)).foregroundStyle(Kit.ink)
                        .frame(minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .fixedSize()
                .accessibilityHint("Something to ask \(PersonPage.callThem(name)) when you next meet")
                .accessibilityIdentifier("person-ask-next")
            }
            Button { store.capture = .init(workstream: workstream?.id, parent: nil, plan: nil) } label: {
                Label("Task", systemImage: "plus").font(.nx(.subheadline, .medium)).foregroundStyle(Kit.ink)
                    .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .fixedSize()
            .accessibilityIdentifier("person-add-task")
            }
        }
    }
}

private struct PersonWash: View {
    var body: some View {
        let a = Theme.workstream("violet", key: "violet").opacity(0.13)
        let b = Theme.workstream("blue", key: "blue").opacity(0.09)
        ZStack {
            Kit.page
            LinearGradient(colors: [a, b], startPoint: .leading, endPoint: .trailing)
        }
    }
}

/// The one timeline. A wide iPad: the day, a mark for what it is, and the words; else a plain list with the day under each.
private struct PersonTimelineList: View {
    @Environment(NexusStore.self) private var store
    let name: String
    let workstream: Workstream?
    let actions: WorkstreamActions?
    let story: PersonStory
    let wide: Bool
    let openDay: ((String) -> Void)?
    @State private var all = false
    @State private var line = ""
    @State private var compose: MailCompose?

    /// how many show before Show all
    private static let fold = 14

    var body: some View {
        let shown: [PersonPage.Beat] = all ? story.beats : Array(story.beats.prefix(Self.fold))
        VStack(alignment: .leading, spacing: 10) {
            head
            addLine
            if story.beats.isEmpty {
                Text("Meetings, mail, chats, what you keep and what any Claude does about \(name) come here, newest first.")
                    .font(.nx(.callout)).foregroundStyle(Kit.muted).fixedSize(horizontal: false, vertical: true)
            }
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(Array(shown.enumerated()), id: \.element.id) { i, b in
                    row(b, day: i > 0 && shown[i - 1].day == b.day ? "" : dayWord(b.day), last: i == shown.count - 1)
                }
            }
            if story.beats.count > shown.count {
                Button("Show all \(story.beats.count)") { all = true }
                    .font(.nx(.subheadline, .medium)).foregroundStyle(Theme.accent).frame(minHeight: 44).buttonStyle(.borderless)
                    .accessibilityIdentifier("person-show-all")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("ws-sessions")
        .sheet(item: $compose) { c in MailComposer(draft: c.draft) }
    }

    private var head: some View {
        HStack(alignment: .firstTextBaseline) {
            Text("What happened").font(.nx(.title3, .semibold)).foregroundStyle(Kit.ink)
            Spacer()
            if let actions, let w = workstream {
                Button { actions.ask(.session(w.id)) } label: { Label("New session", systemImage: "plus") }
                    .font(.nx(.subheadline, .medium)).foregroundStyle(Theme.accent).buttonStyle(.borderless)
                    .disabled(store.snapshot.readOnlyReason != nil)
                    .accessibilityIdentifier("new-session")
            }
        }
    }

    private var addLine: some View {
        WrittenField(text: $line, placeholder: "Add a line (today's date goes on it)", size: 15, id: "person-add-line", hint: "done") {
            let words = line.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !words.isEmpty else { return }
            line = ""
            Task { await story.add(words, name: name, store: store) }
        }
            .padding(.horizontal, 14)
            .frame(minHeight: 44)
            .background(Kit.rests, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .disabled(store.snapshot.readOnlyReason != nil)
            .accessibilityIdentifier("person-line")
    }

    private func dayWord(_ d: String) -> String {
        d == store.today ? "Today" : d == Days.add(store.today, -1) ? "Yesterday" : Days.label(d)
    }

    private func row(_ b: PersonPage.Beat, day: String, last: Bool) -> some View {
        HStack(alignment: .top, spacing: 12) {
            if wide {
                Text(day).font(.nx(.footnote)).foregroundStyle(Kit.muted).lineLimit(1).minimumScaleFactor(0.8)
                    .frame(width: 88, alignment: .leading).padding(.top, 13)
            }
            mark(b, last: last)
            opening(b)
            if !b.session.isEmpty, let actions {
                Button { note(b.session, actions) } label: {
                    Label("Notes", systemImage: "square.and.pencil").font(.nx(.footnote, .medium)).foregroundStyle(Theme.accent)
                        .frame(minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .fixedSize()
                .accessibilityIdentifier("session")
                .accessibilityLabel("Notes, \(b.title)")
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    /// What it is, on the thread that joins the rows.
    private func mark(_ b: PersonPage.Beat, last: Bool) -> some View {
        VStack(spacing: 2) {
            Image(systemName: Self.icon(b.kind)).font(.system(size: 13)).foregroundStyle(Kit.muted)
                .frame(width: 32, height: 32).background(Kit.rests, in: Circle())
                .padding(.top, 6)
            if wide && !last { Kit.line.frame(width: 1).frame(maxHeight: .infinity) }
        }
        .frame(width: 32)
        .accessibilityHidden(true)
    }

    static func icon(_ k: PersonPage.Beat.Kind) -> String {
        switch k {
        case .recording: return "waveform"
        case .meeting: return "calendar"
        case .session: return "square.and.pencil"
        case .mail: return "envelope"
        case .school: return "graduationcap"
        case .chat: return "bubble.left"
        case .kept: return "bookmark"
        case .log: return "clock.arrow.circlepath"
        }
    }

    /// The row's words, opening what it is about where this device can.
    @ViewBuilder private func opening(_ b: PersonPage.Beat) -> some View {
        switch b.kind {
        case .recording:
            NavigationLink { RecordingPage(path: b.opens) } label: { words(b) }.buttonStyle(.plain).accessibilityIdentifier("person-recording")
        case .mail:
            NavigationLink { MailReader(id: b.opens, compose: { compose = MailCompose(draft: $0) }).detailPage() } label: { words(b) }.buttonStyle(.plain).accessibilityIdentifier("person-mail")
        case .kept:
            NavigationLink { KeptThing(path: b.opens) } label: { words(b) }.buttonStyle(.plain).accessibilityIdentifier("person-kept")
        case .log where !b.opens.isEmpty:
            NavigationLink { RecordingPage(path: b.opens) } label: { words(b) }.buttonStyle(.plain).accessibilityIdentifier("person-brain-log")
        case .session where actions != nil:
            Button { if let actions { note(b.opens, actions) } } label: { words(b) }.buttonStyle(.plain).accessibilityIdentifier("session")
        case .meeting where openDay != nil:
            Button { openDay?(b.day) } label: { words(b) }.buttonStyle(.plain).accessibilityIdentifier("person-meeting")
        default:
            words(b).accessibilityElement(children: .combine).accessibilityIdentifier(b.kind == .log ? "person-brain-log" : "person-\(b.kind.rawValue)")
        }
    }

    private func words(_ b: PersonPage.Beat) -> some View {
        let under: String = wide ? b.sub : [dayWord(b.day), b.note].filter { !$0.isEmpty }.joined(separator: " · ")
        return HStack(alignment: .firstTextBaseline, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(b.title).font(.nx(.callout)).foregroundStyle(b.kind == .log ? Kit.muted : Kit.ink)
                    .lineLimit(b.kind == .log ? 4 : 2).multilineTextAlignment(.leading)
                if !under.isEmpty { Text(under).font(.nx(.footnote)).foregroundStyle(Kit.muted).lineLimit(1) }
            }
            Spacer(minLength: 0)
            if b.unread { Circle().fill(Theme.accent).frame(width: 7, height: 7).accessibilityLabel("Unread") }
            if wide && !b.note.isEmpty { Text(b.note).font(.nx(.footnote)).foregroundStyle(Kit.muted).lineLimit(1) }
        }
        .padding(.vertical, 11)
        .frame(minHeight: 44)
        .contentShape(Rectangle())
    }

    private func note(_ path: String, _ actions: WorkstreamActions) {
        actions.note = (path, (try? FolderAccess.read(store.folder.appendingPathComponent(path))) ?? "")
    }
}

/// A kept thing opened by its path, from a page that holds only its title.
private struct KeptThing: View {
    let path: String
    var body: some View {
        CardPage(id: path, go: { PagePushes.ask($0) })
    }
}
