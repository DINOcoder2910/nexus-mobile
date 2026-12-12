import Foundation

/// Which calendar an event made on the iPad or iPhone goes to (New event on the Calendar, a date heard in a recording). The laptop
/// adds events straight to his Google calendar (nexus desktop/backend/src/cal, `calCreate`, the account's primary calendar by
/// default), and reads Google back; the iPad and iPhone see calendars only through iOS (EventKit). So an event made here reaches
/// the laptop only when it goes to that same Google calendar, through the Google account added in iOS Settings, never to the
/// device's default (often iCloud, which the laptop never sees).
///
/// The order: the calendar he picked in Settings › Calendars › New events go to (if it is still there and can take events), else
/// his Google calendar (the one named by the account's address, as iOS names Google's primary), else the device's default.
public enum CalendarPick {
    /// One of the device's calendars, as EventKit gives it.
    public struct Cal: Equatable, Sendable {
        public var id: String
        public var title: String
        /// the account's name in iOS Settings ("Gmail", "Google", "iCloud", "Exchange", "On My iPad", "Subscribed Calendars")
        public var source: String
        /// the account is CalDAV (Google and iCloud both are)
        public var calDAV: Bool
        /// can take new events (not a subscribed or holidays calendar)
        public var writable: Bool

        public init(id: String, title: String, source: String, calDAV: Bool, writable: Bool) {
            self.id = id
            self.title = title
            self.source = source
            self.calDAV = calDAV
            self.writable = writable
        }
    }

    /// Why the calendar was chosen, for the words in Settings.
    public enum Why: String, Equatable, Sendable {
        /// he picked it in Settings
        case picked
        /// his Google calendar, the one the laptop adds to
        case google
        /// no Google calendar here: the device's default
        case deviceDefault
    }

    public struct Choice: Equatable, Sendable {
        public var id: String
        public var why: Why

        public init(id: String, why: Why) {
            self.id = id
            self.why = why
        }
    }

    /// An address on Google's own mail domains.
    static func isGoogleAddress(_ s: String) -> Bool {
        let l = s.lowercased()
        return l.hasSuffix("@gmail.com") || l.hasSuffix("@googlemail.com")
    }

    /// A calendar of a Google account added in iOS Settings: its account is called Gmail or Google (the name iOS gives it), or it is
    /// a CalDAV account other than iCloud whose calendar is named by a Gmail address.
    public static func isGoogle(_ c: Cal) -> Bool {
        let s = c.source.lowercased()
        if s.contains("gmail") || s.contains("google") { return true }
        return c.calDAV && s != "icloud" && isGoogleAddress(c.title)
    }

    /// The Google calendar the laptop adds to: the one named by an address (iOS names a Google account's primary calendar by its
    /// address), else the first Google calendar that takes events.
    public static func google(_ cals: [Cal]) -> Cal? {
        var first: Cal? = nil
        for c in cals where c.writable && isGoogle(c) {
            if c.title.contains("@") { return c }
            if first == nil { first = c }
        }
        return first
    }

    /// Where a new event goes: his pick, else his Google calendar, else the device's default (`deviceDefault`, EventKit's
    /// defaultCalendarForNewEvents). Nil only when the device has no calendar that takes events.
    public static func choose(_ cals: [Cal], picked: String?, deviceDefault: String?) -> Choice? {
        if let p = picked {
            for c in cals where c.id == p && c.writable { return Choice(id: c.id, why: .picked) }
        }
        if let g = google(cals) { return Choice(id: g.id, why: .google) }
        if let d = deviceDefault {
            for c in cals where c.id == d && c.writable { return Choice(id: c.id, why: .deviceDefault) }
        }
        for c in cals where c.writable { return Choice(id: c.id, why: .deviceDefault) }
        return nil
    }

    /// The line under the picker in Settings › Calendars.
    public static func note(_ choice: Choice?, title: String, device: String) -> String {
        guard let choice else { return "No calendar on this \(device) can take new events." }
        switch choice.why {
        case .picked:
            return "New events and dates heard in recordings go to \(title), as you picked."
        case .google:
            return "New events and dates heard in recordings go to your Google calendar (\(title)), the one the laptop adds to, so they show there too."
        case .deviceDefault:
            return "No Google calendar on this \(device), so new events go to \(title) and the laptop won't see them. Add your Google account in the Settings app › Calendar › Accounts."
        }
    }
}
