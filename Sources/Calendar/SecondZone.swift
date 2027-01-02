import EventKit
import NexusCore
import SwiftUI

/// A second time zone (Jan 2 2027, the laptop's too): one other place, picked on this device, off until he picks one. Its hours stand
/// beside his own in the Calendar, an event says its time there, and a school's deadline says when it closes here. The rules and words
/// are NexusCore's Zones.swift.
struct SecondHours: Equatable {
    let name: String
    /// How many minutes its clock is ahead of the one here.
    let shift: Int

    /// Nil with no place picked, or where it keeps the clock he has that day.
    init?(zone: String?, day: String) {
        guard let zone, let n = Zones.shift(zone, here: SecondHours.here, day: day) else { return nil }
        name = Zones.placeName(zone)
        shift = n
    }

    /// The zone this device is in.
    static var here: String { TimeZone.current.identifier }

    /// Its time at one of his hours, as the hours beside it are written ("9 PM"), with its minutes where it is a half hour off.
    func text(_ hour: Int) -> String {
        let m = ((hour * 60 + shift) % 1440 + 1440) % 1440
        // (a day no clock changes on, so every hour exists)
        let day = DateComponents(calendar: Calendar.current, year: 2027, month: 1, day: 6, hour: m / 60, minute: m % 60)
        guard let d = day.date else { return "" }
        return m % 60 == 0 ? d.formatted(.dateTime.hour()) : d.formatted(.dateTime.hour().minute())
    }
}

/// Picks the second place: every place with its time now, found by name, and None. The Calendar's menu and Settings open this one.
struct SecondZonePick: View {
    @Environment(CalendarStore.self) private var cal
    @Environment(\.dismiss) private var dismiss
    @State private var words = ""

    var body: some View {
        let found = Zones.find(words)
        NavigationStack {
            TimelineView(.everyMinute) { time in
                List {
                    if words.isEmpty { row("None", now: "", zone: nil) }
                    ForEach(found) { p in row(p.name, now: now(p.zone, time.date), zone: p.zone) }
                    if found.isEmpty { Text("No place called “\(words)”.").foregroundStyle(Kit.muted) }
                }
                .listStyle(.plain)
            }
            .searchable(text: $words, placement: .navigationBarDrawer(displayMode: .always), prompt: "New York, India, London")
            .navigationTitle("Second time zone")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() }.accessibilityIdentifier("zone-pick-close") } }
        }
    }

    private func row(_ name: String, now: String, zone: String?) -> some View {
        let on: Bool = cal.otherZone == zone
        return Button { cal.otherZone = zone; dismiss() } label: {
            HStack(spacing: 12) {
                Text(name).font(.nx(.body)).foregroundStyle(Kit.ink)
                Spacer(minLength: 8)
                Text(now).font(.nx(.subheadline)).foregroundStyle(Kit.muted).monospacedDigit()
                Image(systemName: "checkmark").foregroundStyle(Theme.accent).opacity(on ? 1 : 0)
            }
            .frame(minHeight: 36)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(now.isEmpty ? name : "\(name), \(now)")
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier("zone-pick-" + (zone ?? "none"))
    }

    /// "9:30pm", with its day where that is another than here.
    private func now(_ zone: String, _ date: Date) -> String {
        guard let c = Zones.clock(date, zone: zone, from: Days.iso(date)) else { return "" }
        return (c.days == 0 ? "" : Days.shortDay(c.day) + " ") + TimeWords.clockAp(c.minutes)
    }
}

/// Settings › Calendars › Second time zone.
struct SecondZoneSetting: View {
    @Environment(CalendarStore.self) private var cal
    @State private var picking = false

    var body: some View {
        Button { picking = true } label: {
            HStack {
                Text("Second time zone").foregroundStyle(Kit.ink)
                Spacer(minLength: 8)
                Text(cal.otherZone.map { Zones.placeName($0) } ?? "None").foregroundStyle(Kit.muted)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("settings-second-zone")
        .sheet(isPresented: $picking) { SecondZonePick().environment(cal) }
    }
}

/// Under an event's sheet: its start to end in the other place. Nothing for an all-day event, or with no other clock.
struct EventZoneLine: View {
    let words: String

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "globe").foregroundStyle(Kit.muted).accessibilityHidden(true)
            Text(words).foregroundStyle(Kit.muted).monospacedDigit()
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("event-second-zone")
            Spacer(minLength: 0)
        }
        .font(.nx(.subheadline))
        .padding(.horizontal, 20).padding(.vertical, 10)
        .frame(maxWidth: .infinity)
        .background { Kit.page.ignoresSafeArea() }
        .overlay(alignment: .top) { PlanLine() }
    }

    static func say(_ event: EKEvent, zone: String?) -> String? {
        guard let zone, !event.isAllDay, let start: Date = event.startDate, let end: Date = event.endDate else { return nil }
        return Zones.spanWords(start: start, end: end, zone: zone, here: SecondHours.here)
    }
}

/// Under a school's day still ahead (its deadline, or the day to reply by): when that day's last minute there comes here, on its
/// state's clock, else the second place's. It doesn't say the school counts so: some count 11:59pm where he is.
struct SchoolCloses: View {
    @Environment(CalendarStore.self) private var cal: CalendarStore?
    let school: School
    let state: String?
    let today: String

    var body: some View {
        if let words {
            VStack(alignment: .leading, spacing: 2) {
                Text(words).font(.nx(.footnote)).foregroundStyle(Kit.muted)
                    .accessibilityIdentifier("school-closes")
                Text("Some schools count 11:59pm where you are.").font(.nx(.caption)).foregroundStyle(Kit.muted)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var words: String? {
        guard let day = SchoolStretch.closesOn(school, today: today), let zone = Zones.stateZone(state) ?? cal?.otherZone,
              day >= today || Zones.stillThere(day: day, zone: zone),
              let w = Zones.closesWords(day: day, zone: zone, here: SecondHours.here) else { return nil }
        // the deadline stands right over it; the day to reply by may not
        return SchoolStretch.phase(school) == .answered ? "Reply by \(Days.label(day)): \(w)" : w
    }
}
