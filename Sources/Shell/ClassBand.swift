import SwiftUI
import NexusCore

/// The band under a class's bar on its Home, in the class's colour (the laptop's ClassPage.tsx `Band`): the unit he is on and how far
/// the course is, at most three of its tools, and every unit as a block under its theme. A block opens Study on that unit; where
/// blocks are too thin to press (the iPhone), the theme is pressed and lists its units. A class with no units has the tools only.
struct ClassBand: View {
    let workstream: Workstream
    let slim: Bool
    let go: (Screen) -> Void
    /// this class's mistakes are there, so Mistakes is one of its tools
    let mistakes: Bool

    @Environment(NexusStore.self) private var store
    @Environment(\.space) private var space
    @Environment(\.horizontalSizeClass) private var size
    @State private var tools = false
    @State private var reviewing = false
    /// the blocks' width, once known
    @State private var width: CGFloat?

    private var color: Color { store.color(workstream: workstream.id) }
    private var study: StudyLibrary.Study? { StudyLibrary.shared.study(workstream.id) }

    var body: some View {
        if let study {
            let course = ClassCourse(study.units ?? [])
            Group {
                if Device.isPhone && size == .compact { onPhone(study, course) } else { banded(study, course) }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("home-tools")
            .readsLearn(workstream, store: store)
            .sheet(isPresented: $tools) { ClassToolsSheet(study: study).environment(store) }
            .classReview(workstream.id, asked: $reviewing)
        }
    }

    private func banded(_ study: StudyLibrary.Study, _ course: ClassCourse) -> some View {
        VStack(alignment: .leading, spacing: space.partGap - 6) {
            top(study, course)
            if course.total > 0 { blocks(course) }
        }
        .padding(.horizontal, space.colPad)
        .padding(.vertical, course.total > 0 ? space.partGap - 6 : 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            LinearGradient(colors: [color.opacity(0.24), color.opacity(0.09)], startPoint: .topLeading, endPoint: .bottomTrailing).background(Kit.page)
        }
    }

    // MARK: the iPhone (Dec 30 2026)

    /// The unit he is on with what is next in it, the cards due as the one button, and the page's quiet line, which opens to every
    /// unit and the tools.
    private func onPhone(_ study: StudyLibrary.Study, _ course: ClassCourse) -> some View {
        let due = StudyLibrary.shared.due(workstream.id)
        return VStack(alignment: .leading, spacing: 0) {
            if course.now != nil || due > 0 {
                HStack(spacing: 10) {
                    if let now = course.now { nowOnPhone(now, course) }
                    Spacer(minLength: 0)
                    if due > 0 { dueButton(due).fixedSize() }
                }
                .padding(.horizontal, phoneEdge)
                .padding(.top, 6)
            }
            PhoneLine(page: "class", id: "units") {
                Text(course.total > 0 ? course.line : "Tools").font(.nx(.subheadline)).foregroundStyle(Kit.muted).lineLimit(1)
            } content: {
                VStack(alignment: .leading, spacing: 14) {
                    if course.total > 0 { blocks(course) }
                    FlowRow(spacing: 8) { pinned(study, 3); allTools }
                }
                .padding(.horizontal, phoneEdge)
                .padding(.top, 4)
                .padding(.bottom, 14)
            }
        }
    }

    private func nowOnPhone(_ now: ClassCourse.Block, _ course: ClassCourse) -> some View {
        Button { SubjectNav.shared.open(unit: now.code, in: workstream.id) } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(now.title).font(.nx(.headline)).foregroundStyle(Kit.ink).lineLimit(1)
                if let next = course.next(lesson: lesson(now)) {
                    Text(next).font(.nx(.subheadline)).foregroundStyle(Kit.muted).lineLimit(1)
                }
            }
            .frame(minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Opens it in Study")
        .accessibilityIdentifier("band-now")
    }

    // MARK: where he is

    @ViewBuilder
    private func top(_ study: StudyLibrary.Study, _ course: ClassCourse) -> some View {
        if slim || course.total == 0 {
            VStack(alignment: .leading, spacing: 10) {
                if course.total > 0 { standing(course) }
                FlowRow(spacing: 8) { buttons(study) }
            }
        } else {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .center, spacing: 16) {
                    standing(course).frame(minWidth: 260, idealWidth: 300, maxWidth: .infinity, alignment: .leading)
                    HStack(spacing: 8) { buttons(study) }.fixedSize()
                }
                VStack(alignment: .leading, spacing: 10) {
                    standing(course)
                    FlowRow(spacing: 8) { buttons(study) }
                }
            }
        }
    }

    private func standing(_ course: ClassCourse) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(course.line).font(.nx(.subheadline)).foregroundStyle(Kit.muted)
                .accessibilityIdentifier("band-on")
            if let now = course.now {
                Button { SubjectNav.shared.open(unit: now.code, in: workstream.id) } label: {
                    Text(now.title).font(.nx(.title2, .semibold)).foregroundStyle(Kit.ink)
                        .multilineTextAlignment(.leading)
                        .frame(minHeight: space.tap, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint("Opens it in Study")
                .accessibilityIdentifier("band-now")
                if let next = course.next(lesson: lesson(now)) {
                    Text(next).font(.nx(.subheadline)).foregroundStyle(Kit.muted)
                        .accessibilityIdentifier("band-next")
                }
            }
        }
    }

    /// the lesson to go on with, when it is in the unit he is on
    private func lesson(_ now: ClassCourse.Block) -> String? {
        guard let next = LearnMap.shared.courses[workstream.id]?.next, next.unit.caseInsensitiveCompare(now.code) == .orderedSame else { return nil }
        return next.title
    }

    // MARK: its tools

    /// what he pinned to the top of Study, else the first of each group (StudyShelfSections' own rule)
    private func pins(_ study: StudyLibrary.Study) -> [StudyShelfSections.Tool] {
        let all = StudyShelfSections.tools(study, store: store, mistakes: mistakes)
        if let saved = SidebarLayoutModel.shared.layout.study[workstream.id] { return saved.compactMap { k in all.first { $0.key == k } } }
        var seen = Set<String>()
        return all.filter { seen.insert($0.group).inserted }
    }

    @ViewBuilder
    private func buttons(_ study: StudyLibrary.Study) -> some View {
        let due = StudyLibrary.shared.due(workstream.id)
        pinned(study, due > 0 ? 2 : 3)
        if due > 0 { dueButton(due) }
        allTools
    }

    private func pinned(_ study: StudyLibrary.Study, _ most: Int) -> some View {
        ForEach(Array(pins(study).prefix(most)), id: \.key) { t in
            pin(t).accessibilityIdentifier("band-pin-\(t.key)")
        }
    }

    private func dueButton(_ due: Int) -> some View {
        Button { reviewing = true } label: {
            words(due == 1 ? "1 card due" : "\(due) cards due", "rectangle.on.rectangle")
        }
        .buttonStyle(.plain)
        .disabled(!StudyLibrary.shared.canWrite(store))
        .accessibilityIdentifier("home-review")
    }

    private var allTools: some View {
        Button { tools = true } label: { words("All tools", "chevron.down", last: true) }
            .buttonStyle(.plain)
            .accessibilityIdentifier("band-all-tools")
    }

    @ViewBuilder
    private func pin(_ t: StudyShelfSections.Tool) -> some View {
        let label = words(t.title, StudyShelfSections.icon(t.key))
        switch t.key {
        case "learn": Button { go(.learn(workstream.id, "")) } label: { label }.buttonStyle(.plain)
        case "bank": Button { go(.bank(workstream.id, nil)) } label: { label }.buttonStyle(.plain)
        // (a list of small tools, not one page)
        case "chem-tools": Button { tools = true } label: { label }.buttonStyle(.plain)
        default:
            NavigationLink { StudyToolHost(workstreamId: workstream.id, key: t.key == "grapher" ? "tool:grapher" : t.key) } label: { label }
                .buttonStyle(.plain)
        }
    }

    private func words(_ title: String, _ icon: String, last: Bool = false) -> some View {
        HStack(spacing: 6) {
            if !last { Image(systemName: icon).imageScale(.small) }
            Text(title).lineLimit(1)
            if last { Image(systemName: icon).imageScale(.small) }
        }
        .font(.nx(.subheadline, .medium)).foregroundStyle(Kit.ink)
        .padding(.horizontal, 12)
        .frame(minHeight: 44)
        .background(color.opacity(last ? 0.3 : 0.18), in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
        .contentShape(Rectangle())
    }

    // MARK: every unit

    private func blocks(_ course: ClassCourse) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if let width {
                let plan = course.plan(width, slim: slim)
                ForEach(plan.rows.indices, id: \.self) { r in
                    ClassThemeRow(themes: plan.rows[r].map { course.themes[$0] }, width: width, single: plan.single, halves: slim, color: color) { code in
                        SubjectNav.shared.open(unit: code, in: workstream.id)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, minHeight: 58, alignment: .topLeading)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
    }
}

/// One line of themes: their blocks with the theme's name under them.
private struct ClassThemeRow: View {
    let themes: [ClassCourse.Theme]
    let width: CGFloat
    let single: Bool
    /// two themes of the same width, however many units they have (the iPhone)
    let halves: Bool
    let color: Color
    let open: (String) -> Void

    var body: some View {
        HStack(alignment: .top, spacing: ClassCourse.themeGap) {
            ForEach(themes) { t in
                if single {
                    pressedByUnit(t)
                } else {
                    pressedWhole(t)
                }
            }
        }
    }

    private func block(_ t: ClassCourse.Theme) -> CGFloat {
        if halves {
            let own: CGFloat = themes.first.map { $0.blocks.count > 12 } == true ? width : (width - ClassCourse.themeGap) / 2
            return ClassCourse.block(own, [t.blocks.count])
        }
        return ClassCourse.block(width, themes.map { $0.blocks.count })
    }

    private func wide(_ t: ClassCourse.Theme) -> CGFloat {
        let n = CGFloat(t.blocks.count)
        return block(t) * n + ClassCourse.blockGap * (n - 1)
    }

    private func pressedByUnit(_ t: ClassCourse.Theme) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: ClassCourse.blockGap) {
                ForEach(t.blocks) { b in
                    Button { open(b.code) } label: {
                        ClassUnitBlock(block: b, color: color)
                            .frame(width: block(t), height: 36)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(b.spoken)
                    .accessibilityHint("Opens it in Study")
                    .accessibilityIdentifier("unit-block-\(b.code)")
                }
            }
            name(t).accessibilityHidden(true)
        }
        .frame(width: wide(t), alignment: .leading)
    }

    private func pressedWhole(_ t: ClassCourse.Theme) -> some View {
        Menu {
            Section(t.name) {
                ForEach(t.blocks) { b in
                    Button { open(b.code) } label: { Label(b.name, systemImage: Self.mark(b)) }
                        .accessibilityLabel(b.spoken)
                }
            }
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: ClassCourse.blockGap) {
                    ForEach(t.blocks) { b in ClassUnitBlock(block: b, color: color).frame(width: block(t), height: 20) }
                }
                name(t)
            }
            .frame(width: wide(t), alignment: .leading)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(t.spoken)
        .accessibilityHint("Lists its units")
        .accessibilityIdentifier("theme-blocks-\(t.id)")
    }

    private func name(_ t: ClassCourse.Theme) -> some View {
        Text(t.name).font(.nx(.caption, t.now ? .semibold : .regular)).foregroundStyle(t.now ? Kit.ink : Kit.muted)
            .lineLimit(1).truncationMode(.tail)
    }

    private static func mark(_ b: ClassCourse.Block) -> String {
        switch b.fill {
        case .full: return "checkmark.circle.fill"
        case .half: return "circle.lefthalf.filled"
        case .empty: return b.now ? "smallcircle.filled.circle" : "circle"
        }
    }
}

/// A unit: full, half or empty, with a ring round the one he is on.
private struct ClassUnitBlock: View {
    let block: ClassCourse.Block
    let color: Color

    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(Kit.ink.opacity(0.14))
                if block.fill == .full { Capsule().fill(color) }
                if block.fill == .half {
                    Rectangle().fill(color).frame(width: g.size.width / 2)
                }
            }
            .clipShape(Capsule())
        }
        .frame(height: 9)
        .overlay {
            if block.now { Capsule().strokeBorder(Kit.ink, lineWidth: 2).padding(.horizontal, -3).padding(.vertical, -4) }
        }
    }
}

/// All tools of a class: Study's own shelf in a sheet, each tool opening inside it.
private struct ClassToolsSheet: View {
    let study: StudyLibrary.Study
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List { StudyShelfSections(study: study) }
                .scrollContentBackground(.hidden)
                .background(Kit.page)
                .navigationTitle("\(study.workstream.name) tools")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Done") { dismiss() }.accessibilityIdentifier("class-tools-done")
                    }
                }
        }
        // (the window's own path is behind the sheet: a tool that would open there opens in here)
        .environment(\.pushPage, nil)
        .modifier(SheetUndoBar())
        .modifier(PageSheet())
    }
}

private struct PageSheet: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 18.0, *), !Device.isPhone { content.presentationSizing(.page) } else { content }
    }
}

/// Start studying in a class's bar, with how long beside it (StartStudy.swift's own block and length); the iPhone has the mark only,
/// its length in the bar's ⋯.
struct ClassStartButton: View {
    let workstreamId: String
    @Environment(\.horizontalSizeClass) private var size

    var body: some View {
        let mine = StudyBlockView.running(workstreamId) != nil
        NavigationLink { StudyBlockView(workstreamId: workstreamId, start: !mine) } label: {
            if Device.isPhone {
                Image(systemName: mine ? "arrow.uturn.backward" : "play.fill")
            } else {
                Label(mine ? "Back to your block" : "Start studying", systemImage: mine ? "arrow.uturn.backward" : "play.fill").labelStyle(.titleAndIcon)
            }
        }
        .modifier(StartLook(plain: Device.isPhone && size == .compact))
        .accessibilityLabel(mine ? "Back to your block" : "Start studying")
        .accessibilityIdentifier("class-start")
        if !Device.isPhone && !mine { StudyBlockLengthMenu() }
    }
}

/// Filled, or a plain mark like the others in the iPhone's bar.
private struct StartLook: ViewModifier {
    let plain: Bool
    func body(content: Content) -> some View {
        if plain { content } else { content.buttonStyle(.kitPrimary) }
    }
}

/// The length for the iPhone's ⋯.
struct ClassStartLength: View {
    @AppStorage(StudyBlockLength.key) private var minutes = 45

    var body: some View {
        Picker(selection: $minutes) {
            ForEach(StudyBlockLength.lengths, id: \.self) { n in Text("\(n) minutes").tag(n) }
        } label: {
            Label("Study for \(minutes) min", systemImage: "timer")
        }
        .pickerStyle(.menu)
    }
}
