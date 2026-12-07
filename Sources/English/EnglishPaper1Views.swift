import SwiftUI
import UIKit
import NexusCore

/// English Paper 1 on the iPad and iPhone (the laptop's Study › English › Paper 1 and Text types, read from the same files):
/// - Paper 1: the texts (pasted, read from a photo or PDF, or found on the web on the laptop) and the plans Claude checked. A text
///   opens with its pictures, words and guiding question beside the guide for its kind: tick what you find, the questions to ask,
///   the terms; a 15-minute plan clock; **Annotate** opens the text on a board to write on (the laptop's board, or a new one).
/// - Text types: every guide by group, one guide whole, and every term with what it does.
/// A text is pasted in here too (Add a text, backend `englishTask`); photos, PDFs and finding one on the web stay on the laptop.
/// A plan is checked and an answer written and marked here too (EnglishWriteViews). The text type guides are put in the folder
/// from here as well (`englishTypesRestore`).
struct EnglishPaper1List: View {
    let workstreamId: String
    let d: EnglishLibrary.Data
    @State private var adding = false

    var body: some View {
        List {
            Section {
                if d.texts.isEmpty {
                    EmptyNote(title: "No Paper 1 texts yet", detail: "Paste one in with Add a text (or, on the laptop, add a photo or PDF, or let Claude find a real one). It shows here to read beside its guide and annotate.", icon: "doc.richtext")
                }
                Button { adding = true } label: { Label("Add a text", systemImage: "plus") }
                    .accessibilityIdentifier("english-p1-add")
                if let e = d.textsError { Text(e).foregroundStyle(Theme.late).font(.nx(.callout)) }
                ForEach(d.texts) { t in
                    NavigationLink {
                        EnglishP1TextPage(workstreamId: workstreamId, text: t)
                    } label: {
                        HStack(spacing: 12) {
                            EnglishPicture(path: t.images.first, height: 54)
                                .frame(width: 42, height: 54)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(t.title).font(.nx(.body)).lineLimit(2)
                                Text([t.kind, t.literary ? "literary" : "", t.images.isEmpty ? "" : "\(t.images.count) \(t.images.count == 1 ? "picture" : "pictures")", t.source]
                                    .filter { !$0.isEmpty }.joined(separator: " · "))
                                    .font(.nx(.caption)).foregroundStyle(.secondary).lineLimit(2)
                            }
                            Spacer()
                            let plans = d.plans.filter { $0.task == t.id }.count
                            if plans > 0 { Chip(text: "\(plans) \(plans == 1 ? "plan" : "plans")") }
                        }
                    }
                    .accessibilityIdentifier("english-p1-text")
                }
            } header: {
                SectionTitle(title: "Texts")
            }
            if !d.plans.isEmpty {
                Section {
                    ForEach(d.plans) { p in
                        NavigationLink {
                            EnglishMdPage(title: p.title, text: p.body)
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(p.title).font(.nx(.body)).lineLimit(2)
                                    Text(["planned \(p.written)", p.minutes.map { "\($0) min" } ?? ""].filter { !$0.isEmpty }.joined(separator: " · "))
                                        .font(.nx(.caption)).foregroundStyle(.secondary)
                                }
                                Spacer()
                                if !p.verdict.isEmpty { Chip(text: p.verdict, color: p.verdict == "strong" ? Theme.accent : p.verdict == "weak" ? Theme.soon : .secondary) }
                            }
                        }
                        .accessibilityIdentifier("english-p1-plan")
                    }
                } header: {
                    SectionTitle(title: "Plans Claude checked")
                }
            }
        }
        .sheet(isPresented: $adding) { EnglishP1AddText(workstreamId: workstreamId) }
    }
}

/// A picture in the data folder (a Paper 1 text as printed), fitted; a page icon when there is none.
struct EnglishPicture: View {
    let path: String?
    var height: CGFloat? = nil
    @Environment(NexusStore.self) private var store
    @State private var image: UIImage?

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image).resizable().scaledToFit()
            } else {
                RoundedRectangle(cornerRadius: 6).fill(Color(uiColor: .tertiarySystemFill))
                    .overlay(Image(systemName: "doc.text").foregroundStyle(.secondary))
            }
        }
        .frame(maxHeight: height)
        .task(id: path) {
            guard let path else { image = nil; return }
            let url = store.folder.appendingPathComponent(path)
            image = UIImage(contentsOfFile: url.path)
        }
    }
}

/// One Paper 1 text: its pictures, words, guiding question and source, beside the guide for its kind (on the iPad; below it on
/// the iPhone), with the plan clock and Annotate.
struct EnglishP1TextPage: View {
    let workstreamId: String
    let text: EnglishP1.Text
    @Environment(NexusStore.self) private var store
    @Environment(\.horizontalSizeClass) private var size
    @Environment(\.openURL) private var openURL
    @State private var clock: Date?
    var lib: EnglishLibrary { .shared }

    var body: some View {
        Group {
            if size == .regular {
                HStack(alignment: .top, spacing: 0) {
                    ScrollView { textCard.padding(20) }.frame(maxWidth: .infinity)
                    Divider()
                    ScrollView { EnglishGuideAside(workstreamId: workstreamId, text: text).padding(16) }.frame(width: 360)
                }
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        textCard
                        Divider()
                        EnglishGuideAside(workstreamId: workstreamId, text: text)
                    }
                    .padding(16)
                }
            }
        }
        .navigationTitle(text.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                planClock
                NavigationLink {
                    EnglishWritePage(workstreamId: workstreamId, task: .p1(text))
                } label: { Label("Write", systemImage: "square.and.pencil") }
                .accessibilityIdentifier("english-p1-write")
                Button {
                    if let b = lib.annotationBoard(store, workstream: workstreamId, text: text) { store.openBoard = .init(path: b, focus: nil) }
                } label: { Label("Annotate", systemImage: "pencil.tip.crop.circle") }
                .accessibilityIdentifier("english-p1-annotate")
            }
        }
        .accessibilityIdentifier("english-p1-page")
    }

    /// 15 minutes to plan, as in the exam's first quarter hour: tap to start, the time left shows, tap again to stop.
    @ViewBuilder private var planClock: some View {
        if let start = clock {
            TimelineView(.periodic(from: start, by: 1)) { ctx in
                let left = Int((15 * 60 - ctx.date.timeIntervalSince(start)).rounded())
                Button {
                    clock = nil
                } label: {
                    Text(left > 0 ? String(format: "%d:%02d left", left / 60, left % 60) : "Time's up")
                        .monospacedDigit()
                        .foregroundStyle(left > 60 ? Theme.accent : Theme.late)
                }
                .accessibilityIdentifier("english-p1-clock")
            }
        } else {
            Button { clock = Date() } label: { Label("Plan · 15 min", systemImage: "timer") }
                .accessibilityIdentifier("english-p1-clock")
        }
    }

    private var textCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 6) {
                if !text.kind.isEmpty { Chip(text: text.kind) }
                Chip(text: text.literary ? "literary" : "non-literary")
            }
            if !text.guiding.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Guiding question").font(.nx(.caption, .semibold)).foregroundStyle(.secondary)
                    Text(text.guiding).font(.nx(.body)).italic()
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.claudeTint, in: RoundedRectangle(cornerRadius: 10))
                .accessibilityIdentifier("english-p1-guiding")
            }
            ForEach(text.images, id: \.self) { p in
                EnglishPicture(path: p)
                    .frame(maxWidth: 760)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .accessibilityIdentifier("english-p1-picture")
            }
            if !text.passage.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(Array(text.passage.components(separatedBy: "\n").filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }.enumerated()), id: \.offset) { _, para in
                        Text(para).font(.nx(.body)).lineSpacing(3).textSelection(.enabled)
                    }
                }
                .frame(maxWidth: 760, alignment: .leading)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("english-p1-passage")
            }
            if !text.source.isEmpty || !text.url.isEmpty {
                HStack(spacing: 6) {
                    Image(systemName: "link").foregroundStyle(.secondary)
                    if let u = URL(string: text.url), !text.url.isEmpty {
                        Button(text.source.isEmpty ? text.url : text.source) { openURL(u) }
                            .font(.nx(.caption)).foregroundStyle(Theme.claude).buttonStyle(.plain)
                    } else {
                        Text(text.source).font(.nx(.caption)).foregroundStyle(.secondary)
                    }
                }
            }
        }
    }
}

/// The guide for a text's kind (or the one picked), its Look for list ticked as you find each thing (kept on this device per
/// text), its questions and its terms.
struct EnglishGuideAside: View {
    let workstreamId: String
    let text: EnglishP1.Text
    @State private var pick = ""
    @State private var ticks: [String] = []
    @State private var showTerms = false
    var lib: EnglishLibrary { .shared }
    private var key: String { "english-look:\(workstreamId):\(text.id)" }

    var body: some View {
        let guides = lib.data(workstreamId).guides
        let matched = EnglishP1.guideFor(text.kind, guides)
        if let g = guides.first(where: { $0.slug == pick }) ?? matched ?? guides.first(where: { $0.group == "method" }) ?? guides.first {
            VStack(alignment: .leading, spacing: 14) {
                Menu {
                    ForEach(EnglishP1.groups, id: \.id) { gr in
                        let gs = guides.filter { $0.group == gr.id }
                        if !gs.isEmpty {
                            Section(gr.title) { ForEach(gs) { x in Button(x.title) { pick = x.slug } } }
                        }
                    }
                } label: {
                    HStack(spacing: 6) {
                        Text("Guide").font(.nx(.caption, .semibold)).foregroundStyle(.secondary)
                        Text(g.title).font(.nx(.callout, .semibold)).lineLimit(1)
                        Image(systemName: "chevron.up.chevron.down").font(.caption2)
                    }
                }
                .accessibilityIdentifier("english-p1-guide-pick")
                if pick.isEmpty && matched == nil {
                    Text("No guide matched the kind of text, so here is the approach to any text. Pick the kind above.")
                        .font(.nx(.caption)).foregroundStyle(.secondary)
                }
                let all = g.look.flatMap { l in l.items.map { "\(g.slug):\($0)" } }
                if !all.isEmpty {
                    HStack {
                        Text("Look for").font(.nx(.headline, .semibold))
                        Spacer()
                        Text("\(all.filter { ticks.contains($0) }.count)/\(all.count)").font(.nx(.callout)).monospacedDigit().foregroundStyle(Theme.accent)
                            .accessibilityIdentifier("english-p1-count")
                    }
                    ForEach(g.look, id: \.title) { l in
                        VStack(alignment: .leading, spacing: 6) {
                            if !l.title.isEmpty { Text(l.title).font(.nx(.caption, .semibold)).foregroundStyle(.secondary) }
                            ForEach(l.items, id: \.self) { item in
                                let k = "\(g.slug):\(item)"
                                Button { tick(k) } label: {
                                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                                        Image(systemName: ticks.contains(k) ? "checkmark.circle.fill" : "circle")
                                            .foregroundStyle(ticks.contains(k) ? Theme.accent : .secondary)
                                        EnglishInline(text: item).font(.nx(.callout))
                                            .foregroundStyle(ticks.contains(k) ? Color.secondary : Color.primary)
                                            .multilineTextAlignment(.leading)
                                    }
                                }
                                .buttonStyle(.plain)
                                .accessibilityIdentifier("english-p1-tick")
                            }
                        }
                    }
                }
                if !g.questions.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Questions to ask").font(.nx(.headline, .semibold))
                        ForEach(g.questions, id: \.self) { q in EnglishInline(text: "• " + q).font(.nx(.callout)) }
                    }
                }
                if !g.terms.isEmpty {
                    DisclosureGroup("Terms (\(g.terms.count))", isExpanded: $showTerms) {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(g.terms, id: \.term) { t in
                                (Text(t.term).bold() + Text(": " + (t.effect.isEmpty ? t.what : t.effect))).font(.nx(.callout))
                            }
                        }
                        .padding(.top, 6)
                    }
                    .font(.nx(.headline, .semibold))
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("english-p1-guide")
            .onAppear { ticks = UserDefaults.standard.stringArray(forKey: key) ?? [] }
        } else {
            Text("The text type guides show here once the laptop has put them in your folder: open Study › English › Text types there once.")
                .font(.nx(.callout)).foregroundStyle(.secondary)
        }
    }

    private func tick(_ k: String) {
        if let i = ticks.firstIndex(of: k) { ticks.remove(at: i) } else { ticks.append(k) }
        if ticks.isEmpty { UserDefaults.standard.removeObject(forKey: key) } else { UserDefaults.standard.set(ticks, forKey: key) }
    }
}

// MARK: Text types

struct EnglishTypesList: View {
    let workstreamId: String
    let d: EnglishLibrary.Data
    @Environment(NexusStore.self) private var store
    @State private var problem: String?

    var body: some View {
        List {
            if d.guides.isEmpty {
                EmptyNote(title: "No text type guides yet", detail: "Add them to your folder (study/english/text-types/): a guide for each kind of text, yours to change.", icon: "lightbulb")
                Button { addGuides() } label: { Label("Add the guides", systemImage: "plus") }
                    .accessibilityIdentifier("english-types-add")
                if let problem { Text(problem).font(.nx(.caption)).foregroundStyle(Theme.late) }
            } else {
                Section {
                    Text("Each guide says what a kind of text is for, what to look for in its words and its visuals, the questions to ask, and the terms with what each one does. The right one sits beside a Paper 1 text.")
                        .font(.nx(.callout)).foregroundStyle(.secondary)
                    NavigationLink {
                        EnglishTermsPage(terms: EnglishP1.allTerms(d.guides))
                    } label: {
                        Label("Every term, with what it does", systemImage: "rectangle.on.rectangle")
                    }
                    .accessibilityIdentifier("english-terms-open")
                }
            }
            ForEach(EnglishP1.groups, id: \.id) { gr in
                let gs = d.guides.filter { $0.group == gr.id }
                if !gs.isEmpty {
                    Section {
                        ForEach(gs) { g in
                            NavigationLink {
                                EnglishGuidePage(guide: g)
                            } label: {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(g.title).font(.nx(.body))
                                    if !g.lede.isEmpty { Text(g.lede).font(.nx(.caption)).foregroundStyle(.secondary).lineLimit(2) }
                                }
                            }
                            .accessibilityIdentifier("english-type-\(g.slug)")
                        }
                    } header: {
                        SectionTitle(title: gr.title)
                    }
                }
            }
        }
    }

    private func addGuides() {
        do {
            try SharedBackend.shared.call("englishTypesRestore", [("id", .string(workstreamId))], folder: store.folder)
            problem = nil
            EnglishLibrary.shared.refreshIfChanged(store)
        } catch {
            problem = (error as? SharedBackend.Failure)?.description ?? error.localizedDescription
        }
    }
}

struct EnglishGuidePage: View {
    let guide: EnglishP1.Guide

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if !guide.matches.isEmpty { Text(guide.matches.prefix(5).joined(separator: ", ")).font(.nx(.caption)).foregroundStyle(.secondary) }
                ForEach(guide.sections, id: \.title) { s in block(s.title) { EnglishMd(text: s.text) } }
                if !guide.look.isEmpty {
                    block("Look for") {
                        ForEach(guide.look, id: \.title) { l in
                            if !l.title.isEmpty { Text(l.title).font(.nx(.callout, .semibold)).padding(.top, 4) }
                            ForEach(l.items, id: \.self) { EnglishInline(text: "• " + $0).font(.nx(.callout)) }
                        }
                    }
                    .accessibilityIdentifier("english-guide-look")
                }
                if !guide.questions.isEmpty {
                    block("Questions to ask") { ForEach(guide.questions, id: \.self) { EnglishInline(text: "• " + $0).font(.nx(.callout)) } }
                }
                if !guide.terms.isEmpty {
                    block("Terms") { ForEach(guide.terms, id: \.term) { EnglishTermRow(term: $0) } }
                }
            }
            .padding(20)
            .frame(maxWidth: 760, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .navigationTitle(guide.title)
        .navigationBarTitleDisplayMode(.inline)
        .accessibilityIdentifier("english-guide-page")
    }

    private func block<C: View>(_ title: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.nx(.headline, .semibold))
            content()
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))
    }
}

struct EnglishTermRow: View {
    let term: EnglishP1.Term
    var showIn = false
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(term.term).font(.nx(.callout, .semibold))
            if !term.what.isEmpty { Text(term.what).font(.nx(.callout)) }
            if !term.effect.isEmpty { Text("→ " + term.effect).font(.nx(.callout)).foregroundStyle(Theme.accent) }
            if showIn && !term.guides.isEmpty { Text(term.guides.joined(separator: ", ")).font(.nx(.caption)).foregroundStyle(.secondary) }
        }
        .padding(.vertical, 3)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("english-term")
    }
}

struct EnglishTermsPage: View {
    let terms: [EnglishP1.Term]
    @State private var find = ""

    var body: some View {
        let shown = EnglishP1.find(terms, find)
        List {
            Section {
                TextField("Find a term, or an effect", text: $find)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .accessibilityIdentifier("english-terms-find")
            } footer: {
                Text("\(shown.count) \(shown.count == 1 ? "term" : "terms"). Learn them in Memorise's Analysis terms deck.")
            }
            ForEach(EnglishP1.groups, id: \.id) { gr in
                let ts = shown.filter { $0.group == gr.id }
                if !ts.isEmpty {
                    Section { ForEach(ts, id: \.term) { EnglishTermRow(term: $0, showIn: true) } } header: { SectionTitle(title: gr.title) }
                }
            }
        }
        .navigationTitle("Terms")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: markdown

/// One line of a guide or a plan with its bold and italics.
struct EnglishInline: View {
    let text: String
    var body: some View {
        if let a = try? AttributedString(markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)) { Text(a) } else { Text(text) }
    }
}

/// A guide's section or a checked plan: headings, bullets, numbered steps and paragraphs.
struct EnglishMd: View {
    let text: String
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(text.components(separatedBy: "\n").enumerated()), id: \.offset) { _, raw in
                let l = raw.trimmingCharacters(in: .whitespaces)
                if l.isEmpty {
                    EmptyView()
                } else if l.hasPrefix("#") {
                    Text(l.drop { $0 == "#" }.trimmingCharacters(in: .whitespaces)).font(.nx(l.hasPrefix("# ") ? .title3 : .headline, .semibold)).padding(.top, 4)
                } else if l.hasPrefix("- ") || l.hasPrefix("* ") {
                    EnglishInline(text: "• " + String(l.dropFirst(2))).font(.nx(.callout))
                } else {
                    EnglishInline(text: l).font(.nx(.callout))
                }
            }
        }
    }
}

/// A checked plan (or any markdown file) to read.
struct EnglishMdPage: View {
    let title: String
    let text: String
    var body: some View {
        ScrollView {
            EnglishMd(text: text)
                .padding(20)
                .frame(maxWidth: 760, alignment: .leading)
                .frame(maxWidth: .infinity)
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Add a text: a Paper 1 text pasted in whole, with its title, kind and where it is from (backend `englishTask`, paper 1).
struct EnglishP1AddText: View {
    let workstreamId: String
    @Environment(NexusStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var kind = ""
    @State private var source = ""
    @State private var passage = ""
    @State private var literary = false
    @State private var problem: String?

    private var words: Int { passage.split(whereSeparator: { $0.isWhitespace }).count }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Title", text: $title).accessibilityIdentifier("english-p1-add-title")
                    TextField("Kind (an advert, a speech, a blog post…)", text: $kind)
                    TextField("Where it is from (optional)", text: $source).textInputAutocapitalization(.never)
                    Toggle("A literary text", isOn: $literary)
                }
                Section {
                    TextEditor(text: $passage)
                        .frame(minHeight: 220)
                        .accessibilityIdentifier("english-p1-add-passage")
                } header: { Text("The text") } footer: { Text("\(words) words. Paste the whole passage.") }
                if let problem { Text(problem).foregroundStyle(Theme.late) }
            }
            .navigationTitle("Add a text")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") { add() }.disabled(words < 30).accessibilityIdentifier("english-p1-add-save")
                }
            }
        }
    }

    private func add() {
        do {
            try SharedBackend.shared.call("englishTask", [
                ("id", .string(workstreamId)), ("paper", .number(1)), ("passage", .string(passage)),
                ("title", .string(title.trimmingCharacters(in: .whitespaces))), ("kind", .string(kind.trimmingCharacters(in: .whitespaces))),
                ("source", .string(source.trimmingCharacters(in: .whitespaces))), ("literary", .bool(literary)),
            ], folder: store.folder)
            EnglishLibrary.shared.refreshIfChanged(store)
            dismiss()
        } catch {
            problem = (error as? SharedBackend.Failure)?.description ?? error.localizedDescription
        }
    }
}
