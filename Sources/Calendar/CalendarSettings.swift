import EventKit
import SwiftUI
import NexusCore

/// Settings › Calendars: whether Nexus may read the device's calendars, which ones show, and how to add the Google and school ones.
struct CalendarSettings: View {
    @Environment(CalendarStore.self) private var cal
    @Environment(\.openURL) private var openURL

    var body: some View {
        Section {
            if cal.canRead {
                Toggle("Events on Today and the Planner", isOn: Binding(get: { cal.eventsOnPlan }, set: { cal.eventsOnPlan = $0 }))
                Toggle("Tasks and deadlines on the Calendar", isOn: Binding(get: { cal.showTasks }, set: { cal.showTasks = $0 }))
                NewEventsTo()
                if cal.calendars.isEmpty {
                    Text("No calendars on this \(Device.name) yet.").foregroundStyle(.secondary)
                }
                ForEach(cal.bySource) { group in
                    DisclosureGroup(group.source) {
                        ForEach(group.calendars, id: \.calendarIdentifier) { c in
                            Toggle(isOn: Binding(get: { cal.isShown(c) }, set: { cal.setShown(c, $0) })) {
                                HStack(spacing: 8) {
                                    Circle().fill(Color(cgColor: c.cgColor)).frame(width: 10, height: 10)
                                    Text(c.title)
                                    if !c.allowsContentModifications { Text("read only").font(.nx(.caption)).foregroundStyle(.secondary) }
                                }
                            }
                        }
                    }
                }
            } else if cal.notAsked {
                Button("Show my calendars in Nexus") { Task { await cal.requestAccess() } }
            } else {
                Label("Nexus may not read your calendars.", systemImage: "lock").foregroundStyle(.secondary)
                Button("Open Settings to allow it") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                }
            }
            // the school timetable: the data folder's, every device's (TimetableEditor)
            NavigationLink {
                TimetableEditor()
            } label: {
                LabeledContent("Timetable", value: cal.timetable.map { "\($0.slots.count) period\($0.slots.count == 1 ? "" : "s")" } ?? "none yet")
            }
            .accessibilityIdentifier("settings-timetable")
        } header: {
            Text("Calendars")
        } footer: {
            Text("Nexus shows the calendars this \(Device.name) already has, and edits them with the system's event sheets. To add your Google calendar or the school's Microsoft 365 one, open the Settings app › Calendar › Accounts (on iOS 18 and later: Apps › Calendar › Calendar Accounts) › Add Account. If the school blocks that, publish your calendar in Outlook on the web and add its ICS link there as a Subscribed Calendar (read only). Events stay in the calendars; nothing is written to the data folder. Study blocks the laptop copies to your calendar are left out here, since their tasks show already.")
        }
    }
}

/// Settings › Calendars › New events go to: Automatic (his Google calendar, the one the laptop adds to, so an event made here shows
/// there too) or a calendar he picks, and a line saying where they go now, warning when the laptop won't see them.
private struct NewEventsTo: View {
    @Environment(CalendarStore.self) private var cal

    var body: some View {
        let choice: CalendarPick.Choice? = cal.newEventChoice
        let target: EKCalendar? = cal.newEventCalendar
        let name: String = target?.title ?? ""
        Picker("New events go to", selection: Binding(get: { cal.newEventsPick ?? "" }, set: { cal.newEventsPick = $0.isEmpty ? nil : $0 })) {
            Text("Automatic").tag("")
            ForEach(cal.writableCalendars, id: \.calendarIdentifier) { c in
                Text("\(c.title) · \(c.source?.title ?? "")").tag(c.calendarIdentifier)
            }
        }
        .accessibilityIdentifier("cal-new-events-to")
        Text(CalendarPick.note(choice, title: name, device: Device.name))
            .font(.nx(.caption))
            .foregroundStyle(choice?.why == .deviceDefault ? Color.orange : Color.secondary)
            .accessibilityIdentifier("cal-new-events-note")
    }
}
