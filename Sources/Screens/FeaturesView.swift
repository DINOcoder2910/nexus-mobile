import SwiftUI
import NexusCore

/// How Nexus works › Everything Nexus can do, as the laptop's Features tab (F1; nexus desktop/src/screens/Features.tsx): every
/// feature on the laptop, iPad and iPhone from the laptop's `docs/features.json` (a copy in Resources/Tools/guide, by
/// tools/features/copy.sh). Each card: what it does, where it is, one thing to try, the devices, the day it first shipped (New for a
/// week), and Tried it (kept on this device). Find, and All | New | Worth trying | Not tried yet, and a device.
struct FeaturesView: View {
    struct Feature: Identifiable {
        let id: String
        let name: String
        let area: String
        let what: String
        let place: String
        let tryIt: String
        let devices: [String]
        let added: String
        let star: Bool
    }

    struct FeatureGroup: Identifiable {
        let title: String
        var list: [Feature]
        var id: String { title }
    }

    enum Show: String, CaseIterable, Identifiable {
        case all = "All", new = "New", star = "Worth trying", untried = "Not tried yet"
        var id: String { rawValue }
    }

    @Environment(NexusStore.self) private var store
    @State private var find = ""
    @State private var show: Show = .all
    @State private var device = ""
    @State private var tried: [String] = UserDefaults.standard.stringArray(forKey: FeaturesView.triedKey) ?? []

    static let triedKey = "nexus.features.tried"
    /// a feature counts as new for this many days after it first shipped, as on the laptop
    static let newDays = 7
    static let deviceNames: [String: String] = ["laptop": "Laptop", "ipad": "iPad", "iphone": "iPhone"]

    /// The laptop's list, read once.
    static let all: [Feature] = {
        guard let url = Bundle.main.url(forResource: "features", withExtension: "json", subdirectory: "Tools/guide"),
              let text = try? String(contentsOf: url, encoding: .utf8),
              let v = try? JSONValue.parse(text) else { return [] }
        var out: [Feature] = []
        for f in v["features"]?.array ?? [] {
            guard let id = f["id"]?.string, let name = f["name"]?.string else { continue }
            let devices: [String] = (f["devices"]?.array ?? []).compactMap(\.string)
            out.append(Feature(id: id, name: name, area: f["area"]?.string ?? "", what: f["what"]?.string ?? "", place: f["where"]?.string ?? "",
                               tryIt: f["try"]?.string ?? "", devices: devices, added: f["added"]?.string ?? "", star: f["star"]?.bool == true))
        }
        return out
    }()

    /// What Go anywhere finds of them on this device.
    static let named: [GoAnywhere.Named] = all.filter { $0.devices.contains(Device.isPhone ? "iphone" : "ipad") }
        .map { GoAnywhere.Named(id: $0.id, name: $0.name, place: $0.place) }

    init(find: String = "") { _find = State(initialValue: find) }

    private var since: String { Days.add(store.today, -Self.newDays) }
    private func isNew(_ f: Feature) -> Bool { f.added > since }

    private var shown: [Feature] {
        let words = find.lowercased().split(separator: " ").map(String.init)
        var out: [Feature] = []
        for f in Self.all {
            if !device.isEmpty && !f.devices.contains(device) { continue }
            switch show {
            case .all: break
            case .new: if !isNew(f) { continue }
            case .star: if !f.star { continue }
            case .untried: if tried.contains(f.id) { continue }
            }
            if !words.isEmpty {
                let t = "\(f.name) \(f.what) \(f.place) \(f.tryIt) \(f.area)".lowercased()
                if !words.allSatisfy({ t.contains($0) }) { continue }
            }
            out.append(f)
        }
        if show == .new { out.sort { $0.added > $1.added } }
        return out
    }

    /// in the guide's order, area by area; "New" by the day things shipped, newest first
    private var groups: [FeatureGroup] {
        var out: [FeatureGroup] = []
        for f in shown {
            let key = show == .new ? "Shipped \(DayWords.day(f.added))" : f.area
            if let i = out.firstIndex(where: { $0.title == key }) { out[i].list.append(f) } else { out.append(FeatureGroup(title: key, list: [f])) }
        }
        return out
    }

    var body: some View {
        let fresh = Self.all.filter { isNew($0) }.count
        let triedCount = Self.all.filter { tried.contains($0.id) }.count
        List {
            Section {
                Text("\(Self.all.count) features on the laptop, iPad and iPhone · \(fresh) new this week · you have tried \(triedCount).")
                    .font(.nx(.subheadline)).foregroundStyle(.secondary)
                    .accessibilityIdentifier("feat-lede")
                Picker("Show", selection: $show) {
                    ForEach(Show.allCases) { s in Text(s == .new ? "New (\(fresh))" : s.rawValue).tag(s) }
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("feat-show")
                Picker("Device", selection: $device) {
                    Text("Any device").tag("")
                    Text("Laptop").tag("laptop")
                    Text("iPad").tag("ipad")
                    Text("iPhone").tag("iphone")
                }
                .accessibilityIdentifier("feat-device")
            }
            if groups.isEmpty {
                Text(find.isEmpty ? "No feature matches." : "No feature matches “\(find)”. The guide may still say it.")
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("feat-none")
            }
            ForEach(groups) { g in
                Section {
                    ForEach(g.list) { f in card(f) }
                } header: {
                    Text("\(g.title) · \(g.list.count)").font(.nx(.subheadline, .semibold))
                }
            }
        }
        .listStyle(.insetGrouped)
        .searchable(text: $find, prompt: "Find a feature")
        .navigationTitle("Everything Nexus can do")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func card(_ f: Feature) -> some View {
        let done = tried.contains(f.id)
        let devices = f.devices.compactMap { Self.deviceNames[$0] }.joined(separator: " · ")
        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(f.name).font(.nx(.body, .semibold)).foregroundStyle(done ? Kit.faint : Kit.ink)
                if f.star { Image(systemName: "star.fill").font(.nx(.caption)).foregroundStyle(Theme.accent).accessibilityLabel("Worth trying") }
                Spacer(minLength: 4)
                if isNew(f) {
                    Text("New · \(DayWords.day(f.added))").font(.nx(.caption, .semibold)).foregroundStyle(Theme.accent)
                        .accessibilityIdentifier("feat-new")
                }
            }
            Text(f.what).font(.nx(.subheadline)).foregroundStyle(Kit.ink).fixedSize(horizontal: false, vertical: true)
            line("Where", f.place)
            line("Try", f.tryIt)
            HStack(spacing: 10) {
                Text(devices).font(.nx(.caption)).foregroundStyle(.secondary)
                Spacer()
                Button { toggle(f.id) } label: {
                    Label(done ? "Tried" : "Tried it", systemImage: done ? "checkmark.circle.fill" : "circle")
                        .font(.nx(.caption, .semibold))
                }
                .buttonStyle(.borderless)
                .accessibilityIdentifier("feat-tried")
                .accessibilityValue(done ? "tried" : "not tried")
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("feat-card")
    }

    private func line(_ label: String, _ text: String) -> some View {
        (Text(label).bold() + Text(" " + text)).font(.nx(.footnote)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }

    private func toggle(_ id: String) {
        if let i = tried.firstIndex(of: id) { tried.remove(at: i) } else { tried.append(id) }
        UserDefaults.standard.set(tried, forKey: Self.triedKey)
    }
}
