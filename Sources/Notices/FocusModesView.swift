import SwiftUI
import NexusCore

/// Focus modes on the iPad and iPhone (Dec 10 2026, the laptop's Focus row and Settings › Focus modes, desktop/src/notices/Focus.tsx):
/// the mode on now and why, each mode to turn on (until you turn it off, or for an hour), Turn off, and an editor for what gets through.
/// The modes live in the data folder (focus/modes.json, focus/now.json), so a mode turned on here is on for the laptop too. The rules are
/// the shared backend's (focusmodes.rs `focusModes`, `focusOn`, `focusOff`, `focusModesSet`); this device's reminders that a mode
/// holds come quietly, with no sound or banner (ReminderCenter, `focusHolds`). A section of a List, in the sheet Notifications' Focus
/// modes opens (FocusModesSheet, Dec 23 2026: what came in is first on that page); the mode on now is said at the page's top too.
struct FocusModesView: View {
    let model: FocusModel
    @Environment(NexusStore.self) private var store

    struct Mode: Identifiable, Equatable {
        /// the backend's id ("" for a new one: the backend makes it from the name)
        var modeId: String
        var name: String
        var icon: String
        var allow: [String]
        var people: String
        var followed: Bool
        var apps: String
        var strict: Bool
        var schedule: [JSONValue]
        var withStudy: Bool
        var withExam: Bool
        /// a small model on the laptop or the G14 reads what the rules hold (focusjudge.rs), and his own words for what shouldn't wait
        var model: Bool = false
        var brief: String = ""
        /// may it use the model? Not Do not disturb (nothing gets through) nor an exam paper's
        var canUseModel: Bool { modeId != "dnd" && !withExam }
        /// the editor's own key for the row
        var id = UUID().uuidString
    }

    /// what each kind is called, as on the laptop (Focus.tsx KIND_WORDS)
    static let kinds: [(String, String)] = [
        ("event", "Calendar"), ("remind", "My reminders"), ("call", "Calls"), ("deadline", "Deadlines"), ("plan", "Planned times"),
        ("mail", "Mail"), ("whatsapp", "WhatsApp"), ("message", "Messages"), ("claude", "What Claude did"), ("sweep", "Claude's sweep"),
        ("drop", "Drop"), ("devices", "Phone and iPad"), ("schoology", "Schoology"), ("nexus", "Everything else"),
    ]

    @State private var editing = false

    private var nowId: String { model.now?.modeId ?? "" }

    var body: some View {
        Section {
            HStack(spacing: 10) {
                Image(systemName: nowId.isEmpty ? "moon" : "moon.fill").foregroundStyle(nowId.isEmpty ? Kit.muted : Theme.accent)
                VStack(alignment: .leading, spacing: 2) {
                    Text(nowId.isEmpty ? "No focus mode on" : "\(model.now?.name ?? "") is on").font(.nx(.body, .semibold))
                    if !model.why.isEmpty { Text(model.why).font(.nx(.caption)).foregroundStyle(.secondary) }
                }
                Spacer(minLength: 0)
                if !nowId.isEmpty {
                    Button("Turn off") { Task { await model.set(store, "focusOff", []) } }
                        .buttonStyle(.borderless)
                        .accessibilityIdentifier("focus-off")
                }
            }
            .accessibilityElement(children: .contain)
            ForEach(model.modes.filter { $0.modeId != nowId }) { m in
                HStack {
                    Text(m.name).font(.nx(.body))
                    Spacer(minLength: 0)
                    Button("On") { Task { await model.set(store, "focusOn", [("id", .string(m.modeId))]) } }
                        .accessibilityIdentifier("focus-on-\(m.modeId)")
                    Button("1 hour") { Task { await model.set(store, "focusOn", [("id", .string(m.modeId)), ("minutes", .number(60))]) } }
                        .accessibilityIdentifier("focus-hour-\(m.modeId)")
                }
                .buttonStyle(.borderless)
                .accessibilityElement(children: .contain)
            }
            Button { editing = true } label: { Label("Edit focus modes", systemImage: "slider.horizontal.3") }
                .accessibilityIdentifier("focus-edit")
                // on the row's own button: a sheet hung on a List's Section never presented (train 12 run 4, docs/ci-lessons.md)
                .sheet(isPresented: $editing) {
                    FocusModesEditor(modes: model.modes) { saved in
                        model.read(saved)
                        store.reload()
                    }
                }
            if let note = model.note { Text(note).font(.nx(.callout)).foregroundStyle(.secondary) }
        } header: {
            Text("Focus")
        } footer: {
            Text("While a mode is on, only what it lets through comes with a sound; the rest comes quietly. The laptop and this device follow the same modes.")
        }
        .task(id: store.snapshot.loadedAt) { await model.load(store) }
    }

    static func mode(_ m: JSONValue) -> Mode {
        Mode(modeId: m["id"]?.string ?? "", name: m["name"]?.string ?? "", icon: m["icon"]?.string ?? "moon",
             allow: (m["allow"]?.array ?? []).compactMap(\.string), people: (m["people"]?.array ?? []).compactMap(\.string).joined(separator: ", "),
             followed: m["followed"]?.bool ?? false, apps: m["apps"]?.string ?? "", strict: m["strict"]?.bool ?? false,
             schedule: m["schedule"]?.array ?? [], withStudy: m["withStudy"]?.bool ?? false, withExam: m["withExam"]?.bool ?? false,
             model: m["model"]?.bool ?? false, brief: m["brief"]?.string ?? "")
    }

    static func json(_ m: Mode) -> JSONValue {
        let people: [JSONValue] = m.people.split(separator: ",").map { JSONValue.string($0.trimmingCharacters(in: .whitespaces)) }
            .filter { $0.string?.isEmpty == false }
        return .object([("id", .string(m.modeId)), ("name", .string(m.name)), ("icon", .string(m.icon)), ("allow", .array(m.allow.map { .string($0) })),
                        ("people", .array(people)), ("followed", .bool(m.followed)), ("apps", .string(m.apps)), ("strict", .bool(m.strict)),
                        ("schedule", .array(m.schedule)), ("withStudy", .bool(m.withStudy)), ("withExam", .bool(m.withExam)),
                        ("model", .bool(m.model && m.canUseModel)), ("brief", .string(m.brief))])
    }

    /// why it is on, as the laptop's sidebar says it
    static func why(_ n: JSONValue?) -> String {
        guard let n else { return "" }
        switch n["why"]?.string ?? "" {
        case "study": return "while the timer runs"
        case "exam": return "around your exam paper"
        case "schedule": return "until \(n["until"]?.string ?? "")"
        default:
            guard let ms = n["until"]?.number else { return "until you turn it off" }
            let f = DateFormatter()
            f.dateFormat = "HH:mm"
            return "until " + f.string(from: Date(timeIntervalSince1970: ms / 1000))
        }
    }
}

/// The focus modes as the backend has them, for the line at the top of Notifications and the modes' own sheet.
@MainActor
@Observable
final class FocusModel {
    private(set) var modes: [FocusModesView.Mode] = []
    private(set) var now: FocusModesView.Mode?
    private(set) var why = ""
    private(set) var note: String?
    /// they were read once: until then nothing is said about what comes through
    private(set) var loaded = false

    func load(_ store: NexusStore) async {
        guard store.snapshot.isDataFolder else { return }
        do {
            let v = try await Task.detached(priority: .userInitiated) { [folder = store.folder] in
                // any timer turns Study on (focusmodes.rs), and this app writes its timers itself: the time files are read again first
                SharedBackend.shared.changed(["time/"])
                return try SharedBackend.shared.call("focusModes", [], folder: folder)
            }.value
            read(v)
        } catch {
            note = "Couldn't read the focus modes: \(error)"
        }
    }

    func set(_ store: NexusStore, _ cmd: String, _ args: [(String, JSONValue)]) async {
        do {
            let v = try await Task.detached(priority: .userInitiated) { [folder = store.folder] in
                try SharedBackend.shared.call(cmd, args, folder: folder)
            }.value
            read(v)
            note = nil
            store.reload()
            store.didWrite()
        } catch {
            note = "\(error)"
        }
    }

    func read(_ v: JSONValue) {
        modes = (v["modes"]?.array ?? []).map(FocusModesView.mode)
        let n: JSONValue? = v["now"]
        let id: String = n?["id"]?.string ?? ""
        // the mode itself says what gets through; `now` may carry only its name
        var on: FocusModesView.Mode? = modes.first { $0.modeId == id }
        if on == nil, !id.isEmpty, let n { on = FocusModesView.mode(n) }
        now = id.isEmpty ? nil : on
        why = FocusModesView.why(n)
        loaded = true
    }

    /// What the mode on now lets through: "Calendar, calls and your reminders come through, the rest comes quietly."
    var through: String {
        guard let now else { return "" }
        let kinds: [String] = now.allow.map { k in FocusModesView.kinds.first { $0.0 == k }?.1 ?? k }
        let people: [String] = now.people.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        return FocusWords.through(kinds: kinds, people: people, chats: now.followed && !now.allow.contains("whatsapp"))
    }
}

/// The modes, one press from Notifications: turn one on, for an hour or until off, and change what each lets through.
struct FocusModesSheet: View {
    let model: FocusModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List { FocusModesView(model: model) }
                .accessibilityIdentifier("focus-list")
                .navigationTitle("Focus modes")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { dismiss() }.accessibilityIdentifier("focus-done")
                    }
                }
        }
        .presentationDetents([.medium, .large])
    }
}

/// The modes' editor (a sheet): name, what gets through, people who always do, and what turns each on by itself. The times each week
/// are shown and kept; they are changed on the laptop (Settings › Focus modes).
struct FocusModesEditor: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var modes: [FocusModesView.Mode]
    private let saved: (JSONValue) -> Void
    @State private var problem: String?

    init(modes: [FocusModesView.Mode], saved: @escaping (JSONValue) -> Void) {
        _modes = State(initialValue: modes)
        self.saved = saved
    }

    var body: some View {
        NavigationStack {
            Form {
                ForEach($modes) { $m in
                    Section {
                        TextField("Name", text: $m.name).accessibilityIdentifier("focus-name-\(m.modeId)")
                        ForEach(FocusModesView.kinds, id: \.0) { k in
                            Toggle(k.1, isOn: Binding(get: { m.allow.contains(k.0) }, set: { on in
                                var list: [String] = m.allow.filter { $0 != k.0 }
                                if on { list.append(k.0) }
                                m.allow = list
                            }))
                            .accessibilityIdentifier("focus-kind-\(m.modeId)-\(k.0)")
                        }
                        TextField("People who always get through (Mum, Rohan Sir)", text: $m.people).accessibilityIdentifier("focus-people-\(m.modeId)")
                        Toggle("The WhatsApp chats I follow get through", isOn: $m.followed)
                        if m.canUseModel {
                            Toggle(isOn: $m.model) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Let a small model read the rest")
                                    Text("On the laptop: what it finds can't wait comes through. It runs on your own computers, never on Claude. On this device only the rules above count.")
                                        .font(.nx(.caption)).foregroundStyle(.secondary)
                                }
                            }
                            .accessibilityIdentifier("focus-model-\(m.modeId)")
                            if m.model {
                                TextField("What should still reach you, in your own words", text: $m.brief, axis: .vertical)
                                    .lineLimit(2...5)
                                    .accessibilityIdentifier("focus-brief-\(m.modeId)")
                            }
                        }
                        // Study is the timer's mode (Dec 16, his ask): any timer turns it on, no other mode comes with the timer
                        if m.modeId == "study" {
                            Label("On while the timer runs (any timer, here or on the laptop)", systemImage: "timer")
                                .font(.nx(.callout)).foregroundStyle(.secondary)
                                .accessibilityIdentifier("focus-study-\(m.modeId)")
                        }
                        Toggle("On around an exam paper", isOn: $m.withExam)
                        if !m.schedule.isEmpty {
                            Text(Self.times(m.schedule)).font(.nx(.caption)).foregroundStyle(.secondary)
                        }
                        // Do not disturb and Study are always there (the backend puts them back)
                        if m.modeId != "dnd" && m.modeId != "study" {
                            Button("Remove this mode", role: .destructive) { let key = m.id
                                modes.removeAll { $0.id == key } }
                        }
                    } header: {
                        Text(m.name.isEmpty ? "New mode" : m.name)
                    }
                }
                Button { modes.append(.init(modeId: "", name: "New mode", icon: "moon", allow: ["call", "event", "remind"], people: "", followed: false, apps: "", strict: false, schedule: [], withStudy: false, withExam: false)) } label: {
                    Label("New focus mode", systemImage: "plus")
                }
                .accessibilityIdentifier("focus-new")
                if let problem { Text(problem).foregroundStyle(.red).font(.nx(.callout)) }
            }
            .accessibilityIdentifier("focus-editor")
            .navigationTitle("Focus modes")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { Task { await save() } }.accessibilityIdentifier("focus-save")
                }
            }
        }
    }

    private func save() async {
        let list: [JSONValue] = modes.map(FocusModesView.json)
        do {
            let v = try await Task.detached(priority: .userInitiated) { [folder = store.folder] in
                try SharedBackend.shared.call("focusModesSet", [("modes", .array(list))], folder: folder)
            }.value
            saved(v)
            store.didWrite()
            dismiss()
        } catch {
            problem = "\(error)"
        }
    }

    /// "Mon–Fri 16:00–18:00" in plain words: the days, then the times
    static func times(_ schedule: [JSONValue]) -> String {
        var out: [String] = []
        for x in schedule {
            var names: [String] = []
            for d in (x["days"]?.array ?? []).compactMap(\.string) {
                let first: String = d.prefix(1).uppercased()
                names.append(first + String(d.dropFirst()))
            }
            let days: String = names.joined(separator: " ")
            out.append("\(days) \(x["from"]?.string ?? "")–\(x["to"]?.string ?? "")")
        }
        return "Each week: " + out.joined(separator: "; ") + " (changed on the laptop)"
    }
}

/// Under the running timer on Time (Dec 16 2026, his ask; the laptop's Time hero, desktop/src/screens/Time.tsx): any timer turns the
/// Study focus mode on, and this says so, with Turn Study off (off until this timer stops) or Turn Study on (back on, still ending with
/// the timer: `focusOn {id: study, auto}`). Read again when the timer changes (`key`: its start).
struct TimerStudyRow: View {
    @Environment(NexusStore.self) private var store
    let key: String
    @State private var nowId = ""
    @State private var nowName = ""
    @State private var nowWhy = ""
    @State private var note: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "graduationcap").foregroundStyle(nowId.isEmpty ? Kit.muted : Theme.accent)
                VStack(alignment: .leading, spacing: 1) {
                    Text(nowId.isEmpty ? "Study is off" : "\(nowName) is on").font(.nx(.subheadline, .semibold))
                    Text(note ?? (nowId.isEmpty ? "Notices come as usual until this timer stops"
                        : nowId == "study" ? "WhatsApp (but the chats you follow), mail, Drop and deadlines wait until the timer stops"
                        : "What it doesn't let through waits in Notifications"))
                        .font(.nx(.caption)).foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("time-study-state")
                Spacer(minLength: 0)
                if !Device.isPhone { toggleButton }
            }
            // under the words on the iPhone: beside it they were five short lines
            if Device.isPhone { toggleButton }
        }
        .task(id: key) { await set(nil, []) }
    }

    @ViewBuilder
    private var toggleButton: some View {
        // a mode that is only on by its weekly schedule (Sleep at night) doesn't hide the toggle: Study comes first when it is on again
        if nowId.isEmpty || nowId == "study" || nowWhy == "schedule" {
            Button(nowId == "study" ? "Turn Study off" : "Turn Study on") { toggle() }
            // (the kit's own: in the timer's row of the list a press on the system's soft one opened the task on the iPhone)
            .buttonStyle(KitTapStyle())
            .accessibilityIdentifier("time-study-toggle")
        }
    }

    private func toggle() {
        let on: Bool = nowId != "study"
        let args: [(String, JSONValue)] = on ? [("id", .string("study")), ("auto", .bool(true))] : []
        Task { await set(on ? "focusOn" : "focusOff", args) }
    }

    /// a command (nil: only read), then what is on now
    private func set(_ cmd: String?, _ args: [(String, JSONValue)]) async {
        do {
            let v = try await Task.detached(priority: .userInitiated) { [folder = store.folder] in
                // the timer was just written by this app (TimeTracker), not the backend: it reads the time files again first
                SharedBackend.shared.changed(["time/"])
                return try SharedBackend.shared.call(cmd ?? "focusModes", args, folder: folder)
            }.value
            nowId = v["now"]?["id"]?.string ?? ""
            nowName = v["now"]?["name"]?.string ?? ""
            nowWhy = v["now"]?["why"]?.string ?? ""
            note = nil
            if cmd != nil { store.didWrite() }
        } catch {
            note = "\(error)"
        }
    }
}
