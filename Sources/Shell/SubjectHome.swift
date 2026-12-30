import SwiftUI
import NexusCore

/// A class's Home, its two outside parts (nexus desktop/src/screens/SubjectFeed.tsx and Drive.tsx, "Rethink the subject pages",
/// Dec 9 2026, his pick "A: Class home"): what its teachers sent and its files in his school Drive. Both are read on the G14
/// through the hub, as Mail is (its Gmail cache and WhatsApp lines, its Drive sign-in); a row opens where it lives.

/// "From your teachers": Gmail, school mail and followed WhatsApp lines of the last 30 days that belong to this class.
struct TeachersFeed: View {
    @Environment(NexusStore.self) private var store
    let workstream: Workstream
    /// on a class's new Home: the rows on the page's own tone, the head as the parts beside it
    var calm = false
    @State private var items: [SubjectFeed.Item]?
    @State private var problem: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if items != nil || problem != nil {
                PagePart("From your teachers", page: "class", id: "teachers", count: items.map { $0.isEmpty ? "nothing new" : "\($0.count)" }) {
                    Text("From your teachers").font(.nx(calm ? .headline : .title3, .semibold)).foregroundStyle(Kit.ink)
                } content: {
                if let problem {
                    ProblemNote(what: problem)
                } else if let items, items.isEmpty {
                    Text("Nothing from \(workstream.name)'s teachers or chats in the last 30 days. Mail and WhatsApp chats show here when their subject line or chat name says \(workstream.name), or when the class's people list the teachers' addresses and the class chat.")
                        .font(.nx(.callout)).foregroundStyle(Kit.muted)
                        .accessibilityIdentifier("feed-empty")
                } else if let items {
                    VStack(spacing: 0) {
                        ForEach(Array(items.prefix(6).enumerated()), id: \.element.id) { i, it in
                            if i > 0 { Kit.line.frame(height: 1).padding(.leading, calm ? 30 : 14) }
                            row(it)
                        }
                    }
                    .modifier(FeedSurface(calm: calm))
                }
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("subject-feed")
        .task(id: workstream.id) { await load() }
    }

    private func row(_ it: SubjectFeed.Item) -> some View {
        Button { open(it) } label: {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: it.kind == "whatsapp" ? "bubble.left" : it.kind == "school" ? "building.columns" : "envelope")
                    .foregroundStyle(it.unread ? Theme.accent : Kit.muted).frame(width: 20)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(it.from).font(.nx(.callout, it.unread ? .semibold : .regular)).foregroundStyle(Kit.ink).lineLimit(1)
                        Spacer(minLength: 8)
                        Text(SubjectFeed.ago(it.at, when: it.when)).font(.nx(.caption)).foregroundStyle(Kit.faint)
                    }
                    if it.kind != "whatsapp" && !it.title.isEmpty {
                        Text(it.title).font(.nx(.callout)).foregroundStyle(Kit.ink).lineLimit(1)
                    }
                    Text(it.text).font(.nx(.footnote)).foregroundStyle(Kit.muted).lineLimit(2)
                }
            }
            .padding(.horizontal, calm ? 0 : 14).padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(it.kind != "gmail")
        .accessibilityIdentifier("feed-row")
        .accessibilityValue(it.kind)
    }

    /// Gmail opens in Mail here; school mail and WhatsApp live on the laptop
    private func open(_ it: SubjectFeed.Item) {
        guard it.kind == "gmail" else { return }
        MailService.shared.openNext = it.key
        WindowRouter.shared.link = URL(string: "nexus://mail")
    }

    private func load() async {
        do {
            let v = try await MailService.shared.call("subjectFeed", [("id", .string(workstream.id))])
            items = SubjectFeed.items(v)
            problem = nil
        } catch {
            items = nil
            problem = (error as? MailError)?.words ?? error.localizedDescription
        }
    }
}

/// "In Drive": the class's files in his school Drive (the teachers' slides, his class folder), with why each belongs here; tap
/// opens it in Drive, + makes a task from it or attaches it to an open task.
struct InDrive: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.openURL) private var openURL
    let workstream: Workstream
    /// on a class's new Home (TeachersFeed's)
    var calm = false
    @State private var drive: SubjectFeed.Drive?
    @State private var problem: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let d = drive {
                PagePart("In Drive", page: "class", id: "drive", count: d.connected ? (d.total > d.files.count ? "\(d.files.count) of \(d.total)" : "\(d.files.count)") : "not connected", gap: 8) {
                    HStack(alignment: .firstTextBaseline) {
                        Text("In Drive").font(.nx(calm ? .headline : .title3, .semibold)).foregroundStyle(Kit.ink)
                        if d.connected && d.total > d.files.count {
                            Text("\(d.files.count) of \(d.total)").font(.nx(.subheadline)).foregroundStyle(Kit.muted)
                        }
                        Spacer()
                    }
                } content: {
                if !d.connected {
                    Text("Your school Drive's files for \(workstream.name) can show here: the teachers' slides and your class folder. Connect Google Drive in Nexus on the G14 (Settings › Google Drive) and they come through the hub.")
                        .font(.nx(.callout)).foregroundStyle(Kit.muted)
                        .accessibilityIdentifier("drive-setup")
                } else {
                    if let e = d.error { Text(e).font(.nx(.footnote)).foregroundStyle(Kit.muted) }
                    if !d.folders.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(d.folders) { f in
                                    Button { if let u = URL(string: f.link) { openURL(u) } } label: { Chip(text: f.name, icon: "folder") }
                                        .buttonStyle(.plain)
                                        .accessibilityIdentifier("drive-folder")
                                }
                            }
                        }
                    }
                    if d.files.isEmpty {
                        Text("No files in Drive name \(workstream.name) yet.").font(.nx(.callout)).foregroundStyle(Kit.muted)
                    } else {
                        VStack(spacing: 0) {
                            ForEach(Array(d.files.prefix(8).enumerated()), id: \.element.id) { i, f in
                                if i > 0 { Kit.line.frame(height: 1).padding(.leading, calm ? 30 : 44) }
                                row(f)
                            }
                        }
                        .modifier(FeedSurface(calm: calm))
                    }
                }
                }
            } else if let problem {
                PagePart("In Drive", page: "class", id: "drive", count: "didn’t load") {
                    Text("In Drive").font(.nx(calm ? .headline : .title3, .semibold)).foregroundStyle(Kit.ink)
                } content: { ProblemNote(what: problem) }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("subject-drive")
        .task(id: workstream.id) { await load() }
    }

    private func row(_ f: SubjectFeed.DriveFile) -> some View {
        let open = store.planning.open.filter { $0.shows(in: workstream.id) }.prefix(8)
        let facts = [f.why.isEmpty ? nil : f.why, f.owner.isEmpty ? nil : f.owner, Self.ago(f.modified)].compactMap { $0 }.joined(separator: " · ")
        return HStack(spacing: 10) {
            Button { if let u = URL(string: f.link) { openURL(u) } } label: {
                HStack(spacing: 10) {
                    Image(systemName: SubjectFeed.kindIcon(f.kind)).foregroundStyle(Theme.accent).frame(width: 20)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(f.name).font(.nx(.callout)).foregroundStyle(Kit.ink).lineLimit(1)
                        Text((SubjectFeed.kindWord[f.kind] ?? "File") + (facts.isEmpty ? "" : " · " + facts))
                            .font(.nx(.caption)).foregroundStyle(Kit.muted).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Menu {
                Button { makeTask(f) } label: { Label("Make a task from it", systemImage: "plus") }
                    .accessibilityIdentifier("drive-make-task")
                if !open.isEmpty {
                    Section("Attach to a task") {
                        ForEach(Array(open)) { t in
                            Button(t.title) { attach(f, to: t) }
                                .accessibilityIdentifier("drive-attach")
                        }
                    }
                }
            } label: {
                Image(systemName: "plus.circle").font(.nx(.body)).foregroundStyle(Kit.muted).frame(width: 36, height: 36).contentShape(Rectangle())
            }
            .accessibilityLabel("More")
            .accessibilityIdentifier("drive-more")
        }
        .padding(.leading, calm ? 0 : 14).padding(.trailing, calm ? 0 : 6).padding(.vertical, 8)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("drive-file")
    }

    /// the file as the task's source, with that change's own Undo on the bar
    private func attach(_ f: SubjectFeed.DriveFile, to t: NexusTask) {
        store.setSource(t, url: f.link, label: f.name)
        if var bar = store.toast, bar.change != nil {
            bar.message = "Attached “\(f.name)” to “\(t.title)”"
            store.toast = bar
        }
    }

    private func makeTask(_ f: SubjectFeed.DriveFile) {
        guard let id = store.add(title: "Go through \(f.name)", workstream: workstream.id),
              let t = store.snapshot.tasks[id] else { return }
        // the add's own bar (where it went, Open, Undo) stays, its Undo taking the link with the task
        let added = store.toast
        store.setSource(t, url: f.link, label: f.name)
        if var bar = added, var c = bar.change, let linked = store.toast?.change, linked.file == c.file {
            c.after = linked.after
            bar.change = c
            store.toast = bar
        }
    }

    /// Drive's modifiedTime ("2026-12-10T08:30:00.000Z") as "3 h" / "2 d"
    static func ago(_ iso: String) -> String? {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        guard let d = f.date(from: iso) ?? ISO8601DateFormatter().date(from: iso) else { return nil }
        return SubjectFeed.ago(d.timeIntervalSince1970 * 1000, when: "")
    }

    private func load() async {
        do {
            let v = try await MailService.shared.call("driveFiles", [("id", .string(workstream.id)), ("limit", .number(40))])
            drive = SubjectFeed.drive(v)
            problem = nil
        } catch {
            drive = nil
            problem = (error as? MailError)?.words ?? error.localizedDescription
        }
    }
}

/// The rows' surface on the older pages; a class's Home has none.
private struct FeedSurface: ViewModifier {
    let calm: Bool
    @ViewBuilder
    func body(content: Content) -> some View {
        if calm { content } else { content.kitSurface() }
    }
}
