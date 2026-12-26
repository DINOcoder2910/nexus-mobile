import SwiftUI
import UserNotifications
import NexusCore

/// "Still studying?" for a timer this device started (the laptop's timer check-in, nexus desktop/backend/src/timewatch.rs): 90
/// minutes after it started or after the last yes, a notice comes (three are handed to iOS ahead, so they come while Nexus is
/// closed), and opening Nexus asks: keep it going, stop it now, or, when the question went unanswered for 10 minutes, stop it at the
/// time it asked, so a forgotten timer doesn't run on into the leaderboard. Off in UI tests unless `-NexusTestCheckIn`.
struct TimerCheckIn: ViewModifier {
    @Environment(NexusStore.self) private var store
    @Environment(\.scenePhase) private var phase
    @State private var tracker = TimeTracker.shared
    @State private var asking: TimeLog.Entry?

    static let every: TimeInterval = ProcessInfo.processInfo.arguments.contains("-NexusTestCheckIn") ? 5 : 90 * 60
    static var off: Bool {
        let args = ProcessInfo.processInfo.arguments
        return args.contains { $0.hasPrefix("-NexusTest") } && !args.contains("-NexusTestCheckIn")
    }
    static let ids = ["nexus-checkin-1", "nexus-checkin-2", "nexus-checkin-3"]

    static func okKey(_ e: TimeLog.Entry) -> String { "checkin.ok.\(e.start)" }

    /// when it asks (next): 90 minutes after the start or the last yes
    static func askAt(_ e: TimeLog.Entry) -> Date? {
        guard let s = e.startDate else { return nil }
        let ok = UserDefaults.standard.double(forKey: okKey(e))
        let base = ok > 0 ? Date(timeIntervalSince1970: ok) : s
        return base.addingTimeInterval(every)
    }

    /// the timer this device runs
    private var mine: TimeLog.Entry? {
        guard let e = tracker.current, e.device == TimeTracker.device else { return nil }
        return e
    }

    func body(content: Content) -> some View {
        content
            .onChange(of: phase) { _, p in if p == .active { look() } }
            .task(id: tracker.current?.start ?? "") {
                schedule()
                while !Task.isCancelled {
                    look()
                    try? await Task.sleep(for: .seconds(Self.every < 60 ? 2 : 60))
                }
            }
            .alert("Still studying?", isPresented: Binding(get: { asking != nil }, set: { if !$0 { asking = nil } }), presenting: asking) { e in
                Button("Yes, keep going") { yes(e) }.accessibilityIdentifier("checkin-yes")
                if let at = Self.askAt(e), Date().timeIntervalSince(at) > 600 {
                    Button("Stop it at \(clock(at))") { tracker.change(e, from: e.startDate ?? at, to: at, store: store) }.accessibilityIdentifier("checkin-stop-then")
                }
                Button("Stop now", role: .destructive) { tracker.stop(store: store) }.accessibilityIdentifier("checkin-stop")
            } message: { e in
                Text("Your timer on \(e.title) has run since \(clock(e.startDate ?? Date())).")
            }
    }

    private func clock(_ d: Date) -> String { d.formatted(date: .omitted, time: .shortened) }

    private func yes(_ e: TimeLog.Entry) {
        UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: Self.okKey(e))
        asking = nil
        schedule()
    }

    private func look() {
        // the timer it asked about has stopped or another took its place: don't ask about a timer no longer running (train 14 run
        // 1: a test's leftover timer was asked about just before the test's own one replaced it)
        if let a = asking, a.start != mine?.start { asking = nil }
        guard !Self.off, asking == nil, let e = mine, let at = Self.askAt(e), at <= Date() else { return }
        asking = e
    }

    private func schedule() {
        let c = UNUserNotificationCenter.current()
        c.removePendingNotificationRequests(withIdentifiers: Self.ids)
        var told: [NoticeEntry] = []
        // Notifications keeps what came (NoticeBook.swift): these three, when iOS lets Nexus tell him, or none once the timer stops
        defer { Self.keep(told) }
        guard !Self.off, let e = mine, let first = Self.askAt(e) else { return }
        for (i, id) in Self.ids.enumerated() {
            let at = first.addingTimeInterval(Double(i) * Self.every)
            let wait = at.timeIntervalSinceNow
            guard wait > 1 else { continue }
            let n = UNMutableNotificationContent()
            n.title = "Still studying?"
            n.body = "Your timer on \(e.title) is still running. Open Nexus to keep it going or stop it."
            n.sound = .default
            c.add(UNNotificationRequest(identifier: id, content: n, trigger: UNTimeIntervalNotificationTrigger(timeInterval: wait, repeats: false)))
            told.append(NoticeEntry(nid: id, at: NoticeBook.ms(at), kind: "timer", title: n.title, body: "Your timer on \(e.title) was still running.", source: "timer"))
        }
    }

    private static func keep(_ told: [NoticeEntry]) {
        guard !told.isEmpty else { NoticeBook.shared.plan([], source: "timer"); return }
        UNUserNotificationCenter.current().getNotificationSettings { s in
            let ok: Bool = s.authorizationStatus == .authorized || s.authorizationStatus == .provisional || s.authorizationStatus == .ephemeral
            NoticeBook.shared.plan(ok ? told : [], source: "timer")
        }
    }
}

extension View {
    func timerCheckIn() -> some View { modifier(TimerCheckIn()) }
}
