import SwiftUI
import NexusCore

/// Travel (Dec 29 2026; Go's grid, Go anywhere): what is wanted standing in a shop abroad, with one hand and maybe no internet. Money
/// (TravelMoneyPart), a two-way translator with a camera (TravelTalkPart, TravelCamera) and phrases to say or show (TravelPhrasesPart).
/// Everything it keeps stays on this device. `-NexusTestTravel` stands in for the rates, Google, the microphone and the voices.
struct TravelView: View {
    enum Part: String { case money, translate, phrases }

    @Environment(\.space) private var space
    @Environment(NexusStore.self) private var store
    @AppStorage("travel.part") private var kept = Part.money.rawValue

    private var part: Binding<Part> {
        Binding(get: { Part(rawValue: kept) ?? .money }, set: { kept = $0.rawValue })
    }

    var body: some View {
        VStack(spacing: 0) {
            KitSwitch(items: [(Part.money, "Money"), (Part.translate, "Translate"), (Part.phrases, "Phrases")], selection: part, tall: true,
                      ids: ["travel-tab-money", "travel-tab-translate", "travel-tab-phrases"])
                .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                .padding(.vertical, space.compact ? 4 : 8)
                .frame(maxWidth: .infinity)
            // the trip he is on, or that starts within two weeks (as Today's line)
            if let t = TripsModel.shared.current(store), TripRules.line(t.rules, today: TripsModel.day(t, store), packed: 0, of: 0) != nil {
                TripWayBack(trip: t, words: "This trip: \(t.name)")
            }
            switch part.wrappedValue {
            case .money: TravelMoneyPart()
            case .translate: TravelTalkPart()
            case .phrases: TravelPhrasesPart()
            }
        }
        .background(Kit.page)
        .task(id: store.snapshot.loadedAt) { await TripsModel.shared.load(store) }
        .navigationTitle("Travel")
        .phoneName("Travel", taken: 60)
        .navigationBarTitleDisplayMode(.inline)
        .preferredColorScheme(ProcessInfo.processInfo.arguments.contains("-NexusTestDark") ? .dark : nil)
    }
}

/// What a full screen of words says, to hold up to someone.
struct TravelShown: Identifiable {
    let id = UUID()
    let text: String
    let lang: String
    /// the same in the other language, small
    var under: String?
}

/// Show: the words as large as the screen takes them. A tap anywhere closes it.
struct TravelShowPage: View {
    let shown: TravelShown
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 16) {
            HStack {
                Spacer()
                Button { dismiss() } label: {
                    Image(systemName: "xmark").font(.nx(size: 20, .semibold)).foregroundStyle(Kit.ink)
                        .frame(width: 52, height: 52).background(Kit.hover, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close")
                .accessibilityIdentifier("travel-show-close")
            }
            Text(shown.text)
                .font(.system(size: 88, weight: .semibold))
                .minimumScaleFactor(0.2)
                .multilineTextAlignment(.center)
                .foregroundStyle(Kit.ink)
                .travelTongue(shown.lang)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .accessibilityIdentifier("travel-show-text")
            if let u = shown.under { Text(u).font(.nx(.body)).foregroundStyle(Kit.muted).multilineTextAlignment(.center).lineLimit(3) }
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Kit.page)
        .contentShape(Rectangle())
        .onTapGesture { dismiss() }
    }
}

extension View {
    /// Characters drawn the way that language draws them: Japanese and Chinese share many, in different shapes.
    func travelTongue(_ code: String) -> some View {
        typesettingLanguage(Locale.Language(identifier: TravelWords.apple(code)))
    }
}

/// A button of Travel's: 44 points to press at least, its sign over a tone.
struct TravelButton: View {
    let title: String
    let icon: String
    let id: String
    let press: () -> Void

    var body: some View {
        Button(action: press) {
            Label(title, systemImage: icon)
                .font(.nx(.callout, .medium))
                .foregroundStyle(Kit.ink)
                .lineLimit(1)
                .padding(.horizontal, 14)
                .frame(minHeight: 44)
                .background(Kit.hover, in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
    }
}
