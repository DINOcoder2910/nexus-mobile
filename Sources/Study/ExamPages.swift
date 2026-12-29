import SwiftUI
import NexusCore

/// A page Exams opens: a subject's Study page, one of its units, one of its tools (cram, mastery, mistakes), or All papers.
enum ExamGo: Hashable {
    case study(String), unit(String, String), tool(String, String), papers
}

private struct ExamGoKey: EnvironmentKey { static let defaultValue: (ExamGo) -> Void = { _ in } }
extension EnvironmentValues {
    var examGo: (ExamGo) -> Void {
        get { self[ExamGoKey.self] }
        set { self[ExamGoKey.self] = newValue }
    }
}

/// Gives what is in it `examGo`. On the iPad a page is one of the stack's path (`push`), so a board opened from it closes back to it;
/// on the iPhone the page it was asked from opens it, so what he picked needs one of its own.
struct ExamPages: ViewModifier {
    let push: ((Screen) -> Void)?
    @State private var opened: ExamGo?

    func body(content: Content) -> some View {
        content
            .environment(\.examGo, go)
            .pageDestinations(Device.isPhone || push == nil) { page in
                page.navigationDestination(item: $opened) { ExamGoPage(to: $0) }
            }
    }

    private func go(_ to: ExamGo) {
        guard let push, !Device.isPhone else { opened = to; return }
        switch to {
        case .study(let id): push(.studyPage(id))
        case .unit(let id, let code): push(.studyUnit(id, code))
        case .tool(let id, let tool): push(.examPage(id, tool))
        case .papers: push(.examPage("", "papers"))
        }
    }
}

struct ExamGoPage: View {
    let to: ExamGo

    var body: some View {
        switch to {
        case .study(let id): StudyPage(workstreamId: id)
        case .unit(let id, let code): UnitDetailView(workstreamId: id, code: code)
        case .papers: AllPapersView()
        case .tool(let id, "mastery"): MasteryView(workstreamId: id)
        case .tool(let id, "mistakes"): MistakesView(workstreamId: id)
        case .tool(let id, _): CramView(workstreamId: id)
        }
    }
}
