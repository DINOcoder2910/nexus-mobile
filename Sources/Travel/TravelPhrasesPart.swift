import SwiftUI
import UIKit
import NexusCore

/// Travel › Phrases: Japanese to say or to show, from the app's own file (Resources/Travel/phrases-ja.json), and the numbers to ring.
struct TravelPhrasesPart: View {
    @Environment(\.space) private var space
    @State private var shown: TravelShown?
    @State private var problem: String?

    private static let book: TravelWords.Book? = Bundle.main.url(forResource: "phrases-ja", withExtension: "json", subdirectory: "Travel")
        .flatMap { try? Data(contentsOf: $0) }.flatMap { TravelWords.book($0) }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: space.partGap) {
                if let problem { ProblemNote(what: problem, id: "travel-phrase-problem") }
                if let book = Self.book {
                    ForEach(book.groups, id: \.title) { g in
                        title(g.title)
                        grid { ForEach(g.phrases, id: \.en) { phrase($0) } }
                    }
                    title("Emergency")
                    grid { ForEach(book.emergency, id: \.number) { call($0) } }
                } else {
                    ProblemNote(what: "The phrases couldn't be read. Installing Nexus again brings them back.")
                }
            }
            .padding(.horizontal, space.colPad)
            .padding(.top, 8)
            .padding(.bottom, space.partGap + 72)
            .frame(maxWidth: 1100)
            .frame(maxWidth: .infinity)
        }
        .fullScreenCover(item: $shown) { TravelShowPage(shown: $0) }
        .onDisappear { TravelSpeaker.shared.stop() }
    }

    private func title(_ words: String) -> some View {
        Text(words).font(.nx(.title3, .bold)).foregroundStyle(Kit.ink).accessibilityAddTraits(.isHeader)
    }

    private func grid<Rows: View>(@ViewBuilder _ rows: () -> Rows) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 320), spacing: 12, alignment: .top)], alignment: .leading, spacing: 12) { rows() }
    }

    private func phrase(_ p: TravelWords.Phrase) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(p.en).font(.nx(.body, .semibold)).foregroundStyle(Kit.ink)
            Text(p.ja).font(.nx(size: 24, .medium)).foregroundStyle(Kit.ink).travelTongue("ja")
            Text(p.romaji).font(.nx(.callout)).foregroundStyle(Kit.muted)
            HStack(spacing: 8) {
                TravelButton(title: "Say", icon: "speaker.wave.2", id: "travel-say") { problem = TravelSpeaker.shared.say(p.ja, "ja") }
                TravelButton(title: "Show", icon: "arrow.up.left.and.arrow.down.right", id: "travel-show") {
                    shown = TravelShown(text: p.ja, lang: "ja", under: p.en)
                }
            }
            .padding(.top, 4)
        }
        .padding(space.compact ? 12 : 16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .kitSurface()
    }

    /// The system asks before it rings.
    private func call(_ c: TravelWords.Call) -> some View {
        Button { if let u = c.url { UIApplication.shared.open(u) } } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(c.name).font(.nx(.body, .semibold)).foregroundStyle(Kit.ink)
                    if let n = c.note { Text(n).font(.nx(.footnote)).foregroundStyle(Kit.muted) }
                    Text(c.number).font(.nx(.title3, .medium)).foregroundStyle(Kit.ink).monospacedDigit()
                }
                Spacer(minLength: 8)
                Image(systemName: "phone.fill").font(.nx(size: 20, .semibold)).foregroundStyle(Theme.accent).frame(width: 44, height: 44)
            }
            .multilineTextAlignment(.leading)
            .padding(space.compact ? 12 : 16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .kitSurface()
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Call \(c.name), \(c.number)")
        .accessibilityIdentifier("travel-call-" + c.number)
    }
}
