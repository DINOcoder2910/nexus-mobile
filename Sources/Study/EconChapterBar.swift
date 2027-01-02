import SwiftUI
import NexusCore

/// The coursebook chapter Economics shows (the laptop's ChapterBar in study/Econ.tsx): everything, one part of the course, or one
/// chapter of it (a pick of EconChapters, kept on this device). Chips for the parts and a menu for the chapter on the iPad; one menu on
/// the iPhone.
struct EconChapterBar: View {
    @Binding var pick: Int

    var body: some View {
        if Device.isPhone { phone } else { pad }
    }

    private var phone: some View {
        Menu {
            choice("Everything", 0, id: "econ-part-all")
            ForEach(EconChapters.parts) { p in
                Menu(p.name) { chapters(p) }
            }
        } label: { look(pick == 0 ? "All chapters" : Self.words(pick), on: pick != 0, menu: true) }
            .accessibilityIdentifier("econ-chapters")
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var pad: some View {
        let part = EconChapters.part(of: pick)
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                chip("Everything", on: pick == 0, id: "econ-part-all") { pick = 0 }
                ForEach(EconChapters.parts) { p in
                    chip(p.name, on: part == p, id: "econ-part-" + p.id) { pick = p.pick }
                }
                if let part {
                    Menu { chapters(part) } label: { look(pick > 0 ? Self.words(pick) : "Chapter", on: pick > 0, menu: true) }
                        .accessibilityIdentifier("econ-chapters")
                }
            }
        }
    }

    /// "Ch 10 Unemployment and inflation", "Macro"
    static func words(_ pick: Int) -> String {
        guard pick > 0 else { return EconChapters.name(pick: pick) }
        return "Ch \(pick) \(EconBooks.names[pick] ?? "")"
    }

    @ViewBuilder
    private func chapters(_ p: EconChapters.Part) -> some View {
        choice("All of it, Ch \(p.from) to \(p.to)", p.pick, id: "econ-part-" + p.id)
        ForEach(p.chapters, id: \.self) { c in choice(Self.words(c), c, id: "econ-ch-\(c)") }
    }

    @ViewBuilder
    private func choice(_ words: String, _ value: Int, id: String) -> some View {
        Button { pick = value } label: {
            if pick == value { Label(words, systemImage: "checkmark") } else { Text(words) }
        }
        .accessibilityIdentifier(id)
    }

    private func chip(_ words: String, on: Bool, id: String, _ tap: @escaping () -> Void) -> some View {
        Button(action: tap) { look(words, on: on, menu: false) }
            .buttonStyle(.plain)
            .accessibilityAddTraits(on ? .isSelected : [])
            .accessibilityIdentifier(id)
    }

    private func look(_ words: String, on: Bool, menu: Bool) -> some View {
        HStack(spacing: 5) {
            Text(words).lineLimit(1)
            if menu { Image(systemName: "chevron.down").imageScale(.small) }
        }
        .modifier(BankChipLook(on: on, small: true))
    }
}

// MARK: - Paper 2

/// Economics' Paper 2 practice sets (the laptop's EconPaper2.tsx): Learn's test lessons for paper 2, each sat on Learn's page.
struct EconPaper2View: View {
    @Environment(NexusStore.self) private var store
    let workstreamId: String
    @AppStorage("nexus.econ.ch") private var pick = 0

    /// The sets Learn has; none with a core from before them, and then nothing points here.
    static func sets(_ id: String) -> [LearnMap.Lesson] {
        (LearnMap.shared.courses[id]?.lessons ?? []).filter { $0.test && $0.papers.contains(2) }
    }

    private static func name(_ title: String) -> String {
        let t = title.replacingOccurrences(of: "Paper 2: ", with: "")
        return t.prefix(1).uppercased() + t.dropFirst()
    }

    private static func units(_ l: LearnMap.Lesson) -> [String] { l.covers.isEmpty ? [l.unit] : l.covers }

    private static func length(_ l: LearnMap.Lesson) -> String {
        let m: Int = l.minutes > 0 ? l.minutes : 105
        return m % 60 == 0 ? "\(m / 60) h" : "\(m / 60) h \(m % 60)"
    }

    var body: some View {
        let sets = Self.sets(workstreamId).filter { l in Self.units(l).contains { EconChapters.has(pick: pick, unit: $0) } }
        List {
            Section {
                Text("Paper 2 is a text with data, then definitions, calculations, explanations with a diagram and one evaluation: 40 marks in 1 h 45. The exam gives you two questions and you answer one.")
                    .font(.nx(.callout)).foregroundStyle(Kit.muted)
                    .accessibilityIdentifier("econ-p2-lede")
            }
            Section {
                if sets.isEmpty { EconNone(what: "practice sets", pick: pick) }
                if let w = store.workstream(workstreamId) {
                    ForEach(sets, id: \.id) { l in
                        NavigationLink { LearnView(workstream: w, at: l.id) } label: { row(l) }
                            .accessibilityIdentifier("econ-p2-" + l.id)
                    }
                }
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) { EconChapterBar(pick: $pick).econTop() }
        .navigationTitle("Paper 2")
        .navigationBarTitleDisplayMode(.inline)
        .readsLearn(store.workstream(workstreamId), store: store)
    }

    private func row(_ l: LearnMap.Lesson) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(Self.name(l.title)).font(.nx(.body, .semibold))
            Text(Econ.chapterWords(Self.units(l))).font(.nx(.caption)).foregroundStyle(Kit.muted)
            Text(l.done ? "Done" : "40 marks · \(Self.length(l))").font(.nx(.caption)).foregroundStyle(l.done ? Theme.accent : Kit.faint)
        }
    }
}

// MARK: - an evaluation list

/// One of the coursebook's evaluation lists, to read: each point and why it holds (the laptop's study/EconLists.tsx).
struct EconListView: View {
    let list: Econ.EvalList

    var body: some View {
        List {
            Section { points(list.points) } header: { SectionTitle(title: "Points", count: list.points.count) }
            if !list.beyond.isEmpty {
                Section { points(list.beyond) } header: { SectionTitle(title: "Beyond IB", count: list.beyond.count) }
            }
        }
        .navigationTitle(list.title)
        .navigationBarTitleDisplayMode(.inline)
        .accessibilityIdentifier("econ-list-page")
    }

    private func points(_ xs: [Econ.Point]) -> some View {
        ForEach(Array(xs.enumerated()), id: \.offset) { _, x in
            VStack(alignment: .leading, spacing: 2) {
                Text(x.point).font(.nx(.body, .semibold))
                if !x.why.isEmpty { Text(x.why).font(.nx(.subheadline)).foregroundStyle(Kit.muted) }
            }
        }
    }
}

/// The line for a pick with nothing in it.
struct EconNone: View {
    let what: String
    let pick: Int
    var body: some View {
        Text(pick == 0 ? "No \(what) yet." : "No \(what) for \(EconChapters.name(pick: pick)) yet. Pick Everything to see the others.")
            .font(.nx(.callout)).foregroundStyle(Kit.muted)
            .accessibilityIdentifier("econ-none")
    }
}

extension View {
    /// what stays at the top of Economics' pages while the list scrolls
    func econTop() -> some View {
        frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 16).padding(.vertical, 8).background(Kit.page)
    }
}
