import SwiftUI
import NexusCore

/// A marked answer's own page (Mistakes, Practise now: `marked:<key>`), for a question that isn't in the bank: the question, how it
/// went with each mark, what he wrote, and the board or the photo it is on.
struct MarkedPage: View {
    @Environment(NexusStore.self) private var store
    let workstreamId: String
    let key: String
    @State private var run: RedPenRun?
    @State private var retry: RedPenAsk?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let run {
                    if let r = run.record {
                        if !r.text.isEmpty { Text(r.text).font(.nx(.body)).foregroundStyle(Kit.muted).accessibilityIdentifier("marked-question") }
                        if r.photo != nil { RedPenPhotos(workstreamId: workstreamId, record: r) }
                        if let b = r.board {
                            Button { store.openBoard = .init(path: b, focus: nil) } label: { Label("Open it on its board", systemImage: "pencil.and.scribble") }
                                .buttonStyle(.kit).accessibilityIdentifier("marked-board")
                        }
                    }
                    RedPenResult(run: run, again: run.record?.text.isEmpty == false ? { retry = again } : nil)
                    if let r = run.record, r.photo == nil, !r.answer.isEmpty {
                        SectionTitle(title: "What you wrote")
                        Text(r.answer).font(.nx(.callout)).textSelection(.enabled).accessibilityIdentifier("marked-answer")
                    }
                } else {
                    LoadingNote(what: "Opening your answer")
                }
            }
            .padding(16)
            .padding(.bottom, Device.isPhone ? PhonePlus.room : 0)
            .frame(maxWidth: 680)
            .frame(maxWidth: .infinity)
        }
        .background(Kit.page)
        .navigationTitle(run?.record?.name ?? "Marked answer")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $retry) { RedPenPhotoSheet(ask: $0) }
        .task(id: key) {
            let r = RedPenRun(workstreamId)
            await r.load(store, key: key)
            run = r
        }
    }

    private var again: RedPenAsk { RedPenAsk(workstreamId: workstreamId, text: run?.record?.text ?? "") }
}

/// Where a row of the mistakes opens: its question in the bank, or its marked answer.
struct MistakePage: View {
    let workstreamId: String
    let item: MistakeStack.Item

    var body: some View {
        if let key = item.marked { MarkedPage(workstreamId: workstreamId, key: key) } else { BankQuestionView(workstreamId: workstreamId, paper: item.paper, q: item.q) }
    }
}
