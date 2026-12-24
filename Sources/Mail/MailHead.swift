import NexusCore
import SwiftUI

/// The one small row over Mail's list (Dec 23 2026, the laptop's MailTabs.tsx): which list this is and the way to the others (Needs you,
/// Needs reply, Waiting on them, Starred, his labels, the saved searches), the Inbox's tabs as far as they fit with the rest under More,
/// and Filter. It never wraps and never pushes the mail down.
struct MailHead: View {
    let views: [MailBox.ViewItem]
    /// the list that shows ("" in a search)
    let view: String
    let saved: [MailSearches.Saved]
    let searched: String
    /// the tabs show (the Inbox, once the G14 sorts)
    let tabbed: Bool
    @Binding var tab: String
    let unread: (String) -> Int
    let needsYou: () -> Void
    let go: (String) -> Void
    /// runs a search (a saved one, a filter's words)
    let run: (String) -> Void
    let from: () -> Void

    private var filtering: Bool { MailSearches.filters.contains { MailSearches.has(searched, $0.word) } }

    var body: some View {
        HStack(spacing: 4) {
            lists
            if tabbed {
                ViewThatFits(in: .horizontal) {
                    tabs(5)
                    tabs(4)
                    tabs(3)
                    tabs(2)
                    tabs(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } else { Spacer(minLength: 0) }
            filter
        }
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }

    // MARK: the lists

    private var here: MailBox.ViewItem? { views.first { $0.id == view } }

    private var lists: some View {
        Menu {
            Button(action: needsYou) { Label("Needs you", systemImage: "person.crop.circle.badge.exclamationmark") }
                .accessibilityIdentifier("mail-view-needs")
            Section {
                ForEach(views) { v in
                    Button { go(v.id) } label: {
                        Label(v.count > 0 ? "\(v.label)  \(v.count)" : v.label, systemImage: v.id == view ? "checkmark" : v.icon)
                    }
                    .accessibilityIdentifier("mail-view-\(v.id.replacingOccurrences(of: ":", with: "-"))")
                }
            }
            if !saved.isEmpty {
                Section("Saved searches") {
                    ForEach(saved) { s in
                        Button { run(s.q) } label: { Label(s.name, systemImage: searched == s.q ? "checkmark" : "bookmark") }
                            .accessibilityIdentifier("mail-saved")
                    }
                }
            }
        } label: { listsFace }
        .buttonStyle(.plain)
        .accessibilityLabel("Lists: \(here?.label ?? "Search")")
        .accessibilityIdentifier("mail-views")
    }

    /// in the Inbox the tabs say where he is, so its mark is enough; any other list says its name
    private var listsFace: some View {
        HStack(spacing: 5) {
            Image(systemName: here?.icon ?? "magnifyingglass").font(.system(size: 14, weight: .medium))
                .foregroundStyle(here?.duet == true ? Theme.claude : Kit.ink)
            if !tabbed {
                Text(here?.label ?? "Search").font(.nx(.subheadline, .semibold)).foregroundStyle(Kit.ink).lineLimit(1)
                if let n = here?.count, n > 0 { Text("\(n)").font(.nx(.caption, .semibold)).foregroundStyle(Kit.muted) }
            }
            Image(systemName: "chevron.down").font(.system(size: 10, weight: .semibold)).foregroundStyle(Kit.muted)
        }
        .padding(.horizontal, 10)
        .frame(minHeight: 36)
        .background(Kit.rests, in: Capsule())
        .contentShape(Capsule())
    }

    // MARK: the tabs

    private func tabs(_ count: Int) -> some View {
        let ids = MailNeeds.headTabs(MailBox.tabs.map(\.id), on: tab, unread: unread, count: count)
        let kept = MailBox.tabs.filter { ids.contains($0.id) }
        let rest = MailBox.tabs.filter { !ids.contains($0.id) }
        return HStack(spacing: 2) {
            ForEach(kept) { t in
                Button { withAnimation(Kit.snap) { tab = t.id } } label: { face(t.label, unread(t.id), on: tab == t.id) }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(tab == t.id ? .isSelected : [])
                    .accessibilityIdentifier("mail-tab-\(t.id)")
            }
            if !rest.isEmpty { more(rest) }
        }
    }

    private func more(_ rest: [MailBox.Tab]) -> some View {
        let news = rest.reduce(0) { $0 + unread($1.id) }
        return Menu {
            ForEach(rest) { t in
                let n = unread(t.id)
                Button { withAnimation(Kit.snap) { tab = t.id } } label: { Label(n > 0 ? "\(t.label)  \(n)" : t.label, systemImage: t.icon) }
                    .accessibilityIdentifier("mail-tab-\(t.id)")
            }
        } label: { face("More", news, on: false, menu: true) }
        .buttonStyle(.plain)
        .accessibilityLabel(news > 0 ? "More tabs, \(news) unread" : "More tabs")
        .accessibilityIdentifier("mail-tabs-more")
    }

    private func face(_ label: String, _ n: Int, on: Bool, menu: Bool = false) -> some View {
        HStack(spacing: 4) {
            Text(label).font(.nx(.subheadline, on ? .semibold : .medium)).foregroundStyle(on ? Kit.ink : Kit.muted)
            if n > 0 { Text("\(n)").font(.nx(.caption, .semibold)).foregroundStyle(Theme.accent).monospacedDigit() }
            if menu { Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold)).foregroundStyle(Kit.muted) }
        }
        .lineLimit(1)
        .fixedSize()
        .padding(.horizontal, 9)
        .frame(minHeight: 36)
        .background(on ? Kit.selected : Color.clear, in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
        .contentShape(Rectangle())
    }

    // MARK: Filter

    private var filter: some View {
        Menu {
            ForEach(MailSearches.filters) { f in
                Button { run(MailSearches.toggle(searched, f.word)) } label: {
                    Label(f.label, systemImage: MailSearches.has(searched, f.word) ? "checkmark" : f.icon)
                }
                .accessibilityIdentifier("mail-chip-\(f.id)")
            }
            Divider()
            Button(action: from) { Label("From…", systemImage: "person") }.accessibilityIdentifier("mail-chip-from")
        } label: {
            Image(systemName: "line.3.horizontal.decrease").font(.system(size: 15, weight: .medium))
                .foregroundStyle(filtering ? Theme.accent : Kit.muted)
                .frame(width: 36, height: 36)
                .background(filtering ? Theme.accent.opacity(0.12) : Color.clear, in: Circle())
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(filtering ? "Filter, on" : "Filter")
        .accessibilityIdentifier("mail-filter")
    }
}

/// Under the head in a search: the filters that are on, each to take off, the other words, and Save search.
struct MailSearchLine: View {
    let searched: String
    let isSaved: Bool
    let run: (String) -> Void
    let save: () -> Void

    var body: some View {
        let on = MailSearches.filters.filter { MailSearches.has(searched, $0.word) }
        let words = on.reduce(searched) { MailSearches.toggle($0, $1.word) }.trimmingCharacters(in: .whitespaces)
        HStack(spacing: 8) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(on) { f in off(f) }
                    if !words.isEmpty { (Text("Results for ").foregroundStyle(Kit.muted) + Text(words).foregroundStyle(Kit.ink)).lineLimit(1) }
                }
            }
            Button(action: save) {
                Label(isSaved ? "Saved" : "Save search", systemImage: isSaved ? "bookmark.fill" : "bookmark")
                    .font(.nx(.subheadline, .medium)).lineLimit(1).fixedSize()
                    .frame(minHeight: 32).contentShape(Rectangle())
            }
            .buttonStyle(.plain).foregroundStyle(isSaved ? Theme.accent : Kit.muted)
            .accessibilityIdentifier(isSaved ? "mail-unsave" : "mail-save-search")
        }
        .font(.nx(.subheadline))
    }

    private func off(_ f: MailSearches.Filter) -> some View {
        Button { run(MailSearches.toggle(searched, f.word)) } label: {
            HStack(spacing: 5) {
                Text(f.label).font(.nx(.subheadline, .medium)).lineLimit(1)
                Image(systemName: "xmark").font(.system(size: 9, weight: .bold)).foregroundStyle(Kit.muted)
            }
            .foregroundStyle(Kit.ink)
            .padding(.horizontal, 10)
            .frame(minHeight: 32)
            .background(Kit.selected, in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Take off \(f.label)")
        .accessibilityIdentifier("mail-on-\(f.id)")
    }
}
