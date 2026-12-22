import SwiftUI
import NexusCore

/// Your picks on the Tracker and a school's page (Dec 22 2026; the laptop's PicksPanel): a row for every set of prompts a school lets him
/// choose from (the UC's 4 of 8, one of Rice's two, Northwestern's optional ones) with what he picked. Pick opens the prompts in full; only
/// the ones he saves are on the essay board.
struct YourPicks: View {
    @Environment(NexusStore.self) private var store
    let model: AppsModel
    let sets: [PickSet]
    /// On a school's own page: no heading, and the school isn't named again.
    var one = false
    @State private var picking: PickSet?

    var body: some View {
        if !sets.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                if !one {
                    HStack(alignment: .firstTextBaseline) {
                        SectionTitle(title: "Your picks", count: nil)
                        Spacer()
                        Text(headline).font(.nx(.caption)).foregroundStyle(.secondary).accessibilityIdentifier("apps-picks-left")
                    }
                }
                VStack(spacing: 0) {
                    ForEach(sets) { g in
                        if g.id != sets.first?.id { Divider().padding(.leading, one ? 0 : 12) }
                        row(g)
                    }
                }
                .background(one ? Color.clear : Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))
            }
            .sheet(item: $picking) { g in PicksSheet(group: g, model: model) }
        }
    }

    private var headline: String {
        let left = sets.filter { $0.open && !$0.sent }.count
        if left == 0 { return "only the prompts you answer go on the board" }
        return left == 1 ? "1 school still to pick" : "\(left) schools still to pick"
    }

    private func row(_ g: PickSet) -> some View {
        Button { picking = g } label: {
            HStack(alignment: .center, spacing: 10) {
                VStack(alignment: .leading, spacing: 4) {
                    if !one { Text(PicksText.school(g)).font(.nx(.subheadline, .semibold)) }
                    Text(PicksText.rule(g)).font(.nx(.caption)).foregroundStyle(.secondary)
                    Text(PicksText.picked(g)).font(.nx(.subheadline)).foregroundStyle(g.picked.isEmpty ? Color.secondary : Color.primary)
                }
                Spacer(minLength: 0)
                Text(g.open ? "Pick" : "Change").font(.nx(.subheadline, .medium)).foregroundStyle(Theme.accent)
            }
            .padding(.horizontal, one ? 0 : 12).padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(store.snapshot.readOnlyReason != nil)
        .accessibilityIdentifier("apps-pick-\(g.id)")
    }
}

/// The words a set to pick from is shown with.
enum PicksText {
    static func school(_ g: PickSet) -> String { g.sys.flatMap { Apps.system($0)?.short } ?? g.school.short }
    static func rule(_ g: PickSet) -> String {
        let limit = g.limitText
        let said = g.lim.map { g.name.contains(String($0)) } ?? true
        let start = g.name.isEmpty ? g.rule : "\(g.name): \(g.rule)"
        return said || limit.isEmpty ? start : "\(start), \(limit)"
    }
    static func picked(_ g: PickSet) -> String {
        if g.picked.isEmpty { return g.open ? "Not picked yet" : "Answering none" }
        return g.list.filter { g.picked.contains($0.id) }.map(\.short).joined(separator: ", ")
    }
}

/// The prompts of a set in full, to tick the ones he answers. One to pick: another takes its place; more: the rest wait while it is full.
struct PicksSheet: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let group: PickSet
    let model: AppsModel
    @State private var picked: Set<String> = []

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(group.list) { q in line(q) }
                } footer: {
                    Text(footer)
                }
            }
            .navigationTitle(PicksText.school(group))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(group.min == 0 && picked.isEmpty ? "Answer none" : "Save \(picked.count) of \(group.max)") { save() }
                        .disabled(!canSave)
                        .accessibilityIdentifier("picks-save")
                }
            }
            .onAppear { picked = Set(group.picked) }
        }
    }

    private var footer: String {
        let campuses = group.sys == nil ? "" : " They are one set for every \(PicksText.school(group)) campus on your list."
        return "\(PicksText.rule(group)). Only the ones you pick go on the essay board.\(campuses)"
    }
    /// An optional set still to decide can be saved with none.
    private var canSave: Bool {
        if picked.count > group.max { return false }
        if picked != Set(group.picked) { return true }
        return group.open && group.min == 0 && picked.isEmpty
    }

    private func line(_ q: PickSet.Option) -> some View {
        let on = picked.contains(q.id)
        let full = group.max > 1 && picked.count >= group.max && !on
        return Button { flip(q.id) } label: {
            HStack(alignment: .top) {
                Image(systemName: on ? "checkmark.circle.fill" : "circle").foregroundStyle(on ? Theme.accent : Color.secondary)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(q.short).font(.nx(.subheadline, .semibold))
                        if q.essay?.done == true { Chip(text: "written", color: Theme.accent) }
                    }
                    Text(q.title).font(.nx(.caption)).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(full)
        .opacity(full ? 0.5 : 1)
        .accessibilityIdentifier("pick-option")
        .accessibilityLabel(q.short)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func flip(_ id: String) {
        if picked.contains(id) { picked.remove(id) } else if group.max == 1 { picked = [id] } else { picked.insert(id) }
    }
    private func save() {
        let ids = group.list.map(\.id).filter { picked.contains($0) }
        AppsData.shared.edit(store) { e, m in try e.setPicks(group, ids, model: m) }
        dismiss()
    }
}

/// A set nothing is picked from yet, on the essay board: one card for the lot, not one per prompt.
struct PickCard: View {
    @Environment(NexusStore.self) private var store
    let group: PickSet
    let model: AppsModel
    @State private var picking = false

    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            Image(systemName: "checklist").font(.system(size: 16)).foregroundStyle(.secondary).frame(width: 18)
            Circle().fill(store.schoolColor(group.school.id)).frame(width: 8, height: 8)
            VStack(alignment: .leading, spacing: 2) {
                Text("\(group.school.short) · \(group.rule)").font(.nx(.caption, .semibold)).foregroundStyle(.secondary)
                Text(group.list.map(\.short).joined(separator: ", or ")).font(.nx(.subheadline))
            }
            Spacer(minLength: 0)
            Button("Pick") { picking = true }
                .buttonStyle(KitButtonStyle(kind: .tone, small: true))
                .disabled(store.snapshot.readOnlyReason != nil)
                .accessibilityIdentifier("board-pick")
        }
        .sheet(isPresented: $picking) { PicksSheet(group: group, model: model) }
    }
}

/// A school's run of one-line answers (USC's ten) as one line on the essay board: how many are written; a tap opens each with its tick.
struct ShortAnswersLine: View {
    let fold: ShortAnswers
    let model: AppsModel
    var go: (Screen) -> Void
    @Environment(NexusStore.self) private var store
    @State private var open = false

    var body: some View {
        let done = fold.essays.filter(\.done).count
        let all = done == fold.essays.count
        let sent = model.sentDocs(fold.school) != nil
        VStack(alignment: .leading, spacing: 6) {
            Button { withAnimation(.snappy(duration: 0.2)) { open.toggle() } } label: {
                HStack(spacing: 8) {
                    Image(systemName: all ? "checkmark.circle.fill" : "circle").font(.system(size: 18)).foregroundStyle(all ? Theme.accent : Color.secondary)
                    Circle().fill(store.schoolColor(fold.school)).frame(width: 8, height: 8)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(model.school(fold.school)?.short ?? fold.school).font(.nx(.caption, .semibold)).foregroundStyle(sent ? Theme.sent : Color.secondary)
                            if sent { Chip(text: "sent", color: Theme.sent) }
                            Text(all ? "written" : "\(done) of \(fold.essays.count) written").font(.nx(.caption)).foregroundStyle(.secondary)
                        }
                        Text("\(fold.essays.count) short answers").font(.nx(.subheadline))
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right").font(.nx(.caption, .semibold)).foregroundStyle(.secondary).rotationEffect(.degrees(open ? 90 : 0))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("board-shorts")
            if open {
                ForEach(fold.essays) { e in EssayLine(essay: e, model: model, master: false, cut: "", go: go) }
            }
        }
        .padding(.vertical, sent ? 4 : 0).padding(.horizontal, sent ? 6 : 0)
        .background { if sent && !open { RoundedRectangle(cornerRadius: 8).fill(Theme.sent.opacity(0.12)) } }
    }
}

/// On a school's page: the prompts found for it that he doesn't answer (undeclared applicants only, taken off), each with why, to put back.
struct OffBoardPrompts: View {
    @Environment(NexusStore.self) private var store
    let school: School
    @State private var open = false

    var body: some View {
        let off = Apps.offBoard(school)
        if !off.isEmpty {
            Button { open.toggle() } label: {
                Text("\(open ? "Hide" : "Show") \(off.count) prompt\(off.count == 1 ? "" : "s") you don't answer").font(.nx(.caption, .medium)).foregroundStyle(Theme.accent)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("school-prompts-off")
            if open {
                ForEach(off, id: \.t) { q in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(q.t).font(.nx(.subheadline)).foregroundStyle(.secondary)
                        HStack {
                            if let why = q.na, !why.isEmpty { Text(why).font(.nx(.caption)).foregroundStyle(.secondary) }
                            Spacer(minLength: 0)
                            Button("Put on the board") { AppsData.shared.edit(store) { e, _ in try e.putBack(q, of: school) } }
                                .buttonStyle(KitButtonStyle(kind: .tone, small: true))
                                .disabled(store.snapshot.readOnlyReason != nil)
                                .accessibilityIdentifier("school-prompt-back")
                        }
                    }
                }
            }
        }
    }
}
