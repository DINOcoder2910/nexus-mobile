import SwiftUI
import QuickLook
import NexusCore

// The Inbox's sides for what isn't a task yet (the laptop's OtherSides.tsx), and the one with nothing picked (InboxAside.tsx).

/// A date that reached him: when it is, where it came from, and Add it.
struct InboxDateSide: View {
    let i: RadarCard.Item
    let base: InboxSideBase
    /// true adds it, false lets it go
    let settle: (Bool) -> Void
    let link: () -> Void

    @Environment(NexusStore.self) private var store
    @Environment(\.space) private var space

    var body: some View {
        Detail(i.title, id: i.id, onClose: base.close) {
            DetailFacts([
                DetailFact("When", InboxQueue.dateWhen(i.due, time: i.time, today: store.today) + (Days.isIso(i.due) && Days.between(store.today, i.due) > 6 ? ", \(Days.label(i.due))" : "")),
                DetailFact("From", ([i.label] + i.also).filter { !$0.isEmpty }.joined(separator: " + ")),
                DetailFact("Why", i.why),
            ])
            if let u = i.under {
                Label("Goes inside “\(u)” as a step", systemImage: "link").font(.nx(.footnote)).foregroundStyle(Kit.muted)
                    .accessibilityIdentifier("tosort-confirm-under-\(i.id)")
            }
            if let m = i.maybe {
                DetailPart("You may have it already") {
                    Button(action: link) { Label("Link to “\(m)”", systemImage: "link").lineLimit(1).inboxTap(space) }
                        .softButton()
                        .accessibilityIdentifier("tosort-confirm-link-\(i.id)")
                }
            }
            Text("It becomes a task on its day once you add it.").font(.nx(.footnote)).foregroundStyle(Kit.muted)
        } head: {
            InboxAt(words: base.at)
        } foot: {
            InboxFoot(skip: base.skip) {
                Button { settle(true) } label: { Label("Add it", systemImage: "checkmark").inboxTap(space) }
                    .mainButton()
                    .accessibilityIdentifier("inbox-date-add")
            } more: {
                Button { settle(false) } label: {
                    Text("Not a task").font(.nx(.subheadline)).foregroundStyle(Kit.muted)
                        .padding(.horizontal, 6).frame(minHeight: space.tap).contentShape(Rectangle())
                }
                .buttonStyle(.plain).hoverEffect()
                .accessibilityIdentifier("tosort-confirm-dismiss-\(i.id)")
            }
        }
        .background { if base.keys { ZStack { InboxKey(.return) { settle(true) }; InboxKey("s", base.skip) } } }
    }
}

/// A recording Claude prepared: what it found, and Review.
struct InboxRecordingSide: View {
    let r: InboxRecording
    let base: InboxSideBase
    let review: () -> Void

    @Environment(NexusStore.self) private var store
    @Environment(\.space) private var space

    var body: some View {
        Detail(r.title, id: r.path, onClose: base.close) {
            DetailFacts([
                DetailFact("What", r.kind.word),
                DetailFact("When", r.when),
                DetailFact("For", store.workstream(r.subject)?.name),
                DetailFact("Found", r.tasks > 0 ? "\(InboxQueue.plural(r.tasks, "task")) and its notes" : "Its notes"),
            ])
            Text("Nothing is filed until you accept it in Recordings.").font(.nx(.footnote)).foregroundStyle(Kit.muted)
        } head: {
            InboxAt(words: base.at)
        } foot: {
            InboxFoot(skip: base.skip) {
                Button(action: review) { Text("Review").inboxTap(space) }
                    .mainButton()
                    .accessibilityIdentifier("inbox-rec-review")
            } more: { EmptyView() }
        }
        .background { if base.keys { ZStack { InboxKey(.return, review); InboxKey("s", base.skip) } } }
    }
}

/// A new file in Drop: a look at it, and what to do with it.
struct InboxFileSide: View {
    let i: DropRow
    let base: InboxSideBase
    let acts: DropActs
    /// the new files stay in Drop and leave the Inbox
    let leave: () -> Void
    let openDrop: () -> Void

    @Environment(NexusStore.self) private var store
    @Environment(\.space) private var space
    @State private var preview: URL?
    @State private var asking = false
    @State private var words = ""

    var body: some View {
        Detail(i.entry.display, id: i.rel, onClose: base.close) {
            Text(facts).font(.nx(.footnote)).foregroundStyle(Kit.muted)
            Button(action: open) { DropPic(row: i, size: 160) }
                .buttonStyle(.plain)
                .accessibilityLabel("Open it")
            DetailPart("What to do with it") {
                FlowRow(spacing: 8) {
                    Menu { DropPlaces(row: i, acts: acts) } label: { Label("Keep it in a folder", systemImage: "folder").inboxTap(space) }
                        .softButton()
                        .accessibilityIdentifier("tosort-drop-keep")
                    if !i.isFolder {
                        Button { words = (i.name as NSString).deletingPathExtension; asking = true } label: { Label("Make a task", systemImage: "checklist").inboxTap(space) }
                            .softButton()
                            .accessibilityIdentifier("tosort-drop-task")
                    }
                    Button(action: openDrop) { Label("Open Drop", systemImage: "tray.and.arrow.down").inboxTap(space) }
                        .softButton()
                        .accessibilityIdentifier("tosort-drop-place")
                }
                .disabled(store.snapshot.readOnlyReason != nil)
            }
        } head: {
            InboxAt(words: base.at)
        } foot: {
            InboxFoot(skip: base.skip) {
                Button(action: open) { Text("Open").inboxTap(space) }
                    .mainButton()
                    .accessibilityIdentifier("tosort-drop-open")
            } more: {
                Button(action: leave) {
                    Text("Leave in Drop").font(.nx(.subheadline)).foregroundStyle(Kit.muted)
                        .padding(.horizontal, 6).frame(minHeight: space.tap).contentShape(Rectangle())
                }
                .buttonStyle(.plain).hoverEffect()
                .accessibilityIdentifier("tosort-drop-leave")
            }
        }
        .background { if base.keys && !asking && preview == nil { ZStack { InboxKey(.return, open); InboxKey("s", base.skip) } } }
        .quickLookPreview($preview)
        .alert("Make a task from this file", isPresented: $asking) {
            TextField("What to do", text: $words)
            Button("Make the task") { acts.makeTask(i, words) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Type it as you would in capture: \"by fri\" gives it a deadline. The file moves out of Drop, beside the task, and the task links it.")
        }
    }

    private var facts: String {
        var parts = ["\(i.who), \(DropRowView.ago(i.at))"]
        if let s = i.entry.size { parts.append(ByteCountFormatter.string(fromByteCount: s, countStyle: .file)) }
        return parts.joined(separator: ", ")
    }

    private func open() {
        if i.isBoard { store.openBoard = .init(path: i.rel) } else if i.isFolder { openDrop() } else { preview = i.url }
    }
}

/// Everything here has been gone through: what was skipped waits for another look.
struct InboxThrough: View {
    let skipped: Int
    let again: () -> Void
    @Environment(\.space) private var space

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(skipped > 0 ? "That's all for now" : "All sorted").font(.nx(.headline, .semibold)).foregroundStyle(Kit.ink)
            Text(skipped > 0 ? "You skipped \(InboxQueue.plural(skipped, "thing"))." : "What is left here is on today already.")
                .font(.nx(.subheadline)).foregroundStyle(Kit.muted)
            if skipped > 0 {
                Button(action: again) { Text("Go through the skipped ones").inboxTap(space) }
                    .softButton()
                    .accessibilityIdentifier("inbox-one-again")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("inbox-one-end")
    }
}

/// Nothing picked: where the tasks are heading (one press files them all there), the ones waiting longest, how many were sorted today.
struct InboxAside: View {
    let rows: [InboxTask]
    let sorted: Int
    let through: InboxThrough?
    let pick: (String) -> Void

    @Environment(NexusStore.self) private var store
    @Environment(\.space) private var space

    var body: some View {
        let heading = self.heading, unplaced = rows.filter { $0.guess == nil }.count
        let oldest = rows.filter { ($0.row.age ?? 0) > 0 }.sorted { ($0.row.age ?? 0) > ($1.row.age ?? 0) }.prefix(4)
        ScrollView {
            VStack(alignment: .leading, spacing: space.partGap) {
                through
                if !heading.isEmpty {
                    DetailPart("Where they're heading") {
                        ForEach(heading, id: \.place.id) { h in
                            HStack(spacing: 10) {
                                SubjectDot(color: store.color(workstream: h.place.id), size: 8)
                                Text(h.place.name).lineLimit(1)
                                Text("\(h.tasks.count)").foregroundStyle(Kit.muted).monospacedDigit()
                                Spacer(minLength: 6)
                                Button { InboxDo.file(h.tasks, in: h.place, store) } label: { Text(h.tasks.count == 1 ? "File it" : "File all").inboxTap(space) }
                                    .softButton()
                                    .disabled(store.snapshot.readOnlyReason != nil)
                                    .accessibilityIdentifier("inbox-aside-file-\(h.place.id)")
                            }
                            .frame(minHeight: space.tap)
                        }
                        if unplaced > 0 { Text("\(InboxQueue.plural(unplaced, "task")) with no guess.").font(.nx(.footnote)).foregroundStyle(Kit.muted) }
                    }
                }
                if !oldest.isEmpty {
                    DetailPart("Waiting longest") {
                        ForEach(oldest) { t in
                            Button { pick(t.id) } label: {
                                HStack(spacing: 10) {
                                    Text(InboxQueue.split(t.task.text).main).lineLimit(1)
                                    Spacer(minLength: 6)
                                    Text(InboxQueue.plural(t.row.age ?? 0, "day")).foregroundStyle(Kit.muted).monospacedDigit()
                                }
                                .frame(minHeight: space.tap).contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("inbox-aside-old")
                        }
                    }
                }
                if heading.isEmpty && oldest.isEmpty && through == nil {
                    Text("Press a row to sort it here.").font(.nx(.subheadline)).foregroundStyle(Kit.muted)
                }
                if sorted > 0 {
                    Text("\(sorted) sorted today").font(.nx(.footnote)).foregroundStyle(Kit.muted).accessibilityIdentifier("inbox-sorted")
                }
            }
            .padding(.horizontal, space.colPad).padding(.vertical, space.partGap)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("inbox-aside")
    }

    /// each place Nexus guesses, the most tasks first
    private var heading: [(place: Workstream, tasks: [InboxTask])] {
        var out: [(place: Workstream, tasks: [InboxTask])] = []
        for t in rows {
            guard let w = t.guess else { continue }
            if let i = out.firstIndex(where: { $0.place.id == w.id }) { out[i].tasks.append(t) } else { out.append((place: w, tasks: [t])) }
        }
        return out.sorted { $0.tasks.count > $1.tasks.count }
    }
}

/// Pick several: file them in one place, Not now, or Done, with one Undo.
struct InboxPickBar: View {
    let taken: [InboxTask]
    let clear: () -> Void
    @Environment(NexusStore.self) private var store
    @Environment(\.space) private var space

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) { count; Spacer(minLength: 8); buttons }
            VStack(alignment: .leading, spacing: 8) {
                HStack { count; Spacer(minLength: 8); clearing }
                HStack(spacing: 8) { doing }
            }
        }
        .lineLimit(1)
        .padding(.horizontal, space.colPad).padding(.vertical, 8)
        .background(Kit.page)
        .overlay(alignment: .top) { Kit.line.frame(height: 1) }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("inbox-pick-bar")
    }

    private var count: some View {
        Text(taken.isEmpty ? "Pick the ones to sort together" : "\(taken.count) picked").font(.nx(.subheadline, .medium)).foregroundStyle(taken.isEmpty ? Kit.muted : Kit.ink)
            .accessibilityIdentifier("inbox-pick-count")
    }
    @ViewBuilder private var buttons: some View { doing; clearing }

    private var clearing: some View {
        Button(action: clear) {
            Text(taken.isEmpty ? "Stop picking" : "Clear").font(.nx(.subheadline)).foregroundStyle(Kit.muted)
                .padding(.horizontal, 6).frame(minHeight: space.tap).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("inbox-pick-clear")
    }

    @ViewBuilder private var doing: some View {
        if !taken.isEmpty {
            Menu {
                ForEach(InboxFiling.subjects(store.snapshot)) { w in
                    Button(w.name) { act { InboxDo.file($0, in: w, store) } }.accessibilityIdentifier("inbox-pick-to-\(w.id)")
                }
            } label: { Label("File in…", systemImage: "folder").inboxTap(space) }
                .softButton()
                .accessibilityIdentifier("inbox-pick-file")
            Button { act { InboxDo.later($0, Days.add(store.today, 1), store) } } label: { Text("Not now").inboxTap(space) }
                .softButton()
                .accessibilityIdentifier("inbox-pick-later")
            Button { act { InboxDo.done($0, store) } } label: { Label("Done", systemImage: "checkmark").inboxTap(space) }
                .softButton()
                .accessibilityIdentifier("inbox-pick-done")
        }
    }

    private func act(_ run: ([InboxTask]) -> Void) {
        let list = taken.filter { store.canEdit($0.task) }
        clear()
        if !list.isEmpty { run(list) }
    }
}
