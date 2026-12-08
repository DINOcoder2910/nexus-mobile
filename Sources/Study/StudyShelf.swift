import SwiftUI
import NexusCore

/// What a subject's Study holds, first on its page: the subject's own tools grouped by when you'd use them, always in the order
/// Learn · Practise · Write · Exam (a group a subject has nothing for is left out), as the laptop's Study shelf (nexus
/// desktop/src/screens/study/Shelf.tsx). Each row goes straight to its page, so nothing sits behind one "Spanish" or "English"
/// row (Dec 5 2026: he couldn't find Spanish's text types, which were inside Writing). The tools stay tailored per subject:
/// the same places, not the same tools.
struct StudyShelfSections: View {
    let study: StudyLibrary.Study
    @Environment(NexusStore.self) private var store
    @Environment(\.pushPage) private var pushPage
    /// this subject's mistakes (mistakeStack), nil on a core without it
    @State private var mistakes: MistakeStack.Stack?

    private var workstreamId: String { study.workstream.id }
    private var spanish: Bool { SpanishLibrary.shared.workstream(workstreamId) != nil }
    private var english: Bool { EnglishLibrary.shared.workstream(workstreamId) != nil }
    private var econ: Bool { Econ.has(store, study.workstream) }
    private var maths: Bool { MathsPrepLibrary.isMaths(study.workstream.name) }
    private var bank: Bool { study.isChemistry || study.isPhysics || maths }

    var body: some View {
        if learn { group("Learn", "understand it", id: "learn") { learnRows } }
        if practise { group("Practise", "make it stick", id: "practise") { practiseRows } }
        if write { group("Write", "answers, marked", id: "write") { writeRows } }
        group("Exam", "close to the paper", id: "exam") { examRows }
    }

    private var learn: Bool { spanish || english || econ || study.isChemistry || study.isPhysics || maths }
    /// a subject with a Learn course (the laptop's learn/registry.ts learnSubjectOf: economics, maths, chemistry, physics)
    private var learnCourse: Bool { econ || maths || study.isChemistry || study.isPhysics }
    private var practise: Bool { spanish || english || econ || bank }
    private var write: Bool { spanish || english || econ }

    private func group<C: View>(_ title: String, _ when: String, id: String, @ViewBuilder _ rows: () -> C) -> some View {
        Section {
            rows()
        } header: {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                SectionTitle(title: title)
                Text(when).font(.nx(.footnote)).foregroundStyle(.secondary).textCase(nil)
            }
            .accessibilityIdentifier("shelf-\(id)")
        }
    }

    private func row(_ title: String, _ sub: String, _ icon: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon).foregroundStyle(Theme.accent).frame(width: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(sub).font(.nx(.caption)).foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder private var learnRows: some View {
        if learnCourse {
            // the laptop's Learn, whole: every unit's lessons, live figures, checks, the tutor and notes (Sources/Learn/LearnWeb.swift)
            // its line as the laptop's shelf has it: lessons done and the next one (LearnMap, read with the row)
            let line = LearnMap.shared.courses[workstreamId]?.line ?? "every unit: lessons, live figures, checks"
            NavigationLink { LearnView(workstream: study.workstream) } label: { row("Learn the course", line, "graduationcap") }
                .accessibilityIdentifier("study-learn")
                .readsLearn(study.workstream, store: store)
            // the laptop's workbench for the subject, inside the same page (nexus desktop/src/learn/pad/benches.tsx)
            if let bench: String = econ ? "econ:bench" : study.isPhysics ? "physics:bench" : maths ? "maths:bench" : nil {
                NavigationLink { LearnView(workstream: study.workstream, at: bench) } label: {
                    row("Workbench", econ ? "a market or a policy, every lens on it" : maths ? "a function or equation, every tool on it" : "a setup, every quantity worked out", "slider.horizontal.3")
                }
                .accessibilityIdentifier("study-bench")
            }
        }
        if spanish {
            NavigationLink { SpanishHost(workstreamId: workstreamId) { SpanishTextTypesList(workstreamId: workstreamId) } } label: {
                row("Text types", "each type: layout, phrases, a model", "text.book.closed")
            }
            .accessibilityIdentifier("study-es-types")
        }
        if english {
            NavigationLink { EnglishHome(workstreamId: workstreamId, start: .quotes) } label: { row("Quote bank", "quotes by theme and character", "bookmark") }
                .accessibilityIdentifier("study-english")
            NavigationLink { EnglishHome(workstreamId: workstreamId, start: .map) } label: { row("Map", "themes and characters, linked", "point.3.connected.trianglepath.dotted") }
                .accessibilityIdentifier("study-english-map")
            NavigationLink { EnglishHome(workstreamId: workstreamId, start: .types) } label: { row("Text types", "what to look for in each", "lightbulb") }
                .accessibilityIdentifier("study-english-types")
        }
        if econ {
            NavigationLink { EconHome(workstreamId: workstreamId, start: "terms") } label: { row("Key terms", "definitions, by unit", "rectangle.stack") }
                .accessibilityIdentifier("study-econ-terms")
            NavigationLink { EconHome(workstreamId: workstreamId, start: "examples") } label: { row("Real-world examples", "with their numbers", "globe") }
                .accessibilityIdentifier("study-econ-examples")
        }
        if study.isChemistry {
            NavigationLink { ChemLabView(workstreamId: workstreamId) } label: { row("Chemistry lab", "substances and reactions, through lenses", "flask") }
                .accessibilityIdentifier("study-chemlab")
            StudyToolRows()
        }
        if study.isPhysics || maths { StudyToolRows(chemistry: false) } // the grapher
    }

    @ViewBuilder private var practiseRows: some View {
        if spanish {
            NavigationLink { SpanishHome(workstreamId: workstreamId) } label: { row("Check and tutor", "check sentences, the tutor, your skills", "character.bubble") }
                .accessibilityIdentifier("study-spanish")
            NavigationLink { OralPage(workstreamId: workstreamId) } label: { row("Oral practice", "past orals, a recording, the listening test", "mic") }
                .accessibilityIdentifier("study-oral-page")
        }
        if english {
            NavigationLink { EnglishHome(workstreamId: workstreamId, start: .skills) } label: { row("Your skills", "next steps, from feedback", "gauge.with.dots.needle.33percent") }
                .accessibilityIdentifier("study-english-skills")
        }
        if econ {
            NavigationLink { EconHome(workstreamId: workstreamId, start: "diagrams") } label: { row("Diagrams", "draw them from memory", "pencil.and.outline") }
                .accessibilityIdentifier("study-econ-diagrams")
            NavigationLink { EconHome(workstreamId: workstreamId, start: "evaluation") } label: { row("Evaluation", "angles, for and against, drills", "scalemass") }
                .accessibilityIdentifier("study-econ-evaluation")
        }
        if bank {
            // the bank keeps destinations of its own: on the iPad's path stack it goes as a page (BankGlance does the same)
            let label = row("Question bank", "every past question, by unit", "rectangle.stack")
            Group {
                if pushPage != nil, !Device.isPhone {
                    NavigationLink(value: Screen.bank(workstreamId, nil)) { label }
                } else {
                    NavigationLink { BankView(workstreamId: workstreamId) } label: { label }
                }
            }
            .accessibilityIdentifier("study-shelf-bank")
        }
        if maths {
            NavigationLink { MathsDrillView(workstreamId: workstreamId) } label: { row(MathsDrillRound.going(workstreamId) ? "Back to your drill round" : "No-calculator drill", MathsDrillRound.going(workstreamId) ? "still going" : "three-minute rounds", "gauge.with.dots.needle.67percent") }
                .accessibilityIdentifier("tool-maths-drill")
        }
    }

    @ViewBuilder private var writeRows: some View {
        if spanish {
            NavigationLink { SpanishHost(workstreamId: workstreamId) { SpanishWritingList(workstreamId: workstreamId) } } label: {
                row("Writing", "a piece to a prompt, marked", "pencil.and.list.clipboard")
            }
            .accessibilityIdentifier("study-es-writing")
        }
        if english {
            NavigationLink { EnglishHome(workstreamId: workstreamId, start: .paper1) } label: { row("Paper 1", "unseen texts: plan, write, marked", "doc.text") }
                .accessibilityIdentifier("study-english-paper1")
            NavigationLink { EnglishHome(workstreamId: workstreamId, start: .essays) } label: { row("Paper 2 essays", "your marked essays", "pencil.line") }
                .accessibilityIdentifier("study-english-essays")
        }
        if econ {
            NavigationLink { EconHome(workstreamId: workstreamId, start: "paper1") } label: { row("Paper 1", "(a) and (b), written and marked", "chart.line.uptrend.xyaxis") }
                .accessibilityIdentifier("study-econ")
        }
    }

    @ViewBuilder private var examRows: some View {
        if spanish {
            NavigationLink { SpanishHost(workstreamId: workstreamId) { SpanishPaperView(workstreamId: workstreamId) } } label: { row("Paper 1", "two tasks, timed, marked", "clock") }
                .accessibilityIdentifier("study-es-paper")
        }
        if maths {
            NavigationLink { MathsPrepHome(workstreamId: workstreamId) } label: { row("Practice papers", "made from your question bank, timed, marked", "doc.text") }
                .accessibilityIdentifier("tool-maths-papers")
        }
        if study.isPhysics {
            NavigationLink { PhysicsPaper1View(workstreamId: workstreamId) } label: { row("Paper 1", "drill, timed paper, mistakes, 1B", "checklist") }
                .accessibilityIdentifier("study-physics")
        }
        if study.isChemistry {
            NavigationLink { ChemPaper1View(workstreamId: workstreamId) } label: { row("Paper 1", "1A multiple choice, 1B, timed", "clock") }
                .accessibilityIdentifier("study-paper1")
        }
        // the subject's mistakes, on a core that keeps the stack (an older one has no mistakeStack: no row)
        if let m = mistakes {
            NavigationLink { MistakesView(workstreamId: workstreamId) } label: { row("Mistakes", MistakeStack.line(m), "arrow.uturn.backward.circle") }
                .accessibilityIdentifier("study-mistakes")
        }
        NavigationLink { CramView(workstreamId: workstreamId) } label: { row("Cram", "the last hours before the paper", "lightbulb") }
            .accessibilityIdentifier("study-cram")
            // on the row that is always there, so it runs (never on the Mistakes row it decides)
            .task(id: "\(workstreamId)|\(BankLibrary.shared.version)") {
                mistakes = await MistakesView.read(workstreamId, folder: store.folder)
            }
    }
}
