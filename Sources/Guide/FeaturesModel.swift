import SwiftUI
import NexusCore

/// How Nexus works › Features: what he looks for and picked, and the page for it, worked out once for each change (NexusCore
/// GuideFeatures). Tried and the day he last looked are kept on this device.
@MainActor @Observable
final class FeaturesModel {
    /// The laptop's docs/features.json (a copy in Resources/Tools/guide, by tools/features/copy.sh), read once.
    static let all: [NexusFeature] = {
        guard let url = Bundle.main.url(forResource: "features", withExtension: "json", subdirectory: "Tools/guide"),
              let text = try? String(contentsOf: url, encoding: .utf8) else { return [] }
        return GuideFeatures.parse(text)
    }()
    /// What Go anywhere finds of them on this device.
    static let named: [GoAnywhere.Named] = all.filter { $0.devices.contains(Device.isPhone ? "iphone" : "ipad") }
        .map { GoAnywhere.Named(id: $0.id, name: $0.name, place: $0.place) }
    static let triedKey = "nexus.features.tried"
    static let seenKey = "nexus.features.seen"

    private(set) var ask = GuideFeatures.Ask()
    private(set) var page = GuideFeatures.Page()
    private(set) var next: [NexusFeature] = []
    var picked: String?
    /// the row the list has to scroll to
    var goTo: String?

    init() {
        ask.tried = Set(UserDefaults.standard.stringArray(forKey: Self.triedKey) ?? [])
        // the day he last looked, as it was when this opened
        ask.seen = UserDefaults.standard.string(forKey: Self.seenKey) ?? ""
    }

    /// the page is on screen
    func looked(_ today: String) {
        UserDefaults.standard.set(today, forKey: Self.seenKey)
        guard ask.today != today || page.kinds.isEmpty else { return }
        ask.today = today
        work()
    }

    var find: String {
        get { ask.find }
        set {
            guard newValue != ask.find else { return }
            // a find looks through everything, whatever was open before it
            if blank(ask.find) && !blank(newValue) { ask.asked = nil; picked = nil }
            ask.find = newValue
            work()
        }
    }
    var device: String {
        get { ask.device }
        set { ask.device = newValue; work() }
    }

    func show(_ s: GuideFeatures.Scope) {
        ask.asked = s
        picked = nil
        work()
    }

    /// One feature, from the guide: everything, with it picked.
    func open(_ id: String) {
        ask.find = ""
        ask.device = ""
        ask.asked = .all
        work()
        picked = id
        goTo = id
    }

    func toggle(_ id: String) {
        if ask.tried.remove(id) == nil { ask.tried.insert(id) }
        UserDefaults.standard.set(ask.tried.sorted(), forKey: Self.triedKey)
        work()
    }

    private func blank(_ s: String) -> Bool { s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    private func work() {
        page = GuideFeatures.page(Self.all, ask, day: DayWords.day)
        next = GuideFeatures.suggested(Self.all, tried: ask.tried, device: WhatsNew.device)
    }
}
