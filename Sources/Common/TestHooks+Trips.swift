import EventKit
import NexusCore

/// `-NexusTestTrips` (UITests/TripsTests): a made-up trip to Osaka he is on its fourth day of, with events, spending and booking mails, and
/// one to Lisbon later; with `-NexusTestTripsNone` no trips at all. Its passes are `-NexusTestWallet`'s, its mailbox `-NexusTestMail`'s. The
/// events are never saved in the simulator's calendar, where other tests would find them.
extension TestHooks {
    nonisolated static let tripSample = ProcessInfo.processInfo.arguments.contains("-NexusTestTrips")
    private nonisolated static let tripZone = "Asia/Tokyo"

    /// the day over there, `n` days on
    private nonisolated static func tripDay(_ n: Int) -> String {
        let now = Date()
        return Days.add(Zones.clock(now, zone: tripZone, from: Days.iso(now))?.day ?? Days.iso(now), n)
    }

    static func trips(_ store: NexusStore) {
        if !store.snapshot.isDataFolder { store.makeSample() }
        let none = ProcessInfo.processInfo.arguments.contains("-NexusTestTripsNone")
        // (the last test's packing list would be joined by this one's)
        for t in store.snapshot.tasks.values where t.title == "Pack for Osaka" { store.delete(t) }
        store.toast = nil
        let rows = """
              - {id: osaka, name: Osaka, start: \(tripDay(-3)), end: \(tripDay(4)), currency: JPY, zone: Asia/Tokyo, words: "Kyoto, Hotel Example"}
              - {id: lisbon, name: Lisbon, start: \(tripDay(60)), end: \(tripDay(66)), currency: EUR, zone: Europe/London}

            """
        try? FolderAccess.write(store.folder.appendingPathComponent(Spending.trips), none ? "trips: []\n" : "trips:\n" + rows)
        try? FolderAccess.write(store.folder.appendingPathComponent(UniMoney.file), """
            spending:
              - {id: o1, date: \(tripDay(-3)), amount: 2400, currency: JPY, what: airport train, category: transport, trip: osaka}
              - {id: o2, date: \(tripDay(-2)), amount: 5200, currency: JPY, what: dinner, category: food, trip: osaka}
              - {id: o3, date: \(tripDay(-1)), amount: 1800, currency: JPY, what: museum, category: fun, trip: osaka}

            """)
        SharedBackend.shared.changed(nil)
        store.reload()
    }

    /// On Osaka's clock, whichever one the simulator keeps.
    static func tripEvents(_ ek: EKEventStore, from first: String, through last: String) -> [CalEvent] {
        let all: [(Int, String, String, String, String, String)] = [
            (-3, "11:30", "12:30", "Land and train to town", "Example Airport", "#5b7fd6"), (-3, "16:00", "16:30", "Check in", "Hotel Example", "#4f9b76"),
            (-2, "10:00", "13:00", "Castle and park", "Castle Park", "#4f9b76"), (-1, "08:30", "09:20", "Train to Nara", "Example Station", "#4f9b76"),
            (-1, "10:00", "14:00", "Deer park", "Nara Park", "#5b7fd6"), (0, "08:00", "09:00", "Market breakfast", "Example Market", "#4f9b76"),
            (0, "11:00", "13:30", "Science museum", "Nakanoshima", "#5b7fd6"), (0, "17:30", "19:00", "Ramen tasting with Kenji", "Fukushima", "#d08a3c"),
            (1, "06:15", "07:00", "Run by the river", "Okawa", "#4f9b76"), (2, "07:30", "16:00", "Day in Kyoto", "Fushimi Inari", "#5b7fd6"),
            (2, "17:00", "18:00", "Tea ceremony", "Gion", "#d08a3c"), (4, "09:30", "10:00", "Check out", "Hotel Example", "#5b7fd6"),
            (4, "13:45", "20:00", "Flight home", "Example Airport", "#d08a3c")
        ]
        var out: [CalEvent] = []
        for (n, from, to, title, place, color) in all {
            let day = tripDay(n)
            guard let a = Zones.moment(day: day, time: from, zone: tripZone), let b = Zones.moment(day: day, time: to, zone: tripZone) else { continue }
            guard Days.iso(a) <= last, Days.iso(b) >= first else { continue }
            let e = EKEvent(eventStore: ek)
            e.title = title
            e.location = place
            e.startDate = a
            e.endDate = b
            out.append(CalEvent(id: "trip-sample|\(title)", event: e, title: title, start: a, end: b, allDay: false, color: CalendarStore.color(hex: color),
                                calendarName: "Trips", location: place, block: false))
        }
        return out
    }

    nonisolated static var tripMails: JSONValue {
        let now = Date().timeIntervalSince1970 * 1000
        let all: [(String, String, String, Double)] = [
            ("trip-m1", "Your ticket for the Osaka jazz newsletter draw", "Jazz Weekly", 9), ("trip-m2", "Tea ceremony reservation, Gion", "Kyoto Tea House", 15),
            ("trip-m3", "Your booking at Hotel Example is confirmed", "Hotel Example", 40)
        ]
        let items: [JSONValue] = all.map { id, subject, from, days in
            .object([("id", .string(id)), ("subject", .string(subject)), ("from", .string(from)), ("at", .number(now - days * 86_400_000))])
        }
        return .object([("items", .array(items)), ("next", .null)])
    }
}
