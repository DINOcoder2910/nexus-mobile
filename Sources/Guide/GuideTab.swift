import SwiftUI
import NexusCore

/// How Nexus works › Guide: what he finds and the chapter he reads.
@MainActor @Observable
final class GuideReader {
    var find = ""
    /// the open chapter
    var chapter = GuideChapters.all[0].id
    /// the iPhone's (and a slim split's) page
    var page: String?
    /// a chapter or `chapter/sub-heading` to scroll to
    var goTo: String?

    /// A chapter from elsewhere (Read more, Go anywhere), whole.
    func open(_ id: String, asPage: Bool) {
        find = ""
        chapter = id
        if asPage { page = id }
    }
}

/// How Nexus works › Guide (the laptop's desktop/src/screens/Guide.tsx): the chapters at the left with the open one's sub-headings, its
/// text at reading width, and its features at the right. A find keeps the paragraphs that hold every word, marked. On the iPhone and
/// in a slim split the chapters are the list and each is a page.
struct GuideTab: View {
    @Bindable var reader: GuideReader
    let slim: Bool
    /// one of a chapter's features, or all of an area
    let toFeature: (String) -> Void
    let toArea: (GuideFeatures.Scope) -> Void

    @Environment(\.space) private var space
    @State private var panes = PanesState()

    private var finding: Bool { !reader.find.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        let shown = GuideChapters.all.compactMap { $0.narrowed(reader.find) }
        if slim { pages(shown) } else { columns(shown) }
    }

    private func whole(_ id: String) -> GuideChapter { GuideChapters.all.first { $0.id == id } ?? GuideChapters.all[0] }

    private func features(_ c: GuideChapter) -> some View { ChapterFeatures(chapter: c, toFeature: toFeature, toArea: toArea).id(c.id) }

    @ViewBuilder private func none(_ shown: [GuideChapter]) -> some View {
        if shown.isEmpty {
            Text("Nothing in the guide says “\(reader.find)”.").font(.nx(.subheadline)).foregroundStyle(Kit.muted)
                .padding(.vertical, 16)
                .accessibilityIdentifier("guide-none")
        }
    }

    // MARK: columns

    private func columns(_ shown: [GuideChapter]) -> some View {
        // (while he finds, the one he pressed among those left, or the first)
        let open = shown.first { $0.id == reader.chapter } ?? shown.first
        return Panes(picked: .constant(String?.none), state: $panes) {
            text(finding ? shown : [whole(reader.chapter)], all: shown, open: open)
        } side: { _ in
            EmptyView()
        } rest: {
            ScrollView {
                if let open { features(open).padding(.horizontal, space.colPad).padding(.top, 16).padding(.bottom, 72) }
            }
        } left: {
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(shown) { c in
                        GuideNavRow(name: c.title, on: c.id == open?.id, id: "guide-chapter-" + c.id) { go(c.id) }
                        if c.id == open?.id {
                            ForEach(c.heads, id: \.self) { h in GuideNavRow(name: h, under: true, id: "guide-head") { reader.goTo = c.id + "/" + h } }
                        }
                    }
                }
                .padding(.horizontal, space.colPad - 10)
                .padding(.vertical, 12)
            }
        }
    }

    private func go(_ id: String) {
        reader.chapter = id
        reader.goTo = id
    }

    private func text(_ list: [GuideChapter], all: [GuideChapter], open: GuideChapter?) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: space.partGap + 6) {
                    none(all)
                    ForEach(list) { c in ChapterText(chapter: c, find: reader.find).id(c.id) }
                    if panes.restHidden, let open { features(open) }
                }
                .frame(maxWidth: 680, alignment: .leading)
                .padding(.horizontal, space.colPad + 4)
                .padding(.top, 20).padding(.bottom, 80)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.immediately)
            .task(id: reader.goTo) {
                guard let to = reader.goTo else { return }
                // (a chapter only just opened)
                try? await Task.sleep(for: .milliseconds(60))
                guard !Task.isCancelled else { return }
                withAnimation(Kit.snap) { proxy.scrollTo(to, anchor: .top) }
                reader.goTo = nil
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            if panes.leftFolded, let open {
                GuidePickMenu(title: open.title, id: "guide-chapters") {
                    ForEach(all) { c in GuideMenuItem(name: c.title, on: c.id == open.id, id: "guide-chapter-" + c.id) { go(c.id) } }
                }
            }
        }
    }

    // MARK: a page each

    private func pages(_ shown: [GuideChapter]) -> some View {
        Panes(picked: $reader.page) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    none(shown).padding(.horizontal, space.colPad)
                    ForEach(shown) { c in chapterRow(c) }
                }
                .padding(.bottom, 80)
            }
            .scrollDismissesKeyboard(.immediately)
        } side: { id in
            let c = whole(id)
            ScrollView {
                VStack(alignment: .leading, spacing: space.partGap + 6) {
                    ChapterText(chapter: c, find: reader.find)
                    features(c)
                }
                .frame(maxWidth: 680, alignment: .leading)
                .padding(.horizontal, space.colPad)
                .padding(.top, 12).padding(.bottom, 96)
                .frame(maxWidth: .infinity)
            }
            .navigationTitle(c.title)
            .navigationBarTitleDisplayMode(.inline)
            .modifier(NameOnPage())
        }
    }

    private func chapterRow(_ c: GuideChapter) -> some View {
        Button {
            reader.chapter = c.id
            reader.page = c.id
        } label: {
            HStack(spacing: 12) {
                Image(systemName: c.icon).font(.nx(.subheadline)).foregroundStyle(Kit.muted).frame(width: 26).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(c.title).font(.nx(.body)).foregroundStyle(Kit.ink)
                    // what it says of the words he looks for
                    if finding, let p = c.sections.first?.paragraphs.first {
                        Text(GuideWords.styled(p, find: reader.find)).font(.nx(.footnote)).foregroundStyle(Kit.muted).lineLimit(3)
                    }
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.right").font(.nx(.caption2, .semibold)).foregroundStyle(Kit.faint).accessibilityHidden(true)
            }
            .padding(.horizontal, space.colPad).padding(.vertical, 8)
            .frame(minHeight: space.row)
            .overlay(alignment: .bottom) { Kit.line.frame(height: 1).padding(.leading, space.colPad + 38) }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("guide-chapter-" + c.id)
    }
}

/// A chapter's words: its name, and its paragraphs under their sub-headings.
private struct ChapterText: View {
    let chapter: GuideChapter
    let find: String
    @Environment(\.space) private var space

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(chapter.title).font(.nx(.title2, .semibold)).foregroundStyle(Kit.ink)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("guide-title")
            ForEach(chapter.sections) { s in
                if let t = s.title {
                    Text(t).font(.nx(.headline, .semibold)).foregroundStyle(Kit.ink)
                        .padding(.top, space.partGap - 12)
                        .accessibilityAddTraits(.isHeader)
                        .id(chapter.id + "/" + t)
                }
                ForEach(s.paragraphs, id: \.self) { p in
                    Text(GuideWords.styled(p, find: find)).font(.nx(.body)).lineSpacing(4).foregroundStyle(Kit.ink)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                        .accessibilityIdentifier("guide-words")
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

enum GuideWords {
    /// a paragraph's markdown, with the words he looks for marked
    static func styled(_ markdown: String, find: String) -> AttributedString {
        var a = (try? AttributedString(markdown: markdown, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(markdown)
        for w in find.split(whereSeparator: \.isWhitespace) {
            var from = a.startIndex
            while from < a.endIndex, let hit = a[from...].range(of: String(w), options: .caseInsensitive) {
                a[hit].backgroundColor = Kit.accentWash
                a[hit].foregroundColor = Theme.accent
                from = hit.upperBound
            }
        }
        return a
    }
}

/// A chapter's features: the first ten, then all of the area most of them are in.
private struct ChapterFeatures: View {
    let toFeature: (String) -> Void
    let toArea: (GuideFeatures.Scope) -> Void
    private let title: String
    private let list: [NexusFeature]
    private let area: GuideFeatures.Count?
    @Environment(\.space) private var space

    init(chapter: GuideChapter, toFeature: @escaping (String) -> Void, toArea: @escaping (GuideFeatures.Scope) -> Void) {
        (self.toFeature, self.toArea) = (toFeature, toArea)
        title = GuideChapters.can(chapter)
        list = GuideFeatures.features(of: chapter.id, in: FeaturesModel.all, device: WhatsNew.device)
        area = GuideFeatures.area(of: list, in: FeaturesModel.all)
    }

    var body: some View {
        if !list.isEmpty {
            DetailPart(title) {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(list.prefix(10)) { f in
                        Button { toFeature(f.id) } label: {
                            HStack(spacing: 10) {
                                Text(f.name).multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
                                FeatureDevices(devices: f.devices)
                            }
                            .padding(.vertical, 6)
                            .frame(minHeight: max(36, space.tap))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("guide-feature")
                    }
                    if list.count > 10, let area {
                        Button("All \(area.count) in \(area.scope.name)") { toArea(area.scope) }
                            .buttonStyle(KitButtonStyle(kind: .plain, small: true))
                            .padding(.leading, -10).padding(.top, 4)
                            .accessibilityIdentifier("guide-features-all")
                    }
                }
            }
        }
    }
}
