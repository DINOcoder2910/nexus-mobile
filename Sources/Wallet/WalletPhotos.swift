import NexusCore
import PDFKit
import SwiftUI

/// As bright as it goes, and awake, while a barcode is on the screen; put back when it goes or the app leaves.
@MainActor
enum WalletBright {
    private static var holds = 0
    private static var was: (light: CGFloat, still: Bool)?

    static func hold() { holds += 1; up() }
    static func letGo() {
        holds = max(0, holds - 1)
        if holds == 0 { down() }
    }
    static func up() {
        guard holds > 0, was == nil else { return }
        was = (UIScreen.main.brightness, UIApplication.shared.isIdleTimerDisabled)
        UIScreen.main.brightness = 1
        UIApplication.shared.isIdleTimerDisabled = true
    }
    static func down() {
        guard let w = was else { return }
        was = nil
        UIScreen.main.brightness = w.light
        UIApplication.shared.isIdleTimerDisabled = w.still
    }
}

private struct WalletBrightWhile: ViewModifier {
    let on: Bool
    @State private var held = false

    func body(content: Content) -> some View {
        content
            .onAppear { set(on) }
            .onDisappear { set(false) }
            .onChange(of: on) { _, now in set(now) }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.willResignActiveNotification)) { _ in WalletBright.down() }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in WalletBright.up() }
    }
    private func set(_ now: Bool) {
        guard now != held else { return }
        held = now
        if now { WalletBright.hold() } else { WalletBright.letGo() }
    }
}
extension View {
    func walletBright(_ on: Bool) -> some View { modifier(WalletBrightWhile(on: on)) }
}

/// An item's photos as tiles; one opens over everything.
struct WalletPhotoTiles: View {
    let row: WalletRow
    /// the tile that adds one
    var add: (() -> Void)?
    @State private var opened: WalletRow.Photo?
    private var model: WalletModel { .shared }
    private var photos: [WalletRow.Photo] { row.photos.filter { !$0.isFile } }

    var body: some View {
        if !photos.isEmpty || add != nil {
            WalletPart(name: "Photos") {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 130, maximum: 190), spacing: 12)], alignment: .leading, spacing: 12) {
                    ForEach(photos, id: \.field) { p in
                        Button { opened = p } label: { WalletPhotoTile(item: row.id, field: p.field) }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Photo \(place(p))")
                            .accessibilityIdentifier("wallet-photo-\(p.field)")
                    }
                    if let add {
                        Button(action: add) {
                            Image(systemName: "camera").font(.system(size: 20)).foregroundStyle(Kit.muted)
                                .frame(maxWidth: .infinity, minHeight: 112)
                                .background(Kit.hover, in: RoundedRectangle(cornerRadius: Kit.surfaceRadius, style: .continuous))
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Add a photo")
                        .accessibilityIdentifier("wallet-photo-add")
                    }
                }
                .padding(.top, 6)
            }
            .fullScreenCover(item: $opened) { p in WalletPhotoPage(item: row.id, field: p.field) }
        }
    }
    private func place(_ p: WalletRow.Photo) -> Int { (photos.firstIndex(of: p) ?? 0) + 1 }
}
extension WalletRow.Photo: @retroactive Identifiable { public var id: String { field } }

/// Shown in place of a photo while someone may be watching.
private struct WalletCovered: View {
    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: "eye.slash").font(.system(size: 20))
            Text("Covered while the screen is recorded or mirrored").font(.nx(.footnote)).multilineTextAlignment(.center)
        }
        .foregroundStyle(Kit.muted)
        .padding(8)
    }
}

private struct WalletPhotoTile: View {
    let item: String
    let field: String
    private var model: WalletModel { .shared }

    var body: some View {
        Color.clear.frame(height: 112).frame(maxWidth: .infinity)
            .overlay {
                if WalletCover.shared.watched {
                    WalletCovered()
                } else if let p = model.pictures[WalletModel.key(item, field)] {
                    Image(uiImage: p).resizable().scaledToFill().accessibilityHidden(true)
                } else {
                    ProgressView()
                }
            }
            .background(Kit.hover)
            .clipShape(RoundedRectangle(cornerRadius: Kit.surfaceRadius, style: .continuous))
            .contentShape(Rectangle())
            .task(id: field) { await model.loadPicture(item, field) }
    }
}

/// One photo over the whole screen: pinch or double tap to come closer.
private struct WalletPhotoPage: View {
    let item: String
    let field: String
    @Environment(\.dismiss) private var dismiss
    private var model: WalletModel { .shared }
    /// (an item that isn't there any more: the Wallet closed)
    private var there: Bool { model.rows.contains { $0.id == item } }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if WalletCover.shared.watched {
                WalletCovered()
            } else if let p = model.pictures[WalletModel.key(item, field)] {
                WalletZoom(picture: p).ignoresSafeArea()
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Photo")
                    .accessibilityIdentifier("wallet-photo-big")
            } else {
                LoadingNote(what: "Opening the photo", page: true)
            }
        }
        .overlay(alignment: .topTrailing) { WalletCloseButton { dismiss() } }
        .environment(\.colorScheme, .dark)
        .task { await model.loadPicture(item, field) }
        .onChange(of: model.state) { _, now in if now != .open && !there { dismiss() } }
        .onChange(of: there) { _, now in if !now && !model.isOpen { dismiss() } }
        .walletOnScreen()
    }
}
struct WalletCloseButton: View {
    let action: () -> Void
    var body: some View {
        WalletRound(name: "Close", icon: "xmark", id: "wallet-over-close", action: action).keyboardShortcut(.cancelAction).padding(16)
    }
}

/// A photo to pinch or double tap (a receipt's page has it too, Sources/Money/SpendIn.swift).
struct WalletZoom: UIViewRepresentable {
    let picture: UIImage

    func makeCoordinator() -> Side { Side() }
    func makeUIView(context: Context) -> Scroll {
        let s = Scroll()
        s.delegate = context.coordinator
        s.maximumZoomScale = 6
        s.showsHorizontalScrollIndicator = false
        s.showsVerticalScrollIndicator = false
        s.contentInsetAdjustmentBehavior = .never
        s.picture.contentMode = .scaleAspectFit
        s.addSubview(s.picture)
        let twice = UITapGestureRecognizer(target: context.coordinator, action: #selector(Side.twice(_:)))
        twice.numberOfTapsRequired = 2
        s.addGestureRecognizer(twice)
        return s
    }
    func updateUIView(_ s: Scroll, context: Context) { if s.picture.image !== picture { s.picture.image = picture } }

    final class Scroll: UIScrollView {
        let picture = UIImageView()
        private var had = CGSize.zero
        override func layoutSubviews() {
            super.layoutSubviews()
            // (its own size changed, not a scroll: the device was turned)
            guard bounds.size != had else { return }
            had = bounds.size
            zoomScale = 1
            picture.frame = CGRect(origin: .zero, size: bounds.size)
            contentSize = bounds.size
        }
    }
    @MainActor
    final class Side: NSObject, UIScrollViewDelegate {
        func viewForZooming(in s: UIScrollView) -> UIView? { (s as? Scroll)?.picture }
        @objc func twice(_ g: UITapGestureRecognizer) {
            guard let s = g.view as? Scroll else { return }
            if s.zoomScale > 1 { s.setZoomScale(1, animated: true); return }
            let p = g.location(in: s.picture), w = s.bounds.width / 3, h = s.bounds.height / 3
            s.zoom(to: CGRect(x: p.x - w / 2, y: p.y - h / 2, width: w, height: h), animated: true)
        }
    }
}

/// An item's kept files (the airline's PDF): a tap shows one here, as pictures of its pages, and writes it nowhere.
struct WalletFileRows: View {
    let row: WalletRow
    @State private var opened: WalletRow.Photo?

    var body: some View {
        let files = row.photos.filter(\.isFile)
        VStack(spacing: 0) {
            ForEach(files, id: \.field) { f in
                Button { opened = f } label: {
                    HStack(spacing: 14) {
                        WalletTile(icon: "doc")
                        VStack(alignment: .leading, spacing: 3) {
                            Text(f.type == "application/pdf" ? "Its PDF" : f.type == WalletShot.pkpass ? "Its Apple Wallet file" : "Its file").font(.nx(.body, .medium)).foregroundStyle(Kit.ink)
                            Text(ByteCountFormatter.string(fromByteCount: Int64(f.size), countStyle: .file)).font(.nx(.subheadline)).foregroundStyle(Kit.muted)
                        }
                        Spacer(minLength: 8)
                        Image(systemName: "chevron.right").font(.nx(.footnote, .semibold)).foregroundStyle(Kit.faint)
                    }
                    .frame(minHeight: 60)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isButton)
                .accessibilityIdentifier("wallet-file-\(f.field)")
                Rectangle().fill(Kit.line).frame(height: 0.5)
            }
        }
        .fullScreenCover(item: $opened) { f in WalletFilePage(item: row.id, file: f) }
    }
}

private struct WalletFilePage: View {
    let item: String
    let file: WalletRow.Photo
    @Environment(\.dismiss) private var dismiss
    @State private var pages: [UIImage]?
    private var model: WalletModel { .shared }

    var body: some View {
        ZStack {
            Kit.page.ignoresSafeArea()
            if WalletCover.shared.watched {
                WalletCovered()
            } else if let pages {
                if pages.isEmpty {
                    EmptyNote(title: "Kept, but it can't be shown here", detail: "It is safe in the Wallet.", icon: "doc")
                } else {
                    ScrollView([.vertical]) {
                        LazyVStack(spacing: 12) {
                            ForEach(Array(pages.enumerated()), id: \.offset) { i, p in
                                Image(uiImage: p).resizable().scaledToFit().accessibilityLabel("Page \(i + 1)")
                            }
                        }
                        .frame(maxWidth: 900)
                        .padding(.top, 72).padding(.horizontal, 12)
                        .frame(maxWidth: .infinity)
                    }
                    .accessibilityIdentifier("wallet-file-big")
                }
            } else {
                LoadingNote(what: "Opening the file", page: true)
            }
        }
        .overlay(alignment: .topTrailing) { WalletCloseButton { dismiss() } }
        .task {
            guard let d = await model.file(item, file.field) else { pages = []; return }
            let made = await Task.detached(priority: .userInitiated) { Self.drawn(d) }.value
            if !Task.isCancelled { pages = made }
        }
        .onChange(of: model.rows.contains { $0.id == item }) { _, there in if !there && !model.isOpen { pages = nil; dismiss() } }
        .onChange(of: model.state) { _, now in if now != .open && !model.rows.contains(where: { $0.id == item }) { pages = nil; dismiss() } }
        .walletOnScreen()
    }

    /// Pictures, not a PDFView: that one offers Copy and Share, which would carry it out of the Wallet.
    private nonisolated static func drawn(_ d: Data) -> [UIImage] {
        if let pdf = PDFDocument(data: d) {
            return (0..<min(pdf.pageCount, 20)).compactMap { i in
                guard let p = pdf.page(at: i) else { return nil }
                let b = p.bounds(for: .mediaBox)
                guard b.width > 0 else { return nil }
                return p.thumbnail(of: CGSize(width: 1400, height: 1400 * b.height / b.width), for: .mediaBox)
            }
        }
        return UIImage(data: d).map { [$0] } ?? []
    }
}

private struct WalletOnScreen: ViewModifier {
    func body(content: Content) -> some View {
        content.onAppear { WalletCover.shared.appeared() }.onDisappear { WalletCover.shared.disappeared() }
    }
}
extension View {
    /// Every page of the Wallet: it counts as up, so the app switcher's picture is covered and the feedback sheet takes none.
    func walletOnScreen() -> some View { modifier(WalletOnScreen()) }
}
