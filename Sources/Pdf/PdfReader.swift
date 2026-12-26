import PDFKit
import SwiftUI

/// What fills the PDF's window over its page: its mind map, or its translation beside it (PdfTabView shows it as an overlay).
enum PdfReading: Equatable {
    case mindMap
    case translation(String)
}

/// A PDF to read: scrolls and zooms, no tools. The other half of Show beside, both halves of a translation, the page beside the map.
/// `link`: which half this is of two that go together. `page`: gone to when it changes.
struct PdfReader: UIViewRepresentable {
    let doc: PDFDocument?
    var page: Int = 0
    /// `page` is only where it starts (it follows the PDF beside it otherwise)
    var once = false
    var link: PdfLink?
    var half: PdfLink.Half = .right
    /// changes when the document's pages did (a page came translated)
    var tick: Int = 0
    var id: String = "pdf-reader"

    final class Keeper {
        var page: Int?
        var tick = 0
    }
    func makeCoordinator() -> Keeper { Keeper() }

    func makeUIView(context: Context) -> PDFView {
        let v = PDFView()
        v.displayMode = .singlePageContinuous
        v.displayDirection = .vertical
        v.autoScales = true
        v.backgroundColor = UIColor(Kit.rests)
        v.isInMarkupMode = false
        v.accessibilityIdentifier = id
        return v
    }

    func updateUIView(_ v: PDFView, context: Context) {
        let keeper = context.coordinator
        if v.document !== doc {
            v.document = doc
            v.autoScales = true
            keeper.page = nil
        }
        if keeper.tick != tick {
            keeper.tick = tick
            v.layoutDocumentView()
            link?.again()
        }
        if keeper.page != page, !(once && keeper.page != nil) {
            keeper.page = page
            let to = page
            // after PDFKit has laid the pages out, or it stays at the top
            DispatchQueue.main.async { if let p = v.document?.page(at: to) { v.go(to: p) } }
        }
        link?.set(v, half)
    }

    static func dismantleUIView(_ v: PDFView, coordinator: Keeper) { v.document = nil }
}

/// Two PDF views that scroll and zoom together: the one under his finger leads. `same`: the other goes to the very same place (a
/// translation); otherwise it moves by as much, from where it was (two places of a book).
@MainActor
final class PdfLink {
    enum Half { case left, right }
    let same: Bool
    var on = true { didSet { last = nil } }
    private weak var left: PDFView?
    private weak var right: PDFView?
    private var watching: [Half: NSKeyValueObservation] = [:]
    private var watched: [Half: ObjectIdentifier] = [:]
    private var leader: Half = .left
    private var last: CGPoint?
    private var lastScale: CGFloat?

    init(same: Bool) { self.same = same }

    func set(_ v: PDFView?, _ half: Half) {
        if half == .left { left = v } else { right = v }
        watch(half)
        // PDFKit makes its scroll view with the document, maybe just after this
        DispatchQueue.main.async { [weak self] in self?.watch(half) }
    }

    /// the page the leading half shows, from 0
    var page: Int? {
        guard let v = view(leader), let p = v.currentPage else { return nil }
        return v.document?.index(for: p)
    }

    private func view(_ h: Half) -> PDFView? { h == .left ? left : right }
    private static func scroll(_ v: PDFView?) -> UIScrollView? { v?.subviews.compactMap { $0 as? UIScrollView }.first }

    private func watch(_ h: Half) {
        guard let s = Self.scroll(view(h)), watched[h] != ObjectIdentifier(s) else { return }
        watched[h] = ObjectIdentifier(s)
        watching[h] = s.observe(\.contentOffset, options: [.new]) { [weak self] _, _ in
            MainActor.assumeIsolated { self?.moved(h) }
        }
    }

    private func moved(_ h: Half) {
        guard on, let v = view(h), let s = Self.scroll(v), s.isTracking || s.isDragging || s.isDecelerating || s.isZooming || s.isZoomBouncing else { return }
        if leader != h { leader = h; last = nil; lastScale = nil }
        follow(v, s)
    }

    /// the follower put where the leader is again (its pages changed)
    func again() {
        guard same else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self, self.on, let v = self.view(self.leader), let s = Self.scroll(v) else { return }
            self.follow(v, s)
        }
    }

    private func follow(_ v: PDFView, _ s: UIScrollView) {
        guard let o = view(leader == .left ? .right : .left), let t = Self.scroll(o) else { return }
        let at = s.contentOffset
        if same {
            if abs(o.scaleFactor - v.scaleFactor) > 0.001 { o.scaleFactor = v.scaleFactor }
            put(t, at)
        } else {
            if let was = lastScale, was > 0, abs(v.scaleFactor / was - 1) > 0.001 {
                o.scaleFactor = o.scaleFactor * v.scaleFactor / was
            } else if let was = last {
                put(t, CGPoint(x: t.contentOffset.x + at.x - was.x, y: t.contentOffset.y + at.y - was.y))
            }
        }
        last = at
        lastScale = v.scaleFactor
    }

    private func put(_ t: UIScrollView, _ p: CGPoint) {
        let i = t.adjustedContentInset
        let mx = max(-i.left, t.contentSize.width - t.bounds.width + i.right), my = max(-i.top, t.contentSize.height - t.bounds.height + i.bottom)
        t.contentOffset = CGPoint(x: min(mx, max(-i.left, p.x)), y: min(my, max(-i.top, p.y)))
    }
}

/// The line between two halves, dragged to share the room; `share` is the left one's part.
struct PdfDivider: View {
    @Binding var share: Double
    let whole: CGFloat
    @State private var from: Double?

    var body: some View {
        ZStack {
            Rectangle().fill(Kit.line).frame(width: 1)
            Capsule().fill(Kit.faint).frame(width: 5, height: 44)
        }
        .frame(width: 16)
        .frame(maxHeight: .infinity)
        .background(Kit.rests)
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 1, coordinateSpace: .global)
                .onChanged { g in
                    let start = from ?? share
                    if from == nil { from = start }
                    share = min(0.75, max(0.25, start + Double(g.translation.width / max(1, whole))))
                }
                .onEnded { _ in from = nil }
        )
        .accessibilityElement()
        .accessibilityLabel("Divider between the two halves")
        .accessibilityValue("\(Int(share * 100)) percent left")
        .accessibilityAdjustableAction { d in share = min(0.75, max(0.25, share + (d == .increment ? 0.05 : -0.05))) }
        .accessibilityIdentifier("pdf-divider")
    }
}

/// Show beside (iPad): the second half next to the PDF with the tools. It is for reading; Use the tools here changes the two over.
struct PdfHalf: View {
    let tab: PdfTab
    let other: PdfTab
    let link: PdfLink
    @AppStorage("pdfScrollTogether") private var together = false
    private var pdf: NexusPdf { NexusPdf.shared }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Menu {
                    ForEach(pdf.tabs) { t in
                        Button { tab.besideId = t.id } label: { Text(t.id == tab.id ? "\(t.name) (another place)" : t.name) }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text(other.name).font(.nx(.subheadline)).lineLimit(1)
                        Image(systemName: "chevron.down").font(.nx(.caption2))
                    }
                }
                .accessibilityIdentifier("pdf-half-pick")
                Spacer(minLength: 4)
                Toggle(isOn: $together) { Label("Scroll together", systemImage: "arrow.up.arrow.down") }
                    .toggleStyle(.button)
                    .font(.nx(.footnote))
                    .accessibilityIdentifier("pdf-half-together")
                if other.id != tab.id {
                    Button("Use the tools here") { change() }.font(.nx(.footnote)).accessibilityIdentifier("pdf-half-tools")
                }
                Button { tab.besideId = nil } label: { Image(systemName: "xmark").frame(width: 32, height: 32) }
                    .accessibilityLabel("Close this half")
                    .accessibilityIdentifier("pdf-half-close")
            }
            .padding(.horizontal, 10)
            .frame(minHeight: 38)
            .background(Kit.rests)
            Rectangle().fill(Kit.line).frame(height: 2)
            if other.doc == nil || other.locked {
                Text("Open this PDF once to read it here.").font(.nx(.subheadline)).foregroundStyle(Kit.muted)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                PdfReader(doc: other.doc, page: other.page, once: true, link: link, half: .right, tick: other.revision, id: "pdf-half")
                    .id(other.id)
            }
        }
        .onAppear { link.on = together; lead() }
        .onChange(of: together) { _, on in link.on = on; lead() }
    }

    private func lead() { DispatchQueue.main.async { link.set(tab.view, .left) } }

    /// the tools go to this PDF; both stay where they are on the screen
    private func change() {
        other.besideId = tab.id
        other.besideFirst = !tab.besideFirst
        tab.besideId = nil
        pdf.activeId = other.id
    }
}
