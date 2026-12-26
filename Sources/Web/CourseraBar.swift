import SwiftUI
import NexusCore

/// Coursera in the Browser (the laptop's browser bar): on a page of a course he has, which item it is, its tick, Next, and the same
/// lecture on YouTube or in the textbook. Nexus knows the page by its address alone (coursera.rs `courseraAt`) and never reads it.
struct CourseraBar: View {
    let model: BrowserModel
    let here: CourseraHere
    /// open an address on this page
    let open: (String) -> Void
    /// open the textbook at a page of its PDF (from 0)
    let book: (CourseraBook, Int) -> Void
    @Environment(NexusStore.self) private var store
    @Environment(\.browserTab) private var browserTab
    @Environment(\.horizontalSizeClass) private var size
    @State private var busy = false

    private var compact: Bool { Device.isPhone || size == .compact }

    var body: some View {
        HStack(spacing: compact ? 4 : 10) {
            if let i = here.item { tick(i) }
            VStack(alignment: .leading, spacing: 1) {
                Text(here.item?.title ?? here.course).font(.nx(.subheadline, .semibold)).foregroundStyle(Kit.ink).lineLimit(1)
                Text(under).font(.nx(.caption)).monospacedDigit().foregroundStyle(Kit.muted).lineLimit(1)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(here.item?.title ?? here.course), \(under)")
            .accessibilityIdentifier("csr-bar-item")
            Spacer(minLength: 4)
            if compact { more } else { elsewhere.buttonStyle(.bordered).controlSize(.small) }
            if let n = here.next {
                Button { open(n.url) } label: {
                    Label(here.item == nil ? "Continue" : "Next", systemImage: "arrow.right").labelStyle(.titleAndIcon)
                }
                .buttonStyle(.bordered).controlSize(.small)
                .accessibilityHint(n.title)
                .accessibilityIdentifier("csr-bar-next")
            }
        }
        .padding(.leading, here.item == nil ? 14 : 4).padding(.trailing, 12)
        .frame(minHeight: 44)
        .background(Kit.rests)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("csr-bar")
    }

    private var under: String {
        guard here.item != nil else { return here.progress.line }
        return compact ? "\(here.progress.done) of \(here.progress.count) done" : [here.module, here.progress.line].compactMap { $0 }.joined(separator: " · ")
    }

    private func tick(_ i: CourseraItem) -> some View {
        Button {
            guard !busy else { return }
            busy = true
            model.stay.setByHand(i.id)
            Task { @MainActor in
                await CourseraCalls.tick(store, ws: here.ws, item: i, done: i.done == nil)
                busy = false
            }
        } label: {
            Image(systemName: i.done == nil ? "circle" : "checkmark.circle.fill").font(.system(size: 20))
                .foregroundStyle(i.done == nil ? Kit.faint : Theme.accent).frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Done: \(i.title)")
        .accessibilityValue(i.done == nil ? "not ticked" : "ticked")
        .accessibilityIdentifier("csr-bar-tick")
    }

    private var bookPage: (book: CourseraBook, page: Int)? {
        guard let b = here.book, let p = here.item?.page else { return nil }
        return (b, p)
    }

    @ViewBuilder
    private var elsewhere: some View {
        if let y = here.item?.youtubeURL {
            Button("YouTube") { beside(y) }.accessibilityIdentifier("csr-bar-yt")
        }
        if let b = bookPage {
            Button("Book p. \(b.book.printed(b.page))") { openBook(b.book, b.page) }.accessibilityIdentifier("csr-bar-page")
        }
    }

    @ViewBuilder
    private var more: some View {
        if here.item?.youtube != nil || bookPage != nil {
            Menu { elsewhere } label: {
                Image(systemName: "ellipsis").foregroundStyle(Kit.muted).frame(width: 40, height: 44).contentShape(Rectangle())
            }
            .accessibilityLabel("On YouTube, in the book")
            .accessibilityIdentifier("csr-bar-more")
        }
    }

    /// The book, or its authors' page while it isn't saved here (CourseraSection.book says why).
    private func openBook(_ b: CourseraBook, _ page: Int) {
        if b.path == nil { beside(b.url) } else { book(b, max(0, page - 1)) }
    }

    /// Another page while this one keeps its place: a tab of its own where there are tabs, else here (Back returns).
    private func beside(_ address: String) {
        guard let u = URL(string: address) else { return }
        if let browserTab {
            NotificationCenter.default.post(name: NavTabs.openWeb, object: nil, userInfo: ["url": u, "from": browserTab, "front": true])
        } else {
            open(address)
        }
    }
}

/// Keeps the page's `coursera` right as its address changes, and ticks a lecture or a reading he leaves for the course's next item
/// after having it in front for most of its minutes (NexusCore CourseraStay), with Undo. On the Browser page always.
struct CourseraWatch: ViewModifier {
    let model: BrowserModel
    /// something covers the page (the book, Reader)
    let covered: Bool
    @Environment(NexusStore.self) private var store
    @Environment(\.scenePhase) private var phase
    @State private var shown = false

    private var front: Bool { shown && phase == .active && !covered && !model.showStart && model.video == nil }
    private static var now: Double { ProcessInfo.processInfo.systemUptime }

    func body(content: Content) -> some View {
        content
            .onAppear { shown = true }
            .onDisappear {
                shown = false
                model.stay.front(false, at: Self.now)
            }
            .onChange(of: front, initial: true) { _, f in model.stay.front(f, at: Self.now) }
            // (and again when the folder is read again: a tick made on the course's page, or on another device)
            .task(id: "\(model.address)|\(store.snapshot.loadedAt)") { await look(model.address, at: Self.now) }
    }

    private func look(_ address: String, at now: Double) async {
        let here = await CourseraCalls.at(address, folder: store.folder)
        guard !Task.isCancelled else { return }
        if model.coursera != here { model.coursera = here }
        guard let left = model.stay.move(to: here, at: now), let i = left.item else { return }
        // (not tied to this task, which the tick's own reload ends)
        Task { @MainActor in
            await CourseraCalls.tick(store, ws: left.ws, item: i, done: true, words: "Ticked “\(i.title)”: you had it open for most of its time",
                                     undone: { model.stay.setByHand(i.id) })
        }
    }
}
