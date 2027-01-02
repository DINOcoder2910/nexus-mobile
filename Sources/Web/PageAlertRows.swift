import SwiftUI
import NexusCore

/// The Browser library's Page alerts: changed and unseen first, each with what it waits for, the value now and when it was looked at.
struct PageAlertRows: View {
    let query: String
    let open: (String) -> Void
    @Environment(NexusStore.self) private var store
    @State private var opened: PageAlerts.Alert?
    @State private var changing: PageAlertAsk?
    private var model: PageAlertsModel { .shared }

    static func found(_ items: [PageAlerts.Alert], _ query: String) -> [PageAlerts.Alert] {
        query.isEmpty ? items : items.filter { WebHistory.matches(query, [$0.title, $0.url, $0.countsWords, $0.only]) }
    }

    var body: some View {
        let l = Self.found(model.items, query)
        VStack(spacing: 0) {
            ForEach(Array(l.enumerated()), id: \.element.id) { i, a in
                if i > 0 { Kit.line.frame(height: 1).padding(.leading, 52) }
                HStack(spacing: 0) {
                    Button { opened = a } label: { row(a) }.buttonStyle(.plain).accessibilityIdentifier("page-alert-row")
                    Menu { menu(a) } label: {
                        Image(systemName: "ellipsis").font(.nx(.footnote)).foregroundStyle(Kit.faint).frame(width: 44, height: 44).contentShape(Rectangle())
                    }
                    .accessibilityLabel("More for \(a.title)").accessibilityIdentifier("page-alert-menu")
                }
                .contextMenu { menu(a) }
            }
        }
        .kitSurface()
        .sheet(item: $opened) { a in
            PageAlertHistory(alert: a) { opened = nil; open(a.url) }
        }
        .sheet(item: $changing) { PageAlertSheet(ask: $0) }
    }

    @ViewBuilder private func menu(_ a: PageAlerts.Alert) -> some View {
        Button { open(a.url) } label: { Label("Open the page", systemImage: "globe") }
        Button { changing = PageAlertAsk(url: a.url, title: a.title, alert: a) } label: { Label("Change…", systemImage: "slider.horizontal.3") }
            .accessibilityIdentifier("page-alert-change")
        Button { Task { await model.pause(a, store) } } label: { Label(a.on ? "Pause" : "Turn on again", systemImage: a.on ? "pause" : "play") }
            .accessibilityIdentifier("page-alert-pause")
        Button(role: .destructive) { Task { await model.remove(a, store) } } label: { Label("Remove", systemImage: "trash") }
            .accessibilityIdentifier("page-alert-remove")
    }

    private func row(_ a: PageAlerts.Alert) -> some View {
        HStack(alignment: .top, spacing: 12) {
            SiteMark(url: a.url)
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(a.title.isEmpty ? WebLists.site(a.url) : a.title).font(.nx(.subheadline, a.unseen > 0 ? .semibold : .regular)).foregroundStyle(Kit.ink).lineLimit(2)
                    if a.unseen > 0 { Circle().fill(Theme.accent).frame(width: 8, height: 8).accessibilityLabel("New") }
                    // (on the name's line: beside everything it left the words under the name half the iPhone's width)
                    Spacer(minLength: 8)
                    if let now = a.now { Text(now).font(.nx(.footnote, .medium)).foregroundStyle(Kit.ink).multilineTextAlignment(.trailing).frame(maxWidth: 120, alignment: .trailing) }
                }
                if a.unseen > 0, let c = a.newest { Text(c.words).font(.nx(.footnote, .medium)).foregroundStyle(Kit.ink).lineLimit(3) }
                Text("\(WebLists.site(a.url)) · when \(a.countsWords)").font(.nx(.caption)).foregroundStyle(Kit.muted).lineLimit(2)
                TimelineView(.periodic(from: .now, by: 60)) { t in
                    Text(foot(a, t.date)).font(.nx(.caption)).foregroundStyle(a.on && a.error != nil ? Theme.soon : Kit.muted).lineLimit(2)
                }
            }
            .multilineTextAlignment(.leading)
        }
        .padding(.leading, 12).padding(.vertical, 10)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .opacity(a.on ? 1 : 0.7)
    }

    private func foot(_ a: PageAlerts.Alert, _ now: Date) -> String {
        [a.trouble, a.looked(now.timeIntervalSince1970 * 1000)].compactMap { $0 }.joined(separator: " · ")
    }
}

/// An alert's history: each change with what it was and what it is now. Opening it marks its changes seen.
private struct PageAlertHistory: View {
    let alert: PageAlerts.Alert
    let open: () -> Void
    @Environment(NexusStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                SwiftUI.Section {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(alert.title).font(.nx(.title3, .semibold)).foregroundStyle(Kit.ink)
                        Text("When \(alert.countsWords)").font(.nx(.callout)).foregroundStyle(Kit.muted)
                        if !alert.only.isEmpty { Text("Only when: \(alert.only)").font(.nx(.callout)).foregroundStyle(Kit.muted) }
                        if let now = alert.now { Text("Now: \(now)").font(.nx(.callout, .medium)).foregroundStyle(Kit.ink) }
                    }
                    Button(action: open) { Label("Open the page", systemImage: "globe") }.accessibilityIdentifier("page-alert-open")
                }
                SwiftUI.Section("What changed") {
                    if alert.changes.isEmpty {
                        Text("Nothing has changed yet.").font(.nx(.callout)).foregroundStyle(Kit.muted).accessibilityIdentifier("page-alert-no-changes")
                    }
                    ForEach(alert.changes) { change($0) }
                }
            }
            .navigationTitle("Page alert")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() }.accessibilityIdentifier("page-alert-done") } }
        }
        .presentationDetents([.medium, .large])
        .task { await PageAlertsModel.shared.seen(alert, store) }
    }

    private func change(_ c: PageAlerts.Change) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(c.words).font(.nx(.callout, .medium)).foregroundStyle(c.told ? Kit.ink : Kit.muted)
            Text(Date(timeIntervalSince1970: c.at / 1000).formatted(date: .abbreviated, time: .shortened)).font(.nx(.caption)).foregroundStyle(Kit.muted)
            ForEach(Array(c.pairs.enumerated()), id: \.offset) { _, p in
                VStack(alignment: .leading, spacing: 2) {
                    if !p[0].isEmpty { Text("Was: \(p[0])").foregroundStyle(Kit.muted) }
                    if !p[1].isEmpty { Text("Now: \(p[1])").foregroundStyle(Kit.ink) }
                }
                .font(.nx(.footnote))
            }
            if !c.told { Text(c.why.isEmpty ? "Not what you asked for, so you weren't told." : c.why).font(.nx(.caption)).foregroundStyle(Kit.muted) }
            else if c.kind == "error", !c.detail.isEmpty { Text(c.detail).font(.nx(.footnote)).foregroundStyle(Kit.muted) }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("page-alert-history-row")
    }
}
