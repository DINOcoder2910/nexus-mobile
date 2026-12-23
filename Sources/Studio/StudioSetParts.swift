import AVKit
import NexusCore
import SwiftUI
import UIKit

/// What the pages of a launch film and of an ad set share: a picture of theirs, a film to play, words to copy, words for Claude, and a
/// picture opened large.

/// A picture in a set's folder, whole in its place; while its file is still on its way it says so.
struct StudioStill: View {
    let url: URL?
    var icon = "photo"
    var fill = false
    var most = 900
    /// words for a file that isn't here yet (nil: only the sign, for small ones)
    var coming: String? = "Still on its way"
    @State private var picture: UIImage?

    var body: some View {
        Rectangle().fill(Kit.hover)
            .overlay {
                if let picture {
                    Image(uiImage: picture).resizable().aspectRatio(contentMode: fill ? .fill : .fit)
                } else {
                    VStack(spacing: 6) {
                        Image(systemName: icon).font(.system(size: 22)).foregroundStyle(Kit.faint)
                        if url == nil, let coming { Text(coming).font(.nx(.footnote)).foregroundStyle(Kit.muted).multilineTextAlignment(.center) }
                    }
                    .padding(8)
                }
            }
            .clipped()
            .task(id: url) {
                guard let url else { picture = nil; return }
                picture = await StudioStills.shared.picture(url, most: most)
            }
    }
}

/// The system's own player, with its sound, its place in the film and the whole screen.
struct StudioSystemPlayer: UIViewControllerRepresentable {
    let player: AVPlayer
    /// the whole screen came or went: the page behind it "disappears" then, and must not stop the film
    let onFull: (Bool) -> Void

    final class Watcher: NSObject, AVPlayerViewControllerDelegate {
        var onFull: (Bool) -> Void
        init(_ onFull: @escaping (Bool) -> Void) { self.onFull = onFull }

        func playerViewController(_ playerViewController: AVPlayerViewController,
                                  willBeginFullScreenPresentationWithAnimationCoordinator coordinator: UIViewControllerTransitionCoordinator) {
            onFull(true)
        }

        func playerViewController(_ playerViewController: AVPlayerViewController,
                                  willEndFullScreenPresentationWithAnimationCoordinator coordinator: UIViewControllerTransitionCoordinator) {
            let done: (Bool) -> Void = onFull
            coordinator.animate(alongsideTransition: nil) { c in
                if !c.isCancelled { done(false) }
            }
        }
    }

    func makeCoordinator() -> Watcher { Watcher(onFull) }

    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let v = AVPlayerViewController()
        v.player = player
        v.delegate = context.coordinator
        v.videoGravity = .resizeAspect
        v.updatesNowPlayingInfoCenter = false
        return v
    }

    func updateUIViewController(_ v: AVPlayerViewController, context: Context) {
        context.coordinator.onFull = onFull
        if v.player !== player { v.player = player }
    }
}

/// A finished film or picture at its own shape: a film's still until it is pressed, then the film with its sound.
struct StudioSetPieceView: View {
    let model: StudioSetModel
    let piece: StudioSet.Piece
    /// its name for VoiceOver: "Winter tin, Story"
    let title: String
    let tallest: CGFloat
    /// a picture shown while there is no still
    var instead: String?
    let onOpen: () -> Void

    var body: some View {
        let shape: CGFloat = CGFloat(piece.shape)
        let here: Bool = model.entry?.file(piece.file) != nil
        content(here)
            .aspectRatio(shape, contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
            .frame(maxWidth: tallest * shape)
            .frame(maxWidth: .infinity)
    }

    @ViewBuilder private func content(_ here: Bool) -> some View {
        if piece.film, model.playing == piece.id, let player = model.player {
            StudioSystemPlayer(player: player, onFull: { model.full = $0 }).accessibilityIdentifier("studio-set-playing")
        } else {
            Button {
                if piece.film { model.play(piece) } else { onOpen() }
            } label: { still(here).contentShape(Rectangle()) }
                .buttonStyle(.plain)
                .disabled(!here)
                .accessibilityLabel(label(here))
                .accessibilityHint(here ? (piece.film ? "Plays the film with its sound" : "Opens it large") : "")
                .accessibilityIdentifier("studio-piece-\(piece.id)")
        }
    }

    private func label(_ here: Bool) -> String {
        let what: String = piece.film ? "film" : "picture"
        return here ? "\(title), \(what)" : "\(title), \(what), still on its way"
    }

    private func still(_ here: Bool) -> some View {
        let name: String? = piece.film ? (piece.pic ?? instead) : piece.file
        return StudioStill(url: model.entry?.file(name), icon: piece.film ? "film" : "photo", most: 1400, coming: here ? nil : "Still on its way")
            .overlay {
                if piece.film && here {
                    Image(systemName: "play.fill").font(.system(size: 24, weight: .semibold)).foregroundStyle(.white)
                        .frame(width: 64, height: 64)
                        .background(.black.opacity(0.55), in: Circle())
                }
            }
            .overlay(alignment: .bottomTrailing) {
                if piece.film && piece.secs > 0 { StudioBadge(words: Studio.length(Int(piece.secs.rounded()), fps: 1)) }
            }
            .overlay(alignment: .bottomLeading) {
                if piece.film && !here { StudioBadge(words: "The film is still on its way") }
            }
    }
}

/// White words on a dark ground, over a picture.
struct StudioBadge: View {
    let words: String
    var body: some View {
        Text(words).font(.nx(.caption, .semibold)).monospacedDigit().foregroundStyle(.white)
            .padding(.horizontal, 7).padding(.vertical, 3)
            .background(.black.opacity(0.62), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            .padding(8)
    }
}

/// Share, for one finished film or picture.
struct StudioShareButton: View {
    let model: StudioSetModel
    let piece: StudioSet.Piece
    var words = true
    @State private var busy = false

    var body: some View {
        Button {
            busy = true
            Task { await model.share(piece); busy = false }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "square.and.arrow.up").font(.system(size: 16, weight: .medium))
                if words { Text("Share").font(.nx(.subheadline, .medium)) }
            }
            .foregroundStyle(Kit.ink)
            .padding(.horizontal, words ? 14 : 0)
            .frame(minWidth: 44, minHeight: 44)
            .background(words ? Kit.hover : Color.clear, in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(busy || model.entry?.file(piece.file) == nil)
        .accessibilityLabel("Share \(piece.name.isEmpty ? piece.sizeName : piece.name)")
        .accessibilityIdentifier("studio-set-share-\(piece.id)")
    }
}

/// Which size: a row of words that moves sideways when they don't fit.
struct StudioSizes: View {
    let sizes: [StudioSet.Piece]
    @Binding var pick: String
    let id: String
    /// what tells two of the same size apart
    var named = false

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(sizes) { p in chip(p) }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Size")
    }

    private func chip(_ p: StudioSet.Piece) -> some View {
        let on: Bool = key(p) == pick
        let words: String = named && !p.name.isEmpty ? p.name : p.sizeName
        return Button { pick = key(p) } label: {
            Text(words).font(.nx(.subheadline, on ? .semibold : .regular)).lineLimit(1)
                .foregroundStyle(on ? Theme.accent : Kit.muted)
                .padding(.horizontal, 12)
                .frame(minHeight: 34)
                .background(on ? Kit.accentWash : Kit.hover, in: RoundedRectangle(cornerRadius: Kit.chipRadius, style: .continuous))
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier("\(id)-\(key(p))")
    }

    private func key(_ p: StudioSet.Piece) -> String { p.size ?? p.id }
}

/// Copy, which says so once it has.
struct StudioCopyButton: View {
    let text: String
    let what: String
    let id: String
    @State private var copied = false

    var body: some View {
        Button {
            UIPasteboard.general.string = text
            copied = true
        } label: {
            HStack(spacing: 5) {
                Image(systemName: copied ? "checkmark" : "doc.on.doc").font(.system(size: 13, weight: .medium))
                Text(copied ? "Copied" : "Copy").font(.nx(.footnote, .semibold))
            }
            .foregroundStyle(Theme.accent)
            .frame(minWidth: 72, minHeight: 44, alignment: .trailing)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(copied ? "Copied" : "Copy \(what)")
        .accessibilityIdentifier(id)
        .task(id: copied) {
            guard copied else { return }
            do { try await Task.sleep(for: .seconds(2)) } catch { return }
            copied = false
        }
    }
}

/// What he said to Claude about one thing, with its answers, and a box to say more.
struct StudioSay: View {
    let model: StudioSetModel
    /// `all`, `beat:<id>`, `ad:<id>` or `piece:<id>`
    let on: String
    let prompt: String
    @State private var writing = false
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        let said: [StudioSetNotes.Line] = model.entry?.notes.said(on: on) ?? []
        VStack(alignment: .leading, spacing: 6) {
            ForEach(said) { l in StudioSaid(model: model, line: l) }
            if model.canWrite {
                if writing { box } else { open }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
    }

    private var open: some View {
        Button {
            writing = true
            focused = true
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "text.bubble").font(.system(size: 14, weight: .medium))
                Text(prompt).font(.nx(.subheadline, .medium)).multilineTextAlignment(.leading)
            }
            .foregroundStyle(Kit.muted)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("studio-tell-\(on)")
    }

    private var empty: Bool { text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    private var box: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .bottom, spacing: 8) {
                TextField("What should change?", text: $text, axis: .vertical)
                    .textFieldStyle(.kit).font(.nx(.body)).lineLimit(1...6)
                    .focused($focused)
                    .accessibilityIdentifier("studio-tell-box-\(on)")
                Button { send() } label: {
                    Image(systemName: "arrow.up").font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(empty ? Kit.faint : Kit.onAccent)
                        .frame(width: 40, height: 40)
                        .background(empty ? Kit.selected : Theme.accent, in: Circle())
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(empty)
                .keyboardShortcut(.return, modifiers: .command)
                .accessibilityLabel("Keep the note")
                .accessibilityIdentifier("studio-tell-send-\(on)")
            }
            Button { close() } label: {
                Text("Cancel").font(.nx(.footnote, .semibold)).foregroundStyle(Theme.accent).frame(minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .onAppear { focused = true }
    }

    private func send() {
        model.say(text, on: on)
        close()
    }

    private func close() {
        focused = false
        writing = false
        text = ""
    }
}

/// One note of his: waiting for the laptop, or done, with what Claude said.
struct StudioSaid: View {
    let model: StudioSetModel
    let line: StudioSetNotes.Line

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if case .say(_, let text) = line.what {
                Text(text).font(.nx(.callout)).foregroundStyle(Kit.ink).fixedSize(horizontal: false, vertical: true)
            }
            if line.took == nil {
                StudioWaits(model: model, line: line, words: "Waiting for your laptop")
            } else if line.said == nil {
                Text("Claude has this").font(.nx(.footnote)).foregroundStyle(Kit.muted)
            }
            if let said = line.said { StudioAnswer(words: said) }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Kit.hover, in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("studio-said-\(line.id)")
    }
}

struct StudioAnswer: View {
    let words: String
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Claude").font(.nx(.footnote, .semibold)).foregroundStyle(Theme.accent)
            Text(words).font(.nx(.callout)).foregroundStyle(Kit.ink).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// "Waiting for your laptop", with the way back.
struct StudioWaits: View {
    let model: StudioSetModel
    let line: StudioSetNotes.Line
    let words: String

    var body: some View {
        HStack(spacing: 8) {
            Label(words, systemImage: "clock").font(.nx(.footnote)).foregroundStyle(Kit.muted)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(words)
            Spacer(minLength: 4)
            if model.canWrite {
                Button { model.takeBack(line) } label: {
                    Text("Take back").font(.nx(.footnote, .semibold)).foregroundStyle(Theme.accent)
                        .frame(minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("studio-takeback-\(line.id)")
            }
        }
    }
}

/// Small words over a few that belong to them ("Words on screen").
struct StudioFact: View {
    let title: String
    let text: String
    var body: some View {
        if !text.isEmpty {
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.nx(.footnote)).foregroundStyle(Kit.muted)
                Text(text).font(.nx(.callout)).foregroundStyle(Kit.ink).fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)
        }
    }
}

/// The project has changed since this was made.
struct StudioOld: View {
    var body: some View {
        Text("Made before the last changes. A new one comes when it is made again on your laptop.")
            .font(.nx(.footnote)).foregroundStyle(Theme.soon).fixedSize(horizontal: false, vertical: true)
    }
}

struct StudioHead: View {
    let title: String
    var body: some View {
        Text(title).font(.nx(.title3, .semibold)).foregroundStyle(Kit.ink).accessibilityAddTraits(.isHeader)
    }
}

/// Pictures on the whole screen, one beside the next.
struct StudioLargeView: View {
    let model: StudioSetModel
    let large: StudioLarge
    let close: () -> Void
    @State private var at: String

    init(model: StudioSetModel, large: StudioLarge, close: @escaping () -> Void) {
        self.model = model
        self.large = large
        self.close = close
        _at = State(initialValue: large.at)
    }

    private var now: StudioLarge.Picture? { large.pictures.first { $0.id == at } }

    var body: some View {
        VStack(spacing: 0) {
            bar
            TabView(selection: $at) {
                ForEach(large.pictures) { p in page(p).tag(p.id) }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
        }
        .background(Color.black.ignoresSafeArea())
        .environment(\.colorScheme, .dark)
    }

    private func page(_ p: StudioLarge.Picture) -> some View {
        StudioLargePicture(url: p.url)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(p.name)
            .accessibilityAddTraits(.isImage)
    }

    private var bar: some View {
        HStack(spacing: 8) {
            Button(action: close) {
                Image(systemName: "xmark").font(.system(size: 17, weight: .semibold)).foregroundStyle(.white)
                    .frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .keyboardShortcut(.escape, modifiers: [])
            .accessibilityLabel("Close")
            .accessibilityIdentifier("studio-large-close")
            Text(now?.name ?? "").font(.nx(.headline, .semibold)).foregroundStyle(.white).lineLimit(1).frame(maxWidth: .infinity)
            if let piece = now?.piece {
                StudioShareButton(model: model, piece: piece, words: false)
            } else {
                Color.clear.frame(width: 44, height: 44)
            }
        }
        .padding(.horizontal, 8)
    }
}

private struct StudioLargePicture: View {
    let url: URL
    @State private var picture: UIImage?

    var body: some View {
        ZStack {
            Color.black
            if let picture { Image(uiImage: picture).resizable().scaledToFit() } else { ProgressView() }
        }
        .task { picture = await StudioStills.shared.picture(url, most: 2800) }
    }
}
