import SwiftUI
import UIKit
import NexusCore

/// Money › Brands on the iPad and iPhone, as the laptop's (nexus `desktop/src/income/Brands.tsx`, backend `brands.rs` through
/// SharedBackend, docs/data-format.md "Brands"): a row per brand on Money, and each brand's page: the best way to reach the people
/// who decide, the research by section with the page each line was published on (what the last refresh found marked New, a moved
/// count Changed), the money streams it is part of (link one), the files made for it, what they said (type a line) and its updates.
/// Refresh searches the web, so it runs on the laptop (Money › Brands there); this page shows what it found.
struct BrandsSection: View {
    let brands: [JSONValue]

    private func s(_ x: JSONValue, _ k: String) -> String { x[k]?.string ?? "" }

    var body: some View {
        Section {
            ForEach(Array(brands.enumerated()), id: \.offset) { _, b in
                NavigationLink {
                    BrandPage(slug: s(b, "slug"))
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(s(b, "name")).font(.nx(.body, .semibold))
                            Text(BrandPage.statusWord(s(b, "status"))).font(.nx(.caption)).foregroundStyle(Kit.muted)
                            if let n = b["new"]?.number, n > 0 { Text("\(Int(n)) new").font(.nx(.caption, .semibold)).foregroundStyle(Theme.accent) }
                        }
                        Text(Self.sub(b)).font(.nx(.caption)).foregroundStyle(Kit.muted).lineLimit(2)
                    }
                }
                .accessibilityIdentifier("brand-row-\(s(b, "slug"))")
            }
        } header: { SectionTitle(title: "Brands") } footer: { Text("Each one's research, contacts, the work for it and what they said. Add a brand on the laptop.").font(.nx(.caption)) }
    }

    static func sub(_ b: JSONValue) -> String {
        var parts: [String] = []
        if let best = b["best"]?.array?.first, let label = best["label"]?.string {
            let value = best["value"]?.string ?? ""
            parts.append(value.isEmpty ? "Reach: \(label)" : "Reach: \(label) · \(value)")
        }
        for st in b["streams"]?.array ?? [] { if let t = st["title"]?.string { parts.append(t) } }
        return parts.isEmpty ? "Not researched yet" : parts.joined(separator: " · ")
    }
}

struct BrandPage: View {
    let slug: String
    @Environment(NexusStore.self) private var store
    @Environment(\.openURL) private var openURL
    @State private var v: JSONValue?
    @State private var problem: String?
    @State private var tab = "research"
    @State private var note = ""
    @State private var via = "WhatsApp"
    @State private var onlyNew = false

    private static let secs: [(String, String)] = [("people", "People who decide"), ("contacts", "Contact points they publish"), ("socials", "Socials"),
        ("places", "Outlets and listings"), ("business", "The business"), ("connections", "Connections"), ("ads", "Ads"), ("press", "Press and interviews")]
    private static let statuses: [(String, String)] = [("prospect", "Prospect"), ("pitched", "Pitched"), ("talking", "Talking"), ("client", "Client"), ("past", "Past client"), ("no", "Said no")]

    static func statusWord(_ s: String) -> String { statuses.first { $0.0 == s }?.1 ?? "Prospect" }
    private func s(_ x: JSONValue, _ k: String) -> String { x[k]?.string ?? "" }
    private var items: [JSONValue] { v?["items"]?.array ?? [] }
    private var updates: [JSONValue] { Array((v?["updates"]?.array ?? []).reversed()) }

    var body: some View {
        List {
            if let problem { Section { ProblemNote(what: problem).bareRow() } }
            if let v {
                Section { head(v) }
                Section {
                    Picker("Show", selection: $tab) {
                        Text("Research \(items.count)").tag("research")
                        Text("Work").tag("work")
                        Text("Messages").tag("messages")
                        Text("Updates").tag("updates")
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("brand-tabs")
                }
                if tab == "research" { research }
                if tab == "work" { work(v) }
                if tab == "messages" { messages }
                if tab == "updates" { updateList }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle(v.map { s($0, "name") } ?? "Brand")
        .task(id: store.snapshot.loadedAt) { await load() }
        .refreshable { await load() }
    }

    private func head(_ v: JSONValue) -> some View {
        let checked = s(v, "checked")
        let fresh = Int(v["new"]?.number ?? 0)
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                if !s(v, "site").isEmpty {
                    Button { open(s(v, "site").hasPrefix("http") ? s(v, "site") : "https://\(s(v, "site"))") } label: { Label(s(v, "site"), systemImage: "globe") }.buttonStyle(.borderless).font(.nx(.callout))
                }
                Spacer()
                Menu {
                    ForEach(Self.statuses, id: \.0) { st in
                        Button(st.1) { Task { await run("brandSet", [("brand", .string(slug)), ("status", .string(st.0))]) } }
                    }
                } label: { Text(Self.statusWord(s(v, "status"))).font(.nx(.callout, .semibold)) }
                    .accessibilityIdentifier("brand-status")
            }
            HStack(spacing: 6) {
                Text(checked.isEmpty ? "Not researched yet" : "Researched \(checked)").font(.nx(.caption)).foregroundStyle(Kit.muted)
                if fresh > 0 { Text("\(fresh) new").font(.nx(.caption, .semibold)).foregroundStyle(Theme.accent) }
            }
            .accessibilityIdentifier("brand-checked")
            if !s(v, "summary").isEmpty { Text(s(v, "summary")).font(.nx(.callout)) }
            Text("Refresh runs on the laptop (Money › Brands): it searches the web again and marks what's new here too.").font(.nx(.caption)).foregroundStyle(Kit.muted)
        }
    }

    @ViewBuilder private var research: some View {
        let best = items.filter { $0["best"]?.bool == true }
        if items.isEmpty {
            Section { Text("Nothing found yet. Press Refresh on the laptop's brand page.").font(.nx(.callout)).foregroundStyle(Kit.muted) }
        } else {
            Section {
                if let reach = v?["reach"]?.string, !reach.isEmpty { Text(reach).font(.nx(.callout)).accessibilityIdentifier("brand-reach") }
                ForEach(Array(best.enumerated()), id: \.offset) { _, i in itemRow(i) }
            } header: { SectionTitle(title: "Best way to reach them") }
            if (v?["new"]?.number ?? 0) > 0 {
                Section { Toggle("Only what the last refresh found or changed", isOn: $onlyNew).font(.nx(.callout)) }
            }
            ForEach(Self.secs, id: \.0) { sec in
                let list = itemsIn(sec.0)
                if !list.isEmpty {
                    Section {
                        ForEach(Array(list.enumerated()), id: \.offset) { _, i in itemRow(i) }
                    } header: { SectionTitle(title: "\(sec.1) (\(list.count))") }
                }
            }
        }
    }

    /// a section's items, only the new and changed ones while Only new is on
    private func itemsIn(_ sec: String) -> [JSONValue] {
        var out: [JSONValue] = []
        for i in items where s(i, "sec") == sec {
            let fresh: Bool = i["new"]?.bool == true || i["moved"]?.bool == true
            if !onlyNew || fresh { out.append(i) }
        }
        return out
    }

    private func itemRow(_ i: JSONValue) -> some View {
        let url = s(i, "url").isEmpty ? s(i, "source") : s(i, "url")
        return Button { if !url.isEmpty { open(url) } } label: {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(s(i, "label")).font(.nx(.callout, .semibold)).foregroundStyle(Kit.ink)
                    if i["new"]?.bool == true { Text("New").font(.nx(.caption, .semibold)).foregroundStyle(Theme.accent) }
                    if i["moved"]?.bool == true { Text("Changed").font(.nx(.caption, .semibold)).foregroundStyle(Theme.late) }
                }
                if !s(i, "value").isEmpty { Text(s(i, "value")).font(.nx(.callout)).foregroundStyle(Kit.ink) }
                if !s(i, "count").isEmpty { Text(Self.countLine(i)).font(.nx(.caption)).foregroundStyle(Kit.muted) }
                if !s(i, "note").isEmpty { Text(written: s(i, "note")).font(.nx(.caption)).foregroundStyle(Kit.muted) }
                if !url.isEmpty { Text(Self.host(url)).font(.nx(.caption)).foregroundStyle(Theme.accent) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("brand-item")
    }

    static func countLine(_ i: JSONValue) -> String {
        let count = i["count"]?.string ?? ""
        let was = i["was"]?.string ?? ""
        return i["moved"]?.bool == true && !was.isEmpty ? "\(count) (was \(was))" : count
    }

    static func host(_ u: String) -> String {
        if u.hasPrefix("mailto:") { return "write: \(u.dropFirst(7))" }
        if u.hasPrefix("tel:") { return "call: \(u.dropFirst(4))" }
        var h = u.replacingOccurrences(of: "https://", with: "").replacingOccurrences(of: "http://", with: "")
        if h.hasPrefix("www.") { h = String(h.dropFirst(4)) }
        return h.split(separator: "/").first.map(String.init) ?? h
    }

    @ViewBuilder private func work(_ v: JSONValue) -> some View {
        let linked = v["linked"]?.array ?? []
        let all = v["allStreams"]?.array ?? []
        let ids = Set(linked.map { s($0, "id") })
        let free = all.filter { !ids.contains(s($0, "id")) }
        Section {
            if linked.isEmpty { Text("Not linked to a money stream yet.").font(.nx(.callout)).foregroundStyle(Kit.muted) }
            ForEach(Array(linked.enumerated()), id: \.offset) { _, st in
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(s(st, "title")).font(.nx(.callout, .semibold))
                        Text(written: s(st, "next").isEmpty ? "no next step yet" : "next: \(s(st, "next"))").font(.nx(.caption)).foregroundStyle(Kit.muted)
                    }
                    Spacer()
                    Button("Unlink") { Task { await run("brandSet", [("brand", .string(slug)), ("unlink", .string(s(st, "id")))]) } }.buttonStyle(.borderless).font(.nx(.caption))
                }
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("brand-stream-\(s(st, "id"))")
            }
            if !free.isEmpty {
                Menu {
                    ForEach(Array(free.enumerated()), id: \.offset) { _, st in
                        Button(s(st, "title")) { Task { await run("brandSet", [("brand", .string(slug)), ("link", .string(s(st, "id")))]) } }
                    }
                } label: { Label("Link a money stream", systemImage: "link") }
                    .accessibilityIdentifier("brand-link")
            }
        } header: { SectionTitle(title: "Money streams it's part of") }
        Section {
            let files = v["files"]?.array ?? []
            if files.isEmpty { Text("Ads, photos and drafts for them go in its folder in Money ideas › brands.").font(.nx(.callout)).foregroundStyle(Kit.muted) }
            ForEach(Array(files.enumerated()), id: \.offset) { _, f in fileRow(f) }
        } header: { SectionTitle(title: "Made for them") }
    }

    private func fileRow(_ f: JSONValue) -> some View {
        let name = s(f, "name")
        let url = store.folder.appendingPathComponent(s(f, "path"))
        let isImage = name.lowercased().hasSuffix(".png") || name.lowercased().hasSuffix(".jpg") || name.lowercased().hasSuffix(".jpeg")
        return HStack(spacing: 10) {
            if isImage, let img = UIImage(contentsOfFile: url.path) {
                Image(uiImage: img).resizable().scaledToFill().frame(width: 44, height: 44).clipShape(RoundedRectangle(cornerRadius: 6))
            } else {
                Image(systemName: name.lowercased().hasSuffix(".mp4") ? "film" : "doc").frame(width: 44, height: 44).foregroundStyle(Kit.muted)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(.nx(.callout)).lineLimit(1)
                if !s(f, "group").isEmpty { Text(s(f, "group")).font(.nx(.caption)).foregroundStyle(Kit.muted) }
            }
        }
        .accessibilityIdentifier("brand-file")
    }

    @ViewBuilder private var messages: some View {
        let said = updates.filter { s($0, "from") == "them" }
        Section {
            Picker("Where", selection: $via) {
                ForEach(["WhatsApp", "Instagram", "Call", "Meeting", "Email"], id: \.self) { Text($0).tag($0) }
            }
            TextField("What they said, in a line…", text: $note)
                .onSubmit { Task { await addNote() } }
                .accessibilityIdentifier("brand-note")
            Button("Add") { Task { await addNote() } }.disabled(note.trimmingCharacters(in: .whitespaces).isEmpty).accessibilityIdentifier("brand-note-go")
        } header: { SectionTitle(title: "What they said") } footer: { Text("Their mail is in Mail; the laptop's brand page lists it and can look through WhatsApp for you, never sending.").font(.nx(.caption)) }
        if !said.isEmpty {
            Section {
                ForEach(Array(said.enumerated()), id: \.offset) { _, u in updateRow(u) }
            }
        }
    }

    private var updateList: some View {
        Section {
            if updates.isEmpty { Text("Nothing yet.").font(.nx(.callout)).foregroundStyle(Kit.muted) }
            ForEach(Array(updates.enumerated()), id: \.offset) { _, u in updateRow(u) }
        }
    }

    private func updateRow(_ u: JSONValue) -> some View {
        let kind = s(u, "from") == "them" ? (s(u, "via").isEmpty ? "they said" : "\(s(u, "via")) said") : s(u, "kind")
        return VStack(alignment: .leading, spacing: 2) {
            Text(written: s(u, "text")).font(.nx(.callout))
            Text("\(s(u, "date")) · \(kind)").font(.nx(.caption)).foregroundStyle(Kit.muted)
        }
        .accessibilityIdentifier("brand-update")
    }

    private func open(_ u: String) {
        if let url = URL(string: u) { openURL(url) }
    }

    private func addNote() async {
        let t = note.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        note = ""
        let kind = via == "Call" ? "call" : via == "Meeting" ? "meeting" : "message"
        await run("brandNote", [("brand", .string(slug)), ("text", .string(t)), ("from", .string("them")), ("kind", .string(kind)), ("via", .string(via))])
    }

    private func load() async {
        let folder = store.folder
        let slug = slug
        do {
            v = try await Task.detached(priority: .userInitiated) { try SharedBackend.shared.call("brand", [("brand", .string(slug))], folder: folder) }.value
            problem = nil
        } catch { problem = "Couldn't read this brand: \(error.localizedDescription)" }
    }

    private func run(_ cmd: String, _ args: [(String, JSONValue)]) async {
        guard store.snapshot.readOnlyReason == nil else { problem = "The folder is read-only here, so nothing was written."; return }
        let folder = store.folder
        do {
            _ = try await Task.detached(priority: .userInitiated) { try SharedBackend.shared.call(cmd, args, folder: folder) }.value
            problem = nil
            store.reload()
        } catch { problem = "Couldn't save that: \(error.localizedDescription)" }
        await load()
    }
}
