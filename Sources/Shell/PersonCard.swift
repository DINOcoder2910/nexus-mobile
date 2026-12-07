import SwiftUI
import EventKit
import NexusCore

/// A person's card on their People page, above Sessions: the laptop's person panel (nexus desktop/src/brain/Person.tsx, the
/// `person` command), read only. When you last met (the newest session), what they owe you (open tasks anywhere whose Waiting on
/// names them, matched as the laptop matches: titles dropped, whole words, an address's own part) and what your Brain keeps on
/// them (`brain/topics/<Name>.md`: its notes and the last 5 lines of its Log).
struct PersonCard: View {
    @Environment(NexusStore.self) private var store
    @Environment(CalendarStore.self) private var cal
    let workstream: Workstream
    @State private var names: [String] = []
    @State private var brain: PersonPage.Brain?
    @State private var lastMet: String?

    var body: some View {
        let owe: [NexusTask] = PersonPage.theyOwe(Array(store.snapshot.tasks.values), names: names)
        VStack(alignment: .leading, spacing: 12) {
            Text("Where things stand").font(.nx(.title3, .semibold)).foregroundStyle(Kit.ink)
            Text(lastLine).font(.nx(.subheadline)).foregroundStyle(Kit.muted)
                .accessibilityIdentifier("person-last-contact")
            if let n = nextMeeting() {
                Text(nextLine(n)).font(.nx(.subheadline)).foregroundStyle(Kit.ink)
                    .accessibilityIdentifier("person-next")
            }
            VStack(alignment: .leading, spacing: 4) {
                // the laptop's heading since round 5: "Waiting on Ms Rivera" (what they owe you), beside "You owe them" there
                Text(PersonPage.waitingHeading(workstream.name)).font(.nx(.footnote, .semibold)).foregroundStyle(Kit.faint)
                    .accessibilityIdentifier("person-waiting-head")
                if owe.isEmpty {
                    Text("Nothing waiting on \(workstream.name).").font(.nx(.callout)).foregroundStyle(Kit.faint)
                } else {
                    ForEach(owe, id: \.id) { t in oweRow(t) }
                }
            }
            if let brain { brainPart(brain) }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Kit.rests, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("ws-person")
        .task(id: "\(workstream.folder)|\(store.snapshot.loadedAt.timeIntervalSince1970)") { load() }
    }

    /// The next event with them in this device's calendars (the next 60 days): its title or an attendee names them.
    private func nextMeeting() -> CalEvent? {
        guard cal.canRead, !names.isEmpty else { return nil }
        let list: [CalEvent] = cal.events(from: store.today, through: Days.add(store.today, 60))
        var meetings: [PersonPage.Meeting] = []
        for e in list {
            let people: [String] = (e.event?.attendees ?? []).compactMap { $0.name }
            meetings.append(PersonPage.Meeting(title: e.title, people: people, start: e.start, end: e.end))
        }
        guard let i = PersonPage.next(meetings, names: names, now: Date()) else { return nil }
        return list[i]
    }

    /// "Next: today at 15:00 · Coffee with Ms Lee", "Next: Thu 11 Dec, 15:00 · …".
    private func nextLine(_ e: CalEvent) -> String {
        let today: Bool = e.days.first == store.today
        let time: String = e.start.formatted(date: .omitted, time: .shortened)
        let day: String = e.start.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
        let when: String = e.allDay ? (today ? "today" : day) : (today ? "today at \(time)" : "\(day), \(time)")
        return "Next: \(when) · \(e.title)"
    }

    private var lastLine: String {
        guard let lastMet else { return "No sessions yet." }
        return "Last contact: \(PersonPage.ago(lastMet, today: store.today))"
    }

    private func oweRow(_ t: NexusTask) -> some View {
        let since: String = t.waitingSince.map { "asked \(PersonPage.ago($0, today: store.today).lowercased())" } ?? ""
        return Button { store.openTaskId = t.id } label: {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(t.title).font(.nx(.callout, .medium)).foregroundStyle(Kit.ink).lineLimit(2)
                Spacer(minLength: 0)
                if !since.isEmpty { Text(since).font(.nx(.footnote)).foregroundStyle(Kit.faint).lineLimit(1) }
            }
            .padding(.vertical, 5)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("person-owes")
    }

    private func brainPart(_ b: PersonPage.Brain) -> some View {
        let lines: [PersonPage.LogLine] = Array(b.log.prefix(5))
        return VStack(alignment: .leading, spacing: 4) {
            Text("From your Brain").font(.nx(.footnote, .semibold)).foregroundStyle(Kit.faint)
            if !b.notes.isEmpty {
                Text(b.notes).font(.nx(.callout)).foregroundStyle(Kit.ink).lineLimit(6)
                    .accessibilityIdentifier("person-brain-notes")
            }
            ForEach(Array(lines.enumerated()), id: \.offset) { _, l in
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(l.day.isEmpty ? "" : PersonPage.ago(l.day, today: store.today)).font(.nx(.footnote)).foregroundStyle(Kit.faint)
                        .frame(width: 84, alignment: .leading)
                    Text(l.text).font(.nx(.callout)).foregroundStyle(Kit.muted).lineLimit(2)
                    Spacer(minLength: 0)
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("person-brain-log")
            }
        }
    }

    /// The names they go by (the page's name and aliases, its `people:` entries, their Brain page's name and aliases), their
    /// Brain page and the newest session's day.
    private func load() {
        let root = store.folder
        let yaml = (try? FolderAccess.read(root.appendingPathComponent(workstream.folder + "/workstream.yaml"))).flatMap { try? TaskFile.settings($0) }
        var all: [String] = [workstream.name] + workstream.aliases
        all += TaskFile.list(yaml?["people"])
        let dir = root.appendingPathComponent(PersonPage.topicsFolder, isDirectory: true)
        let files = (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []
        let found = PersonPage.findBrain(files, names: [workstream.name] + workstream.aliases) { f in
            try? FolderAccess.read(dir.appendingPathComponent(f))
        }
        if let found { all += [found.name] + found.aliases }
        names = all
        brain = found
        let inFolder = (try? FileManager.default.contentsOfDirectory(atPath: root.appendingPathComponent(workstream.folder).path)) ?? []
        lastMet = WorkstreamText.sessions(inFolder, folder: workstream.folder).first?.date
    }
}
