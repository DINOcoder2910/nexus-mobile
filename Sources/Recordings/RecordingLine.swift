import NexusCore
import SwiftUI
import UIKit

/// An opened recording as one line (Dec 23 2026, the laptop's RecTrack.tsx): its length as who spoke when, with tasks, promises,
/// decisions, dates, moments and pictures pinned where they were heard. It is the page's player: press or drag along it to go
/// there, press a pin to hear it and read its words. Pins a finger couldn't tell apart are one with a count.
struct RecordingLine: View {
    let track: RecTrackData
    let marks: [RecordingTrack.Mark]
    let player: RecPlayer
    /// the subject's colour: the one who talks most
    let tint: Color
    /// the iPhone's, staying at the top: play at the wave's left, the rest in one line under it
    var small = false
    /// it stays at the top while the page scrolls under it
    var stays = false
    /// what to say when there is nothing to play
    var quiet: String
    /// a mark's picture, by its file in the recording's folder
    var folder: URL
    var openPicture: (String) -> Void
    /// shows the words said at a time (nil: there are none)
    var inWords: ((Double) -> Void)?
    /// pins a moment of one of the kinds
    var pin: ((Double, String) -> Void)?

    @State private var picked: [String] = []
    @State private var wide = !Device.isPhone
    @Environment(\.dynamicTypeSize) private var typeSize

    private var side: Bool { wide && !typeSize.isAccessibilitySize }
    private let pinRow: CGFloat = 46
    private var lineHeight: CGFloat { small ? 44 : side ? 56 : 60 }

    var body: some View {
        VStack(alignment: .leading, spacing: small ? 2 : 6) {
            if small {
                HStack(alignment: .bottom, spacing: 12) {
                    if player.has { playButton(44) }
                    line
                }
                if player.has {
                    HStack(spacing: 12) {
                        RecClock(player: player, total: track.total)
                        speed(height: 44)
                        Spacer(minLength: 8)
                        pinHere(words: true)
                    }
                    .frame(height: 40)
                }
                foot
            } else if side {
                HStack(alignment: .bottom, spacing: 18) {
                    if player.has { controls.frame(height: lineHeight) }
                    line
                }
                HStack(alignment: .top, spacing: 12) {
                    foot
                    Spacer(minLength: 0)
                    pinHere(words: true)
                }
            } else {
                line
                if player.has { controls }
                foot
            }
            card
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onGeometryChange(for: Bool.self) { $0.size.width >= 460 } action: { wide = $0 }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("rec-track")
    }

    // MARK: play, time, speed

    private var controls: some View {
        HStack(spacing: 12) {
            playButton(48)
            if side {
                VStack(alignment: .leading, spacing: 0) {
                    RecClock(player: player, total: track.total)
                    speed(height: 30)
                }
                .fixedSize()
            } else {
                RecClock(player: player, total: track.total)
                Spacer(minLength: 8)
                pinHere(words: false)
                speed(height: 44)
            }
        }
    }

    private func playButton(_ size: CGFloat) -> some View {
        Button { player.toggle() } label: {
            Image(systemName: player.playing ? "pause.fill" : "play.fill")
                .font(.system(size: 18, weight: .semibold)).foregroundStyle(Kit.page)
                .frame(width: size, height: size).background(Kit.ink, in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(player.playing ? "Pause" : "Play")
        .accessibilityIdentifier("rec-play")
    }

    @ViewBuilder private func pinHere(words: Bool) -> some View {
        if player.has, let pin { RecPinHere(player: player, words: words, pin: pin) }
    }

    private static func words(_ r: Float) -> String { r == r.rounded() ? "\(Int(r))×" : String(format: "%g×", Double(r)) }

    private func speed(height: CGFloat) -> some View {
        Menu {
            Section("Speed") {
                ForEach(RecPlayer.speeds, id: \.self) { s in
                    Button { player.setRate(s) } label: {
                        if player.rate == s { Label(Self.words(s), systemImage: "checkmark") } else { Text(Self.words(s)) }
                    }
                }
            }
            Button(player.muted ? "Sound on" : "Mute", systemImage: player.muted ? "speaker.wave.2" : "speaker.slash") { player.setMuted(!player.muted) }
        } label: {
            HStack(spacing: 4) {
                Text(Self.words(player.rate) + (player.muted ? " muted" : ""))
                Image(systemName: "chevron.down").font(.system(size: 10, weight: .semibold))
            }
            .font(.nx(.footnote, .medium)).foregroundStyle(Kit.muted)
            .frame(minWidth: 44, minHeight: height, alignment: side || small ? .leading : .trailing)
            .contentShape(Rectangle())
        }
        .accessibilityLabel("Speed \(Self.words(player.rate))")
        .accessibilityIdentifier("rec-speed")
    }

    // MARK: the line

    private var line: some View {
        GeometryReader { g in
            let width = g.size.width
            let top: CGFloat = marks.isEmpty ? 0 : pinRow
            ZStack(alignment: .topLeading) {
                bars.offset(y: top)
                if !marks.isEmpty { pins(width) }
            }
        }
        .frame(height: lineHeight + (marks.isEmpty ? 0 : pinRow))
    }

    private var bars: some View {
        ZStack(alignment: .leading) {
            RecBars(bars: side ? track.wide : track.narrow, colors: colors, tint: tint, ticks: marks.map { $0.at / track.total })
            RecPlayhead(player: player, total: track.total)
            RecLineTouch(player: player, total: track.total, inWords: inWords)
        }
        .frame(height: lineHeight)
    }

    private var colors: [String: Color] {
        Dictionary(track.voices.map { ($0.who, Self.color($0, tint: tint)) }, uniquingKeysWith: { a, _ in a })
    }

    static func color(_ v: RecordingTrack.Voice, tint: Color) -> Color {
        guard let name = v.tint else { return tint }
        return name == "faint" ? Kit.faint : Theme.workstream(name, key: name)
    }

    private func pins(_ width: CGFloat) -> some View {
        let all = RecordingTrack.pins(marks, total: track.total, width: width)
        return ForEach(all) { p in
            let ids = p.marks.map(\.id)
            Button { press(p) } label: { RecPinSign(marks: p.marks, tint: tint, on: picked == ids) }
                .buttonStyle(.plain)
                .accessibilityLabel(p.marks.count == 1 ? Self.said(p.marks[0]) : "\(p.marks.count) things from \(Recordings.clock(p.marks[0].at))")
                .accessibilityIdentifier("rec-mark")
                .position(x: p.x, y: 22)
        }
    }

    private static func said(_ m: RecordingTrack.Mark) -> String {
        "\(m.label) at \(Recordings.clock(m.at))" + (m.text.isEmpty ? "" : ": \(m.text)")
    }

    private func press(_ p: RecordingTrack.Pin) {
        let ids = p.marks.map(\.id)
        if picked == ids { picked = []; return }
        picked = ids
        if let first = p.marks.first { player.seek(first.at) }
    }

    // MARK: under it

    /// (on the iPhone who spoke and "No sound kept" share one line, where they fit)
    @ViewBuilder private var foot: some View {
        if Device.isPhone { FlowRow(spacing: 14) { voices } } else { VStack(alignment: .leading, spacing: 6) { voices } }
    }

    @ViewBuilder
    private var voices: some View {
        if !track.voices.isEmpty {
            FlowRow(spacing: 14) {
                ForEach(track.voices, id: \.who) { v in
                    HStack(spacing: 6) {
                        Circle().fill(Self.color(v, tint: tint)).frame(width: 8, height: 8)
                        Text(v.who + (track.voices.count > 1 ? " \(v.percent)%" : ""))
                    }
                    .font(.nx(.footnote)).foregroundStyle(Kit.muted)
                    .accessibilityElement(children: .combine)
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("rec-voices")
        }
        if !player.has {
            Text(quiet + " · " + Recordings.clock(track.total)).font(.nx(.footnote)).foregroundStyle(Kit.muted)
                .accessibilityIdentifier("rec-quiet")
        }
    }

    /// what the pressed pin is, with the words said there
    @ViewBuilder
    private var card: some View {
        let open = marks.filter { picked.contains($0.id) }.sorted { $0.at < $1.at }
        if !open.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                Divider().overlay(tint.opacity(0.3))
                HStack(alignment: .top, spacing: 0) {
                    if stays && open.count > 1 {
                        // (the line stays at the top there: several things in one pin scroll in their own part, or no page is left under it)
                        ScrollView { cardRows(open) }.frame(height: 236)
                    } else {
                        cardRows(open)
                    }
                    Spacer(minLength: 8)
                    Button { picked = [] } label: {
                        Image(systemName: "xmark").font(.system(size: 13, weight: .semibold)).foregroundStyle(Kit.muted)
                            .frame(width: 44, height: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).accessibilityLabel("Close").accessibilityIdentifier("rec-mark-close")
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("rec-mark-card")
        }
    }

    private func quote(_ m: RecordingTrack.Mark) -> String? {
        guard let i = RecordingTrack.said(at: m.at, starts: track.starts) else { return nil }
        let p = track.ps[i]
        return p.text == m.text ? nil : "“" + (p.who.isEmpty ? "" : p.who + ": ") + p.text + "”"
    }

    private func cardRows(_ open: [RecordingTrack.Mark]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(open) { m in cardRow(m) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func cardRow(_ m: RecordingTrack.Mark) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Button { player.seek(m.at) } label: {
                HStack(spacing: 6) {
                    Image(systemName: RecPinSign.icon(m)).font(.system(size: 13, weight: .medium)).foregroundStyle(RecPinSign.ink(m, tint: tint))
                    Text(m.label).font(.nx(.subheadline, .semibold)).foregroundStyle(Kit.ink)
                    Text(Recordings.clock(m.at)).font(.nx(.footnote)).monospacedDigit().foregroundStyle(Kit.muted)
                }
                .frame(minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(m.label), \(Recordings.clock(m.at))")
            if !m.text.isEmpty { Text(LocalizedStringKey(m.text)).font(.nx(.callout)).foregroundStyle(Kit.ink).lineLimit(4) }
            if let q = quote(m) { Text(q).font(.nx(.footnote)).foregroundStyle(Kit.muted).lineLimit(3) }
            HStack(spacing: 14) {
                if let f = m.picture {
                    Button { openPicture(f) } label: { RecThumb(url: folder.appendingPathComponent(f), width: 84, height: 56) }
                        .buttonStyle(.plain).accessibilityLabel("Open the picture")
                }
                if let inWords {
                    Button("In the words") {
                        if stays { picked = [] } // (the words come up right under the line)
                        inWords(m.at)
                    }
                        .font(.nx(.footnote, .semibold)).foregroundStyle(Theme.accent).buttonStyle(.plain)
                        .frame(minHeight: 44)
                        .accessibilityIdentifier("rec-mark-words")
                }
            }
        }
    }
}

/// A pin: its sign in a small rounded square, or how many it holds; a finger's width to press.
struct RecPinSign: View {
    let marks: [RecordingTrack.Mark]
    let tint: Color
    let on: Bool

    static func icon(_ m: RecordingTrack.Mark) -> String {
        switch m.kind {
        case .task: return "checklist"
        case .wait: return "person.2"
        case .decision: return "flag"
        case .date: return "calendar"
        case .picture: return "photo"
        case .moment: return Recordings.pinIcon(m.moment ?? "")
        }
    }
    @MainActor static func ink(_ m: RecordingTrack.Mark, tint: Color) -> Color {
        switch m.kind {
        case .task: return tint
        case .date: return Theme.soon
        case .moment: return LiveButtons.tint(m.moment ?? "")
        default: return Kit.muted
        }
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 9, style: .continuous)
        let solid = marks.count == 1 && marks[0].kind == .task
        VStack(spacing: 0) {
            sign
                .frame(width: 30, height: 30)
                .foregroundStyle(solid ? Kit.page : marks.count == 1 ? Self.ink(marks[0], tint: tint) : Kit.ink)
                .background(solid ? tint : Kit.page, in: shape)
                .overlay { shape.strokeBorder(on ? Kit.ink : solid ? Color.clear : Kit.line, lineWidth: on ? 2 : 1) }
            Rectangle().fill(on ? Kit.ink : Kit.faint).frame(width: 1, height: 10)
        }
        .frame(width: 44, height: 44, alignment: .bottom)
        .contentShape(Rectangle())
    }

    @ViewBuilder
    private var sign: some View {
        if marks.count == 1 {
            Image(systemName: Self.icon(marks[0])).font(.system(size: 13, weight: .semibold))
        } else {
            Text("\(marks.count)").font(.system(size: 14, weight: .semibold)).monospacedDigit()
        }
    }
}

/// The bars, drawn once: the voice's colour, as tall as what was said there; dots where nothing has been said. A tick at each
/// pinned thing's own time, so a joined pin still shows where its things are.
private struct RecBars: View {
    let bars: [RecordingTrack.Bar]
    let colors: [String: Color]
    let tint: Color
    let ticks: [Double]

    var body: some View {
        Canvas { ctx, size in
            let n = max(1, bars.count)
            let slot = size.width / CGFloat(n)
            let w = max(1.5, slot * 0.5)
            let room = size.height - 10
            for (i, b) in bars.enumerated() {
                let x = (CGFloat(i) + 0.5) * slot
                let quiet = b.who == nil
                let h = quiet ? 2 : max(3, room * b.height)
                let r = CGRect(x: x - w / 2, y: size.height / 2 - h / 2, width: w, height: h)
                let c: Color = quiet ? Kit.faint : (colors[b.who ?? ""] ?? tint)
                ctx.fill(Path(roundedRect: r, cornerRadius: w / 2), with: .color(c))
            }
            for t in ticks {
                let x = min(size.width - 1, max(1, CGFloat(t) * size.width))
                ctx.fill(Path(ellipseIn: CGRect(x: x - 2, y: 0, width: 4, height: 4)), with: .color(Kit.muted))
            }
        }
        .accessibilityHidden(true)
    }
}

/// Where it is playing: what is still to come is paler, with a line at the place.
private struct RecPlayhead: View {
    let player: RecPlayer
    let total: Double
    var body: some View {
        GeometryReader { g in
            if player.now > 0 {
                let x = min(1, player.now / total) * g.size.width
                Rectangle().fill(Kit.page.opacity(0.6)).frame(width: max(0, g.size.width - x)).offset(x: x)
                Capsule().fill(Kit.ink).frame(width: 2.5).offset(x: max(0, min(g.size.width - 2.5, x - 1.25)))
            }
        }
        .allowsHitTesting(false)
    }
}

/// The part of the line a finger and VoiceOver use (its own view: it reads the time as it plays).
private struct RecLineTouch: View {
    let player: RecPlayer
    let total: Double
    var inWords: ((Double) -> Void)?
    var body: some View {
        RecScrub { f in player.drag(f * total) } end: { f, keep in
            if !player.has {
                if let f { inWords?(f * total) }
            } else if let f { player.seek(f * total) } else { player.dragged(keep) }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(player.has ? "Play from" : "The recording")
        .accessibilityValue("\(Recordings.clock(Double(player.second))) of \(Recordings.clock(total))")
        .accessibilityAdjustableAction { way in
            guard player.has else { return }
            player.seek(min(total, max(0, player.now + (way == .increment ? 10 : -10))))
        }
        .accessibilityIdentifier("rec-line")
    }
}

private struct RecClock: View {
    let player: RecPlayer
    let total: Double
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(Recordings.clock(Double(player.second))).font(.nx(.title3, .semibold)).foregroundStyle(Kit.ink)
            Text(Recordings.clock(total)).font(.nx(.footnote)).foregroundStyle(Kit.muted)
        }
        .monospacedDigit()
        .lineLimit(1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(Recordings.clock(Double(player.second))) of \(Recordings.clock(total))")
        .accessibilityIdentifier("rec-time")
    }
}

/// A picture of the recording, small, read once and not at full size.
struct RecThumb: View {
    let url: URL
    let width: CGFloat
    let height: CGFloat
    @State private var image: UIImage?
    var body: some View {
        ZStack {
            Kit.hover
            if let image { Image(uiImage: image).resizable().scaledToFill() }
        }
        .frame(width: width, height: height)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .contentShape(Rectangle())
        .task(id: url) {
            let size = CGSize(width: width * 3, height: height * 3)
            image = await Task.detached(priority: .utility) { () -> UIImage? in
                guard let full = UIImage(contentsOfFile: url.path) else { return nil }
                let k = max(size.width / max(1, full.size.width), size.height / max(1, full.size.height))
                return k >= 1 ? full : full.preparingThumbnail(of: CGSize(width: full.size.width * k, height: full.size.height * k))
            }.value
        }
    }
}

/// A press or a sideways drag along the line. UIKit's own recognizers: up and down still scrolls the page, and the navigation's
/// swipe back waits for this one (iOS 26 goes back from anywhere on a page).
private struct RecScrub: UIViewRepresentable {
    /// a finger moving, at a share of the width
    var move: (Double) -> Void
    /// let go: where it was pressed (a tap), or nil after a drag, with whether to keep it
    var end: (Double?, Bool) -> Void

    init(move: @escaping (Double) -> Void, end: @escaping (Double?, Bool) -> Void) { self.move = move; self.end = end }

    func makeUIView(context: Context) -> Pad {
        let v = Pad()
        v.backgroundColor = .clear
        v.pan.addTarget(context.coordinator, action: #selector(Coord.pan(_:)))
        v.pan.delegate = context.coordinator
        v.addGestureRecognizer(v.pan)
        v.addGestureRecognizer(UITapGestureRecognizer(target: context.coordinator, action: #selector(Coord.tap(_:))))
        return v
    }
    func updateUIView(_ v: Pad, context: Context) { context.coordinator.of = self }
    func makeCoordinator() -> Coord { Coord(self) }

    final class Coord: NSObject, UIGestureRecognizerDelegate {
        var of: RecScrub
        init(_ o: RecScrub) { of = o }
        private func share(_ g: UIGestureRecognizer) -> Double {
            guard let v = g.view, v.bounds.width > 0 else { return 0 }
            return Double(max(0, min(1, g.location(in: v).x / v.bounds.width)))
        }
        @objc func tap(_ g: UITapGestureRecognizer) { of.end(share(g), true) }
        @objc func pan(_ g: UIPanGestureRecognizer) {
            switch g.state {
            case .began, .changed: of.move(share(g))
            case .ended: of.end(nil, true)
            case .cancelled, .failed: of.end(nil, false)
            default: break
            }
        }
        func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool {
            guard let p = g as? UIPanGestureRecognizer else { return true }
            let v = p.velocity(in: p.view)
            return abs(v.x) > abs(v.y)
        }
    }

    final class Pad: UIView {
        let pan = UIPanGestureRecognizer()
        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard window != nil else { return }
            var r: UIResponder? = self
            while let next = r?.next {
                if let nav = next as? UINavigationController {
                    nav.interactivePopGestureRecognizer?.require(toFail: pan)
                    if #available(iOS 26.0, *) { nav.interactiveContentPopGestureRecognizer?.require(toFail: pan) }
                    return
                }
                r = next
            }
        }
    }
}
