import Foundation
import NexusCore

/// `-NexusTestTravel` (UITests/TravelTests): fixed rates, made-up translations and heard words, so no network, microphone, voice or camera.
extension TestHooks {
    nonisolated static var travelCheck: Bool { ProcessInfo.processInfo.arguments.contains("-NexusTestTravel") }

    nonisolated static let travelRates = TravelMoney.Rates(
        day: "2026-12-29",
        rates: ["USD": 1, "INR": 93.5, "JPY": 162.5, "EUR": 0.9366, "GBP": 0.7824, "AED": 3.6725, "KRW": 1450, "CAD": 1.4, "SGD": 1.3],
        fetched: 1_798_502_551)

    /// each test starts from the page's first look
    static func travelSample() {
        for k in ["travel.part", "travel.from", "travel.to", "travel.mine", "travel.theirs", "travel.sound", "travel.told"] {
            UserDefaults.standard.removeObject(forKey: k)
        }
    }

    nonisolated static func travelHeard(_ lang: String) -> String { lang == "ja" ? "まっすぐ行ってください" : "Where is the station?" }

    nonisolated static func travelAnswer(_ text: String, to: String) async throws -> String {
        try await Task.sleep(for: .milliseconds(300))
        let known = ["where is the station?": "駅はどこですか？", "まっすぐ行ってください": "Please go straight ahead.", "thank you": "ありがとうございます"]
        return known[text.lowercased()] ?? "\(text) (\(to))"
    }
}
