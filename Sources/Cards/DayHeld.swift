import SwiftUI
import NexusCore

/// What Nexus kept of a day by itself: its check-in, events, the tasks done, the cards kept and the recordings, each opening its own
/// place. A part with nothing isn't there.
struct DayHeld: View {
    let day: String
    let go: (Screen) -> Void
    @Environment(NexusStore.self) private var store
    @Environment(CalendarStore.self) private var cal
    @State private var recordings: [Recordings.Entry] = []
    @State private var sheet: EventSheet?
    @Environment(\.horizontalSizeClass) private var across
    private var phone: Bool { Device.isPhonePage(across) }
    /// the parts opened past their first rows
    @State private var whole: Set<String> = []
    private static let few = 5

    var body: some View {
        let events = events, done = done, cards = cards
        VStack(alignment: .leading, spacing: phone ? 0 : 26) {
            DayCheckIn(model: DayPageModel.of(day, store)).padding(.bottom, phone ? 14 : 0)
            if !events.isEmpty { part("Events", "events", events) { eventRow($0) } }
            if !done.isEmpty { part("Done", "done", done) { TaskRow(task: $0, compact: true) } }
            if !cards.isEmpty { part("Cards kept", "cards", cards) { c in line(c.title, "note.text", id: "day-card") { go(.card(c.id)) } } }
            if !recordings.isEmpty {
                part("Recordings", "recordings", recordings) { r in
                    line(r.meta.title.isEmpty ? r.meta.kind.word : r.meta.title, "waveform", id: "day-recording") {
                        store.recordingOpen = r.path
                        go(.recordings)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .eventSheet($sheet, store: cal)
        .task { await CardStore.shared.watch(store) }
        .task(id: store.snapshot.loadedAt) { await readRecordings() }
        .onReceive(NotificationCenter.default.publisher(for: NexusStore.wrote)) { n in
            if (n.userInfo?["touched"] as? [String])?.contains(where: { $0.hasPrefix(Recordings.dir) }) == true { Task { await readRecordings() } }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("day-side")
    }

    private func part<Row: Identifiable, Line: View>(_ title: String, _ id: String, _ rows: [Row], @ViewBuilder _ line: @escaping (Row) -> Line) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            PagePart(title, page: "daypage", id: id, count: "\(rows.count)", startsOpen: true) {
                SectionTitle(title: title, count: rows.count).padding(.bottom, 4)
            } content: {
                ForEach(whole.contains(id) ? rows : Array(rows.prefix(Self.few))) { line($0) }
                if rows.count > Self.few, !whole.contains(id) {
                    Button("\(rows.count - Self.few) more") { whole.insert(id) }
                        .buttonStyle(.plain).font(.nx(.subheadline)).foregroundStyle(Theme.accent)
                        .frame(minHeight: 44).accessibilityIdentifier("day-more-" + id)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("day-part-" + id)
    }

    private func line(_ title: String, _ icon: String, tint: Color = Kit.muted, after: String = "", id: String, press: @escaping () -> Void) -> some View {
        Button(action: press) {
            HStack(spacing: 10) {
                Image(systemName: icon).font(.system(size: 14)).foregroundStyle(tint).frame(width: 20)
                Text(title).font(.nx(.subheadline)).foregroundStyle(Kit.ink).lineLimit(2).multilineTextAlignment(.leading)
                Spacer(minLength: 6)
                if !after.isEmpty { Text(after).font(.nx(.caption)).foregroundStyle(Kit.muted).lineLimit(1) }
            }
            .frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityIdentifier(id)
    }

    // MARK: what there is

    private var events: [CalEvent] {
        // (an event two calendars both have shows once, as on Today)
        var seen: Set<String> = []
        return cal.events(on: day).filter { seen.insert("\($0.start.timeIntervalSince1970) \($0.title)").inserted }
    }
    private func eventRow(_ e: CalEvent) -> some View {
        line(e.title, "calendar", tint: e.color, after: e.allDay ? "" : e.start.formatted(date: .omitted, time: .shortened), id: "day-event-row") {
            // a period of the timetable has no sheet of its own: the Calendar on its day
            if let s = e.sheet { sheet = s; return }
            store.calendarDay = day
            go(.calendar)
        }
    }

    private var done: [NexusTask] {
        store.snapshot.tasks.values.filter { $0.done && ($0.doneOn ?? "").hasPrefix(day) }
            .sorted { ($0.doneOn ?? "", $0.title) < ($1.doneOn ?? "", $1.title) }
    }

    private var cards: [LibraryCard] {
        (CardStore.shared.library?.cards ?? []).filter { !$0.topicPage && $0.added.hasPrefix(day) }
    }

    private func readRecordings() async {
        let folder = store.folder, day = day
        let got = await Task.detached(priority: .utility) {
            Recordings.list(folder).filter { ($0.path as NSString).lastPathComponent.hasPrefix(day) }
        }.value
        if got != recordings { recordings = got }
    }
}

/// The evening check-in's summary; a press shows the whole of it. Written on the evening shutdown, only read here.
private struct DayCheckIn: View {
    /// the words' own, which reads the file for both (handed in, not fetched in `onAppear`: with nothing to show yet that never came,
    /// so the check-in stayed away)
    let model: DayPageModel
    @State private var all = false

    var body: some View {
        if let f = model.file, let said = f.checkin {
            let short = f.summary
            VStack(alignment: .leading, spacing: 6) {
                SectionTitle(title: "Check-in")
                Text(written: all ? said : short).font(.nx(.subheadline)).foregroundStyle(Kit.ink).textSelection(.enabled)
                    .accessibilityIdentifier("day-checkin-words")
                if said != short {
                    Button(all ? "Less" : "All of it") { all.toggle() }
                        .buttonStyle(.plain).font(.nx(.subheadline)).foregroundStyle(Theme.accent)
                        .frame(minHeight: 44).accessibilityIdentifier("day-checkin-open")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("day-checkin")
        }
    }
}
