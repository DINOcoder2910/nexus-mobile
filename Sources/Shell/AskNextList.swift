import EventKit
import NexusCore
import SwiftUI

/// "Ask next time" (nexus desktop/src/brain/AskNext.tsx; the rules are NexusCore's AskNext): what he means to ask someone when they
/// next meet, where he meets them: their page, and the sheet of the next event with them. A row's ring ticks the task, its words
/// open it, and the box under them adds one more.
struct AskNextList: View {
    @Environment(NexusStore.self) private var store
    let who: String
    let ws: String?
    let tasks: [NexusTask]
    /// the words over them (an event is the next time, so its sheet says only "Ask Ms Lee")
    let heading: String
    /// rows shown before "Show all"
    var most = 8
    /// the box takes the keyboard as it comes
    var typing = false
    /// the box was left empty
    var onLeave: (() -> Void)?
    let open: (String) -> Void
    @State private var words = ""
    @State private var all = false
    @State private var focused = false

    private var locked: Bool { store.snapshot.readOnlyReason != nil || !store.snapshot.isDataFolder }

    var body: some View {
        let shown: [NexusTask] = all ? tasks : Array(tasks.prefix(most))
        VStack(alignment: .leading, spacing: 2) {
            Text(heading).font(.nx(.subheadline, .semibold)).foregroundStyle(Kit.ink)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("ask-next-head")
            ForEach(shown) { row($0) }
            if shown.count < tasks.count {
                Button { withAnimation(Kit.snap) { all = true } } label: {
                    Text("Show all \(tasks.count)").font(.nx(.subheadline)).foregroundStyle(Kit.muted)
                        .frame(minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("ask-next-all")
            }
            if !locked {
                WrittenField(text: $words, placeholder: "Something to ask \(PersonPage.callThem(who))…", boxed: true, id: "ask-next-add", hint: "done",
                             focus: $focused, onSubmit: add)
                    .padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("ask-next")
        .task { if typing { focused = true } }
        .onChange(of: focused) { was, now in
            if was && !now && words.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { onLeave?() }
        }
    }

    private func row(_ t: NexusTask) -> some View {
        let line: String = AskNext.line(t.title, who: t.ask ?? who)
        return HStack(alignment: .center, spacing: 12) {
            TickRing(task: t, testId: "ask-next-tick", said: line, reach: 11)
            Button { open(t.id) } label: {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(line).font(.nx(.callout)).foregroundStyle(Kit.ink).lineLimit(3).multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                    if let s = side(t) { Text(s).font(.nx(.footnote)).foregroundStyle(Kit.muted).lineLimit(1).fixedSize() }
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Opens the task")
            .accessibilityIdentifier("ask-next-open")
        }
    }

    /// its day when it has one, else since when it waits
    private func side(_ t: NexusTask) -> String? {
        if let d = t.due { return "due " + Days.relative(d, today: store.today).lowercased() }
        guard let a = t.added.map({ String($0.prefix(10)) }), Days.isIso(a), a < store.today else { return nil }
        return "since " + Days.label(a)
    }

    private func add() {
        let text: String = words.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        if store.addAsk(text, who: who, workstream: ws) != nil { words = "" }
    }
}

/// Under the system's view of an event: what waits for the people it is with, when it is today or the next one with them. Nothing at
/// all otherwise. Once shown it stays while the sheet is open, so the last one ticked has its Undo here.
struct EventAsks: View {
    @Environment(NexusStore.self) private var store
    let event: EKEvent
    let cal: CalendarStore
    /// told whether there is anything, for the sheet's own layout
    @Binding var shown: Bool
    let open: (String) -> Void
    @State private var people: [AskNext.Waits] = []
    @State private var book: AskNext.Book?

    var body: some View {
        // (never an empty view: the reading below hangs on it)
        VStack(alignment: .leading, spacing: 14) {
            if !people.isEmpty {
                ForEach(people) { w in
                    AskNextList(who: w.who, ws: w.ws, tasks: now(w), heading: "Ask \(PersonPage.callThem(w.who))", most: people.count > 1 ? 2 : 3, open: open)
                }
                UndoBar().animation(.snappy, value: store.toast)
            }
        }
        .padding(.horizontal, 20).padding(.vertical, people.isEmpty ? 0 : 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background { if !people.isEmpty { Kit.page.ignoresSafeArea() } }
        .overlay(alignment: .top) { if !people.isEmpty { PlanLine() } }
        .background { if !people.isEmpty { Color.clear.modifier(OwnsUndoBar()) } }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("event-asks")
        .task(id: event.eventIdentifier) { await look() }
    }

    /// that person's open ones now
    private func now(_ w: AskNext.Waits) -> [NexusTask] {
        guard let book else { return w.tasks }
        return AskNext.waiting(store.snapshot, book, ws: w.ws, names: w.names)
    }

    @MainActor private func look() async {
        guard store.snapshot.tasks.values.contains(where: { $0.ask != nil && !$0.done }), let e = AskNext.event(event), e.day >= store.today else { return }
        let files = PersonDates.Files(store)
        let read = await Task.detached(priority: .userInitiated) { files.book() }.value
        guard !Task.isCancelled else { return }
        let c = Calendar.current.dateComponents([.hour, .minute], from: Date())
        let found = AskNext.at(e, among: AskNext.events(cal, from: store.today, through: e.day), AskNext.waiting(store.snapshot, read),
                               today: store.today, nowMinute: (c.hour ?? 0) * 60 + (c.minute ?? 0))
        book = read
        people = found
        shown = !found.isEmpty
    }
}

extension AskNext {
    /// The calendar's events as `at` reads them: not someone's birthday, nor a study block, which is named after its task.
    @MainActor static func events(_ cal: CalendarStore, from: String, through: String) -> [Event] {
        cal.events(from: from, through: through).filter { $0.person == nil && !$0.block }.map { e in
            Event(title: e.title, people: (e.event?.attendees ?? []).compactMap(\.name), day: Days.iso(e.start), minute: e.allDay ? nil : clock(e.start))
        }
    }

    static func event(_ e: EKEvent) -> Event? {
        guard let start: Date = e.startDate else { return nil }
        return Event(title: e.title ?? "", people: (e.attendees ?? []).compactMap(\.name), day: Days.iso(start), minute: e.isAllDay ? nil : clock(start))
    }

    private static func clock(_ d: Date) -> Int {
        let c = Calendar.current.dateComponents([.hour, .minute], from: d)
        return (c.hour ?? 0) * 60 + (c.minute ?? 0)
    }
}

extension NexusStore {
    /// One more to ask them, in their People page's tasks (else the Inbox). The words as typed: a day in them stays words, since
    /// with a day of its own it would be on his lists. Returns its id.
    @discardableResult
    func addAsk(_ text: String, who: String, workstream: String?) -> String? {
        var x = CaptureFacts()
        x.ask = who
        return add(title: AskNext.capital(text.split(whereSeparator: \.isWhitespace).joined(separator: " ")), workstream: workstream, extras: x)
    }
}
