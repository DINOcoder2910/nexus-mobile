import SwiftUI
import NexusCore

/// Admissions mail (Dec 9 2026, the laptop's AppsMail.tsx; backend nexus admitmail.rs): every email a school on his list sent, as a
/// dated card on its page and in the Tracker, sorted into what it is (decision posted, something missing, interview, portal,
/// financial aid, deadline, event, received, news). The ones that ask for something offer a task with its day (Add, Undo in the
/// toast); the x lets a card go; news folds under one line. The mail is the G14's Gmail cache, so the cards are asked through the
/// hub's Mail door (MailService, as Mail is); with no hub the shared backend here answers with what this device has (no mail, but
/// the decision days set on the schools). Today's `AdmissionsDayCard`: a school's decision day (the day before, the day, then
/// waiting until it is in) and a decision email that came.
enum AdmissionsMail {
    struct Item: Identifiable, Hashable {
        var id = "", source = "", kind = "", subject = "", from = "", day = "", snippet = ""
        var schools: [String] = []
        var schoolIds: [String] = []
        var task: (title: String, due: String)?
        var added: String?
        static func == (a: Item, b: Item) -> Bool { a.id == b.id && a.added == b.added }
        func hash(into h: inout Hasher) { h.combine(id) }
        var asks: Bool { task != nil && added == nil }
    }
    struct Decides { var day = "", from = ""; var about = false }
    struct DayRow: Identifiable { var id = "", name = "", portal = "", stage = "", day = ""; var about = false }

    static let label: [String: (String, String)] = [
        "decision": ("Decision posted", "graduationcap"), "missing": ("Something missing", "exclamationmark.triangle"),
        "interview": ("Interview", "person.2"), "portal": ("Portal", "link"), "aid": ("Financial aid", "dollarsign.circle"),
        "deadline": ("Deadline", "clock"), "event": ("Event", "calendar"), "received": ("Received", "checkmark.circle"), "news": ("News", "envelope"),
    ]
    static let rank = ["decision", "missing", "interview", "portal", "aid", "deadline", "event", "received", "news"]

    /// through the hub to the G14 (its Gmail cache); a read falls back to this device's backend
    @MainActor static func call(_ cmd: String, _ args: [(String, JSONValue)] = [], folder: URL) async throws -> JSONValue {
        do { return try await MailService.shared.call(cmd, args) } catch {
            guard cmd == "admissionsMail" || cmd == "admissionsDay" else { throw error }
            let a = args
            return try await Task.detached(priority: .utility) { try SharedBackend.shared.call(cmd, a, folder: folder) }.value
        }
    }

    static func items(_ v: JSONValue) -> [Item] {
        (v["items"]?.array ?? []).map { x in
            var it = Item(id: x["id"]?.string ?? "", source: x["source"]?.string ?? "", kind: x["kind"]?.string ?? "news",
                          subject: x["subject"]?.string ?? "", from: x["from"]?.string ?? "", day: x["day"]?.string ?? "",
                          snippet: x["snippet"]?.string ?? "")
            it.schools = (x["schools"]?.array ?? []).map { $0["name"]?.string ?? "" }
            it.schoolIds = (x["schools"]?.array ?? []).map { $0["id"]?.string ?? "" }
            if let t = x["task"], let title = t["title"]?.string { it.task = (title, t["due"]?.string ?? "") }
            it.added = x["added"]?.string
            return it
        }
    }

    static func decides(_ v: JSONValue) -> [String: Decides] {
        var out: [String: Decides] = [:]
        for (k, d) in v["decides"]?.object ?? [] { out[k] = Decides(day: d["day"]?.string ?? "", from: d["from"]?.string ?? "", about: d["about"]?.bool ?? false) }
        return out
    }

    /// last Gmail search of the schools' domains (at most every 15 minutes, as the laptop's)
    @MainActor static var lastRead = Date.distantPast
}

/// The Admissions mail card: on a school's page (`school`) or under the schools (every applying one)
struct AdmissionsMailCard: View {
    var school: String?
    /// the school still waits for its decision: its decision day can be set here
    var canSet = false
    /// beside a list: nothing at all while there is no mail and no day to say
    var brief = false
    @Environment(NexusStore.self) private var store
    @State private var items: [AdmissionsMail.Item]?
    @State private var decides: [String: AdmissionsMail.Decides] = [:]
    @State private var news = false
    @State private var busy = ""
    @State private var turn = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let items, !brief || !items.isEmpty || day { card(items) } else { Color.clear.frame(height: 0) }
        }
        .task(id: "\(school ?? "")|\(turn)|\(store.snapshot.loadedAt.timeIntervalSince1970)") { await load() }
    }

    private var day: Bool { school.map { decides[$0] != nil || canSet } ?? false }

    private func card(_ items: [AdmissionsMail.Item]) -> some View {
        let main = items.filter { $0.kind != "news" }.sorted { a, b in
            if a.asks != b.asks { return a.asks }
            if a.asks { let ra = AdmissionsMail.rank.firstIndex(of: a.kind) ?? 9, rb = AdmissionsMail.rank.firstIndex(of: b.kind) ?? 9; if ra != rb { return ra < rb } }
            return a.day > b.day
        }
        let rest = items.filter { $0.kind == "news" }
        let asking = main.filter(\.asks).count
        return AppsCard(title: "Admissions mail", count: nil, trailing: items.isEmpty ? "Gmail and school Outlook" : "\(asking) asking for something, \(items.count) in all") {
            if let school { decisionDay(school) }
            if items.isEmpty {
                Text("No email from \(school == nil ? "your schools" : "this school") yet. It comes from the Gmail the laptop handed to the G14.")
                    .font(.nx(.caption)).foregroundStyle(.secondary)
                    .accessibilityIdentifier("am-empty")
            }
            ForEach(main) { it in row(it) }
            if !rest.isEmpty {
                Button("\(news ? "Hide" : "Show") \(rest.count) news email\(rest.count == 1 ? "" : "s")") { news.toggle() }
                    .font(.nx(.subheadline))
                    .accessibilityIdentifier("am-news")
                if news { ForEach(rest) { it in row(it) } }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(school == nil ? "apps-mail" : "school-mail")
    }

    @ViewBuilder private func decisionDay(_ id: String) -> some View {
        let d = decides[id]
        if d != nil || canSet {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 10) {
                    Image(systemName: "graduationcap").foregroundStyle(Theme.accent)
                    Text(d?.about == true ? "Decision expected around" : "Decision expected").font(.nx(.subheadline))
                    if canSet && store.snapshot.readOnlyReason == nil {
                        DatePicker("", selection: Binding(get: { Days.date(d?.day ?? "") ?? Date() }, set: { setDay(id, Days.iso($0)) }), displayedComponents: .date)
                            .labelsHidden()
                            .accessibilityIdentifier("school-decides-day")
                    } else if let d { Text(Days.label(d.day)).font(.nx(.subheadline, .semibold)) }
                    Spacer(minLength: 0)
                }
                if d?.from == "mail" || d == nil {
                    Text(d == nil ? "Today reminds you the day before" : "From their email").font(.nx(.caption)).foregroundStyle(.secondary)
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("school-decides")
        }
    }

    private func row(_ it: AdmissionsMail.Item) -> some View {
        let k = AdmissionsMail.label[it.kind] ?? ("Email", "envelope")
        return HStack(alignment: .top, spacing: 10) {
            // the kind's id on its icon: a lone row's container folds into the card's, and its id with it
            Image(systemName: k.1).foregroundStyle(it.asks ? Theme.accent : .secondary).frame(width: 22)
                .accessibilityIdentifier("am-card-\(it.kind)")
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    if it.kind != "news" { Text(k.0).font(.nx(.caption, .semibold)) }
                    if school == nil { Text(it.schools.joined(separator: ", ")).font(.nx(.caption)).foregroundStyle(Theme.accent) }
                    Text(Days.label(it.day) + (it.source == "school" ? " · school Outlook" : "")).font(.nx(.caption)).foregroundStyle(.secondary)
                }
                if it.source == "gmail" {
                    Button { open(it) } label: { Text(it.subject).font(.nx(.subheadline)).multilineTextAlignment(.leading) }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("am-open")
                } else {
                    Text(it.subject).font(.nx(.subheadline))
                }
                if let t = it.task, it.added == nil {
                    Text("Task: \(t.title)\(t.due.isEmpty ? "" : ", due \(Days.label(t.due))")").font(.nx(.caption)).foregroundStyle(.secondary)
                        .accessibilityIdentifier("am-task")
                }
                if it.added != nil {
                    Label("Added as a task", systemImage: "checkmark").font(.nx(.caption)).foregroundStyle(.secondary)
                        .accessibilityIdentifier("am-added")
                }
            }
            Spacer(minLength: 6)
            if it.asks && store.snapshot.readOnlyReason == nil {
                Button("Add task") { Task { await add(it) } }
                    .mainButton().tint(Theme.accent).controlSize(.small)
                    .disabled(busy == it.id)
                    .accessibilityIdentifier("am-add")
            }
            Button { Task { await letGo(it) } } label: { Image(systemName: "xmark") }
                .buttonStyle(.borderless).foregroundStyle(.secondary)
                .accessibilityLabel("Let this card go")
                .accessibilityIdentifier("am-dismiss")
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .contain)
    }

    private func load() async {
        let folder = store.folder
        let args: [(String, JSONValue)] = school.map { [("id", .string($0))] } ?? []
        if let v = try? await AdmissionsMail.call("admissionsMail", args, folder: folder) {
            items = AdmissionsMail.items(v)
            decides = AdmissionsMail.decides(v)
        } else if items == nil { items = [] }
        // the Gmail search of the schools' domains, when the card opens (not more than every 15 minutes), then the cards again
        if Date().timeIntervalSince(AdmissionsMail.lastRead) > 15 * 60 {
            AdmissionsMail.lastRead = Date()
            if (try? await MailService.shared.call("admissionsMailRead")) != nil { turn += 1 }
        }
    }

    private func add(_ it: AdmissionsMail.Item) async {
        busy = it.id
        defer { busy = "" }
        let mail = it.id, school = it.schoolIds.first ?? ""
        do {
            let r = try await AdmissionsMail.call("admissionsMailAdd", [("mail", .string(mail)), ("school", .string(school))], folder: store.folder)
            let task = r["task"]?.string ?? ""
            store.toast = .init(message: "Added: \(it.task?.title ?? it.subject)", action: .init(label: "Undo", testId: "am-undo") {
                Task {
                    _ = try? await AdmissionsMail.call("admissionsMailDismiss", [("mail", .string(mail)), ("back", .bool(true)), ("task", .string(task))], folder: store.folder)
                    store.toast = .init(message: "Undone")
                    turn += 1
                }
            })
            // the task is written on the G14; sync brings it here
            turn += 1
        } catch {
            store.problem = (error as? MailError)?.words ?? error.localizedDescription
        }
    }

    private func letGo(_ it: AdmissionsMail.Item) async {
        let mail = it.id
        do {
            _ = try await AdmissionsMail.call("admissionsMailDismiss", [("mail", .string(mail))], folder: store.folder)
            store.toast = .init(message: "Card let go", action: .init(label: "Undo", testId: "am-undo") {
                Task {
                    _ = try? await AdmissionsMail.call("admissionsMailDismiss", [("mail", .string(mail)), ("back", .bool(true))], folder: store.folder)
                    turn += 1
                }
            })
            items?.removeAll { $0.id == mail }
        } catch {
            store.problem = (error as? MailError)?.words ?? error.localizedDescription
        }
    }

    /// the Gmail conversation, in Mail here
    private func open(_ it: AdmissionsMail.Item) {
        MailService.shared.openNext = it.id
        WindowRouter.shared.link = URL(string: "nexus://mail")
    }

    /// the decision day of a school still waiting (`decides:` in its workstream.yaml, through this device's backend as the laptop's appsSet)
    private func setDay(_ id: String, _ day: String) {
        let folder = store.folder
        Task {
            do {
                let items: JSONValue = .array([.object([("id", .string(id)), ("values", .object([("decides", .string(day))]))])])
                _ = try await Task.detached { try SharedBackend.shared.call("appsSet", [("items", items)], folder: folder) }.value
                store.reload()
                turn += 1
            } catch {
                store.problem = (error as? SharedBackend.Failure)?.description ?? error.localizedDescription
            }
        }
    }
}

/// Today's decision-day rows, read with Today (TodayView's task), so an empty card takes no room
@MainActor @Observable final class AdmissionsDayLibrary {
    static let shared = AdmissionsDayLibrary()
    private(set) var rows: [AdmissionsMail.DayRow] = []

    func load(_ store: NexusStore) async {
        guard let v = try? await AdmissionsMail.call("admissionsDay", folder: store.folder) else { return }
        rows = (v["items"]?.array ?? []).map { x in
            AdmissionsMail.DayRow(id: x["id"]?.string ?? "", name: x["name"]?.string ?? "", portal: x["portal"]?.string ?? "",
                                  stage: x["stage"]?.string ?? "", day: x["day"]?.string ?? "", about: x["about"]?.bool ?? false)
        }
    }
}

/// Today: a school's decision comes out tomorrow / today / is due and not in yet / its email came
struct AdmissionsDayCard: View {
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(AdmissionsDayLibrary.shared.rows) { r in row(r) }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("today-admissions")
    }

    private func said(_ r: AdmissionsMail.DayRow) -> (String, String) {
        let when = r.about ? "around \(Days.label(r.day))" : Days.label(r.day)
        switch r.stage {
        case "posted": return ("\(r.name): your decision is posted", "Read it in the portal, then say what it was on the school's page: Nexus adds the next steps.")
        case "tomorrow": return ("\(r.name)'s decision comes out tomorrow", "Expected \(when). Make sure you can sign in to the portal.")
        case "today": return ("\(r.name)'s decision day", "Expected today\(r.about ? " (roughly)" : ""). It shows in the portal first; the email may come later.")
        default: return ("\(r.name)'s decision is due", "It was expected \(when). Check the portal: once you know, say what it was on the school's page.")
        }
    }

    private func row(_ r: AdmissionsMail.DayRow) -> some View {
        let t = said(r)
        return HStack(spacing: 12) {
            Image(systemName: "graduationcap.fill").font(.title3).foregroundStyle(r.stage == "posted" || r.stage == "today" ? Theme.accent : .secondary)
            VStack(alignment: .leading, spacing: 2) {
                // the stage's id on the title: a lone row's container folds into the card's, and its id with it (train 8 run 2)
                Text(t.0).font(.nx(.subheadline, .semibold)).accessibilityIdentifier("admday-\(r.stage)")
                Text(t.1).font(.nx(.caption)).foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            if let u = URL(string: r.portal), !r.portal.isEmpty {
                Button { openURL(u) } label: { Label("Portal", systemImage: "link") }
                    .mainButton().tint(Theme.accent).controlSize(.small)
                    .accessibilityIdentifier("admday-portal")
            }
            Button(r.name) { WindowRouter.shared.link = URL(string: "nexus://school/\(r.id)") }
                .softButton().controlSize(.small)
                .accessibilityIdentifier("admday-school")
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 14).fill(Kit.rests))
        .accessibilityElement(children: .contain)
    }
}
