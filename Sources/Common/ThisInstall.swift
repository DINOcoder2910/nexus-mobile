import SwiftUI
import NexusCore

/// When this install stops working (Dec 7 2026). Nexus is sideloaded with Sideloadly on a free Apple ID, so each install runs for
/// 7 days from when it was signed and is then reinstalled from the G14. The day comes from the bundle's `embedded.mobileprovision`
/// (NexusCore `InstallExpiry`); the simulator, CI and a store build have none, so they never warn. Shown as the card on Today and
/// Home from 2 days left (`InstallExpiryCard`), the line in Settings › About (`InstallUntilRow`), and two 9:00 notices
/// (ReminderCenter). `-NexusTestExpiryDays N` makes it stop at 23:59 N days from now (UITests/InstallExpiryUITests).
enum ThisInstall {
    static let argument = "-NexusTestExpiryDays"
    /// the card's "Not now": the app's day it was put away on
    static let dismissedKey = "nexus.installExpiry.dismissed"

    /// The moment it stops; nil without a profile.
    static let expiry: Date? = faked ?? fromBundle()

    /// The test's made-up expiry, when the launch argument asks for one.
    static var faked: Date? {
        let args: [String] = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: argument), i + 1 < args.count, let n = Int(args[i + 1]) else { return nil }
        let c = Calendar.current
        guard let day = c.date(byAdding: .day, value: n, to: c.startOfDay(for: Date())) else { return nil }
        return c.date(byAdding: .minute, value: 23 * 60 + 59, to: day)
    }

    private static func fromBundle() -> Date? {
        guard let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision") else { return nil }
        guard let data = try? Data(contentsOf: url) else { return nil }
        return InstallExpiry.expiry(profile: data)
    }
}

/// On Today and Home from 2 days left: "Nexus on this iPad stops on Wednesday: reinstall it from the G14 with Sideloadly before
/// then." Not now puts it away for the rest of the day.
struct InstallExpiryCard: View {
    @Environment(NexusStore.self) private var store
    @AppStorage(ThisInstall.dismissedKey) private var dismissed = ""

    var body: some View {
        let now = Date()
        if let expiry = ThisInstall.expiry, InstallExpiry.warns(until: expiry, now: now), dismissed != store.today {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Image(systemName: "clock.arrow.circlepath").foregroundStyle(Theme.soon)
                Text(InstallExpiry.warning(device: Device.name, expiry: expiry, now: now))
                    .font(.nx(.subheadline)).foregroundStyle(Kit.ink)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityIdentifier("install-expiry-text")
                Button("Not now") { dismissed = store.today }
                    .font(.nx(.subheadline, .semibold))
                    .foregroundStyle(.secondary)
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("install-expiry-dismiss")
            }
            .padding(.horizontal, 14).padding(.vertical, Device.isPhone ? 10 : 14)
            .background(Kit.rests, in: RoundedRectangle(cornerRadius: 14))
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("install-expiry")
        }
    }
}

/// Settings › About: "This install works until Wed 9 Dec at 14:20" (nothing without a profile).
struct InstallUntilRow: View {
    var body: some View {
        if let expiry = ThisInstall.expiry {
            Text(InstallExpiry.until(expiry))
                .accessibilityIdentifier("settings-install-until")
        }
    }
}
