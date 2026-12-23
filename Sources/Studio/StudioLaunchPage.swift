import NexusCore
import SwiftUI

/// A launch film: while it is a draft, its storyboard and one button, "Make the film"; once there are pieces, the film in the size he
/// picks, the store pictures and the words, with the storyboard under them.
struct StudioLaunchPage: View {
    let model: StudioSetModel
    let set: StudioSet
    let wide: Bool
    let size: CGSize

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                head
                if !set.films.isEmpty { StudioLaunchFilm(model: model, films: set.films, tallest: wide ? max(320, size.height * 0.62) : max(300, size.height * 0.56)) }
                if !set.pictures.isEmpty { StudioStorePictures(model: model, pictures: set.pictures) }
                if !set.words.isEmpty { StudioWords(words: set.words, wide: wide) }
                if let board = set.board, !board.beats.isEmpty { StudioStoryboard(model: model, board: board, wide: wide) }
                if set.board == nil && set.pieces.isEmpty {
                    EmptyNote(title: "Nothing to see yet", detail: "The storyboard comes here from your laptop when it is ready.", icon: "film.stack")
                }
            }
            .padding(16)
            .frame(maxWidth: 1180, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if !KeyboardWatch.shared.up { StudioMakeBar(model: model) }
        }
    }

    private var head: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let board = set.board {
                if !board.idea.isEmpty {
                    Text(board.idea).font(.nx(.title3, .semibold)).foregroundStyle(Kit.ink).fixedSize(horizontal: false, vertical: true)
                }
                StudioFact(title: "For", text: board.who)
                StudioFact(title: "Sound", text: board.sound)
            }
            StudioWhole(model: model, prompt: "Note for Claude about the whole film")
        }
        .frame(maxWidth: 720, alignment: .leading)
    }
}

/// The one button of a draft, always at hand; pressed, what became of it.
private struct StudioMakeBar: View {
    let model: StudioSetModel

    var body: some View {
        switch model.entry?.yes ?? .no {
        case .no: EmptyView()
        case .wanted:
            if model.canWrite {
                bar {
                    Button { model.makeTheFilm() } label: {
                        Text("Make the film").font(.nx(.headline, .semibold)).frame(maxWidth: Device.isPhone ? .infinity : 260, minHeight: 34)
                    }
                    .mainButton()
                    .accessibilityIdentifier("studio-make")
                }
            }
        case .waiting:
            bar {
                VStack(alignment: .leading, spacing: 0) {
                    if let line = model.entry?.notes.make {
                        StudioWaits(model: model, line: line, words: "You said yes. Waiting for your laptop")
                    }
                    Text("The film is made when this project is next open in Studio there.").font(.nx(.footnote)).foregroundStyle(Kit.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: 520)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("studio-make-waits")
            }
        case .making:
            bar {
                Text("Your laptop has your yes. The film comes here when it is made.").font(.nx(.callout)).foregroundStyle(Kit.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("studio-making")
            }
        }
    }

    private func bar<C: View>(@ViewBuilder _ inside: () -> C) -> some View {
        inside()
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 16).padding(.vertical, 10)
            .background(.bar)
    }
}

// MARK: the storyboard

private struct StudioStoryboard: View {
    let model: StudioSetModel
    let board: StudioSet.Board
    let wide: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                StudioHead(title: "Storyboard")
                Text(length).font(.nx(.subheadline)).foregroundStyle(Kit.muted)
            }
            if wide {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 300, maximum: 560), spacing: 16, alignment: .top)], alignment: .leading, spacing: 16) { cards }
            } else {
                LazyVStack(alignment: .leading, spacing: 16) { cards }
            }
        }
    }

    private var length: String {
        let n: Int = board.beats.count
        let beats: String = n == 1 ? "1 beat" : "\(n) beats"
        return board.secs > 0 ? "\(beats), \(Studio.length(Int(board.secs.rounded()), fps: 1)) long" : beats
    }

    private var cards: some View {
        ForEach(Array(board.beats.enumerated()), id: \.element.id) { i, b in
            StudioBeatCard(model: model, beat: b, number: i + 1, draft: !board.made, open: { open(b.id) })
        }
    }

    /// The storyboard's pictures large, to go through in order.
    private func open(_ id: String) {
        var list: [StudioLarge.Picture] = []
        for b in board.beats {
            if let u = model.entry?.file(b.shownPic) { list.append(.init(id: b.id, name: b.name, url: u)) }
        }
        if list.contains(where: { $0.id == id }) { model.large = StudioLarge(pictures: list, at: id) }
    }
}

private struct StudioBeatCard: View {
    let model: StudioSetModel
    let beat: StudioSet.Beat
    let number: Int
    let draft: Bool
    let open: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            picture
            VStack(alignment: .leading, spacing: 10) {
                title
                StudioFact(title: "Seen", text: beat.shownWhat)
                StudioFact(title: "Words on screen", text: beat.shownWords)
                StudioFact(title: "Said", text: beat.voice)
                StudioFact(title: "Note", text: beat.note)
                if draft && beat.ways.count > 1 { StudioWays(model: model, beat: beat) }
                StudioSay(model: model, on: "beat:\(beat.id)", prompt: "Note for Claude")
            }
            .padding(14)
        }
        .kitSurface()
        .clipShape(RoundedRectangle(cornerRadius: Kit.surfaceRadius, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("studio-beat-\(beat.id)")
    }

    private var picture: some View {
        let url: URL? = model.entry?.file(beat.shownPic)
        return Button(action: open) {
            StudioStill(url: url, coming: beat.shownPic == nil ? "No picture yet" : "Still on its way")
                .aspectRatio(16.0 / 9.0, contentMode: .fit)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(url == nil)
        .accessibilityLabel("Picture of \(beat.name)")
        .accessibilityHint("Opens it large")
        .accessibilityIdentifier("studio-beat-picture-\(beat.id)")
    }

    private var title: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text("\(number). \(beat.name)").font(.nx(.headline, .semibold)).foregroundStyle(Kit.ink).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            if beat.secs > 0 {
                Text(seconds).font(.nx(.subheadline)).monospacedDigit().foregroundStyle(Kit.muted).lineLimit(1).fixedSize()
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    private var seconds: String {
        let whole: Bool = beat.secs == beat.secs.rounded()
        return whole ? "\(Int(beat.secs)) s" : String(format: "%.1f s", beat.secs)
    }
}

/// The ways a beat can go, as pictures; the one picked is marked.
private struct StudioWays: View {
    let model: StudioSetModel
    let beat: StudioSet.Beat

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(waits ? "Your pick waits for your laptop" : "Pick one of \(beat.ways.count)").font(.nx(.footnote)).foregroundStyle(Kit.muted)
                .accessibilityIdentifier("studio-ways-\(beat.id)")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 10) {
                    ForEach(beat.ways) { w in way(w) }
                }
                .padding(2)
            }
        }
    }

    private var waits: Bool { model.entry?.notes.waits(.way(beat: beat.id, way: "")) ?? false }

    private func way(_ w: StudioSet.Way) -> some View {
        let on: Bool = beat.way == w.id
        let name: String = w.name.isEmpty ? "Another way" : w.name
        return Button { model.pick(way: w.id, of: beat) } label: {
            VStack(alignment: .leading, spacing: 4) {
                StudioStill(url: model.entry?.file(w.pic), most: 500, coming: nil)
                    .frame(width: 128, height: 72)
                    .clipShape(RoundedRectangle(cornerRadius: Kit.chipRadius, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: Kit.chipRadius, style: .continuous).strokeBorder(on ? Theme.accent : Kit.line, lineWidth: on ? 3 : 1)
                    }
                    .overlay(alignment: .topTrailing) {
                        if on {
                            Image(systemName: "checkmark.circle.fill").font(.system(size: 20)).symbolRenderingMode(.palette)
                                .foregroundStyle(Kit.onAccent, Theme.accent).padding(6)
                        }
                    }
                Text(name).font(.nx(.footnote, on ? .semibold : .regular)).foregroundStyle(on ? Kit.ink : Kit.muted)
                    .multilineTextAlignment(.leading).frame(width: 128, alignment: .leading)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!model.canWrite)
        .accessibilityLabel(name)
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier("studio-way-\(beat.id)-\(w.id)")
    }
}

// MARK: what was made

private struct StudioLaunchFilm: View {
    let model: StudioSetModel
    let films: [StudioSet.Piece]
    let tallest: CGFloat
    @State private var pick = ""

    private var now: StudioSet.Piece { films.first { ($0.size ?? $0.id) == pick } ?? films[0] }

    var body: some View {
        let p: StudioSet.Piece = now
        VStack(alignment: .leading, spacing: 10) {
            StudioHead(title: "The film")
            if films.count > 1 { StudioSizes(sizes: films, pick: chosen, id: "studio-size", named: true) }
            StudioSetPieceView(model: model, piece: p, title: p.name.isEmpty ? p.sizeName : p.name, tallest: tallest, onOpen: {})
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(facts(p)).font(.nx(.footnote)).foregroundStyle(Kit.muted).monospacedDigit()
                    if p.old { StudioOld() }
                }
                Spacer(minLength: 8)
                StudioShareButton(model: model, piece: p)
            }
            StudioSay(model: model, on: "piece:\(p.id)", prompt: "Note for Claude about this one").id(p.id)
        }
        .onChange(of: pick) { _, _ in model.stop() }
    }

    private var chosen: Binding<String> {
        let p: StudioSet.Piece = now
        return Binding(get: { p.size ?? p.id }, set: { pick = $0 })
    }

    private func facts(_ p: StudioSet.Piece) -> String {
        var out: [String] = []
        if p.w > 0 && p.h > 0 { out.append("\(p.w) × \(p.h)") }
        if p.bytes > 0 { out.append(ByteCountFormatter.string(fromByteCount: Int64(p.bytes), countStyle: .file)) }
        return out.joined(separator: ", ")
    }
}

private struct StudioStorePictures: View {
    let model: StudioSetModel
    let pictures: [StudioSet.Piece]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            StudioHead(title: "Store pictures")
            LazyVGrid(columns: [GridItem(.adaptive(minimum: Device.isPhone ? 150 : 190, maximum: 280), spacing: 12, alignment: .top)], alignment: .leading, spacing: 16) {
                ForEach(pictures) { p in tile(p) }
            }
        }
    }

    private func tile(_ p: StudioSet.Piece) -> some View {
        let name: String = p.name.isEmpty ? p.sizeName : p.name
        return VStack(alignment: .leading, spacing: 4) {
            StudioSetPieceView(model: model, piece: p, title: name, tallest: 300, onOpen: { open(p.id) })
            HStack(spacing: 4) {
                Text(name).font(.nx(.footnote)).foregroundStyle(Kit.muted).lineLimit(2)
                Spacer(minLength: 4)
                StudioShareButton(model: model, piece: p, words: false)
            }
            if p.old { StudioOld() }
        }
    }

    private func open(_ id: String) {
        var list: [StudioLarge.Picture] = []
        for p in pictures {
            if let u = model.entry?.file(p.file) { list.append(.init(id: p.id, name: p.name, url: u, piece: p)) }
        }
        model.large = StudioLarge(pictures: list, at: id)
    }
}

/// The store and post words, each part with its own Copy.
private struct StudioWords: View {
    let words: String
    let wide: Bool

    var body: some View {
        let parts: [(title: String, text: String)] = Studio.wordParts(words)
        VStack(alignment: .leading, spacing: 10) {
            StudioHead(title: "Words")
            LazyVGrid(columns: wide ? [GridItem(.flexible(), spacing: 16, alignment: .top), GridItem(.flexible(), spacing: 16, alignment: .top)] : [GridItem(.flexible())],
                      alignment: .leading, spacing: 12) {
                ForEach(parts.indices, id: \.self) { i in part(parts[i].title, parts[i].text, i) }
            }
        }
    }

    private func part(_ title: String, _ text: String, _ i: Int) -> some View {
        let name: String = title.isEmpty ? "Words" : title
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Text(name).font(.nx(.subheadline, .semibold)).foregroundStyle(Kit.ink)
                Spacer(minLength: 8)
                StudioCopyButton(text: text, what: name, id: "studio-copy-words-\(i)")
            }
            Text(text).font(.nx(.callout)).foregroundStyle(Kit.ink).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 14).padding(.top, 2).padding(.bottom, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .kitSurface()
    }
}
