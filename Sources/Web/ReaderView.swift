import AVFoundation
import NexusCore
import SwiftUI

/// What Reader shows: a page's words (the page open now, or a Read later copy).
struct ReaderDoc: Identifiable {
    var id: String { url }
    let title: String
    let url: String
    let text: String
    /// the Read later copy it came from (Done reading takes it off)
    var kept: WebLists.Kept?
}

/// Reader on the iPad and iPhone (Dec 14 2026, the laptop's Reader round after Readwise Reader): the page's words alone in a calm
/// column with its pictures, Contents (the page's headings; the part being read is ticked), how far through and the minutes
/// left, opening where he stopped on that page, one Aa menu for the look (size, page, letters, width, kept), and Listen, which
/// reads from the part at the top, marks the part it is reading and keeps it in view, at a speed that is kept.
struct ReaderView: View {
    let doc: ReaderDoc
    var onOpen: (() -> Void)?
    var onDone: (() -> Void)?
    var onClose: () -> Void
    /// (Dec 16 2026) a Read later page: the place a device kept on its bookmark line (0-1), and where a new one goes when he
    /// closes Reader (so the laptop and the start page pick up there too)
    var place: Double? = nil
    var onPlace: ((Double, Int) -> Void)? = nil

    @AppStorage("nexus.reader.size") private var size: Double = 19
    @AppStorage("nexus.reader.theme") private var theme = "page"
    @AppStorage("nexus.reader.serif") private var serif = true
    @AppStorage("nexus.reader.width") private var width = "medium"
    @AppStorage("nexus.reader.rate") private var rate: Double = 1
    @State private var blocks: [ReaderText.Block] = []
    /// the block at the top of the view: the last one whose top edge is above the view's top
    @State private var top = 0
    @State private var atEnd = false
    /// opened where he stopped: the block it opened at, while he is still there (the note sits over the column, since the
    /// jump scrolls the column's own top out of sight)
    @State private var resumedAt: Int?
    @State private var speech = ReaderSpeech()
    /// the iPhone (compact): Listen and the page's buttons go in the bottom bar, where the top bar has no room for them
    @Environment(\.horizontalSizeClass) private var sizeClass

    private static let atKey = "nexus.reader.at"
    private var heads: [ReaderText.Block] { blocks.filter { $0.kind == .heading } }
    private var current: Int? { heads.last(where: { $0.id <= top })?.id }
    private var columnWidth: CGFloat { width == "narrow" ? 560 : width == "wide" ? 820 : 680 }
    private var paper: Color {
        switch theme {
        case "sepia": Color(red: 0.957, green: 0.925, blue: 0.847)
        case "dark": Color(red: 0.106, green: 0.106, blue: 0.114)
        default: Kit.page
        }
    }
    private var ink: Color {
        switch theme {
        case "sepia": Color(red: 0.263, green: 0.204, blue: 0.133)
        case "dark": Color(red: 0.902, green: 0.89, blue: 0.863)
        default: Kit.ink
        }
    }
    private var faint: Color { theme == "page" ? Kit.muted : ink.opacity(0.65) }
    private func font(_ scale: Double = 1, weight: Font.Weight = .regular) -> Font {
        .system(size: size * scale, weight: weight, design: serif ? .serif : .default)
    }

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 14) {
                        Text("\(WebLists.site(doc.url)) · \(ReaderText.minutes(words: ReaderText.words(blocks))) min read")
                            .font(.footnote).foregroundStyle(faint)
                        Text(ReaderText.bareTitle(doc.title.isEmpty ? WebLists.site(doc.url) : doc.title, site: WebLists.site(doc.url)))
                            .font(font(1.45, weight: .semibold)).foregroundStyle(ink)
                            .accessibilityIdentifier("browser-reader")
                            .id(-1)
                        if blocks.isEmpty {
                            Text("No words were kept for this page: open it to read.").font(font()).foregroundStyle(faint)
                        }
                        ForEach(blocks) { b in
                            block(b)
                                .id(b.id)
                                .padding(.horizontal, 6).padding(.vertical, 2)
                                .background(speech.current == b.id ? Color.accentColor.opacity(0.12) : .clear, in: RoundedRectangle(cornerRadius: 6))
                                .onGeometryChange(for: CGFloat.self) { $0.frame(in: .named("reader")).minY } action: { seen(b.id, $0) }
                        }
                        Color.clear.frame(height: 40)
                            .onAppear { atEnd = true }
                            .onDisappear { atEnd = false }
                    }
                    .textSelection(.enabled)
                    .frame(maxWidth: columnWidth, alignment: .leading)
                    .padding(.horizontal, 20).padding(.vertical, 18)
                    .frame(maxWidth: .infinity)
                }
                .coordinateSpace(name: "reader")
                .background(paper)
                .overlay(alignment: .top) {
                    GeometryReader { g in
                        Rectangle().fill(Color.accentColor.opacity(0.75))
                            .frame(width: g.size.width * progress, height: 2)
                    }
                    .frame(height: 2)
                    .allowsHitTesting(false)
                }
                .overlay(alignment: .top) {
                    if let at = resumedAt, abs(top - at) < 3 {
                        Button {
                            resumedAt = nil
                            withAnimation { proxy.scrollTo(-1, anchor: .top) }
                            keep(nil)
                        } label: {
                            (Text("Picked up where you stopped · ").foregroundStyle(faint) + Text("From the start").foregroundStyle(Color.accentColor))
                                .font(.footnote)
                                .padding(.horizontal, 12).padding(.vertical, 6)
                                .background(paper.opacity(0.95), in: Capsule())
                                .shadow(color: .black.opacity(0.08), radius: 6, y: 2)
                        }
                        .buttonStyle(.plain)
                        .padding(.top, 10)
                        .accessibilityIdentifier("reader-resume")
                    }
                }
                .overlay(alignment: .bottomTrailing) {
                    Text(ReaderText.left(blocks, top: top, atEnd: atEnd))
                        .font(.caption.monospacedDigit()).foregroundStyle(faint)
                        .padding(.horizontal, 10).padding(.vertical, 4)
                        .background(paper.opacity(0.9), in: Capsule())
                        .padding(14)
                        .allowsHitTesting(false)
                        .accessibilityIdentifier("reader-left")
                }
                .onAppear { start(proxy) }
                .onDisappear {
                    guard let onPlace else { return }
                    let p = ReaderText.place(blocks, top: top, atEnd: atEnd)
                    if abs(p.read - (place ?? 0)) >= 0.02 { onPlace(p.read, p.left) }
                }
                .onChange(of: speech.current) { _, id in
                    // (the part being read is kept in view, a quarter of the way down)
                    guard let id else { return }
                    withAnimation(.easeOut(duration: 0.25)) { proxy.scrollTo(id, anchor: UnitPoint(x: 0.5, y: 0.25)) }
                }
                .onDisappear { speech.stop() }
                .toolbar { toolbar(proxy) }
                .toolbarBackground(paper, for: .navigationBar)
            }
            .navigationBarTitleDisplayMode(.inline)
        }
        .preferredColorScheme(theme == "dark" ? .dark : nil)
    }

    private var progress: CGFloat {
        let all = max(1, ReaderText.words(blocks)), before = ReaderText.words(blocks.prefix(top))
        return atEnd ? 1 : CGFloat(before) / CGFloat(all)
    }

    @ViewBuilder private func block(_ b: ReaderText.Block) -> some View {
        switch b.kind {
        case .heading:
            Text(b.text).font(font(1.08, weight: .semibold)).foregroundStyle(ink).padding(.top, 10)
        case .item:
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("•").foregroundStyle(faint)
                Text(b.text).font(font()).foregroundStyle(ink).lineSpacing(size * 0.3)
            }
        case .quote:
            Text(b.text).font(font().italic()).foregroundStyle(faint).lineSpacing(size * 0.3)
                .padding(.leading, 14)
                .overlay(alignment: .leading) { Rectangle().fill(Color.accentColor).frame(width: 3) }
        case .picture:
            VStack(spacing: 6) {
                AsyncImage(url: URL(string: b.src ?? "")) { phase in
                    if let img = phase.image { img.resizable().scaledToFit().clipShape(RoundedRectangle(cornerRadius: 8)) }
                    else if phase.error != nil { EmptyView() }
                    else { RoundedRectangle(cornerRadius: 8).fill(faint.opacity(0.12)).frame(height: 140) }
                }
                .frame(maxWidth: .infinity)
                if !b.text.isEmpty { Text(b.text).font(.footnote).foregroundStyle(faint).multilineTextAlignment(.center) }
            }
            .frame(maxWidth: .infinity)
        case .paragraph:
            Text(b.text).font(font()).foregroundStyle(ink).lineSpacing(size * 0.3)
        }
    }

    @ToolbarContentBuilder private func toolbar(_ proxy: ScrollViewProxy) -> some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) { Button(doc.kept == nil ? "Back to the page" : "Close") { onClose() }.accessibilityIdentifier("reader-close") }
        ToolbarItemGroup(placement: .primaryAction) {
            if heads.count >= 2 {
                Menu {
                    ForEach(heads) { h in
                        Button { withAnimation { proxy.scrollTo(h.id, anchor: .top) } } label: {
                            if current == h.id { Label(h.text, systemImage: "checkmark") } else { Text(h.text) }
                        }
                    }
                } label: { Label("Contents", systemImage: "list.bullet") }
                    .accessibilityIdentifier("reader-contents")
            }
            Menu {
                Section("Size") {
                    Button { size = min(30, size + 1.5) } label: { Label("Bigger", systemImage: "textformat.size.larger") }
                    Button { size = max(13, size - 1.5) } label: { Label("Smaller", systemImage: "textformat.size.smaller") }
                }
                Picker("Page", selection: $theme) {
                    Text("Like the app").tag("page"); Text("Sepia").tag("sepia"); Text("Dark").tag("dark")
                }
                .pickerStyle(.inline)
                Picker("Letters", selection: $serif) { Text("Book (serif)").tag(true); Text("Plain").tag(false) }
                .pickerStyle(.inline)
                Picker("Width", selection: $width) { Text("Narrow").tag("narrow"); Text("Medium").tag("medium"); Text("Wide").tag("wide") }
                .pickerStyle(.inline)
            } label: { Label("Look", systemImage: "textformat.size") }
                .accessibilityIdentifier("reader-look")
            if sizeClass != .compact {
                listen
                if let onOpen { Button("Open page") { onOpen() }.accessibilityIdentifier("browser-reader-open") }
            }
        }
        if sizeClass == .compact {
            ToolbarItemGroup(placement: .bottomBar) {
                listen
                Spacer()
                if let onOpen { Button("Open page") { onOpen() }.accessibilityIdentifier("browser-reader-open") }
                if let onDone { Button("Done reading") { onDone() }.accessibilityIdentifier("browser-reader-done") }
            }
        } else if let onDone {
            ToolbarItem(placement: .bottomBar) { Button("Done reading") { onDone() }.accessibilityIdentifier("browser-reader-done") }
        }
    }

    /// Listen, and its speed while it reads
    @ViewBuilder private var listen: some View {
        Button {
            if speech.talking { speech.stop() } else { speech.speak(blocks, from: top, rate: rate) }
        } label: { Label(speech.talking ? "Stop" : "Listen", systemImage: speech.talking ? "stop.fill" : "speaker.wave.2") }
            .accessibilityIdentifier("reader-listen")
        if speech.talking {
            Button("\(rate.formatted())×") {
                let all: [Double] = [1, 1.25, 1.5, 1.75, 2]
                rate = all[((all.firstIndex(of: rate) ?? 0) + 1) % all.count]
                speech.speak(blocks, from: speech.current ?? top, rate: rate)
            }
            .accessibilityIdentifier("reader-rate")
        }
    }

    // MARK: where he stopped (the block at the top of the view, per page, the newest 150)

    private func start(_ proxy: ScrollViewProxy) {
        blocks = ReaderText.blocks(doc.text)
        let here = (UserDefaults.standard.dictionary(forKey: Self.atKey)?[doc.url] as? [String: Any])?["i"] as? Int
        // (no place on this device: as far through as another device kept it)
        let there = place.flatMap { $0 > 0.02 ? ReaderText.block(at: $0, blocks) : nil }
        guard let at = here ?? there, at > 0, at < blocks.count else { return }
        resumedAt = at
        top = at
        DispatchQueue.main.async { proxy.scrollTo(at, anchor: .top) }
    }

    /// A block's top edge moved. Each report alone says where the top is (a block above the line is at or before it, one below
    /// the line is after it), so nothing is kept per block: the lazy column drops blocks it jumped past without telling (Dec 14:
    /// on the iPhone, Contents' jump left the old blocks' edges behind and the top stuck at 0%).
    private func seen(_ id: Int, _ minY: CGFloat) {
        var t = top
        if minY <= 4 { if id > t { t = id } } else if id <= t { t = max(0, id - 1) }
        guard t != top else { return }
        top = t
        keep(t > 0 ? t : nil)
    }

    private func keep(_ i: Int?) {
        var all = UserDefaults.standard.dictionary(forKey: Self.atKey) ?? [:]
        if let i { all[doc.url] = ["i": i, "t": Date().timeIntervalSince1970] } else { all[doc.url] = nil }
        if all.count > 150 {
            let old = all.sorted { (($0.value as? [String: Any])?["t"] as? Double ?? 0) < (($1.value as? [String: Any])?["t"] as? Double ?? 0) }.prefix(all.count - 150)
            for (k, _) in old { all[k] = nil }
        }
        UserDefaults.standard.set(all, forKey: Self.atKey)
    }
}

/// Listen: the column read aloud a block at a time from `from`, the block being read in `current`.
@MainActor @Observable
final class ReaderSpeech: NSObject, AVSpeechSynthesizerDelegate {
    var current: Int?
    var talking = false
    @ObservationIgnored private let synth = AVSpeechSynthesizer()
    @ObservationIgnored private var ids: [ObjectIdentifier: Int] = [:]
    @ObservationIgnored private var last: ObjectIdentifier?

    override init() {
        super.init()
        synth.delegate = self
        synth.usesApplicationAudioSession = true
    }

    func speak(_ blocks: [ReaderText.Block], from: Int, rate: Double) {
        synth.stopSpeaking(at: .immediate)
        ids = [:]
        let todo = blocks.filter { $0.id >= from && $0.kind != .picture }
        guard !todo.isEmpty else { stop(); return }
        Audio.prepareForSpeaking()
        for b in todo {
            let u = AVSpeechUtterance(string: b.text)
            u.voice = Voices.voice(Voices.language(of: b.text))
            u.rate = min(AVSpeechUtteranceMaximumSpeechRate, Voices.rate * Float(rate))
            ids[ObjectIdentifier(u)] = b.id
            last = ObjectIdentifier(u)
            synth.speak(u)
        }
        talking = true
        current = todo.first?.id
    }

    func stop() {
        synth.stopSpeaking(at: .immediate)
        ids = [:]
        talking = false
        current = nil
    }

    nonisolated func speechSynthesizer(_ s: AVSpeechSynthesizer, didStart u: AVSpeechUtterance) {
        let key = ObjectIdentifier(u)
        Task { @MainActor in if let id = self.ids[key] { self.current = id } }
    }

    nonisolated func speechSynthesizer(_ s: AVSpeechSynthesizer, didFinish u: AVSpeechUtterance) {
        let key = ObjectIdentifier(u)
        Task { @MainActor in if key == self.last && self.ids[key] != nil { self.talking = false; self.current = nil } }
    }
}
