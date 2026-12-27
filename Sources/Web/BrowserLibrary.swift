import SwiftUI
import NexusCore

/// The Browser's library (Dec 23 2026, the laptop's nexus desktop/src/web/Library.tsx): the pages he was on, his bookmarks, his
/// highlights and what he kept to read later, as one screen with one search box, by day, a site's pages gathered under it. It stands
/// over the new tab, inside the Browser, so the address bar and Undo stay in reach. A page with nothing in it isn't offered; the iPad's
/// Browser keeps no downloads, so there is none for them.
struct BrowserLibrary: View {
    enum Page: String, CaseIterable, Identifiable {
        case history, bookmarks, highlights, later, alerts
        var id: String { rawValue }
        var title: String {
            switch self {
            case .history: return "History"
            case .bookmarks: return "Bookmarks"
            case .highlights: return "Highlights"
            case .later: return "Read later"
            case .alerts: return "Page alerts"
            }
        }
        var icon: String {
            switch self {
            case .history: return "clock"
            case .bookmarks: return "bookmark"
            case .highlights: return "highlighter"
            case .later: return "text.badge.plus"
            case .alerts: return "bell"
            }
        }
    }

    @Environment(NexusStore.self) private var store
    @Environment(\.horizontalSizeClass) private var size
    let page: Page
    /// the ones with something in them
    let pages: [Page]
    let lists: BrowserLists
    let go: (Page) -> Void
    let open: (String) -> Void
    let read: (WebLists.Kept) -> Void
    let close: () -> Void
    @State private var query = ""
    @FocusState private var searching: Bool
    /// sites of a day shown whole ("day|site")
    @State private var whole: Set<String> = []
    private var history: BrowserHistory { .shared }
    /// History as a table (HistoryTable) or by day: this device keeps which
    @State private var table = TableState.of("web-history")
    @State private var kept = HistoryRows()

    var body: some View {
        Group {
            if page == .history && table.asTable { historyTable } else { days }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("browser-library")
    }

    private var days: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 22) {
                head
                content
            }
            .padding(.horizontal, 16).padding(.top, size == .regular ? 24 : 8).padding(.bottom, 24)
            .frame(maxWidth: 752, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
    }

    // MARK: the top

    private var head: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button(action: close) {
                Label("New tab", systemImage: "chevron.left").font(.nx(.subheadline, .medium)).foregroundStyle(Kit.muted)
                    .frame(minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("browser-library-close")
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 12) { title.fixedSize(); Spacer(minLength: 8); howMany.fixedSize() }
                VStack(alignment: .leading, spacing: 2) { title; howMany }
            }
            places
            search
            if page == .history && !history.visits.isEmpty { look }
        }
    }

    private var look: some View {
        KitSwitch(items: [(false, "Days"), (true, "Table")], selection: Binding(get: { table.asTable }, set: { table.asTable = $0 }))
            .fixedSize()
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("browser-history-look")
    }

    private var title: some View {
        Text(page.title).font(.nx(.title, .semibold)).foregroundStyle(Kit.ink)
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("browser-library-title")
    }

    private var howMany: some View {
        Text(countWords).font(.nx(.footnote)).foregroundStyle(Kit.muted)
            .accessibilityIdentifier("browser-library-count")
    }

    private var countWords: String {
        func n(_ c: Int, _ one: String) -> String { "\(c) \(one)\(c == 1 ? "" : "s")" }
        switch page {
        case .history: return "\(n(history.visits.count, "page")), on this \(Device.name) only"
        case .bookmarks: return n(lists.bookmarks.count, "bookmark")
        case .highlights: return n(lists.highlights.count, "highlight")
        case .later: return "\(n(lists.kept.count, "page")), readable offline"
        case .alerts: return n(PageAlertsModel.shared.items.count, "page alert")
        }
    }

    /// the library's pages, the one he is on kept in the row even once it is empty
    private var places: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 2) {
                ForEach(Page.allCases.filter { $0 == page || pages.contains($0) }) { p in
                    Button { query = ""; searching = false; go(p) } label: {
                        Text(p.title).font(.nx(.subheadline, p == page ? .semibold : .regular)).foregroundStyle(p == page ? Kit.ink : Kit.muted)
                            .padding(.horizontal, 12).frame(minHeight: 34)
                            .background(p == page ? Kit.selected : .clear, in: Capsule())
                            .frame(minHeight: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(p == page ? .isSelected : [])
                    .accessibilityIdentifier("browser-library-" + p.rawValue)
                }
            }
        }
    }

    private var search: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(Kit.muted).accessibilityHidden(true)
            TextField("Search \(page.title.lowercased())", text: $query)
                .textFieldStyle(.plain).font(.nx(.body)).autocorrectionDisabled().textInputAutocapitalization(.never).submitLabel(.search)
                .focused($searching)
                .accessibilityIdentifier("browser-library-search")
            if !query.isEmpty {
                Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Kit.faint).frame(width: 44, height: 44).contentShape(Rectangle()) }
                    .buttonStyle(.plain).accessibilityLabel("Clear the search")
            }
        }
        .padding(.leading, 14).padding(.trailing, query.isEmpty ? 14 : 0).frame(minHeight: 46)
        .overlay { RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous).strokeBorder(Kit.line).allowsHitTesting(false) }
    }

    // MARK: the lists

    @ViewBuilder private var content: some View {
        switch page {
        case .history: historyDays
        case .bookmarks: bookmarkFolders
        case .highlights: highlightDays
        case .later: laterDays
        case .alerts: alertRows
        }
    }

    /// nothing to show: nothing kept, or nothing that has the words he typed
    private func nothing(_ words: String) -> some View {
        Text(query.isEmpty ? words : "Nothing here has “\(query)”.").font(.nx(.callout)).foregroundStyle(Kit.muted)
            .frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 8)
            .accessibilityIdentifier("browser-library-nothing")
    }

    private func dayHead(_ label: String, _ count: Int) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(label).font(.nx(.headline, .semibold)).foregroundStyle(Kit.ink)
            Text("\(count)").font(.nx(.footnote)).foregroundStyle(Kit.muted)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    private var hairline: some View { Kit.line.frame(height: 1).padding(.leading, 52) }

    // MARK: History

    /// The pages in the one table (DataTable; the laptop's Table there, Dec 26 2026): its views, filter, order and groups. Search is the
    /// library's own box.
    private var historyTable: some View {
        let views = HistoryTable.views.map { TablePageView(id: $0.id, name: $0.name, look: $0.look, empty: $0.empty) }
        let spec = TableSpec<HistoryTable.Row>(page: "web-history", one: "page", many: "pages", columns: HistoryTable.columns, views: views,
                                               open: { open($0.visit.url) }, ownHead: true)
        let rows = kept.of(history.visits, query)
        return DataTable(spec, rows: rows) {
            // (a row's own corners are round and cut what stands in them: the space keeps the head clear of them)
            SwiftUI.Section { tableHead(rows.isEmpty).padding(.vertical, 18).bareRow() }
        } lead: {
            tableHead(rows.isEmpty)
        } menu: { r in
            visitMenu(r.visit)
        } row: { r in
            visitRow(r.visit, under: false)
        }
    }
    private func tableHead(_ none: Bool) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            head
            if none { nothing("No pages yet. The ones you open here show up, newest first.") }
        }
    }

    @ViewBuilder private var historyDays: some View {
        let found = query.isEmpty ? history.visits : history.visits.filter { WebHistory.matches(query, [$0.title, $0.url]) }
        let days = WebHistory.days(found, today: store.today, at: \.at, key: { WebLists.site($0.url) })
        if days.isEmpty { nothing("Pages you open show here, on this \(Device.name) only.") }
        ForEach(days, id: \.day) { d in
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    dayHead(d.label, d.count)
                    Spacer(minLength: 8)
                    if query.isEmpty {
                        Button { remove(d.groups.flatMap(\.items), "\(d.label) removed from History") } label: {
                            Text("Remove this day").font(.nx(.footnote, .medium)).foregroundStyle(Kit.muted).frame(minHeight: 44).contentShape(Rectangle())
                        }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("browser-history-day-off-\(d.day)")
                    }
                }
                .frame(minHeight: 44)
                VStack(spacing: 0) {
                    ForEach(Array(d.groups.enumerated()), id: \.element.key) { i, g in
                        if i > 0 { hairline }
                        siteRows(g, day: d.day)
                    }
                }
                .kitSurface()
            }
        }
        if query.isEmpty && !history.visits.isEmpty {
            Button { remove(history.visits, "History cleared on this \(Device.name)") } label: {
                Label("Clear all history", systemImage: "trash").font(.nx(.subheadline, .medium)).foregroundStyle(Theme.late)
                    .frame(minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("browser-history-clear")
        }
    }

    /// one page alone is its own row; more of one site stand under its name, four until he asks for the rest
    @ViewBuilder private func siteRows(_ g: WebHistory.Group<WebHistory.Visit>, day: String) -> some View {
        if g.items.count == 1 {
            visitRow(g.items[0], under: false)
        } else {
            let key = "\(day)|\(g.key)"
            let shown = whole.contains(key) ? g.items : Array(g.items.prefix(4))
            HStack(spacing: 12) {
                SiteMark(url: g.items[0].url)
                Text(g.key).font(.nx(.subheadline, .semibold)).foregroundStyle(Kit.ink).lineLimit(1)
                Text("\(g.items.count) pages").font(.nx(.caption)).foregroundStyle(Kit.muted).fixedSize()
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12).padding(.top, 10).padding(.bottom, 2)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("browser-history-site-\(g.key)")
            ForEach(shown) { v in visitRow(v, under: true) }
            if g.items.count > shown.count {
                Button { whole.insert(key) } label: {
                    Text("Show the other \(g.items.count - shown.count)").font(.nx(.footnote, .medium)).foregroundStyle(Kit.muted)
                        .padding(.leading, 52).frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle())
                }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("browser-history-more-\(g.key)")
            }
        }
    }

    /// a page he was on: tap opens it, its ⋯ (and holding it) copies its link or takes it out of the history
    private func visitRow(_ v: WebHistory.Visit, under: Bool) -> some View {
        HStack(spacing: 0) {
            WebRow(url: v.url, title: v.title, end: v.at > 0 ? WebCarry.clock(v.at) : "", under: under) { open(v.url) }
                .accessibilityIdentifier("browser-history-row")
            Menu { visitMenu(v) } label: {
                Image(systemName: "ellipsis").font(.nx(.footnote)).foregroundStyle(Kit.faint).frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .accessibilityLabel("More for \(v.title.isEmpty ? WebLists.site(v.url) : v.title)")
            .accessibilityIdentifier("browser-history-menu")
        }
        .contextMenu { visitMenu(v) }
    }

    @ViewBuilder private func visitMenu(_ v: WebHistory.Visit) -> some View {
        copyLink(v.url)
        Button(role: .destructive) { remove([v], "Removed from History") } label: { Label("Remove from History", systemImage: "xmark") }
            .accessibilityIdentifier("browser-history-off")
    }

    private func copyLink(_ url: String) -> some View {
        Button { UIPasteboard.general.string = WebLists.cleanURL(url); store.toast = .init(message: "Link copied") } label: { Label("Copy link", systemImage: "link") }
    }

    private func remove(_ gone: [WebHistory.Visit], _ words: String) {
        history.remove(gone)
        store.toast = .init(message: words)
        store.toast?.action = NexusStore.ToastAction(label: "Undo", testId: "toast-undo-action") { BrowserHistory.shared.putBack(gone) }
    }

    // MARK: Bookmarks, by folder as he keeps them

    @ViewBuilder private var bookmarkFolders: some View {
        let found = query.isEmpty ? lists.bookmarks : lists.bookmarks.filter { WebHistory.matches(query, [$0.title, $0.url, $0.folder]) }
        let folders = Dictionary(grouping: found, by: { $0.folder.isEmpty ? "Bookmarks" : $0.folder })
        let names = folders.keys.sorted { a, b in a == "Bookmarks" ? b != "Bookmarks" : b == "Bookmarks" ? false : a < b }
        if names.isEmpty { nothing("The star on a page bookmarks it.") }
        ForEach(names, id: \.self) { f in
            let items = folders[f] ?? []
            VStack(alignment: .leading, spacing: 4) {
                dayHead(f, items.count).frame(minHeight: 36, alignment: .leading)
                    .accessibilityIdentifier("browser-folder-\(f)")
                LazyVStack(spacing: 0) {
                    ForEach(Array(items.enumerated()), id: \.element.id) { i, b in
                        if i > 0 { hairline }
                        WebRow(url: b.url, title: b.name, end: store.workstream(b.subject)?.name ?? "") { open(b.url) }
                            .contextMenu { copyLink(b.url) }
                            .accessibilityIdentifier("browser-bookmark-row")
                    }
                }
                .kitSurface()
            }
        }
    }

    // MARK: Highlights, a page's together

    @ViewBuilder private var highlightDays: some View {
        let found = query.isEmpty ? lists.highlights : lists.highlights.filter { WebHistory.matches(query, [$0.title, $0.url, $0.text]) }
        let days = WebHistory.days(found, today: store.today, at: \.at, key: { WebCarry.pageKey($0.url) })
        if days.isEmpty { nothing("What you highlight on a page in the laptop's Browser shows here.") }
        ForEach(days, id: \.highlightsId) { d in
            VStack(alignment: .leading, spacing: 4) {
                dayHead(d.label, d.count).frame(minHeight: 36, alignment: .leading)
                VStack(spacing: 0) {
                    ForEach(Array(d.groups.enumerated()), id: \.element.key) { i, g in
                        if i > 0 { hairline }
                        quotes(g.items)
                    }
                }
                .kitSurface()
            }
        }
    }

    private func quotes(_ items: [WebLists.Highlight]) -> some View {
        let first = items[0]
        return VStack(alignment: .leading, spacing: 0) {
            WebRow(url: first.url, title: first.title, end: store.workstream(first.subject)?.name ?? "") { open(first.url) }
                .contextMenu { copyLink(first.url) }
                .accessibilityIdentifier("browser-highlight-page")
            VStack(alignment: .leading, spacing: 10) {
                ForEach(items) { h in
                    Text(h.text).font(.nx(.subheadline)).foregroundStyle(Kit.ink).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                        .padding(.leading, 12)
                        .overlay(alignment: .leading) { Capsule().fill(Theme.key).frame(width: 3) }
                        .accessibilityIdentifier("browser-highlight")
                }
            }
            .padding(.leading, 52).padding(.trailing, 12).padding(.bottom, 14)
        }
    }

    // MARK: Read later

    @ViewBuilder private var laterDays: some View {
        let found = query.isEmpty ? lists.kept : lists.kept.filter { WebHistory.matches(query, [$0.title, $0.url, $0.text]) }
        let days = WebHistory.days(found, today: store.today, at: \.at, key: \.file)
        if days.isEmpty { nothing("A page's ⋯ › Read later keeps its words here.") }
        ForEach(days, id: \.laterId) { d in
            VStack(alignment: .leading, spacing: 4) {
                dayHead(d.label, d.count).frame(minHeight: 36, alignment: .leading)
                VStack(spacing: 0) {
                    ForEach(Array(d.groups.enumerated()), id: \.element.key) { i, g in
                        if i > 0 { hairline }
                        laterRow(g.items[0])
                    }
                }
                .kitSurface()
            }
        }
    }

    // MARK: Page alerts

    @ViewBuilder private var alertRows: some View {
        if PageAlertRows.found(PageAlertsModel.shared.items, query).isEmpty { nothing("A page's ⋯ › Tell me when this changes… puts it here.") }
        else { PageAlertRows(query: query, open: open) }
    }

    private func laterRow(_ k: WebLists.Kept) -> some View {
        WebRow(url: k.url, title: k.title, end: lists.laterWords(k)) { read(k) }
            .contextMenu {
                Button { open(k.url) } label: { Label("Open the page", systemImage: "globe") }
                copyLink(k.url)
            }
            .accessibilityIdentifier("browser-library-later-row")
    }
}

/// A day's id on its own page of the library: the pages share one lazy list, which kept a page's rows under the next page's name when
/// both had the same day (Highlights' under Read later, Dec 26 2026, BrowserLookPhoneTests)
private extension WebHistory.Day {
    var highlightsId: String { "highlights " + day }
    var laterId: String { "later " + day }
}

/// History's rows for the table, made again only when the pages or the search change.
@MainActor
private final class HistoryRows {
    private var visits: [WebHistory.Visit] = [], query = "", rows: [HistoryTable.Row] = []
    func of(_ v: [WebHistory.Visit], _ q: String) -> [HistoryTable.Row] {
        if v == visits && q == query { return rows }
        (visits, query) = (v, q)
        rows = (q.isEmpty ? v : v.filter { WebHistory.matches(q, [$0.title, $0.url]) }).map { HistoryTable.Row($0) }
        return rows
    }
}
