import Foundation

/// The laptop as the hub while the G14 is away (the Nexus repo's docs/sync.md "The laptop as standby hub"). The laptop's device file says
/// where its hub answers when it is switched on (`standby.url`), and the token is the G14's, so this device changes only its hub address.
/// Here: reading that address, and what Settings › Sync offers from where this device syncs now. No network, no settings.
public enum StandbyHub {
    public enum Offer: Equatable, Sendable {
        case none
        /// on the G14 (or an address of the user's own): the laptop's address to go to
        case useLaptop(String)
        /// through the laptop now: the G14's address to go back to
        case backToG14(String)
    }

    /// a device file's `standby` block: its address, only http or https with a host
    public static func url(_ any: Any?) -> String? {
        guard let o = any as? [String: Any], let u = o["url"] as? String, DeviceLink.webURL(u), key(u) != nil else { return nil }
        return u
    }

    /// The standby address of the laptop heard of last (`devices` newest first, as `DeviceLink.all` gives them).
    public static func known(_ devices: [DeviceInfo], me: String) -> String? {
        devices.first { $0.isLaptop && $0.standby != nil && $0.device.caseInsensitiveCompare(me) != .orderedSame }?.standby
    }

    /// `current`: the hub address now. `g14` and `laptop`: what was kept when this device moved to the laptop (nil when it didn't).
    /// `standby`: the laptop's address as its file says it now. The laptop's address may have changed since, so either one counts.
    public static func offer(current: String, g14: String?, laptop: String?, standby: String?) -> Offer {
        guard let now = key(current) else { return .none }
        let there = [laptop, standby].compactMap { $0 }.compactMap { key($0) }
        if there.contains(now) {
            // (its address typed by hand: the G14's was never kept, so there is none to go back to)
            guard let g14, let home = key(g14), home != now else { return .none }
            return .backToG14(g14)
        }
        guard let standby, key(standby) != nil else { return .none }
        return .useLaptop(standby)
    }

    /// two spellings of one address are the same (no scheme, no port, a slash at the end)
    private static func key(_ address: String) -> String? { HTTPSyncTransport.hubURL(address)?.absoluteString.lowercased() }
}
