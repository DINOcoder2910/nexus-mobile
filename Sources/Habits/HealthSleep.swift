import Foundation
import HealthKit

/// Sleep from Apple Health, which an Apple Watch writes to: the last nights asleep (core, deep, REM or plain asleep; in bed and
/// awake left out), the Watch's and the iPhone's samples merged so a night is never counted twice, each night under the day you
/// woke up (anything ending before 6 pm counts toward that day's night). Habits sends them to the backend's `sleepImport`
/// (`from: health`, which wins over a typed night). Reading Health needs the HealthKit entitlement: the NexusMobile-Live.ipa
/// download carries it (build.yml), and Sideloadly asks Apple for it with a free Apple ID; the plain .ipa doesn't, and then
/// `read` says so.
enum HealthSleep {
    static var available: Bool { Device.isPhone && HKHealthStore.isHealthDataAvailable() }

    /// Health was read once with the user's yes, so Habits reads it again each time it opens.
    static var wasAllowed: Bool {
        get { available && UserDefaults.standard.bool(forKey: "nexus-health-sleep") }
        set { UserDefaults.standard.set(newValue, forKey: "nexus-health-sleep") }
    }

    struct Night: Equatable {
        var day: String
        var bed: String
        var wake: String
        var minutes: Int
    }

    struct Failure: Error {
        var words: String
    }

    private static let health = HKHealthStore()

    /// Asks once (iOS shows its own Health sheet), then reads the last `days` nights. Empty when there is no sleep, or reading
    /// was not allowed (Health never says which).
    static func read(days: Int) async throws -> [Night] {
        guard available else { throw Failure(words: "Apple Health is on the iPhone.") }
        let type = HKCategoryType(.sleepAnalysis)
        try await health.requestAuthorization(toShare: [], read: [type])
        let end = Date()
        let start = Calendar.current.date(byAdding: .day, value: -days, to: end) ?? end
        let predicate = HKQuery.predicateForSamples(withStart: start, end: end)
        let query = HKSampleQueryDescriptor(predicates: [.categorySample(type: type, predicate: predicate)], sortDescriptors: [SortDescriptor(\.startDate)])
        let samples = try await query.result(for: health)
        var spans: [(Date, Date)] = []
        for s in samples where asleep.contains(s.value) { spans.append((s.startDate, s.endDate)) }
        let nights = group(spans)
        if !nights.isEmpty { wasAllowed = true }
        return nights
    }

    /// The sleep stages that are sleep: asleep (unspecified), core, deep, REM.
    private static let asleep: Set<Int> = [1, 3, 4, 5]

    /// The spans asleep, by the day woken up, overlaps merged.
    static func group(_ spans: [(Date, Date)]) -> [Night] {
        var byDay: [String: [(Date, Date)]] = [:]
        for s in spans {
            let shifted = s.1.addingTimeInterval(6 * 3600)
            byDay[day(shifted), default: []].append(s)
        }
        var out: [Night] = []
        for (d, list) in byDay {
            let sorted = list.sorted { $0.0 < $1.0 }
            var total: TimeInterval = 0
            var current: (Date, Date)? = nil
            for s in sorted {
                if let c = current, s.0 <= c.1 {
                    current = (c.0, max(c.1, s.1))
                } else {
                    if let c = current { total += c.1.timeIntervalSince(c.0) }
                    current = s
                }
            }
            if let c = current { total += c.1.timeIntervalSince(c.0) }
            let minutes = Int((total / 60).rounded())
            guard minutes >= 30, let first = sorted.first else { continue }
            var last = first.1
            for s in sorted where s.1 > last { last = s.1 }
            out.append(Night(day: d, bed: hhmm(first.0), wake: hhmm(last), minutes: minutes))
        }
        return out.sorted { $0.day < $1.day }
    }

    /// Why reading failed, in words.
    static func words(_ error: Error) -> String {
        if let f = error as? Failure { return f.words }
        let text = "\(error)"
        if text.contains("entitlement") || (error as? HKError)?.code == .errorAuthorizationDenied {
            return "This install of Nexus can't read Apple Health. Install NexusMobile-Live.ipa with Sideloadly (it asks Apple for Health), or log last night by hand."
        }
        return "Couldn't read Apple Health: \(error.localizedDescription)"
    }

    private static func day(_ d: Date) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    private static func hhmm(_ d: Date) -> String {
        let c = Calendar.current.dateComponents([.hour, .minute], from: d)
        return String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
    }
}
