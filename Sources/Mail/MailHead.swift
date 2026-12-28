import NexusCore
import SwiftUI

/// Mail's lists as a menu, where the left column has no room (the iPhone, a narrow window): the button says which list shows. The same
/// lists as MailLists, with Needs you before them.
struct MailListsMenu: View {
    let views: [MailBox.ViewItem]
    /// the list that shows ("" in a search)
    let view: String
    let saved: [MailSearches.Saved]
    let searched: String
    /// the tabs stand beside it and say where he is: its mark is enough
    let short: Bool
    let needsYou: () -> Void
    let go: (String) -> Void
    /// runs a saved search
    let run: (String) -> Void

    @Environment(\.space) private var space
    private var here: MailBox.ViewItem? { views.first { $0.id == view } }

    var body: some View {
        Menu {
            Button(action: needsYou) { Label("Needs you", systemImage: "person.crop.circle.badge.exclamationmark") }
                .accessibilityIdentifier("mail-view-needs")
            let groups = MailBox.groups(views)
            ForEach(groups.indices, id: \.self) { i in
                Section { ForEach(groups[i]) { v in item(v) } }
            }
            if !saved.isEmpty {
                Section("Saved searches") {
                    ForEach(saved) { s in
                        Button { run(s.q) } label: { Label(s.name, systemImage: searched == s.q ? "checkmark" : "bookmark") }
                            .accessibilityIdentifier("mail-saved")
                    }
                }
            }
        } label: { face }
        .buttonStyle(.plain)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .accessibilityLabel("Lists: \(here?.label ?? "Search")")
        .accessibilityIdentifier("mail-views")
    }

    private func item(_ v: MailBox.ViewItem) -> some View {
        Button { go(v.id) } label: {
            Label(v.count > 0 ? "\(v.label)  \(v.count)" : v.label, systemImage: v.id == view ? "checkmark" : v.icon)
        }
        .accessibilityIdentifier("mail-view-\(v.id.replacingOccurrences(of: ":", with: "-"))")
    }

    private var face: some View {
        HStack(spacing: 5) {
            Image(systemName: here?.icon ?? "magnifyingglass").font(.nx(.footnote, .medium))
                .foregroundStyle(here?.duet == true ? Theme.claude : Kit.ink)
            if !short {
                Text(here?.label ?? "Search").font(.nx(.subheadline, .semibold)).foregroundStyle(Kit.ink).lineLimit(1)
                if let n = here?.count, n > 0 { Text("\(n)").font(.nx(.caption, .semibold)).foregroundStyle(Kit.muted) }
            }
            Image(systemName: "chevron.down").font(.nx(.caption2, .semibold)).foregroundStyle(Kit.muted)
        }
        .padding(.horizontal, 10)
        .frame(maxWidth: short ? nil : .infinity, minHeight: space.tap, alignment: .leading)
        .contentShape(Rectangle())
    }
}

/// The Inbox's tabs with their unread counts (the laptop's MailTabs.tsx): as many as fit where they stand, the rest under More. In the
/// bar on the iPad, over the mail on the iPhone.
struct MailTabs: View {
    @Binding var tab: String
    let unread: (String) -> Int

    @Environment(\.space) private var space

    var body: some View {
        ViewThatFits(in: .horizontal) {
            tabs(5)
            tabs(4)
            tabs(3)
            tabs(2)
            tabs(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }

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
        .frame(minHeight: space.tap)
        .background(on ? Kit.selected : Color.clear, in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
        .contentShape(Rectangle())
    }
}

/// The filters in the bar's ⋯ menu: Gmail's search words, a tap each. One that is on is a chip over the mail (MailSearchLine).
struct MailFilterItems: View {
    let searched: String
    let run: (String) -> Void
    let from: () -> Void

    var body: some View {
        Section("Show only") {
            ForEach(MailSearches.filters) { f in
                Button { run(MailSearches.toggle(searched, f.word)) } label: {
                    Label(f.label, systemImage: MailSearches.has(searched, f.word) ? "checkmark" : f.icon)
                }
                .accessibilityIdentifier("mail-chip-\(f.id)")
            }
            Button(action: from) { Label("From…", systemImage: "person") }.accessibilityIdentifier("mail-chip-from")
        }
    }
}

/// Under the head in a search: the filters that are on, each to take off, the other words, and Save search.
struct MailSearchLine: View {
    let searched: String
    let isSaved: Bool
    let run: (String) -> Void
    let save: () -> Void
    @Environment(\.space) private var space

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
                    .frame(minHeight: space.tap).contentShape(Rectangle())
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
            .frame(minHeight: space.tap)
            .background(Kit.selected, in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Take off \(f.label)")
        .accessibilityIdentifier("mail-on-\(f.id)")
    }
}
