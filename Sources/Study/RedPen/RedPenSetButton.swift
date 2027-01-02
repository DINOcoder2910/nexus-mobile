import SwiftUI
import NexusCore

/// A practice set's question answered on paper: a photo of it marked, and its marks given to the set's question as his own taps are.
struct RedPenSetButton: View {
    @Environment(NexusStore.self) private var store
    let run: PracticeRun
    let item: PracticeSet.Item
    @State private var ask: RedPenAsk?

    private func of(_ q: String) -> RedPenAsk { RedPenAsk(workstreamId: run.workstreamId, paper: item.paper, q: q) }

    var body: some View {
        Group {
            if item.parts.count > 1 {
                Menu {
                    ForEach(item.parts, id: \.q) { p in Button(QuestionName.of(p.q)) { ask = of(p.q) } }
                } label: { label }
            } else if let p = item.parts.first {
                Button { ask = of(p.q) } label: { label }
            }
        }
        .buttonStyle(.kit)
        .accessibilityIdentifier("redpen-photo")
        .sheet(item: $ask) { a in
            RedPenPhotoSheet(ask: a) { r in run.give(a.q, r.got, item, store) }
        }
    }

    private var label: some View { Label("Mark a photo of my answer", systemImage: "camera").frame(minHeight: 30) }
}
