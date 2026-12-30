import Foundation

extension ClientActivity {
    /// The quiet line on a person's Activity for what isn't known yet, as nexus desktop/src/community/known.ts: when they were last heard from,
    /// what is missing, and why (their Nexus is on a version from before it was kept, and whether he sent them a newer one). Never a big empty
    /// page while something is known.
    public struct Them: Equatable, Sendable {
        public var name: String
        public var computers: [ClientComputer]
        public var updates: [ClientUpdate]
        /// on their clock
        public var today: String
        public var zone: TimeZone

        init(name: String, computers: [ClientComputer], updates: [ClientUpdate], today: String, zone: TimeZone) {
            (self.name, self.computers, self.updates, self.today, self.zone) = (name, computers, updates, today, zone)
        }

        /// `zone`: theirs, when their app says it.
        public init(_ page: ClientPersonPage, zone: String?, now: Date = Date(), device: TimeZone = .current) {
            let theirs = zone.flatMap { TimeZone(identifier: $0) } ?? device
            self.init(name: page.person.name, computers: page.computers, updates: page.updates, today: ClientActivity.iso(now, theirs), zone: theirs)
        }

        /// The first version that tells each: a course's days, then what was open when and each lesson's times (Nexus's versions say their day).
        static let needsDays = "0.20261225.0"
        static let needsTimes = "0.20261226.1159"

        /// The day a version was made: "0.20261226.1158" is 2026-12-26; nil for one that doesn't say.
        private static func made(_ v: String) -> String? {
            let p = v.split(separator: ".", omittingEmptySubsequences: false)
            func digits(_ s: Substring) -> Bool { !s.isEmpty && s.utf8.allSatisfy { (48...57).contains($0) } }
            guard p.count > 1, digits(p[0]), digits(p[1]), p[1].count == 8, p[1].hasPrefix("20") else { return nil }
            return "\(p[1].prefix(4))-\(p[1].dropFirst(4).prefix(2))-\(p[1].suffix(2))"
        }

        /// "Last heard from yesterday, 11:49 PM.": the newest of their computers and what their course told.
        private func heard(_ more: [String]) -> String {
            let all: [Moment?] = (computers.map(\.seen) + more).map { Moment($0, zone) }
            return Moment.last(all).map { "Last heard from \(ActivityWords.when($0, today))." } ?? ""
        }

        /// The version they are on, "23 Dec's", and the newest he sent them for that kind of computer that they aren't on yet, "the version you
        /// sent today".
        private func versions(_ needs: String) -> (has: String, on: String, sent: String)? {
            func seen(_ c: ClientComputer) -> String { Moment(c.seen, zone).map { "\($0.day) \(10_000 + ($0.minute ?? 0))" } ?? "" }
            guard let c = computers.filter({ !$0.version.isEmpty }).steady({ seen($0) > seen($1) }).first else { return nil }
            let made = Self.made(c.version)
            let on = made.map { ($0 == today ? "today" : ActivityWords.date($0)) + "'s" } ?? "version \(ClientVersions.short(c.version))"
            let newer: [ClientUpdate] = updates.filter { u in
                guard !u.withdrawn, u.state != .waiting, (u.os == .macos) == (c.os == .macos) else { return false }
                return Clients.compareVersions(u.version, c.version) > 0 && Clients.compareVersions(u.version, needs) >= 0
            }
            guard let sent = newer.steady({ Clients.compareVersions($0.version, $1.version) > 0 }).first else { return (c.version, on, "") }
            guard let m = Moment(sent.sentAt ?? sent.at, zone) else { return (c.version, on, "the version you sent") }
            let day = ActivityWords.day(m.day, today)
            let when = day == "today" || day == "yesterday" ? day : "on " + ActivityWords.date(m.day)
            return (c.version, on, "the version you sent \(when)")
        }

        /// When it will be there: "once Sam's Nexus is on the version you sent today; it's still on 23 Dec's".
        private func until(_ needs: String, _ then: String) -> String {
            guard let v = versions(needs) else { return "once \(name)'s Nexus is updated" }
            if Clients.compareVersions(v.has, needs) >= 0 { return then }
            if !v.sent.isEmpty { return "once \(name)'s Nexus is on \(v.sent); it's still on \(v.on)" }
            return "once \(name)'s Nexus has the next version, which isn't sent yet; it's on \(v.on) now"
        }

        private func joined(_ l: String...) -> String { l.filter { !$0.isEmpty }.joined(separator: " ") }

        /// A course whose days, or whose lessons' times, aren't known; nil when they are.
        func line(_ c: ClientCourse) -> String? {
            if c.days.contains(where: { !$0.parts.isEmpty }) { return nil }
            let then = "the next time \(name) works on it"
            if !c.days.isEmpty { return "The time of each lesson shows here \(until(Self.needsTimes, then))." }
            let begun = c.seconds > 0 || c.topicsDone > 0 || c.lessons.contains(where: \.done)
            return joined(heard([c.at]), begun ? "When each lesson was done shows here \(until(Self.needsDays, then))." : "When they use it shows here once \(name) has started it.")
        }

        /// All of Nexus: "" when nothing is missing, nil when nothing at all is known.
        public func line(_ a: ClientActivity, _ courses: [ClientCourse]) -> String? {
            if a.told { return a.visits ? "" : "What was open at each time shows here \(until(Self.needsTimes, "the next time \(name) is on"))." }
            let last = heard(courses.map(\.at)), days = !a.days.isEmpty
            if last.isEmpty, courses.isEmpty { return nil }
            let far: [String] = days ? [] : courses.map { "\($0.topicsDone) of \($0.topicsTotal) topics done in the \($0.name)" }
            let only = ActivityWords.listed(courses.filter { !$0.days.isEmpty }.map(\.name))
            let what = days ? "So far this is only the \(only). What else they use" : "When they use Nexus"
            // (every version shares its use, so an old one is named and not blamed)
            let v = versions("0.0.0")
            return joined(last, far.isEmpty ? "" : far.joined(separator: ", ") + ".", "\(what) shows here once \(name)'s Nexus has shared it.",
                          v.map { $0.sent.isEmpty ? "" : "It's still on \($0.on), not \($0.sent)." } ?? "")
        }
    }
}
