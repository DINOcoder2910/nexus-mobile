import SwiftUI
import NexusCore

/// How Nexus works › Features (the laptop's desktop/src/screens/Features.tsx): the kinds at the left, the list by area, and what he
/// picked beside it (FeaturePicked). Where the left column has no room it is a menu over the list.
struct FeaturesView: View {
    @Bindable var model: FeaturesModel
    let readMore: (NexusFeature) -> Void

    @Environment(NexusStore.self) private var store
    @Environment(\.space) private var space
    @State private var panes = PanesState()
    @Environment(\.horizontalSizeClass) private var across
    private var phone: Bool { Device.isPhone && across == .compact }

    var body: some View {
        Panes(picked: $model.picked, state: $panes) {
            list
        } side: { id in
            if let f = FeaturesModel.all.first(where: { $0.id == id }) {
                FeaturePicked(feature: f, new: model.page.fresh.contains(id), tried: model.ask.tried.contains(id), toggle: { model.toggle(id) },
                              readMore: GuideFeatures.chapter(of: f) == nil ? nil : { readMore(f) }) { model.picked = nil }
            }
        } rest: {
            FeaturesIdle(count: FeaturesModel.all.count, tried: FeaturesModel.all.reduce(0) { $0 + (model.ask.tried.contains($1.id) ? 1 : 0) },
                         next: model.next) { model.picked = $0 }
        } left: {
            kinds
        }
        .onAppear { model.looked(store.today) }
        .onChange(of: store.today) { _, now in model.looked(now) }
    }

    private var kinds: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(model.page.kinds) { c in row(c) }
                Color.clear.frame(height: space.partGap)
                ForEach(model.page.areas) { c in row(c) }
            }
            .padding(.horizontal, space.colPad - 10)
            .padding(.vertical, 12)
        }
    }
    private func row(_ c: GuideFeatures.Count) -> some View {
        GuideNavRow(name: c.scope.name, count: c.count, on: model.page.scope == c.scope, id: "feat-show-" + c.scope.key) { model.show(c.scope) }
    }

    private var menu: some View {
        let page = model.page
        let count = (page.kinds + page.areas).first { $0.scope == page.scope }?.count
        return GuidePickMenu(title: page.scope.name, count: count, id: "feat-show") {
            Section { ForEach(page.kinds) { c in item(c) } }
            Section { ForEach(page.areas) { c in item(c) } }
        }
    }
    private func item(_ c: GuideFeatures.Count) -> some View {
        GuideMenuItem(name: "\(c.scope.name) (\(c.count))", on: model.page.scope == c.scope, id: "feat-show-" + c.scope.key) { model.show(c.scope) }
    }

    private var list: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    Color.clear.frame(height: 1).id("feat-top")
                    if model.page.groups.isEmpty { none }
                    ForEach(model.page.groups) { g in
                        if phone {
                            // (what he looks for, or the one area he picked, is never in a shut fold)
                            PhoneFold(g.name, page: "features", id: g.id, count: "\(g.list.count)",
                                      held: model.find.isEmpty && model.page.groups.count > 1 ? nil : .constant(true)) { rows(g.list).padding(.horizontal, -space.colPad) }
                                .padding(.horizontal, space.colPad)
                        } else {
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Text(g.name).font(.nx(.headline, .semibold)).foregroundStyle(Kit.ink)
                                Text("\(g.list.count)").font(.nx(.footnote)).foregroundStyle(Kit.muted).monospacedDigit()
                            }
                            .accessibilityElement(children: .combine)
                            .accessibilityAddTraits(.isHeader)
                            .padding(.horizontal, space.colPad)
                            .padding(.top, space.partGap).padding(.bottom, 6)
                            rows(g.list)
                        }
                    }
                }
                // (the iPhone's + and the iPad's feedback button float over the foot)
                .padding(.bottom, 80)
            }
            .scrollDismissesKeyboard(.immediately)
            .onChange(of: model.ask) { was, now in
                if was.asked != now.asked || was.find != now.find || was.device != now.device { proxy.scrollTo("feat-top", anchor: .top) }
            }
            .task(id: model.goTo) {
                guard let id = model.goTo else { return }
                // (on the iPhone its area may be folded)
                if phone, let g = model.page.groups.first(where: { $0.list.contains { $0.id == id } }) {
                    UserDefaults.standard.set(true, forKey: PhonePage.foldKey("features", g.id))
                }
                // (its rows are only just there)
                try? await Task.sleep(for: .milliseconds(250))
                guard !Task.isCancelled else { return }
                proxy.scrollTo(id, anchor: .center)
                model.goTo = nil
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) { if panes.leftFolded { menu } }
    }

    private func rows(_ list: [NexusFeature]) -> some View {
        ForEach(list) { f in
            FeatureRow(feature: f, new: model.page.scope != .new && model.page.fresh.contains(f.id), tried: model.ask.tried.contains(f.id),
                       picked: model.picked == f.id) { model.picked = f.id }
        }
    }

    private var none: some View {
        Text(model.find.isEmpty ? "Nothing here." : "No feature matches “\(model.find)”. The guide may still say it.")
            .font(.nx(.subheadline)).foregroundStyle(Kit.muted)
            .padding(space.colPad)
            .accessibilityIdentifier("feat-none")
    }
}

/// A feature in the list: its name, what it does in a few words, new or tried, and its devices.
private struct FeatureRow: View {
    let feature: NexusFeature
    let new: Bool
    let tried: Bool
    let picked: Bool
    let pick: () -> Void

    @Environment(\.space) private var space
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        Button(action: pick) {
            // (at the largest text the icons go under the words)
            let across = type.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6)) : AnyLayout(HStackLayout(spacing: 12))
            across {
                VStack(alignment: .leading, spacing: 2) {
                    Text(feature.name).font(.nx(.subheadline, .medium)).foregroundStyle(Kit.ink).lineLimit(2).multilineTextAlignment(.leading)
                    Text(feature.short).font(.nx(.footnote)).foregroundStyle(Kit.muted).lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                HStack(spacing: 12) {
                    if tried {
                        Image(systemName: "checkmark").font(.nx(.caption, .semibold)).foregroundStyle(Theme.accent).accessibilityLabel("Tried")
                    } else if new {
                        Text("new").font(.nx(.footnote)).foregroundStyle(Theme.accent)
                    }
                    FeatureDevices(devices: feature.devices)
                }
                .fixedSize()
            }
            .padding(.horizontal, space.colPad).padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: space.row2, alignment: .leading)
            .background(picked ? Kit.selected : .clear)
            .overlay(alignment: .bottom) { Kit.line.frame(height: 1).padding(.leading, space.colPad) }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(picked ? .isSelected : [])
        .accessibilityIdentifier("feat-card")
        .id(feature.id)
    }
}
