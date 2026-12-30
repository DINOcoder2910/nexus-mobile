import UIKit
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

    /// (a joined request is answered a line at a time, as Google answers it)
    nonisolated static func travelAnswer(_ text: String, to: String) async throws -> String {
        try await Task.sleep(for: .milliseconds(300))
        return text.components(separatedBy: "\n").map { travelLine($0, to: to) }.joined(separator: "\n")
    }

    private nonisolated static func travelLine(_ text: String, to: String) -> String {
        let known = ["where is the station?": "駅はどこですか？", "まっすぐ行ってください": "Please go straight ahead.", "thank you": "ありがとうございます"]
        if let k = known[text.lowercased()] { return k }
        // the menu below, by a part of each line: Vision may read a character differently, or a row together with its price
        let bare = text.filter { !$0.isWhitespace }
        guard to == "en", let dish = travelMenuWords.first(where: { bare.contains($0.part) }) else { return "\(text) (\(to))" }
        let price = bare.filter { ("0"..."9").contains($0) }
        return price.isEmpty ? dish.en : "\(dish.en) ¥\(price)"
    }

    private nonisolated static let travelMenuWords: [(part: String, en: String)] = [
        ("すすめ", "Today's specials"), ("ラーメン", "Miso ramen"), ("唐揚", "Fried chicken"), ("餃子", "Pan-fried dumplings"),
        ("うどん", "Udon noodles with tempura"), ("カツ", "Pork cutlet on rice"), ("アイス", "Matcha ice cream"),
        ("アレルギ", "If you have an allergy, please tell our staff before you order."), ("スタッフ", "Please tell our staff."),
    ]

    /// A made-up menu for the camera's photo way: the real Vision reads it on the simulator.
    static func travelMenu() -> UIImage {
        let size = CGSize(width: 1200, height: 1600)
        let f = UIGraphicsImageRendererFormat()
        f.scale = 1
        f.opaque = true
        let dishes = [("味噌ラーメン", "950円"), ("鶏の唐揚げ", "680円"), ("焼き餃子", "520円"), ("天ぷらうどん", "1,100円"), ("カツ丼", "900円"), ("抹茶アイス", "380円")]
        return UIGraphicsImageRenderer(size: size, format: f).image { c in
            UIColor(red: 0.96, green: 0.92, blue: 0.83, alpha: 1).setFill()
            c.fill(CGRect(origin: .zero, size: size))
            func write(_ s: String, _ x: CGFloat, _ y: CGFloat, _ pt: CGFloat, _ weight: UIFont.Weight = .medium) {
                let font = UIFont(name: weight == .bold ? "HiraginoSans-W6" : "HiraginoSans-W3", size: pt) ?? .systemFont(ofSize: pt, weight: weight)
                (s as NSString).draw(at: CGPoint(x: x, y: y), withAttributes: [.font: font, .foregroundColor: UIColor(red: 0.16, green: 0.1, blue: 0.08, alpha: 1)])
            }
            write("本日のおすすめ", 320, 110, 80, .bold)
            for (i, d) in dishes.enumerated() {
                write(d.0, 120, 320 + CGFloat(i) * 150, 56)
                write(d.1, 880, 320 + CGFloat(i) * 150, 56)
            }
            write("アレルギーをお持ちの方は、ご注文の前に", 120, 1330, 44)
            write("スタッフにお知らせください。", 120, 1394, 44)
        }
    }
}
