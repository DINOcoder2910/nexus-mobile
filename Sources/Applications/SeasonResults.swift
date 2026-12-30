import NexusCore
import SwiftUI

/// A school's result, recorded from its page or from Applications' Results: the same writes, through the laptop's backend.
@MainActor
enum AppsOutcome {
    /// A result's colour everywhere: in is green, still open amber.
    nonisolated static func color(_ result: String) -> Color {
        switch result {
        case "admitted": return Theme.planned
        case "deferred", "waitlisted": return Theme.soon
        default: return .secondary
        }
    }

    static func record(_ s: School, _ result: String, _ store: NexusStore) {
        write("appDecisionSet", [("id", .string(s.id)), ("result", .string(result))], s, store) { v in
            let n = v["tasks"]?.array?.count ?? 0
            let steps = n == 0 ? "" : n == 1 ? ", 1 next step added" : ", \(n) next steps added"
            store.toast = .init(message: "\(s.short): \(AppsResults.label(result).lowercased())\(steps)")
        }
    }

    /// The result taken away (its steps stay: they are tasks, his to tick or remove), as the laptop's.
    static func clear(_ s: School, _ store: NexusStore) {
        let item: JSONValue = .object([("id", .string(s.id)), ("values", .object([("decision", .null)]))])
        write("appsSet", [("items", .array([item]))], s, store) { _ in store.toast = .init(message: "\(s.short): no result") }
    }

    /// One write through the laptop's backend, off the main thread; the backend reads the school's files again first (this
    /// app's own edits write them too).
    /// `all`: it writes more than this school's files.
    static func write(_ cmd: String, _ args: [(String, JSONValue)], _ s: School, _ store: NexusStore, all: Bool = false, done: @escaping (JSONValue) -> Void) {
        let folder = store.folder
        let touched: [String]? = all ? nil : [s.path, s.tasksPath]
        Task {
            do {
                let v = try await Task.detached(priority: .userInitiated) { () throws -> JSONValue in
                    SharedBackend.shared.changed(touched)
                    return try SharedBackend.shared.call(cmd, args, folder: folder)
                }.value
                store.reload()
                store.didWrite(listChanged: true, touched: touched)
                done(v)
            } catch {
                store.problem = (error as? SharedBackend.Failure)?.description ?? error.localizedDescription
            }
        }
    }
}

/// The five results and No result, the inside of a menu.
struct ResultChoices: View {
    @Environment(NexusStore.self) private var store
    let school: School

    var body: some View {
        let d = AppsResults.decision(school.raw)
        ForEach(AppsResults.results, id: \.id) { r in
            Button { AppsOutcome.record(school, r.id, store) } label: {
                if d?.result == r.id { Label(r.label, systemImage: "checkmark") } else { Text(r.label) }
            }
        }
        if d != nil {
            Divider()
            Button(role: .destructive) { AppsOutcome.clear(school, store) } label: { Label("No result", systemImage: "xmark.circle") }
        }
    }
}

/// A school's result in its colour ("Waiting", "Deferred · EA"), with the menu to record it where this device can.
struct ResultSaid: View {
    let school: School
    let menu: Bool

    var body: some View {
        if menu {
            Menu { ResultChoices(school: school) } label: { said }
                .accessibilityLabel("\(school.short)'s result: \(line)")
                .accessibilityIdentifier("results-record-\(school.id)")
        } else {
            said
        }
    }

    private var said: some View {
        let d = AppsResults.decision(school.raw)
        return HStack(spacing: 4) {
            Text(line).font(.nx(.footnote, d == nil ? .regular : .semibold))
            if menu { Image(systemName: "chevron.down").imageScale(.small).font(.nx(.caption2)) }
        }
        .foregroundStyle(d.map { AppsOutcome.color($0.result) } ?? Kit.muted)
        .lineLimit(1)
        .frame(minHeight: 40)
        .contentShape(Rectangle())
    }

    private var line: String {
        guard let d = AppsResults.decision(school.raw) else { return "Waiting" }
        return AppsSeason.resultText(school) + (d.round.map { " · " + (Apps.roundNames[$0] ?? $0.uppercased()) } ?? "")
    }
}

/// The results and offers (the laptop's, opened from Answered): each school sent or answered as a card with its result to record, the
/// admitted first, then the ones still waiting with the day their answer comes, then the closed ones.
struct ResultsRow: View {
    @Environment(NexusStore.self) private var store
    let model: AppsModel
    var go: (Screen) -> Void
    /// This iPad's core records a result (an older one doesn't).
    @State private var canDecide = false
    @State private var canCommit = false
    /// The offers side by side (CompareOffers.swift), asked for when there are two or more.
    @State private var comparing: Bool

    init(model: AppsModel, comparing: Bool = false, go: @escaping (Screen) -> Void) {
        self.model = model
        self.go = go
        _comparing = State(initialValue: comparing)
    }

    private func result(_ s: School) -> String { AppsResults.decision(s.raw)?.result ?? "" }

    var body: some View {
        let all = model.applying.filter { $0.applied != nil || !result($0).isEmpty }
        let admits = OfferTable.admits(all)
        let waiting = all.filter { AppsResults.waitsForResult(AppsResults.decision($0.raw)) }
        let closed = all.filter { ["denied", "withdrawn"].contains(result($0)) }
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                SectionTitle(title: "Results", count: nil)
                Text(words(admits, waiting.count)).font(.nx(.subheadline)).foregroundStyle(.secondary)
                Spacer(minLength: 0)
                if admits.count > 1 {
                    Button(comparing ? "Close" : "Compare offers") { withAnimation(Kit.spring) { comparing.toggle() } }
                        .buttonStyle(KitButtonStyle(kind: comparing ? .plain : .tone, small: true))
                        .accessibilityLabel(comparing ? "Close the comparison" : "Compare offers")
                        .accessibilityIdentifier("results-compare")
                }
            }
            if comparing && admits.count > 1 {
                CompareOffers(model: model, admits: admits, canDecide: canDecide, canCommit: canCommit, go: go)
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 250), spacing: 10, alignment: .top)], spacing: 10) {
                ForEach((comparing && admits.count > 1 ? [] : admits) + waiting + closed) { s in card(s, admits) }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("apps-results")
        .task {
            let folder = store.folder
            let can = await Task.detached(priority: .utility) { () -> (Bool, Bool) in
                (SharedBackend.shared.knows("appDecisionSet", folder: folder), SharedBackend.shared.knows("appsCommit", folder: folder))
            }.value
            canDecide = can.0
            canCommit = can.1
        }
    }

    private func words(_ admits: [School], _ waiting: Int) -> String {
        if admits.isEmpty { return waiting == 0 ? "" : "\(waiting) waiting" }
        return "\(admits.count) admitted" + (waiting == 0 ? "" : ", \(waiting) waiting") + (admits.first { OfferTable.isGoing($0) }.map { ", going to \($0.short)" } ?? "")
    }

    private func card(_ s: School, _ admits: [School]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Button { go(.school(s.id)) } label: {
                    Text(s.short).font(.nx(.subheadline, .semibold)).foregroundStyle(Kit.ink).lineLimit(1)
                        .frame(maxWidth: .infinity, minHeight: 40, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("results-school-\(s.id)")
                ResultSaid(school: s, menu: canDecide && store.snapshot.readOnlyReason == nil)
            }
            Button { go(.school(s.id)) } label: {
                Text(next(s).text).font(.nx(.footnote)).foregroundStyle(next(s).ask ? Theme.accent : .secondary)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, minHeight: 30, alignment: .topLeading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if canCommit && store.snapshot.readOnlyReason == nil && result(s) == "admitted" { GoingButton(school: s, admits: admits).padding(.bottom, 6) }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .background(Kit.rests, in: RoundedRectangle(cornerRadius: 12))
        .accessibilityElement(children: .contain)
    }

    /// What is next for it, and whether that asks him for something (its page has the place to say it).
    private func next(_ s: School) -> (text: String, ask: Bool) {
        let d = AppsResults.decision(s.raw)
        if d?.result == "admitted" {
            if let net = AppsResults.offer(s.raw)?.net { return ("\(AppsResults.money(net)) a year", false) }
            return ("the offer: add it on its page", true)
        }
        if AppsResults.waitsForResult(d) {
            if let day = AppsSeason.answerDay(s) {
                let n = Days.between(model.today, day)
                return ("results \(Days.label(day)) · \(n > 1 ? "\(n) days left" : AppsSeason.inDays(n))", false)
            }
            return ("results: pick the day", true)
        }
        return (d?.at.map { SiteFacts.fmtDate($0) } ?? "", false)
    }
}
