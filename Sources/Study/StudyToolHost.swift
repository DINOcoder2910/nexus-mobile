import SwiftUI
import NexusCore

/// The one frame of a study tool on the iPad and iPhone (the laptop's desktop/src/screens/study/ToolPage.tsx; nexus docs/one-tool.md):
/// the navigation bar is the bar, with back to the subject's Study on its left and the tool's own buttons on its right (ToolBarItems'
/// order). The tool's name in the middle opens the subject's other tools, in Study's groups, and one picked there takes this one's
/// place, so back is always one step to Study however many were looked at. Study's shelf opens every tool through here; a page inside
/// says its name with `.studyTool(_:id:here:)`.
struct StudyToolHost: View {
    let workstreamId: String
    @State private var key: String
    @Environment(\.dismiss) private var dismiss

    init(workstreamId: String, key: String) {
        self.workstreamId = workstreamId
        _key = State(initialValue: key)
    }

    var body: some View {
        StudyToolPage(workstreamId: workstreamId, key: key)
            .id(key)
            .environment(\.studyToolGo, StudyToolGo(open: { open($0) }, study: { dismiss() }))
    }

    private func open(_ k: String) {
        // the bank is a page of the stack's path on the iPad, so a board opened from it closes back to it (StudyShelf's own row)
        if k == "bank", !Device.isPhone { PagePushes.ask(.bank(workstreamId, nil)) } else { key = k }
    }
}

/// How a tool's page goes to another of the subject's tools, and back to Study. nil where the page isn't in a StudyToolHost (opened
/// from a card, a lesson, Today): its name is then only its name.
struct StudyToolGo {
    var open: (String) -> Void
    var study: () -> Void
}
private struct StudyToolGoKey: EnvironmentKey { static let defaultValue: StudyToolGo? = nil }
extension EnvironmentValues {
    var studyToolGo: StudyToolGo? {
        get { self[StudyToolGoKey.self] }
        set { self[StudyToolGoKey.self] = newValue }
    }
}

extension View {
    /// A study tool's bar: its name, which opens the subject's other tools. `here` is the tool's key on the shelf
    /// (StudyShelfSections.tools), so the menu marks it.
    func studyTool(_ title: String, id: String, here: String) -> some View {
        modifier(StudyToolBar(title: title, id: id, here: here))
    }

    /// `studyTool` when the page stands on its own; inside another tool (a tab of the question bank) that tool's bar stays.
    @ViewBuilder
    func toolNamed(_ on: Bool, _ title: String, id: String, here: String) -> some View {
        if on { studyTool(title, id: id, here: here) } else { self }
    }
}

private struct StudyToolBar: ViewModifier {
    let title: String
    let id: String
    let here: String
    @Environment(\.studyToolGo) private var go

    func body(content: Content) -> some View {
        let page = content.navigationTitle(title).navigationBarTitleDisplayMode(.inline)
        if let go {
            page.toolbarTitleMenu { StudyToolMenu(id: id, here: here, go: go) }
        } else {
            page
        }
    }
}

/// The subject's tools as a menu, in the shelf's groups and order, then the way to all of its Study.
private struct StudyToolMenu: View {
    @Environment(NexusStore.self) private var store
    let id: String
    let here: String
    let go: StudyToolGo

    var body: some View {
        if let study = StudyLibrary.shared.study(id) {
            let all = StudyShelfSections.tools(study, store: store, mistakes: true).flatMap(Self.pages)
            ForEach(["learn", "practise", "write", "exam"], id: \.self) { g in
                let rows = all.filter { $0.group == g }
                if !rows.isEmpty {
                    Section(g.capitalized) {
                        ForEach(rows, id: \.key) { t in
                            Button { if t.key != here { go.open(t.key) } } label: {
                                Label(t.title, systemImage: t.key == here ? "checkmark" : StudyShelfSections.icon(t.key))
                            }
                            .accessibilityIdentifier("goto-\(t.key)")
                        }
                    }
                }
            }
        }
        Section {
            Button { go.study() } label: { Label("All of \(store.workstream(id)?.name ?? "the subject")'s Study", systemImage: "square.grid.2x2") }
                .accessibilityIdentifier("goto-study")
        }
    }

    /// a shelf entry that is several pages (Chemistry tools) gives them one by one, as "tool:vsepr"
    private static func pages(_ t: StudyShelfSections.Tool) -> [StudyShelfSections.Tool] {
        let chemistry = t.key == "chem-tools"
        guard chemistry || t.key == "grapher" else { return [t] }
        return ToolCatalog.tools.filter { ToolCatalog.chemistry.contains($0.name) == chemistry || $0.name == "cells" }
            .map { StudyShelfSections.Tool(key: "tool:" + $0.name, group: t.group, title: $0.title, sub: $0.desc) }
    }
}

/// The page of a tool, by its key on the shelf.
private struct StudyToolPage: View {
    @Environment(NexusStore.self) private var store
    let workstreamId: String
    let key: String

    var body: some View {
        if key.hasPrefix("tool:") { ChemToolScreen(name: String(key.dropFirst(5)), workstreamId: workstreamId) }
        else if key == "learn" || key.hasSuffix("-bench") { learn }
        else if key.hasPrefix("econ-") { EconHome(workstreamId: workstreamId, start: Self.econ[key] ?? "paper1") }
        else if key.hasPrefix("english") { EnglishHome(workstreamId: workstreamId, start: Self.english[key] ?? .quotes) }
        else { other }
    }

    @ViewBuilder private var learn: some View {
        if let w = store.workstream(workstreamId) {
            LearnView(workstream: w, at: key == "learn" ? "" : key.replacingOccurrences(of: "-bench", with: ":bench"))
        } else {
            EmptyNote(title: "No such course", icon: "graduationcap")
        }
    }

    private static let econ = ["econ-terms": "terms", "econ-examples": "examples", "econ-diagrams": "diagrams", "econ-eval": "evaluation", "econ-p1": "paper1"]
    private static let english: [String: EnglishHome.Tab] = ["english": .quotes, "english-map": .map, "english-types": .types, "english-skills": .skills,
                                                            "english-p1": .paper1, "english-p2": .essays]

    @ViewBuilder private var other: some View {
        switch key {
        case "es-types": SpanishHost(workstreamId: workstreamId) { SpanishTextTypesList(workstreamId: workstreamId) }
        case "es-writing": SpanishHost(workstreamId: workstreamId) { SpanishWritingList(workstreamId: workstreamId) }
        case "es-paper": SpanishPaperView(workstreamId: workstreamId)
        case "spanish": SpanishHome(workstreamId: workstreamId)
        case "oral": OralPage(workstreamId: workstreamId)
        case "listen": ListenPage(workstreamId: workstreamId)
        case "lab": ChemLabView(workstreamId: workstreamId)
        case "bank": BankView(workstreamId: workstreamId)
        case "maths-drill": MathsDrillView(workstreamId: workstreamId)
        case "maths-papers": MathsPrepHome(workstreamId: workstreamId)
        case "physics": PhysicsPaper1View(workstreamId: workstreamId)
        case "paper1": ChemPaper1View(workstreamId: workstreamId)
        case "walk": StudyWalkView(workstreamId: workstreamId)
        case "mistakes": MistakesView(workstreamId: workstreamId)
        default: CramView(workstreamId: workstreamId)
        }
    }
}
