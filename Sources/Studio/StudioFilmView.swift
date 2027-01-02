import AVFoundation
import NexusCore
import SwiftUI
import UIKit

/// A film he keeps on this device: watched, commented on and trimmed here while the laptop sleeps. What he takes out is left out while
/// it plays; the laptop makes the same cuts in the project when it is next open there.
struct StudioFilmView: View {
    let id: String
    @Environment(NexusStore.self) private var store
    @State private var model: StudioModel
    @State private var zoom: CGFloat = 1
    @State private var full = false
    @State private var languages = false
    @State private var typing: StudioTyping = .new
    @FocusState private var focused: Bool

    init(id: String) {
        self.id = id
        _model = State(initialValue: StudioModel(id: id))
    }

    var body: some View {
        GeometryReader { g in
            content(g.size)
        }
        .background(Kit.page)
        .navigationTitle(model.film?.name ?? "Film")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { bar }
        .background { keys }
        .task { await model.load(store) }
        .onReceive(NotificationCenter.default.publisher(for: NexusStore.readAgain)) { n in changed(n) }
        .onReceive(NotificationCenter.default.publisher(for: NexusStore.wrote)) { n in changed(n) }
        .onReceive(NotificationCenter.default.publisher(for: .AVPlayerItemDidPlayToEndTime)) { n in model.ended(n.object) }
        .onDisappear { if !full { model.close() } }
        .fullScreenCover(isPresented: $full) { StudioFullScreen(model: model, close: { full = false }) }
        .sensoryFeedback(.selection, trigger: model.cuts)
        .sensoryFeedback(.impact(weight: .heavy), trigger: model.stops)
        .ownFoot()
        .overlay(alignment: .topLeading) { forTheCheck }
    }

    /// Sync brought something, or another window wrote: read the film again when it is about this one.
    private func changed(_ n: Notification) {
        if let paths = n.userInfo?["touched"] as? [String], !Studio.touches(paths, film: id) { return }
        // (its own line, just added)
        if (n.object as AnyObject?) === store && n.name == NexusStore.wrote { return }
        Task { await model.load(store) }
    }

    // MARK: the page

    @ViewBuilder private func content(_ size: CGSize) -> some View {
        if model.edit != nil, let film = model.film {
            if size.width >= 760 && !Device.isPhone {
                HStack(spacing: 0) {
                    beside(film, size).frame(maxWidth: .infinity, maxHeight: .infinity).ignoresSafeArea(.keyboard)
                    Rectangle().fill(Kit.line).frame(width: 1).ignoresSafeArea(edges: .bottom)
                    VStack(spacing: 0) {
                        ScrollView {
                            StudioComments(model: model, typing: $typing, focus: $focused).padding(16)
                        }
                        .scrollDismissesKeyboard(.interactively)
                        if model.canWrite { StudioCommentBox(model: model, typing: $typing, focus: $focused).padding(12) }
                    }
                    .frame(width: min(360, size.width * 0.34))
                }
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        screen(film).frame(maxWidth: .infinity).frame(height: height(film, size))
                        controls(film, wide: false)
                        StudioComments(model: model, typing: $typing, focus: $focused).padding(.horizontal, 16).padding(.top, 8)
                    }
                    .padding(.bottom, 16)
                }
                .scrollDismissesKeyboard(.interactively)
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    if model.canWrite {
                        StudioCommentBox(model: model, typing: $typing, focus: $focused)
                            .padding(.horizontal, 12).padding(.vertical, 8)
                            .background(.bar)
                    }
                }
            }
        } else if let problem = model.problem {
            ProblemNote(what: problem, safe: "The film on your laptop is as it was.", action: { Task { await model.load(store) } })
                .padding(16).frame(maxHeight: .infinity, alignment: .top)
        } else if !model.looked {
            LoadingNote(what: "Opening the film", page: true)
        } else if model.entry == nil {
            EmptyNote(title: "This film isn’t here any more", detail: "It was taken off your devices in Studio on the laptop.", icon: "film").frame(maxHeight: .infinity)
        } else {
            EmptyNote(title: "Still on its way", detail: "The film comes over from your laptop. It opens here by itself once all of it has arrived.", icon: "film").frame(maxHeight: .infinity)
        }
    }

    private func beside(_ film: StudioFilm, _ size: CGSize) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            screen(film).frame(maxWidth: .infinity, maxHeight: .infinity).padding(.horizontal, 16).padding(.top, 8)
            controls(film, wide: true)
        }
        .padding(.bottom, 12)
    }

    /// The film's height on the iPhone: as wide as the page, and never so tall that the strip is off it.
    private func height(_ film: StudioFilm, _ size: CGSize) -> CGFloat {
        let shape: CGFloat = CGFloat(film.height) / CGFloat(max(1, film.width))
        return min(size.width * shape, max(160, size.height * 0.46))
    }

    private func screen(_ film: StudioFilm) -> some View {
        StudioScreen(model: model, attached: !full)
            .aspectRatio(CGFloat(film.width) / CGFloat(max(1, film.height)), contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: Device.isPhone && film.width > film.height ? 0 : Kit.controlRadius, style: .continuous))
            .overlay {
                GeometryReader { g in
                    Color.clear.contentShape(Rectangle()).onTapGesture { p in pressed(p, g.size, film) }
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(film.name)
            .accessibilityAddTraits(.isButton)
            .accessibilityHint(model.playing ? "Stops the film" : "Plays the film")
            .accessibilityIdentifier("studio-screen")
            .accessibilityAction { model.toggle() }
            .overlay { StudioPin(model: model, film: film) }
    }

    /// A press on the picture plays or stops; while he writes a comment about the picture standing there it points.
    private func pressed(_ p: CGPoint, _ size: CGSize, _ film: StudioFilm) {
        guard model.writing, !model.playing else { model.toggle(); return }
        if let spot = StudioSpot.pressed(Double(p.x), Double(p.y), film: film, width: Double(size.width), height: Double(size.height)) { model.pointed = spot }
    }

    // MARK: under the film

    private func controls(_ film: StudioFilm, wide: Bool) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            StudioTransport(model: model, film: film, full: $full, languages: wide ? $languages : nil).padding(.horizontal, 12)
            // (on the iPhone the time and the keys fill their line)
            if !wide { StudioTongueButton(model: model, shown: $languages).padding(.horizontal, 12) }
            StudioStrip(model: model, zoom: $zoom, dots: dots, onDot: { id in
                if let n = model.entry?.notes.notes.first(where: { $0.id == id }) { model.go(to: n) }
            })
                .frame(height: StudioStrip.height)
            if model.canWrite { StudioTools(model: model, film: film).padding(.horizontal, 12) }
            takenOut(film)
            length(film).padding(.horizontal, 16)
        }
    }

    private var dots: [StudioStrip.Dot] {
        guard let film = model.film else { return [] }
        var out: [StudioStrip.Dot] = []
        for n in model.entry?.notes.notes ?? [] {
            let p = model.whereIs(n)
            out.append(.init(id: n.id, now: p.now, done: n.done, label: "Comment at \(Studio.moment(p.now, fps: film.fps)): \(n.text)"))
        }
        return out
    }

    /// The pieces taken out whole, each to put back.
    @ViewBuilder private func takenOut(_ film: StudioFilm) -> some View {
        let gone: [StudioPiece] = (model.edit?.pieces ?? []).filter { $0.out }
        if !gone.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    Text("Taken out").font(.nx(.footnote, .medium)).foregroundStyle(Kit.muted)
                    ForEach(gone) { p in
                        let can: Bool = model.canWrite && (model.edit?.canPutBack(p.id) ?? false)
                        Button { model.putBack(p.id) } label: {
                            HStack(spacing: 6) {
                                Text("\(p.name), \(Studio.span(p.hi - p.lo, fps: film.fps))").font(.nx(.footnote, .medium)).foregroundStyle(can ? Kit.ink : Kit.muted).lineLimit(1)
                                if can { Image(systemName: "arrow.uturn.backward").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.accent) }
                            }
                            .padding(.horizontal, 12)
                            .frame(minHeight: 34)
                            .background(Kit.hover, in: RoundedRectangle(cornerRadius: Kit.chipRadius, style: .continuous))
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(!can)
                        .accessibilityLabel(can ? "Put back \(p.name)" : "\(p.name), cut on your laptop too")
                        .accessibilityIdentifier("studio-back-\(p.id)")
                    }
                }
                .padding(.horizontal, 16)
            }
        }
    }

    /// How long it is now, and what becomes of the cuts.
    private func length(_ film: StudioFilm) -> some View {
        let e: StudioEdit? = model.live
        let total: Int = e?.time.total ?? film.frames
        let less: Int = e?.shorter ?? 0
        let long: String = Studio.length(total, fps: film.fps)
        return VStack(alignment: .leading, spacing: 2) {
            Text(less == 0 ? "\(long) long" : "\(long) long, \(Studio.span(less, fps: film.fps)) shorter")
                .font(.nx(.subheadline, .semibold)).foregroundStyle(Kit.ink).monospacedDigit()
                .accessibilityIdentifier("studio-length")
            if model.newer {
                Text("A newer version is on its way.").font(.nx(.footnote)).foregroundStyle(Kit.muted)
            } else if less > 0 {
                Text((e?.waiting ?? []).isEmpty ? "Your laptop has made these cuts too." : "Your laptop makes the same cuts when this film is next open there.")
                    .font(.nx(.footnote)).foregroundStyle(Kit.muted).fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("studio-waiting")
            }
        }
    }

    // MARK: the bar and the keyboard

    @ToolbarContentBuilder private var bar: some ToolbarContent {
        ToolBarItems(
            undo: model.canWrite ? ToolStep(can: !focused && (model.edit?.canUndo ?? false), run: { model.undo() }) : nil,
            redo: model.canWrite ? ToolStep(can: !focused && (model.edit?.canRedo ?? false), run: { model.redo() }) : nil,
            own: { EmptyView() },
            claude: { EmptyView() },
            main: {
                // (on the iPhone it is in the ⋯, so that the film's name has room; the ring shows while it is made)
                if !Device.isPhone || model.making != nil {
                    Button { Task { await model.share() } } label: {
                        if let making = model.making {
                            ProgressView(value: making).progressViewStyle(.circular).controlSize(.small)
                        } else {
                            Label("Share the film", systemImage: "square.and.arrow.up")
                        }
                    }
                    .disabled(model.edit == nil || model.making != nil)
                    .accessibilityLabel(model.making == nil ? "Share the film" : "Making the film to share")
                    .accessibilityIdentifier("studio-share")
                }
            },
            more: {
                if Device.isPhone {
                    Button { Task { await model.share() } } label: { Label("Share the film", systemImage: "square.and.arrow.up") }
                        .disabled(model.edit == nil || model.making != nil)
                }
                Button { closer(2) } label: { Label("See the strip closer", systemImage: "plus.magnifyingglass") }
                Button { closer(0.5) } label: { Label("See the strip from further", systemImage: "minus.magnifyingglass") }
                Button { zoom = 1 } label: { Label("Whole film in sight", systemImage: "arrow.left.and.right") }
            }
        )
    }

    private func closer(_ by: CGFloat) {
        guard let film = model.film, let e = model.edit else { return }
        let most: CGFloat = StudioStripView.most(total: e.time.total, fps: film.fps, width: 600)
        zoom = min(most, max(1, zoom * by))
    }

    /// The keys of a player: space, the arrows a frame at a time (with Shift a second), Delete. Off while he types.
    private var keys: some View {
        let second: Int = max(1, Int((model.film?.fps ?? 30).rounded()))
        return Group {
            Button("Play or stop") { model.toggle() }.keyboardShortcut(.space, modifiers: [])
            Button("A frame back") { model.step(-1) }.keyboardShortcut(.leftArrow, modifiers: [])
            Button("A frame on") { model.step(1) }.keyboardShortcut(.rightArrow, modifiers: [])
            Button("A second back") { model.step(-second) }.keyboardShortcut(.leftArrow, modifiers: .shift)
            Button("A second on") { model.step(second) }.keyboardShortcut(.rightArrow, modifiers: .shift)
            Button("Split") { model.split() }.keyboardShortcut("b", modifiers: .command)
            Button("Remove") { if let p = model.pick { model.remove(p.id) } }.keyboardShortcut(.delete, modifiers: [])
        }
        .disabled(focused || full || languages || model.edit == nil)
        .opacity(0)
        .accessibilityHidden(true)
    }

    /// For the UI check: what this device last wrote about the film, which a test can't read from the data folder itself.
    @ViewBuilder private var forTheCheck: some View {
        if TestHooks.studio, let e = model.edit {
            let cut: String = e.ranges.map { "\($0.a)-\($0.b)" }.joined(separator: " ")
            let saved: String = StudioEdit(film: e.film, notes: StudioShelf.notes(id, store.folder)).ranges.map { "\($0.a)-\($0.b)" }.joined(separator: " ")
            let said: [StudioNote] = model.entry?.notes.notes ?? []
            let spots: String = said.compactMap { $0.spot.map { "\($0.x),\($0.y)" } }.joined(separator: " ")
            Text("cuts \(cut) saved \(saved) comments \(said.count) spots \(spots)").font(.system(size: 2)).opacity(0.02).allowsHitTesting(false)
                .accessibilityIdentifier("studio-lines")
        }
    }
}

/// The picked piece, and what can be done with it. (Its own view: Split follows the film as it plays.)
private struct StudioTools: View {
    let model: StudioModel
    let film: StudioFilm

    var body: some View {
        let p: StudioPiece? = model.pick
        VStack(alignment: .leading, spacing: 4) {
            Text(p.map { about($0) } ?? "Press a clip to trim it. Pinch to see it closer.")
                .font(.nx(.subheadline)).foregroundStyle(p == nil ? Kit.muted : Kit.ink).monospacedDigit()
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 4)
                .accessibilityIdentifier("studio-picked")
            ViewThatFits(in: .horizontal) {
                buttons(p, words: true)
                buttons(p, words: false)
            }
        }
    }

    private func about(_ p: StudioPiece) -> String {
        let whole: Int = p.hi - p.lo
        let long: String = Studio.span(p.count, fps: film.fps)
        return whole == p.count ? "\(p.name), \(long)" : "\(p.name), \(long) of \(Studio.span(whole, fps: film.fps))"
    }

    private func buttons(_ p: StudioPiece?, words: Bool) -> some View {
        HStack(spacing: 8) {
            StudioTool(title: "Split", icon: "square.split.2x1", words: words, id: "studio-split") { model.split() }
                .disabled(!model.canSplit())
            StudioTool(title: "Remove", icon: "trash", words: words, id: "studio-remove") { if let p { model.remove(p.id) } }
                .disabled(p.map { !(model.edit?.canRemove($0.id) ?? false) } ?? true)
            StudioTool(title: "Put back", icon: "arrow.uturn.backward.circle", words: words, id: "studio-putback") { if let p { model.putBack(p.id) } }
                .disabled(p.map { !(model.edit?.canPutBack($0.id) ?? false) } ?? true)
        }
    }
}

/// One of the buttons under the strip.
private struct StudioTool: View {
    let title: String
    let icon: String
    let words: Bool
    let id: String
    let run: () -> Void
    @Environment(\.isEnabled) private var enabled

    var body: some View {
        Button(action: run) {
            HStack(spacing: 6) {
                Image(systemName: icon).font(.system(size: 16, weight: .medium))
                if words { Text(title).font(.nx(.subheadline, .medium)).lineLimit(1).fixedSize() }
            }
            .foregroundStyle(enabled ? Kit.ink : Kit.faint)
            .padding(.horizontal, 14)
            .frame(minWidth: 52, minHeight: 44)
            .background(Kit.hover, in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityIdentifier(id)
    }
}

/// Play, a frame back and on, the time, and the whole screen.
private struct StudioTransport: View {
    let model: StudioModel
    let film: StudioFilm
    @Binding var full: Bool
    /// the languages' button, where there is room for it here
    let languages: Binding<Bool>?

    var body: some View {
        HStack(spacing: 0) {
            key("backward.frame.fill", "A frame back", "studio-back") { model.step(-1) }
            key(model.playing ? "pause.fill" : "play.fill", model.playing ? "Stop" : "Play", "studio-play", big: true) { model.toggle() }
            key("forward.frame.fill", "A frame on", "studio-on") { model.step(1) }
            Text("\(Studio.moment(model.now, fps: film.fps)) of \(Studio.length(model.time.total, fps: film.fps))")
                .font(.nx(.callout, .medium)).monospacedDigit().foregroundStyle(Kit.ink).lineLimit(1).minimumScaleFactor(0.7)
                .padding(.leading, 8)
                .accessibilityIdentifier("studio-time")
            Spacer(minLength: 8)
            if let languages { StudioTongueButton(model: model, shown: languages).padding(.trailing, 4) }
            key("arrow.up.left.and.arrow.down.right", "Full screen", "studio-full") { full = true }
        }
    }

    private func key(_ icon: String, _ name: String, _ id: String, big: Bool = false, run: @escaping () -> Void) -> some View {
        Button(action: run) {
            Image(systemName: icon).font(.system(size: big ? 24 : 17, weight: .medium)).foregroundStyle(Kit.ink)
                .frame(width: big ? 56 : 48, height: 48)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(name)
        .accessibilityIdentifier(id)
    }
}

/// The picture: the player, the frame it stands on behind it, and over it the frame at an end being dragged.
struct StudioScreen: View {
    let model: StudioModel
    /// one screen shows the player at a time: this one, or the whole screen's
    let attached: Bool

    var body: some View {
        ZStack {
            Color.black
            if let still = model.still { Image(uiImage: still).resizable().scaledToFit() }
            StudioPlayerLayer(player: attached ? model.player : nil)
            if let peek = model.peek { Image(uiImage: peek).resizable().scaledToFit().background(Color.black) }
        }
    }
}

/// The mark on the picture where a comment points. (Its own view: it follows the film as it plays.)
private struct StudioPin: View {
    let model: StudioModel
    let film: StudioFilm

    var body: some View {
        GeometryReader { g in
            if let at = model.pin?.place(film: film, width: Double(g.size.width), height: Double(g.size.height)) {
                Circle().fill(Theme.accent)
                    .overlay { Circle().strokeBorder(.white, lineWidth: 3) }
                    .frame(width: 24, height: 24)
                    .shadow(color: .black.opacity(0.5), radius: 3)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("What the comment points at")
                    .accessibilityIdentifier("studio-pin")
                    .position(x: CGFloat(at.x), y: CGFloat(at.y))
            }
        }
        .allowsHitTesting(false)
    }
}

private struct StudioPlayerLayer: UIViewRepresentable {
    let player: AVPlayer?

    final class Plate: UIView {
        override static var layerClass: AnyClass { AVPlayerLayer.self }
    }

    func makeUIView(context: Context) -> Plate {
        let v = Plate()
        v.isUserInteractionEnabled = false
        (v.layer as? AVPlayerLayer)?.videoGravity = .resizeAspect
        (v.layer as? AVPlayerLayer)?.player = player
        return v
    }

    func updateUIView(_ v: Plate, context: Context) {
        guard let layer = v.layer as? AVPlayerLayer, layer.player !== player else { return }
        layer.player = player
    }
}

/// The film on the whole screen: a press shows or hides what is over it.
private struct StudioFullScreen: View {
    let model: StudioModel
    let close: () -> Void
    @State private var shown = true

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            StudioScreen(model: model, attached: true)
                .ignoresSafeArea()
                .contentShape(Rectangle())
                .onTapGesture { withAnimation(.easeOut(duration: 0.15)) { shown.toggle() } }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(model.film?.name ?? "Film")
            if let film = model.film { StudioPin(model: model, film: film).ignoresSafeArea() }
            if shown, let film = model.film { over(film) }
        }
        .statusBarHidden(!shown)
        .persistentSystemOverlays(shown ? .automatic : .hidden)
        .environment(\.colorScheme, .dark)
        .background {
            Group {
                Button("Play or stop") { model.toggle() }.keyboardShortcut(.space, modifiers: [])
                Button("Close") { close() }.keyboardShortcut(.escape, modifiers: [])
                Button("A frame back") { model.step(-1) }.keyboardShortcut(.leftArrow, modifiers: [])
                Button("A frame on") { model.step(1) }.keyboardShortcut(.rightArrow, modifiers: [])
            }
            .opacity(0)
            .accessibilityHidden(true)
        }
    }

    private func over(_ film: StudioFilm) -> some View {
        VStack {
            HStack {
                Spacer()
                Button(action: close) {
                    Image(systemName: "xmark").font(.system(size: 17, weight: .semibold)).foregroundStyle(.white)
                        .frame(width: 44, height: 44).background(.black.opacity(0.45), in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close the full screen")
                .accessibilityIdentifier("studio-full-close")
            }
            Spacer()
            HStack(spacing: 14) {
                Button { model.toggle() } label: {
                    Image(systemName: model.playing ? "pause.fill" : "play.fill").font(.system(size: 22, weight: .medium)).foregroundStyle(.white)
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(model.playing ? "Stop" : "Play")
                Slider(value: place, in: 0...Double(max(1, model.time.total - 1)))
                    .tint(.white)
                    .accessibilityLabel("Place in the film")
                    .accessibilityValue(Studio.moment(model.now, fps: film.fps))
                Text("\(Studio.moment(model.now, fps: film.fps)) of \(Studio.length(model.time.total, fps: film.fps))")
                    .font(.nx(.footnote, .medium)).monospacedDigit().foregroundStyle(.white).lineLimit(1).fixedSize()
            }
            .padding(.horizontal, 14).padding(.vertical, 6)
            .background(.black.opacity(0.45), in: RoundedRectangle(cornerRadius: Kit.surfaceRadius, style: .continuous))
        }
        .padding(16)
        .transition(.opacity)
    }

    private var place: Binding<Double> {
        Binding(get: { Double(model.now) }, set: { v in model.scrub(Int(v.rounded())) })
    }
}
