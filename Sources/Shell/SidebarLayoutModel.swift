import SwiftUI
import NexusCore

/// The sidebar's layout from the data folder's nexus.yaml (`sidebar:`, NexusCore SidebarLayout): the laptop's Edit sidebar and pins,
/// with the iPad's own choices over them. Read with the folder; the iPad's Edit sidebar writes `sidebar: ipad:` and the shared pins.
@Observable final class SidebarLayoutModel {
    static let shared = SidebarLayoutModel()
    private(set) var layout = SidebarLayout()
    /// Edit sidebar's sheet is showing.
    var editing = false

    /// The iPad's own part (`sidebar: ipad:`), kept as it is when only the shared pins change.
    private var own: SidebarLayout?

    func refresh(_ store: NexusStore) {
        let text = DataFolder.text(store.folder, "nexus.yaml") ?? ""
        let next = SidebarLayout.forIPad(text)
        own = SidebarLayout.iPadOwn(text)
        if next != layout { layout = next }
    }

    /// The iPad's own layout (nil: Reset, back to the laptop's) and the shared pins, written to nexus.yaml line by line.
    func save(_ store: NexusStore, pad: SidebarLayout?, pins: [SidebarLayout.Pin]? = nil) {
        if let r = store.snapshot.readOnlyReason { store.problem = r; return }
        let url = store.folder.appendingPathComponent("nexus.yaml")
        do {
            let before = try FolderAccess.read(url)
            let after = try SidebarLayout.writingIPad(before, pad, pins: pins ?? layout.pins)
            if after != before {
                try FolderAccess.write(url, after)
                store.didWrite(touched: ["nexus.yaml"])
            }
            layout = SidebarLayout.forIPad(after)
            own = SidebarLayout.iPadOwn(after)
        } catch {
            store.problem = "The sidebar's layout could not be saved: \(error)"
        }
    }

    /// a subject's tools pinned at the top of its Study (shared with the laptop: `sidebar: study:`)
    func saveStudy(_ store: NexusStore, id: String, keys: [String]) {
        if let r = store.snapshot.readOnlyReason { store.problem = r; return }
        let url = store.folder.appendingPathComponent("nexus.yaml")
        do {
            let before = try FolderAccess.read(url)
            let after = try SidebarLayout.writingStudy(before, id: id, keys: keys)
            if after != before {
                try FolderAccess.write(url, after)
                store.didWrite(touched: ["nexus.yaml"])
            }
            layout = SidebarLayout.forIPad(after)
        } catch {
            store.problem = "The pinned tools could not be saved: \(error)"
        }
    }

    func setShow(_ store: NexusStore, _ id: String, _ s: SidebarLayout.Show) { save(store, pad: layout.setting(id, s)) }

    func move(_ store: NexusStore, ids: [String], from: IndexSet, to: Int) {
        var list = layout.ordered(ids)
        list.move(fromOffsets: from, toOffset: to)
        var l = layout
        l.order = list
        save(store, pad: l)
    }

    func unpin(_ store: NexusStore, _ to: String) { save(store, pad: own, pins: layout.pins.filter { $0.to != to }) }

    /// Reset: the iPad's own part goes, so it follows the laptop's layout again (the pins stay).
    func reset(_ store: NexusStore) { save(store, pad: nil) }
}

/// A pin from nexus.yaml with what it opens here.
struct SharedPin: Identifiable {
    let pin: SidebarLayout.Pin
    let target: PinTarget
    var id: String { pin.to }
}

/// Edit sidebar on the iPad: drag the places into order, each shown, shown only when it has something new, or under More; subjects
/// shown or under More; Reset goes back to the laptop's layout. What changes here is for the iPad only (`sidebar: ipad:`).
struct SidebarEditSheet: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let rows: [Sidebar.PlaceRow]
    let subjects: [Workstream]
    private var model: SidebarLayoutModel { .shared }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(model.layout.ordered(rows.map(\.id)), id: \.self) { id in
                        if let r = rows.first(where: { $0.id == id }) {
                            HStack {
                                Label(r.title, systemImage: r.icon)
                                Spacer()
                                Picker(r.title, selection: Binding(get: { model.layout.show(id) }, set: { model.setShow(store, id, $0) })) {
                                    Text("Shown").tag(SidebarLayout.Show.shown)
                                    Text("When new").tag(SidebarLayout.Show.quiet)
                                    Text("Under More").tag(SidebarLayout.Show.hidden)
                                }
                                .pickerStyle(.menu)
                                .labelsHidden()
                                .accessibilityIdentifier("edit-show-" + id)
                            }
                        }
                    }
                    .onMove { model.move(store, ids: rows.map(\.id), from: $0, to: $1) }
                } header: {
                    Text("Places")
                } footer: {
                    Text("Drag to reorder. Under More, a row is one tap away. The laptop's layout comes first; what you change here is for this \(Device.name), and Reset goes back to the laptop's.")
                }
                if !subjects.isEmpty {
                    Section("Subjects") {
                        ForEach(subjects) { w in
                            Toggle(w.name, isOn: Binding(get: { model.layout.show("s:" + w.id) != .hidden },
                                                         set: { model.setShow(store, "s:" + w.id, $0 ? .shown : .hidden) }))
                        }
                    }
                }
            }
            .environment(\.editMode, .constant(.active))
            .navigationTitle("Edit sidebar")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                // Reset at the top beside Done, as on the laptop (at the list's foot it was below the fold)
                ToolbarItem(placement: .cancellationAction) {
                    Button("Reset", role: .destructive) { model.reset(store) }.accessibilityIdentifier("edit-reset")
                }
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() }.accessibilityIdentifier("edit-done") }
            }
        }
    }
}

/// What a pin opens on the iPad: a place, a subject's tab, a page on top (the question bank, Study), a notebook or a board; nil for a
/// place the iPad doesn't have (the laptop's Grapher, a terminal).
enum PinTarget {
    case screen(Screen, tab: SubjectPage.Tab?)
    case onTop(Screen)
    case board(String)

    init?(_ to: String) {
        guard let p = PlacePath(to) else { return nil }
        switch p {
        case .place(let id):
            let map: [String: Screen] = ["home": .home, "today": .today, "planner": .planner, "tasks": .tasks, "calendar": .calendar,
                                         "applications": .applications, "inbox": .inbox, "recordings": .recordings, "drop": .drop, "mail": .mail,
                                         "ideas": .ideas, "time": .time, "settings": .settings, "habits": .habits, "stickies": .stickyNotes, "printer": .printer, "smarthome": .smartHome, "wallet": .wallet, "travel": .travel, "studio": .studio(""), "workshop": .workshop(""), "history": .history, "actions": .history, "money": .money, "books": .books, "reports": .reports, "clients": .clients]
            guard let s = map[id] else { return nil }
            self = .screen(s, tab: nil)
        case .subject(let id, let view, let at):
            if view == "study", let at, at.hasPrefix("bank") { self = .onTop(.bank(id, nil)); return }
            if view == "study", at != nil { self = .onTop(.studyPage(id)); return }
            let tab: SubjectPage.Tab = ["tasks": .tasks, "notebooks": .notebooks, "study": .study, "files": .files][view] ?? .overview
            self = .screen(.subject(id), tab: tab)
        case .notebook(let path): self = .screen(.notebook(path), tab: nil)
        case .board(let path): self = .board(path)
        case .pdf, .file: return nil
        case .screen(let s):
            if s == IntroCourse.id { self = .screen(.learn(s, ""), tab: nil); return }
            guard s == "guide" else { return nil }
            self = .screen(.guide, tab: nil)
        case .workshop(let id): self = id.isEmpty ? .screen(.workshop(""), tab: nil) : .onTop(.workshop(id))
        }
    }
}
