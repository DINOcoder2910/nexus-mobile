import NexusCore
import QuickLook
import SwiftUI

/// What a client's people asked for, in the laptop's three groups: what waits for him, what Claude is on, what is done. A row opens in
/// place, one at a time: their words, what Claude changed, why it is stuck.
struct ClientRequestsView: View {
    let client: String
    /// the one to open at first
    let first: String?
    let pushed: Bool
    let go: (ClientPage) -> Void

    @Environment(NexusStore.self) private var store
    @State private var lib = ClientsLibrary.shared
    @State private var requests: ClientRequests?
    @State private var open: String?
    @State private var files = false
    @State private var began = false
    @State private var preview: URL?

    var body: some View {
        ScrollViewReader { proxy in
            List {
                PageHead(title: pushed ? nil : "Requests", sub: about).bareRow()
                if let requests {
                    if requests.isEmpty {
                        EmptyNote(title: "Nothing asked for yet", icon: "tray").bareRow()
                    }
                    ForEach(ClientRequest.Group.allCases, id: \.self) { g in
                        if !requests[g].isEmpty {
                            Section(g.title) {
                                ForEach(requests[g]) { r in row(r).id(r.id) }
                            }
                        }
                    }
                } else {
                    LoadingNote(what: "Reading the requests", rows: 3).bareRow()
                }
            }
            .contentMargins(.bottom, 80, for: .scrollContent)
            .task(id: lib.version) {
                await load()
                guard !began, requests != nil else { return }
                began = true
                if let first, requests?[first] != nil {
                    open = first
                    // once its words have their height
                    try? await Task.sleep(for: .milliseconds(150))
                    withAnimation { proxy.scrollTo(first, anchor: .top) }
                }
            }
        }
        .modifier(ClientBar(pushed: pushed, title: "Requests"))
        .quickLookPreview($preview)
    }

    private var about: String {
        guard let c = lib.list?[client] else { return "" }
        return "What \(c.name) asked for in \(c.appName)"
    }

    private func load() async {
        let data = store.folder
        let c = client
        let got = await Task.detached(priority: .userInitiated) { Clients.requests(of: c, in: data) }.value
        guard !Task.isCancelled else { return }
        requests = got ?? ClientRequests()
    }

    // MARK: a request

    private func row(_ r: ClientRequest) -> some View {
        let on = open == r.id
        return VStack(alignment: .leading, spacing: 14) {
            Button {
                files = false
                withAnimation(.snappy(duration: 0.2)) { open = on ? nil : r.id }
            } label: { head(r, on) }
                .buttonStyle(.plain)
                .accessibilityValue(on ? "Open" : "Closed")
                .accessibilityIdentifier("client-request-\(r.state.rawValue)")
            if on { more(r) }
        }
        .padding(.vertical, 6)
    }

    private func head(_ r: ClientRequest, _ on: Bool) -> some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                Text(r.title).font(.nx(.body, .semibold)).foregroundStyle(Kit.ink)
                if !r.what.isEmpty { Text(r.what).font(.nx(.subheadline)).foregroundStyle(Kit.muted) }
                FlowRow(spacing: 8) {
                    Text(r.status).font(.nx(.footnote, .semibold)).foregroundStyle(r.tone.color)
                    Text(who(r)).font(.nx(.footnote)).foregroundStyle(Kit.muted)
                    if !on, let a = ask(r) {
                        Text(a.onBoard).font(.nx(.footnote)).foregroundStyle(Kit.muted)
                    }
                }
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: 4)
            Image(systemName: "chevron.right").font(.nx(.footnote, .semibold)).foregroundStyle(Kit.faint)
                .rotationEffect(.degrees(on ? 90 : 0)).padding(.top, 4)
        }
        .contentShape(Rectangle())
    }

    /// where everyone votes for it, when he put it on the board
    private func ask(_ r: ClientRequest) -> ClientAsk? { lib.list?[client]?.board?.ask(of: r.id) }

    private func who(_ r: ClientRequest) -> String {
        var parts: [String] = []
        if !r.people.isEmpty { parts.append(ClientWords.names(r.people.map(\.name))) }
        if let d = r.changedDate { parts.append(ClientWords.when(d)) }
        return parts.joined(separator: ", ")
    }

    @ViewBuilder private func more(_ r: ClientRequest) -> some View {
        ForEach(r.words) { w in said(w) }
        if let f = r.fix, f.made || !f.summary.isEmpty { changed(f) }
        if let why = r.why, r.state == .stuck {
            VStack(alignment: .leading, spacing: 4) {
                Label("Why it is stuck", systemImage: "exclamationmark.triangle").font(.nx(.subheadline, .semibold)).foregroundStyle(Theme.soon)
                text(why)
            }
        }
        if let l = laptop(r) { Text(l).font(.nx(.footnote)).foregroundStyle(Kit.muted).accessibilityIdentifier("client-request-laptop") }
        FlowRow(spacing: 8) {
            ForEach(r.people) { p in
                Button { go(.person(client: client, person: p.id)) } label: {
                    // (as above: a Label's icon column here left no room for its words)
                    HStack(spacing: 6) {
                        Image(systemName: "bubble.left").accessibilityHidden(true)
                        Text(r.people.count == 1 ? "Open the chat" : "Open \(p.name)'s chat")
                    }
                }
                .buttonStyle(.kit)
                .accessibilityIdentifier("client-open-chat")
            }
            if let a = ask(r) {
                Button(a.onBoard) { go(.board(client: client, news: false)) }.buttonStyle(KitButtonStyle(kind: .plain))
                    .accessibilityIdentifier("client-request-board")
            }
        }
    }

    private func said(_ w: ClientRequest.Words) -> some View {
        var parts: [String] = []
        if let p = w.place { parts.append(p) }
        if let d = w.date { parts.append(ClientWords.when(d)) }
        if let v = w.version { parts.append("version \(v)") }
        return VStack(alignment: .leading, spacing: 8) {
            FlowRow(spacing: 8) {
                Text(w.name).font(.nx(.subheadline, .semibold)).foregroundStyle(Kit.ink)
                Text(parts.joined(separator: ", ")).font(.nx(.subheadline)).foregroundStyle(Kit.muted)
            }
            if !w.text.isEmpty { text(w.text) }
            ClientFiles(files: w.files, preview: $preview)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .kitSurface(Kit.page)
    }

    private func changed(_ f: ClientRequest.Fix) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            // (a Label in a list takes the wide icon column of a row)
            HStack(spacing: 8) {
                Image(systemName: "sparkles").accessibilityHidden(true)
                Text("What Claude changed")
            }
            .font(.nx(.subheadline, .semibold)).foregroundStyle(Theme.claude)
            text(f.summary.isEmpty ? f.title : f.summary)
            FlowRow(spacing: 12) {
                if !f.checks.isEmpty { Text(f.checks).font(.nx(.footnote)).foregroundStyle(Kit.muted) }
                if !f.files.isEmpty {
                    Button { withAnimation(.snappy(duration: 0.2)) { files.toggle() } } label: {
                        HStack(spacing: 4) {
                            Text(f.files.count == 1 ? "1 file" : "\(f.files.count) files")
                            Image(systemName: "chevron.down").imageScale(.small).rotationEffect(.degrees(files ? 180 : 0))
                        }
                        .font(.nx(.footnote, .medium)).foregroundStyle(Kit.ink).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityValue(files ? "Open" : "Closed")
                    .accessibilityIdentifier("client-request-files")
                }
            }
            if files {
                ForEach(f.files, id: \.self) { p in
                    Text(p).font(.system(.footnote, design: .monospaced)).foregroundStyle(Kit.muted)
                }
            }
            if let last = f.asked.last {
                Text("You asked: \(last)").font(.nx(.footnote)).foregroundStyle(Kit.muted)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func text(_ t: String) -> some View {
        Text(t).font(.nx(.body)).foregroundStyle(Kit.ink).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
    }

    /// what the laptop does next with it, when that waits for him
    private func laptop(_ r: ClientRequest) -> String? {
        guard r.group == .look else { return nil }
        switch r.state {
        case .ready: return "Try it and ship it on your laptop."
        case .stuck: return "Pick it up on your laptop."
        case .asked: return r.needsFix ? "Start it on your laptop." : "Answer from your laptop."
        default: return nil
        }
    }
}

/// The name of a page beside the list, and the line under it.
struct PageHead: View {
    var title: String?
    var sub: String
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            if let title { Text(title).font(.nx(.title2, .semibold)).foregroundStyle(Kit.ink).accessibilityAddTraits(.isHeader) }
            if !sub.isEmpty { Text(sub).font(.nx(.subheadline)).foregroundStyle(Kit.muted) }
        }
        // in line with the sections' names under it, and clear of the list's round corner, which cut the first letter
        .padding(.horizontal, 16).padding(.vertical, 4)
    }
}
