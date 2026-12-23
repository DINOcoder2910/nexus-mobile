import SwiftUI
import NexusCore

/// Submitted essays on the Tracker (Dec 21 2026; the laptop's AppsSent.tsx): each school whose application is all sent (the UC's campuses
/// as one row), newest sent first, with the docs holding the final essays it got (`final_docs:` on its workstream.yaml, every campus of a
/// system alike) and the prompts it holds that link a doc of their own. Its prompts on the essay board take the same violet.
struct SubmittedEssays: View {
    @Environment(NexusStore.self) private var store
    let model: AppsModel
    var go: (Screen) -> Void

    var body: some View {
        let rows = model.sentRows
        if !rows.isEmpty {
            let linked = rows.filter { !$0.docs.isEmpty }.count
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline) {
                    SectionTitle(title: "Submitted essays", count: nil)
                    Spacer()
                    Text(linked == rows.count ? "the final essays each school got" : "\(linked) of \(rows.count) schools linked")
                        .font(.nx(.caption)).foregroundStyle(.secondary)
                        .accessibilityIdentifier("apps-sent-count")
                }
                VStack(spacing: 0) {
                    ForEach(Array(rows.enumerated()), id: \.element.id) { i, r in
                        if i > 0 { Divider().padding(.leading, 12) }
                        SentLine(row: r, model: model, go: go)
                    }
                }
                .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))
                .overlay(alignment: .leading) { UnevenRoundedRectangle(topLeadingRadius: 12, bottomLeadingRadius: 12).fill(Theme.sent).frame(width: 3) }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("apps-sent")
        }
    }
}

/// One sent school: its name (opens its page), campuses and day sent, each final essays doc (tap opens it, the menu changes, renames or
/// removes it, with Undo), its prompts' own docs, and Link the final essays.
struct SentLine: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.openURL) private var openURL
    let row: SentRow
    let model: AppsModel
    var go: (Screen) -> Void
    @State private var asking: Ask?
    @State private var url = ""
    @State private var title = ""

    enum Ask: Identifiable { case add, change(Int), rename(Int); var id: String { "\(self)" } }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Button { go(.school(row.school.id)) } label: { Text(row.name).font(.nx(.subheadline, .semibold)).foregroundStyle(Theme.sent) }
                    .buttonStyle(.plain)
                Text((row.campuses.count > 1 ? "\(row.campuses.count) campuses · " : "") + "sent \(SiteFacts.fmtDate(row.applied, year: false))")
                    .font(.nx(.caption)).foregroundStyle(.secondary)
                Spacer(minLength: 0)
            }
            FlowRow {
                ForEach(Array(row.docs.enumerated()), id: \.element.url) { i, d in
                    Menu {
                        Button { open(d.url) } label: { Label("Open the doc", systemImage: "doc.text") }
                        Button { url = d.url; title = d.title; asking = .change(i) } label: { Label("Change the link", systemImage: "link") }
                        Button { title = d.title; asking = .rename(i) } label: { Label("Rename", systemImage: "pencil") }
                        Button(role: .destructive) { save(row.docs.enumerated().filter { $0.offset != i }.map(\.element), "\(row.name): link removed") } label: {
                            Label("Remove the link", systemImage: "trash")
                        }
                    } label: {
                        Label(d.title.isEmpty ? "Final essays" : d.title, systemImage: "doc.text.fill").font(.nx(.subheadline, .medium))
                            .padding(.horizontal, 10).padding(.vertical, 5)
                            .background(Theme.sent.opacity(0.14), in: Capsule())
                            .foregroundStyle(Theme.sent)
                    } primaryAction: { open(d.url) }
                    .accessibilityIdentifier("sent-doc-open")
                }
                ForEach(row.essays) { e in
                    Button { open(e.doc) } label: {
                        Label(e.docTitle.isEmpty ? e.title : e.docTitle, systemImage: "doc.text").font(.nx(.caption)).lineLimit(1)
                            .padding(.horizontal, 8).padding(.vertical, 4)
                            .background(Color(uiColor: .tertiarySystemFill), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("sent-essay-open")
                }
                Button { url = ""; title = "Final essays"; asking = .add } label: {
                    Label(row.docs.isEmpty ? "Link the final essays" : "Add", systemImage: "link.badge.plus").font(.nx(.subheadline))
                }
                .accessibilityIdentifier("sent-doc-link")
                .disabled(store.snapshot.readOnlyReason != nil)
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 10)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("apps-sent-row")
        .alert(alertTitle, isPresented: Binding(get: { asking != nil }, set: { if !$0 { asking = nil } })) {
            if !renaming {
                TextField("https://docs.google.com/…", text: $url).textInputAutocapitalization(.never).keyboardType(.URL).autocorrectionDisabled()
            }
            TextField("Name it", text: $title)
            Button("Save") { commit() }
            Button("Cancel", role: .cancel) { asking = nil }
        } message: { Text("The doc with the essays you sent \(row.name). Only the link is kept, never anything from the doc.") }
    }

    private var renaming: Bool { if case .rename = asking { return true }; return false }
    private var alertTitle: String {
        switch asking { case .rename: return "Rename the doc"; case .change: return "Change the link"; default: return "Link the final essays" }
    }

    private func open(_ s: String) { if let u = URL(string: s) { openURL(u) } }

    private func commit() {
        let u = url.trimmingCharacters(in: .whitespacesAndNewlines), t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        var docs = row.docs
        switch asking {
        case .add: docs.append(FinalDoc(url: u, title: t)); save(docs, "\(row.name): final essays linked")
        case .change(let i) where i < docs.count: docs[i] = FinalDoc(url: u, title: t); save(docs, "\(row.name): link changed")
        case .rename(let i) where i < docs.count: docs[i].title = t; save(docs, "\(row.name): doc renamed")
        default: break
        }
        asking = nil
    }

    private func save(_ docs: [FinalDoc], _ message: String) {
        AppsData.shared.edit(store) { e, m in try e.setFinalDocs(row.school, docs, model: m, message: message) }
    }
}
