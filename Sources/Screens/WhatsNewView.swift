import SwiftUI
import NexusCore

/// What's new on the iPad and iPhone (Dec 9 2026, his "whats new is missing on ipad"; the laptop has Roadmap › Ships and its What's new
/// after an update, nexus desktop/src/claude/Ships.tsx): the features this device gained, by the day they shipped, newest first, from
/// the laptop's docs/features.json (Resources/Tools/guide, tools/features/copy.sh, copied again by every iPad train). After an update
/// the sidebar (More on the iPhone) has a What's new row with the features this device didn't have before, until it is opened or
/// closed. Also on Roadmap ("What's new in each update"), in Go anywhere and under ⋯ of How Nexus works.
@MainActor @Observable final class WhatsNew {
    static let shared = WhatsNew()
    static let knownKey = "nexus.whatsnew.known"
    /// how far back the page goes
    static let days = 30

    /// Go anywhere's What's new: How Nexus works opens the page when it appears
    var pending = false
    /// the features new on this device since the last update, until seen
    private(set) var unseen: [String] = []

    static var device: String { Device.isPhone ? "iphone" : "ipad" }
    static var deviceName: String { Device.isPhone ? "iPhone" : "iPad" }
    static var mine: [NexusFeature] { FeaturesModel.all.filter { $0.devices.contains(device) } }

    init() {
        let args = ProcessInfo.processInfo.arguments
        let defaults = UserDefaults.standard
        let ids = Self.mine.map(\.id)
        if args.contains("-NexusTestWhatsNew") {
            // the screenshots: as after an update that brought the newest day's features
            let newest = Self.mine.map(\.added).max() ?? ""
            unseen = Self.mine.filter { $0.added == newest }.map(\.id)
            return
        }
        if args.contains(where: { $0.hasPrefix("-NexusTest") }) { return }
        if let known = defaults.stringArray(forKey: Self.knownKey) {
            let k = Set(known)
            unseen = ids.filter { !k.contains($0) }
        } else if Self.installedBefore {
            // the first update that has What's new: the last week's features count as new
            let since = Days.add(Days.today(), -7)
            unseen = Self.mine.filter { $0.added > since }.map(\.id)
        } else {
            // a fresh install: nothing is new yet, the guide has it all
            defaults.set(ids, forKey: Self.knownKey)
        }
    }

    /// the app was in use before this update: it syncs with a hub (set up by hand, which no test does), not a fresh install
    /// (train 8: a Documents-age rule could show the row in the middle of a long UI test run)
    private static var installedBefore: Bool {
        !(UserDefaults.standard.string(forKey: "sync.hubAddress") ?? "").isEmpty
    }

    func seen() {
        unseen = []
        UserDefaults.standard.set(Self.mine.map(\.id), forKey: Self.knownKey)
    }
}

/// The sidebar's row after an update (More on the iPhone): "What's new · N new on the iPad", opens the page, × closes it.
struct WhatsNewRow: View {
    @State private var open = false
    private var news: WhatsNew { WhatsNew.shared }

    var body: some View {
        if !news.unseen.isEmpty {
            Section {
                HStack(spacing: 10) {
                    Button { open = true } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "sparkles").foregroundStyle(Theme.accent).frame(width: 20)
                            VStack(alignment: .leading, spacing: 1) {
                                Text("What's new").foregroundStyle(Kit.ink)
                                Text("\(news.unseen.count) new on the \(WhatsNew.deviceName) since your last update").font(.nx(.caption)).foregroundStyle(Kit.muted)
                            }
                            Spacer(minLength: 0)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.borderless)
                    .accessibilityIdentifier("whatsnew-row")
                    Button { withAnimation(Kit.snap) { news.seen() } } label: { Image(systemName: "xmark").font(.nx(.caption)) }
                        .buttonStyle(.borderless).foregroundStyle(.secondary)
                        .accessibilityLabel("Close What's new")
                        .accessibilityIdentifier("whatsnew-close")
                }
                // seen once closed: the row (and this sheet with it) stays while it is open
                .sheet(isPresented: $open, onDismiss: { news.seen() }) { NavigationStack { WhatsNewView(closes: true) } }
            }
        }
    }
}

/// The page: what came new since the last update first (after one), then the last month's features on this device by the day
/// they shipped, each with what it does, where it is and one thing to try; at the foot, Everything Nexus can do.
struct WhatsNewView: View {
    var closes = false
    /// Everything Nexus can do, where How Nexus works is right under this page; without it the app goes there
    var toFeatures: (() -> Void)?
    @Environment(\.dismiss) private var dismiss
    @Environment(NexusStore.self) private var store
    @State private var g14 = G14PartsLook()
    @State private var fresh: Set<String> = []

    private var groups: [GuideFeatures.Group] {
        let since = Days.add(Days.today(), -WhatsNew.days)
        var out: [GuideFeatures.Group] = []
        let list = WhatsNew.mine.filter { $0.added > since || fresh.contains($0.id) }.sorted { $0.added > $1.added }
        let now = list.filter { fresh.contains($0.id) }
        if !now.isEmpty { out.append(.init(name: "New since your last update", list: now)) }
        for f in list where !fresh.contains(f.id) {
            let key = "Shipped \(DayWords.day(f.added))"
            if let i = out.firstIndex(where: { $0.name == key }) { out[i].list.append(f) } else { out.append(.init(name: key, list: [f])) }
        }
        return out
    }

    var body: some View {
        let g = groups
        List {
            Section {
                Text("What the \(WhatsNew.deviceName) gained in the last \(WhatsNew.days) days, newest first. The laptop's own list is on its Roadmap › Ships.")
                    .font(.nx(.subheadline)).foregroundStyle(.secondary)
                    .accessibilityIdentifier("whatsnew-lede")
            }
            Section {
                onRows
                G14PartsRows(look: g14)
            } header: {
                Text("What you’re on").font(.nx(.subheadline, .semibold)).foregroundStyle(.secondary)
            } footer: {
                Text(G14Parts.autoWords(g14.settings.auto)).accessibilityIdentifier("g14parts-auto-says")
            }
            if g.isEmpty {
                Text("Nothing new on the \(WhatsNew.deviceName) in the last \(WhatsNew.days) days.").foregroundStyle(.secondary)
                    .accessibilityIdentifier("whatsnew-none")
            }
            ForEach(g) { grp in
                Section {
                    ForEach(grp.list) { f in card(f) }
                } header: {
                    Text("\(grp.name) · \(grp.list.count)").font(.nx(.subheadline, .semibold))
                        .foregroundStyle(grp.name.hasPrefix("New since") ? Theme.accent : .secondary)
                }
            }
            Section {
                Button(action: everything) { Label("Everything Nexus can do", systemImage: "sparkles.rectangle.stack") }
                    .accessibilityIdentifier("whatsnew-all")
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("What's new")
        .navigationBarTitleDisplayMode(.inline)
        // closer while something is on its way
        .task(id: g14.moving) { await g14.follow(store) }
        .toolbar {
            if closes { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() }.accessibilityIdentifier("whatsnew-done") } }
        }
        .onAppear {
            // what this update brought stays at the top while the page is open; the row goes (from the row's sheet: once it closes)
            if fresh.isEmpty { fresh = Set(WhatsNew.shared.unseen) }
            if !closes { WhatsNew.shared.seen() }
        }
    }

    /// How Nexus works › Features. Its columns stand only on a stack's first page, so this page goes and the place opens (never a push
    /// from here), once the way out is done.
    private func everything() {
        dismiss()
        if let toFeatures { toFeatures(); return }
        GuideDoor.shared.ask = .features
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(700))
            WindowRouter.shared.link = URL(string: "nexus://guide")
        }
    }

    /// What you're on (Dec 11, as the laptop's Roadmap › Ships side panel): this device's build and the day it was made, a newer build
    /// waiting on the G14 for Sideloadly, and what the laptop and the other devices run (their files in devices/, DeviceLinkService);
    /// then the G14's parts, each with its version and an Update (G14PartsRows, Dec 24).
    @ViewBuilder private var onRows: some View {
        let newest = AppServices.sync.newestBuild
        let mine = LivePresence.build
        VStack(alignment: .leading, spacing: 3) {
            Text("This \(WhatsNew.deviceName)").font(.nx(.body, .semibold)).foregroundStyle(Kit.ink)
            Text(Self.buildWords(mine, built: LivePresence.built)).font(.nx(.footnote)).foregroundStyle(.secondary)
            if let n = newest, mine != "dev", !WhatYoureOn.same(mine, n) {
                Text("A newer build (\(String(n.prefix(7)))) is ready on the G14: install it with Sideloadly.")
                    .font(.nx(.footnote)).foregroundStyle(Theme.accent)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("whatsnew-on-me")
        ForEach(Self.others(), id: \.device) { d in
            VStack(alignment: .leading, spacing: 3) {
                Text(d.isLaptop ? "Laptop · \(d.device)" : d.device).font(.nx(.body, .semibold)).foregroundStyle(Kit.ink)
                Text(words(d)).font(.nx(.footnote)).foregroundStyle(.secondary)
                if !d.isLaptop, let n = newest, let b = d.build, !WhatYoureOn.same(b, n) {
                    Text("A newer build is ready on the G14 for it.").font(.nx(.footnote)).foregroundStyle(Theme.accent)
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("whatsnew-on-device")
        }
    }

    /// the other devices' files; in the screenshots, only a laptop on a ship queue run (a file another UI test left in the simulator's
    /// folder, LaptopLinkTests' Duo, must not stand in for it: train 12 run 3)
    private static func others() -> [DeviceInfo] {
        guard ProcessInfo.processInfo.arguments.contains("-NexusTestWhatsNew") else { return DeviceLinkService.shared.others() }
        let sample = #"{"device":"Zephyrus Duo 16","app":"nexus-desktop","at":"","build":"0cd22db","ship":"Ship queue (11): Go, the iPhone's launch grid (guide and card); The website deploys again"}"#
        return DeviceInfo.parse(Data(sample.utf8)).map { [$0] } ?? []
    }

    private func words(_ d: DeviceInfo) -> String {
        if d.isLaptop { return d.ship.map(WhatYoureOn.shipWords) ?? d.build.map { "Build \($0)" } ?? "Not known yet: it says once it runs the newest Nexus" }
        guard let b = d.build else { return "Not known yet: it says with its next build" }
        return Self.buildWords(b, built: d.built ?? "")
    }

    /// "Build abc1234, built Wed 10 Dec" (a build made on a Mac in Xcode says so)
    private static func buildWords(_ build: String, built: String) -> String {
        if build == "dev" { return "A build made on a Mac" }
        let day: String = String(built.prefix(10))
        if day.isEmpty { return "Build \(build)" }
        return "Build \(build), built \(DayWords.day(day))"
    }

    private func card(_ f: NexusFeature) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(f.name).font(.nx(.body, .semibold)).foregroundStyle(Kit.ink)
            Text(f.what).font(.nx(.subheadline)).foregroundStyle(Kit.ink).fixedSize(horizontal: false, vertical: true)
            if !f.place.isEmpty { line("Where", f.place) }
            if !f.tryIt.isEmpty { line("Try", f.tryIt) }
        }
        .padding(.vertical, 3)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("whatsnew-card")
    }

    private func line(_ label: String, _ text: String) -> some View {
        (Text(label).bold() + Text(" " + text)).font(.nx(.footnote)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }
}
