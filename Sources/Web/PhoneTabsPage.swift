import SwiftUI
import NexusCore

/// The iPhone Browser's tabs (Dec 29 2026): a card for each with its picture, and the laptop's open tabs on the other side.
struct PhoneTabsPage: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.space) private var space
    @State private var away = AwayTabs()
    /// laptop tabs closed from here: gone at once, until the laptop's own list comes back without them
    @State private var closing: Set<String> = []
    private var tabs: PhoneWebTabs { .shared }
    private var side: CGFloat { space.compact ? 44 : 48 }
    private var laptop: [AwayTabs.Row] { away.rows.filter { $0.from == nil && !closing.contains($0.url) } }

    var body: some View {
        let theirs = laptop
        let other = tabs.laptopSide && !theirs.isEmpty
        VStack(spacing: 0) {
            if !theirs.isEmpty {
                HStack(spacing: 4) {
                    segment("iPhone \(tabs.ids.count)", "iphone", on: !other, id: "browser-phone-tabs") { tabs.laptopSide = false }
                    segment("Laptop \(theirs.count)", "laptopcomputer", on: other, id: "browser-laptop-tabs") { tabs.laptopSide = true }
                }
                .padding(4)
                .background(Kit.rests, in: Capsule())
                .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 8)
                .frame(maxWidth: 500)
            }
            if other { laptopList(theirs) } else { cards }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .safeAreaInset(edge: .bottom, spacing: 0) { foot }
        .background(Kit.page.ignoresSafeArea())
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("browser-tabs-page")
        .swipeBack { tabs.listing = false }
        .task(id: store.snapshot.loadedAt) {
            let next = AwayTabs(laptop: DeviceLinkService.shared.laptop(), sent: [])
            if next.laptop?.tabsAt != away.laptop?.tabsAt { closing = [] }
            away = next
        }
    }

    private func segment(_ words: String, _ icon: String, on: Bool, id: String, pick: @escaping () -> Void) -> some View {
        Button(action: pick) {
            Label(words, systemImage: icon).font(.nx(.callout, on ? .semibold : .regular)).foregroundStyle(on ? Kit.ink : Kit.muted).lineLimit(1)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(on ? Kit.hover : Color.clear, in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier(id)
    }

    // MARK: this iPhone's

    private var cards: some View {
        ScrollViewReader { scroll in
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150, maximum: 240), spacing: 14)], spacing: 14) {
                    ForEach(Array(tabs.tabs.enumerated()), id: \.element.id) { i, t in card(i, t).id(t.id) }
                }
                .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 16)
            }
            .onAppear { scroll.scrollTo(tabs.active) }
        }
    }

    private func card(_ i: Int, _ t: PhoneTabs.Tab) -> some View {
        let front = t.id == tabs.active
        let shape = RoundedRectangle(cornerRadius: Kit.surfaceRadius, style: .continuous)
        return Button { tabs.show(t.id); tabs.listing = false } label: {
            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    sign(t, 18)
                    Text(t.words).font(.nx(.footnote, .medium)).foregroundStyle(Kit.ink).lineLimit(1)
                    Spacer(minLength: 36)
                }
                .padding(.leading, 12).frame(height: 44)
                .background(Kit.rests)
                picture(t)
            }
            .clipShape(shape)
            .overlay { shape.strokeBorder(front ? Theme.accent : Kit.line, lineWidth: front ? 2 : 1) }
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(t.words)
        .accessibilityAddTraits(front ? .isSelected : [])
        .accessibilityIdentifier("browser-tab-\(i)")
        .overlay(alignment: .topTrailing) {
            Button { tabs.close(t.id) } label: {
                Image(systemName: "xmark").font(.nx(.footnote, .semibold)).foregroundStyle(Kit.muted).frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Close \(t.words)").accessibilityIdentifier("browser-tab-\(i)-close")
        }
        .task { if !t.url.isEmpty { await tabs.fetchPicture(t.id) } }
    }

    @ViewBuilder private func sign(_ t: PhoneTabs.Tab, _ size: CGFloat) -> some View {
        if t.url.isEmpty {
            Image(systemName: "square.grid.2x2").font(.nx(size: size * 0.8)).foregroundStyle(Kit.muted).frame(width: size, height: size).accessibilityHidden(true)
        } else { SiteMark(url: t.url, size: size) }
    }

    private func picture(_ t: PhoneTabs.Tab) -> some View {
        Kit.page
            .aspectRatio(0.88, contentMode: .fit)
            .overlay(alignment: .top) {
                if let p = tabs.pictures[t.id], !t.url.isEmpty {
                    Image(uiImage: p).resizable().aspectRatio(contentMode: .fill)
                } else {
                    sign(t, 40).frame(maxHeight: .infinity)
                }
            }
            .clipped()
            .accessibilityHidden(true)
    }

    // MARK: the laptop's

    private func laptopList(_ rows: [AwayTabs.Row]) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Open on your \(away.laptop?.device ?? "laptop")").font(.nx(.footnote, .semibold)).foregroundStyle(Kit.muted)
                    if let at = away.laptop?.tabsAt { Text(DeviceLink.ago(at)).font(.nx(.footnote)).foregroundStyle(Kit.muted) }
                }
                LazyVStack(spacing: 0) {
                    ForEach(Array(rows.enumerated()), id: \.element.url) { i, r in
                        if i > 0 { Kit.line.frame(height: 0.5).padding(.leading, 42) }
                        AwayRow(row: r, id: "browser-laptop-list-\(i)", open: { if let u = URL(string: r.url) { tabs.open(u) } }, close: { closeThere(r.url) })
                    }
                }
                .kitSurface()
            }
            .padding(16)
            .frame(maxWidth: 652).frame(maxWidth: .infinity)
        }
    }

    private func closeThere(_ url: String) {
        closing.insert(url)
        Task { store.toast = .init(message: await DeviceLinkService.shared.closeLaptopTab(url: url)) }
    }

    // MARK: the foot

    private var foot: some View {
        HStack {
            Button { tabs.new(); tabs.listing = false } label: {
                Image(systemName: "plus").font(.nx(.body, .semibold)).foregroundStyle(Kit.ink).frame(width: side, height: side)
                    .glassLayer(Circle(), solid: Kit.rests).contentShape(Circle())
            }
            .accessibilityLabel("New tab").accessibilityIdentifier("browser-new-tab")
            Spacer()
            if tabs.ids.count > 1 && !(tabs.laptopSide && !laptop.isEmpty) {
                Button(action: closeAll) { words("Close all", .regular) }
                    .accessibilityIdentifier("browser-tabs-close-all")
                Spacer()
            }
            Button { tabs.listing = false } label: { words("Done", .semibold) }
                .accessibilityIdentifier("browser-tabs-done")
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 16).padding(.bottom, 4)
        .frame(height: PhoneBrowser.barRoom, alignment: .bottom)
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }
    private func words(_ s: String, _ weight: Font.Weight) -> some View {
        Text(s).font(.nx(.callout, weight)).foregroundStyle(Kit.ink).fixedSize().padding(.horizontal, 20).frame(height: side)
            .glassLayer(Capsule(), solid: Kit.rests).contentShape(Capsule())
    }

    private func closeAll() {
        let was = tabs.closeAll()
        let n = was.tabs.filter { !$0.url.isEmpty }.count
        guard n > 0 else { return }
        store.toast = .init(message: "Closed \(n) tab\(n == 1 ? "" : "s")", action: .init(label: "Undo", testId: "browser-tabs-undo") { tabs.putBack(was) })
    }
}
