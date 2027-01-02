import SwiftUI
import NexusCore

/// What another page asks of How Nexus works before it opens: Go anywhere's paragraph of the guide, What's new's Everything Nexus can do.
@MainActor @Observable
final class GuideDoor {
    static let shared = GuideDoor()
    enum Ask: Equatable { case features, feature(String), chapter(String) }
    var ask: Ask?
}

/// How Nexus works (the sidebar, a tile on the iPhone's Go; the laptop's F1, desktop/src/screens/Guide.tsx; redrawn Dec 28 2026): five
/// tabs under one bar. Features (FeaturesView.swift), the Guide (Sources/Guide/GuideTab.swift), and the three maps of Nexus. A tab
/// stands on the stack's first page and brings its own Panes; the find and the filter it needs go in the bar beside the tabs.
struct GuideView: View {
    enum Tab: String, CaseIterable, Identifiable {
        case features, guide, atlas, viewMap, flowMap
        var id: String { rawValue }
        var name: String {
            switch self {
            case .features: return "Features"
            case .guide: return "Guide"
            case .atlas: return "Feature map"
            case .viewMap: return "View map"
            case .flowMap: return "Flow map"
            }
        }
        @MainActor var label: String { self == .features ? "Features \(FeaturesModel.all.count)" : name }
    }

    @Environment(\.horizontalSizeClass) private var across
    @State private var tab = Tab.features
    @State private var features = FeaturesModel()
    @State private var reader = GuideReader()
    @State private var viewMap = ViewMapModel()
    @State private var flowMap = FlowMapModel()
    @State private var whatsNew = false
    @State private var width: CGFloat = 0

    private var slim: Bool { Device.isPhone || across == .compact }
    private var phone: Bool { Device.isPhone && across == .compact }

    var body: some View {
        Group {
            switch tab {
            case .features:
                FeaturesView(model: features) { f in
                    if let c = GuideFeatures.chapter(of: f) { leaving { reader.open(c, asPage: slim); tab = .guide } }
                }
                .modifier(GuideFind(words: $features.find, prompt: "What do you want to do?"))
            case .guide:
                GuideTab(reader: reader, slim: slim, toFeature: { id in leaving { features.open(id); tab = .features } },
                         toArea: { s in leaving { features.find = ""; features.device = ""; features.show(s); tab = .features } })
                    .modifier(GuideFind(words: $reader.find, prompt: "Find in the guide"))
            case .atlas: GuideAtlas()
            // (these two bring their find and their filter's button themselves)
            case .viewMap: ViewMapView(model: viewMap)
            case .flowMap: FlowMapView(model: flowMap)
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .navigationTitle("How Nexus works")
        .modifier(GuideHead(on: phone, title: tab.name, tab: $tab))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { bar }
        .sheet(isPresented: $whatsNew, onDismiss: { WhatsNew.shared.seen() }) {
            NavigationStack { WhatsNewView(closes: true, toFeatures: { features.show(.all); tab = .features }) }
        }
        .preferredColorScheme(ProcessInfo.processInfo.arguments.contains("-NexusTestDark") ? .dark : nil)
        .onAppear(perform: answer)
        .onChange(of: WhatsNew.shared.pending) { _, _ in answer() }
        .onChange(of: GuideDoor.shared.ask) { _, _ in answer() }
    }

    /// Go anywhere's What's new, or a page another one asked for
    private func answer() {
        if WhatsNew.shared.pending { WhatsNew.shared.pending = false; whatsNew = true }
        guard let ask = GuideDoor.shared.ask else { return }
        GuideDoor.shared.ask = nil
        leaving {
            switch ask {
            case .features: features.show(.all); tab = .features
            case .feature(let id): features.open(id); tab = .features
            case .chapter(let id): reader.open(id, asPage: slim); tab = .guide
            }
        }
    }

    /// To another tab from what is picked: on the iPhone that is a page of the tab being left, and it has to be gone first.
    private func leaving(_ go: @escaping () -> Void) {
        guard slim, features.picked != nil || reader.page != nil || viewMap.picked != nil || flowMap.picked != nil else { return go() }
        features.picked = nil
        reader.page = nil
        viewMap.picked = nil
        flowMap.picked = nil
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(700))
            go()
        }
    }

    // MARK: the bar

    @ToolbarContentBuilder private var bar: some ToolbarContent {
        if !phone {
            ToolbarItem(placement: .principal) {
                if !slim && width >= 1000 {
                    HStack(spacing: 14) {
                        if width >= 1240 { Text("How Nexus works").font(.nx(.headline, .semibold)).foregroundStyle(Kit.ink) }
                        Picker("Show", selection: $tab) { ForEach(Tab.allCases) { t in Text(t.label).tag(t) } }
                            .pickerStyle(.segmented)
                            .frame(width: 480)
                            .accessibilityIdentifier("guide-tabs")
                    }
                } else {
                    tabMenu
                }
            }
        }
        if tab == .features { ToolbarItem(placement: .topBarTrailing) { deviceMenu } }
        ToolbarItem(placement: .topBarTrailing) {
            Menu {
                Button { whatsNew = true } label: { Label("What's new", systemImage: "sparkles") }.accessibilityIdentifier("guide-whatsnew")
            } label: { Image(systemName: "ellipsis") }
                .accessibilityLabel("More")
                .accessibilityIdentifier("guide-more")
        }
    }

    /// where the five don't fit: the open one, with the others in its menu
    private var tabMenu: some View {
        Menu {
            Picker("Show", selection: $tab) { ForEach(Tab.allCases) { t in Text(t.label).tag(t) } }
        } label: {
            HStack(spacing: 5) {
                Text(tab.name).font(.nx(.headline, .semibold))
                Image(systemName: "chevron.down").font(.nx(.caption2, .semibold))
            }
            .foregroundStyle(Kit.ink)
        }
        .accessibilityIdentifier("guide-tabs")
    }

    private var deviceMenu: some View {
        let on = FeatureDevices.names[features.device]
        return Menu {
            GuideMenuItem(name: "Any device", on: on == nil, id: "feat-dev-any") { features.device = "" }
            ForEach(FeatureDevices.order, id: \.self) { d in
                GuideMenuItem(name: FeatureDevices.names[d] ?? d, on: features.device == d, id: "feat-dev-" + d) { features.device = d }
            }
        } label: {
            if slim {
                Image(systemName: on == nil ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill")
            } else {
                HStack(spacing: 5) {
                    Text(on ?? "Any device").font(.nx(.subheadline))
                    Image(systemName: "chevron.down").font(.nx(.caption2, .semibold))
                }
            }
        }
        .accessibilityLabel("Device: \(on ?? "any")")
        .accessibilityIdentifier("feat-device")
    }
}

/// The iPhone's: which of the five is open, large in the bar, with the others in its menu.
private struct GuideHead: ViewModifier {
    let on: Bool
    let title: String
    @Binding var tab: GuideView.Tab

    func body(content: Content) -> some View {
        if on {
            content.phoneHead(title, id: "guide-tabs", hint: "The guide's other pages") {
                Picker("Show", selection: $tab) { ForEach(GuideView.Tab.allCases) { t in Text(t.label).tag(t) } }
            }
        } else {
            content
        }
    }
}

/// A tab's find in the bar; on the iPhone always in sight under it.
struct GuideFind: ViewModifier {
    @Binding var words: String
    let prompt: String

    func body(content: Content) -> some View {
        content.searchable(text: $words, placement: Device.isPhone ? .navigationBarDrawer(displayMode: .always) : .automatic, prompt: Text(prompt))
    }
}

/// The Feature map: the Atlas (Roadmap › Map) beside the View map and the Flow map, the three maps of Nexus in one place (Dec 10, the
/// View map's suggestion he OK'd). Its own IdeasModel for Add to Ideas.
private struct GuideAtlas: View {
    @State private var model = IdeasModel()
    var body: some View { AtlasView(model: model) }
}
