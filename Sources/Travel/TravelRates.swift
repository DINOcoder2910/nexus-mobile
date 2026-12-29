import Foundation
import Observation
import NexusCore

/// The day's exchange rates (NC/TravelMoney.swift): the ones that come with the app until the first fetch, then the last ones fetched,
/// kept on this device (never in his data folder). Asked for again when Travel or Go anywhere's answer wants them and the kept ones are
/// over 12 hours old; a fetch that fails changes nothing, the day under the amounts says how old they are.
@MainActor
@Observable
final class TravelRates {
    static let shared = TravelRates()

    private(set) var now: TravelMoney.Rates
    @ObservationIgnored private var busy = false
    @ObservationIgnored private var tried: Date?

    private init() {
        if TestHooks.travelCheck {
            now = TestHooks.travelRates
            return
        }
        let own: TravelMoney.Rates? = Bundle.main.url(forResource: "rates", withExtension: "json", subdirectory: "Travel")
            .flatMap { try? Data(contentsOf: $0) }.flatMap { TravelMoney.kept($0) }
        let kept: TravelMoney.Rates? = (try? Data(contentsOf: Self.file)).flatMap { TravelMoney.kept($0) }
        // (a newer app can bring newer rates than the ones kept)
        if let kept, kept.day >= own?.day ?? "" { now = kept } else { now = own ?? TravelMoney.Rates(day: "", rates: ["USD": 1]) }
    }

    /// Application Support/Travel, on this device only
    static let folder: URL = URL.applicationSupportDirectory.appendingPathComponent("Travel", isDirectory: true)
    private static let file: URL = folder.appendingPathComponent("rates.json")

    static func keep(_ data: Data, in file: URL) {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? data.write(to: file, options: .atomic)
    }

    func refresh() async {
        if TestHooks.travelCheck || busy || !now.old(now: Date().timeIntervalSince1970) { return }
        // (each letter typed in Go anywhere asks: not again within a minute of a try that failed)
        if let t = tried, Date().timeIntervalSince(t) < 60 { return }
        guard let url = URL(string: TravelMoney.address) else { return }
        busy = true
        tried = Date()
        defer { busy = false }
        let ask = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        guard let (data, response) = try? await URLSession.shared.data(for: ask), (response as? HTTPURLResponse)?.statusCode == 200,
              let got = TravelMoney.fetched(data, now: Date().timeIntervalSince1970) else { return }
        now = got
        if let d = try? JSONEncoder().encode(got) { Self.keep(d, in: Self.file) }
    }
}
