import SwiftUI
import NexusCore

/// The feature he picked, beside the list or as the iPhone's page: what it does, one thing to try, where it is, and at the foot the way
/// there (only to a place this app has), I've tried it (kept on this device) and its chapter of the guide.
struct FeaturePicked: View {
    let feature: NexusFeature
    let new: Bool
    let tried: Bool
    let toggle: () -> Void
    /// nil when no chapter tells about it
    let readMore: (() -> Void)?
    let close: () -> Void

    private var link: URL? {
        guard feature.devices.contains(WhatsNew.device), let place = feature.opens else { return nil }
        return URL(string: "nexus://" + place)
    }

    var body: some View {
        Detail(feature.name, id: feature.id, onClose: close) {
            Text(feature.what).font(.nx(.subheadline)).foregroundStyle(Kit.ink).fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
                .accessibilityIdentifier("feat-what")
            if !feature.tryIt.isEmpty { DetailPart("Try it") { Text(feature.tryIt).textSelection(.enabled) } }
            if !feature.place.isEmpty { DetailPart("Where it is") { Text(feature.place).textSelection(.enabled) } }
            DetailFacts([
                DetailFact("Works on", FeatureDevices.words(feature.devices)),
                DetailFact("Since", feature.added.isEmpty ? nil : DayWords.day(feature.added)),
                DetailFact("Kind", feature.area),
            ])
        } head: {
            if feature.star {
                Image(systemName: "star").font(.nx(.subheadline)).foregroundStyle(Theme.soon)
                    .accessibilityLabel("Worth trying")
                    .accessibilityIdentifier("feat-star")
            }
            if new { Text("New").font(.nx(.footnote, .medium)).foregroundStyle(Theme.accent).padding(.leading, feature.star ? 6 : 0) }
        } foot: {
            // (three beside each other are wider than the column is at its narrowest)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { there; tick; more }
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) { there; tick }
                    more
                }
                VStack(alignment: .leading, spacing: 8) { there; tick; more }
            }
        }
    }

    @ViewBuilder private var there: some View {
        if let link {
            Button("Take me there") { WindowRouter.shared.link = link }
                .buttonStyle(KitButtonStyle(kind: .primary, small: true))
                .accessibilityIdentifier("feat-open")
        }
    }
    private var tick: some View {
        Button(action: toggle) { Label(tried ? "Tried" : "I’ve tried it", systemImage: "checkmark") }
            .buttonStyle(KitButtonStyle(small: true))
            .accessibilityValue(tried ? "tried" : "not tried")
            .accessibilityIdentifier("feat-tried")
    }
    @ViewBuilder private var more: some View {
        if let readMore {
            Button("Read more", action: readMore)
                .buttonStyle(KitButtonStyle(kind: .plain, small: true))
                .accessibilityIdentifier("feat-more")
        }
    }
}

/// Beside the list while nothing is picked: how many there are, and a few worth trying next.
struct FeaturesIdle: View {
    let count: Int
    let tried: Int
    let next: [NexusFeature]
    let pick: (String) -> Void
    @Environment(\.space) private var space

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: space.partGap) {
                Text("\(count) features. You have tried \(tried).").font(.nx(.subheadline)).foregroundStyle(Kit.muted)
                    .accessibilityIdentifier("feat-idle")
                if !next.isEmpty {
                    DetailPart("Worth trying next") {
                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(next) { f in
                                Button { pick(f.id) } label: {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(f.name).fontWeight(.medium)
                                        Text(f.tryIt).foregroundStyle(Kit.muted)
                                    }
                                    .multilineTextAlignment(.leading)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.vertical, 6)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .accessibilityIdentifier("feat-next")
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, space.colPad)
            .padding(.top, 16).padding(.bottom, 72)
        }
    }
}
