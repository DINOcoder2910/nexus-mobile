import NexusCore
import SwiftUI
import UniformTypeIdentifiers

/// Reports on the iPad and iPhone, as the laptop's (nexus `desktop/src/reports`, docs/data-format.md "Live reports"): a sheet of
/// monthly figures kept as a dashboard and a report of every month. The list is this one, read from each report.json (its name and
/// `now`, the newest month in a sentence, which the report's page writes); a report itself is the laptop's own page (ReportPage.swift).
struct ReportsView: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.horizontalSizeClass) private var across
    @State private var list: [ReportLine]?
    @State private var problem: String?
    /// what is open over the list: a report, or a new one from the sheets picked
    @State private var open: ReportAsk?

    var body: some View {
        List {
            if let problem { ProblemNote(what: problem, action: { Task { await load() } }).bareRow() }
            if let list {
                if list.isEmpty {
                    first.bareRow()
                } else {
                    Section {
                        ForEach(list) { r in row(r) }
                    } footer: {
                        Button("Look at a sample, a tea company with invented figures") { open = .sample }
                            .font(.nx(.footnote, .medium)).foregroundStyle(Kit.muted).buttonStyle(.plain).padding(.top, 8)
                            .accessibilityIdentifier("report-sample")
                    }
                }
            } else if problem == nil {
                LoadingNote(what: "Reading your reports", rows: 3).bareRow()
            }
        }
        .contentMargins(.top, Device.isPhonePage(across) ? 4 : nil, for: .scrollContent)
        .navigationTitle("Reports")
        .navigationBarTitleDisplayMode(Device.isPhone ? .inline : .automatic)
        .phoneName("Reports", taken: 60)
        .toolbar {
            if let list, !list.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { pick() } label: { Label("New from a sheet", systemImage: "plus") }.accessibilityIdentifier("report-new")
                }
            }
        }
        .navigationDestination(item: $open) { ask in ReportPage(ask: ask) }
        .task(id: store.snapshot.loadedAt) { await load() }
        .onChange(of: open) { _, now in if now == nil { Task { await load() } } }
        .refreshable { await load() }
    }

    private func row(_ r: ReportLine) -> some View {
        Button { open = ReportAsk(id: r.id, name: r.name) } label: {
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(r.name).font(.nx(.headline, .semibold)).foregroundStyle(Kit.ink)
                    Spacer(minLength: 8)
                    if !r.month.isEmpty {
                        Text(r.fresh ? "\(r.monthName), new" : r.monthName).font(.nx(.footnote, r.fresh ? .semibold : .regular))
                            .foregroundStyle(r.fresh ? Theme.accent : Kit.muted)
                    }
                }
                Text(r.says.isEmpty ? "Open it to read its figures" : r.says).font(.nx(.subheadline)).foregroundStyle(Kit.muted)
                    .multilineTextAlignment(.leading)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("report-row-\(r.id)")
    }

    /// nothing yet: what a sheet needs, and a sample to look at
    private var first: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Start with a sheet").font(.nx(.title2, .semibold)).foregroundStyle(Kit.ink)
            Text("Pick an Excel or CSV file. A row for each month and name works best: Month, Product, Sales, and a Plan if there is one. Add the next month’s sheet when it comes, and the dashboard and its report move on by themselves.")
                .font(.nx(.callout)).foregroundStyle(Kit.muted).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 10) {
                Button("Choose a sheet") { pick() }.mainButton().accessibilityIdentifier("report-new")
                Button("Look at a sample") { open = .sample }.softButton().accessibilityIdentifier("report-sample")
            }
            .padding(.top, 4)
        }
        .frame(maxWidth: 560, alignment: .leading)
        .padding(.top, Device.isPhonePage(across) ? 4 : 24).padding(.bottom, 24)
    }

    private func pick() {
        FilePicker.pick(ReportAsk.types) { urls in if !urls.isEmpty { open = ReportAsk(id: "new", name: "New report", sheets: urls) } }
    }

    private func load() async {
        let folder = store.folder
        do {
            list = try await Task.detached(priority: .userInitiated) { try ReportLine.all(folder) }.value
            problem = nil
        } catch {
            problem = (error as? SharedBackend.Failure)?.description ?? error.localizedDescription
        }
    }
}

/// A report to open: one of his, the sample, or a new one from sheets just picked.
struct ReportAsk: Hashable, Identifiable {
    var id: String
    var name: String
    var sheets: [URL] = []

    static let sample = ReportAsk(id: "sample", name: "Sample report")
    static var types: [UTType] {
        var out: [UTType] = [.commaSeparatedText, .tabSeparatedText]
        if let x = UTType("org.openxmlformats.spreadsheetml.sheet") { out.append(x) }
        return out
    }
}

/// A report's line in the list.
struct ReportLine: Identifiable, Equatable, Sendable {
    var id: String
    var name: String
    /// the newest month (YYYY-MM), "" when it has no figures yet
    var month: String
    var says: String
    /// a month came in that he hasn't opened the report of
    var fresh: Bool

    var monthName: String {
        let p = month.split(separator: "-")
        guard p.count == 2, let m = Int(p[1]), (1...12).contains(m) else { return month }
        let names: [String] = ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"]
        return "\(names[m - 1]) \(p[0])"
    }

    /// Every report not put away, by name.
    static func all(_ folder: URL) throws -> [ReportLine] {
        // no reports/ yet: none
        guard FileManager.default.fileExists(atPath: folder.appendingPathComponent("reports", isDirectory: true).path) else { return [] }
        let dir = try SharedBackend.shared.call("dir", [("path", .string("reports"))], folder: folder)
        var out: [ReportLine] = []
        for e in dir["entries"]?.array ?? [] {
            guard e["dir"]?.bool == true, let id = e["name"]?.string, let r = try? saved(id, folder), r["off"]?.bool != true else { continue }
            let month = r["now"]?["month"]?.string ?? ""
            let read = r["read"]?.string ?? ""
            out.append(ReportLine(id: id, name: r["name"]?.string ?? id, month: month, says: r["now"]?["says"]?.string ?? "", fresh: !read.isEmpty && month > read))
        }
        return out.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    static func path(_ id: String) -> String { "reports/\(id)/report.json" }

    /// its report.json, nil when there is none
    static func saved(_ id: String, _ folder: URL) throws -> JSONValue? {
        let t = try SharedBackend.shared.call("readText", [("path", .string(path(id))), ("missingOk", .bool(true))], folder: folder)
        guard t["missing"]?.bool != true, let text = t["text"]?.string else { return nil }
        return try JSONValue.parse(text)
    }

    /// Undo of Put away.
    static func putBack(_ id: String, _ folder: URL) throws {
        guard let r = try saved(id, folder) else { return }
        try SharedBackend.shared.call("writeText", [("path", .string(path(id))), ("text", .string(r.setting("off", .bool(false)).text + "\n"))], folder: folder)
    }
}
