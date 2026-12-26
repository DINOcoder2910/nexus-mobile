import SwiftUI
import NexusCore

/// The test log on a project's page, above its log (nexus docs/data-format.md "Test log"): the test's sentence, its chart, Log a try,
/// and the tries. A project with no test shows only a quiet button to start one; a core without the commands shows nothing.
struct TestLogSection: View {
    let workstream: Workstream
    @Environment(NexusStore.self) private var store

    /// what goes to the share sheet
    private struct Shared: Identifiable {
        let id = UUID()
        let items: [Any]
    }

    @State private var model = TestLogModel()
    @State private var logging = false
    @State private var starting = false
    @State private var editing = false
    @State private var opened: TestLog.Try?
    @State private var shared: Shared?
    @State private var all = false

    private var editable: Bool { store.snapshot.readOnlyReason == nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let tests = model.tests {
                if let d = model.detail {
                    head(d)
                    card(d, tests)
                    list(d)
                } else if tests.isEmpty && editable {
                    Button { starting = true } label: { Label("Test log", systemImage: "chart.bar") }
                        .font(.nx(.subheadline, .medium))
                        .buttonStyle(.bordered)
                        .accessibilityIdentifier("testlog-new")
                }
            }
        }
        .task(id: "\(workstream.id)|\(store.snapshot.loadedAt.timeIntervalSince1970)") { await model.load(store, project: workstream.id) }
        .sheet(isPresented: $logging) { TrySheet(model: model).environment(store) }
        .sheet(isPresented: $starting) { TestLogForm(model: model, project: workstream.id, editing: false).environment(store) }
        .sheet(isPresented: $editing) { TestLogForm(model: model, project: workstream.id, editing: true).environment(store) }
        .sheet(item: $opened) { t in TryEditSheet(model: model, attempt: t, editable: editable).environment(store) }
        .sheet(item: $shared) { s in TestLogShareSheet(items: s.items).presentationDetents([.medium, .large]) }
    }

    private func head(_ d: TestLog.Detail) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text("Test log").font(.nx(.title3, .semibold)).foregroundStyle(Kit.ink)
            Text("\(d.tries.count)").font(.nx(.subheadline)).foregroundStyle(Kit.muted)
            Spacer()
            if editable {
                Menu {
                    Button { editing = true } label: { Label("Edit the test", systemImage: "pencil") }
                    Button { starting = true } label: { Label("New test", systemImage: "plus") }
                } label: {
                    Image(systemName: "ellipsis").frame(width: 44, height: 32).contentShape(Rectangle())
                }
                .foregroundStyle(Kit.muted)
                .accessibilityLabel("Test options")
                .accessibilityIdentifier("testlog-more")
            }
        }
    }

    private func card(_ d: TestLog.Detail, _ tests: [TestLog.Summary]) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                title(d, tests)
                if !d.ask.isEmpty { Text(d.ask).font(.nx(.callout)).foregroundStyle(Kit.muted) }
            }
            if let h = d.sums.headline {
                Text(h).font(.nx(.title3, .semibold)).foregroundStyle(Kit.ink).accessibilityIdentifier("testlog-headline")
            } else {
                Text(d.tries.isEmpty ? "No tries yet." : "Nothing to count yet.").font(.nx(.callout)).foregroundStyle(Kit.muted)
            }
            if d.sums.overall.n > 0 {
                look(d)
                TestLogChart(sums: d.sums)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(TestLog.shareText(d))
                    .accessibilityIdentifier("testlog-chart")
            }
            if !d.tries.isEmpty {
                VStack(alignment: .leading, spacing: 2) {
                    Text(TestLog.countWords(d)).accessibilityIdentifier("testlog-counted")
                    if let few = TestLog.fewWords(d) { Text(few) }
                }
                .font(.nx(.footnote)).foregroundStyle(Kit.muted)
            }
            HStack(spacing: 10) {
                if editable {
                    Button { logging = true } label: { Label("Log a try", systemImage: "plus").frame(maxWidth: .infinity, minHeight: 50) }
                        .buttonStyle(.kitPrimary)
                        .accessibilityIdentifier("testlog-log")
                }
                if d.sums.overall.n > 0 { share(d) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .kitSurface()
    }

    @ViewBuilder
    private func title(_ d: TestLog.Detail, _ tests: [TestLog.Summary]) -> some View {
        if tests.count > 1 {
            Menu {
                ForEach(tests) { t in
                    Button {
                        model.picked = t.test
                        all = false
                        Task { await model.load(store) }
                    } label: {
                        if t.test == d.test { Label(t.title, systemImage: "checkmark") } else { Text(t.title) }
                    }
                }
            } label: {
                HStack(spacing: 6) {
                    Text(d.title).font(.nx(.body, .semibold)).multilineTextAlignment(.leading)
                    Image(systemName: "chevron.up.chevron.down").imageScale(.small).foregroundStyle(Kit.muted)
                }
                .foregroundStyle(Kit.ink)
                .frame(minHeight: 32)
                .contentShape(Rectangle())
            }
            .accessibilityIdentifier("testlog-pick")
        } else {
            Text(d.title).font(.nx(.body, .semibold)).foregroundStyle(Kit.ink)
        }
    }

    /// Which result, over what: kept with the test (trialSet `chart`), so every device shows the same one.
    private func look(_ d: TestLog.Detail) -> some View {
        let of = Binding<String>(get: { d.sums.of }, set: { chart(of: $0, by: d.sums.by) })
        let by = Binding<String>(get: { d.sums.by ?? "" }, set: { chart(of: d.sums.of, by: $0.isEmpty ? nil : $0) })
        return Menu {
            if d.results.count > 1 {
                Picker("Show", selection: of) { ForEach(d.results) { f in Text(f.name).tag(f.id) } }
            }
            Picker("By", selection: by) {
                ForEach(d.settings) { f in Text("By \(f.name)").tag(f.id) }
                Text("By day").tag("day")
                Text(d.sums.kind == .number ? "Each try in order" : "All tries together").tag("")
            }
        } label: {
            HStack(spacing: 5) {
                Text(TestLog.chartName(d)).font(.nx(.subheadline, .medium))
                if editable { Image(systemName: "chevron.up.chevron.down").imageScale(.small) }
            }
            .foregroundStyle(Kit.muted)
            .frame(minHeight: 32)
            .contentShape(Rectangle())
        }
        .disabled(!editable)
        .accessibilityIdentifier("testlog-look")
    }

    private func chart(of: String, by: String?) {
        Task { @MainActor in
            do {
                let c: JSONValue = .object([("of", .string(of)), ("by", by.map { .string($0) } ?? .null)])
                try await model.send("trialSet", [("chart", c)], store: store)
            } catch { store.toast = .init(message: TestLogModel.words(error)) }
            await model.load(store)
        }
    }

    // MARK: sharing

    private func share(_ d: TestLog.Detail) -> some View {
        Menu {
            Button { sharePicture(d) } label: { Label("Chart and sentence", systemImage: "chart.bar") }
            Button { shareCsv() } label: { Label("Every try, as a spreadsheet", systemImage: "tablecells") }
            Button {
                UIPasteboard.general.string = TestLog.shareText(d)
                store.toast = .init(message: "Copied")
            } label: { Label("Copy the words", systemImage: "doc.on.doc") }
        } label: {
            Image(systemName: "square.and.arrow.up").font(.nx(.body)).foregroundStyle(Kit.ink)
                .frame(width: 50, height: 50)
                .background(Kit.hover, in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
                .contentShape(Rectangle())
        }
        .accessibilityLabel("Share")
        .accessibilityIdentifier("testlog-share")
    }

    private func sharePicture(_ d: TestLog.Detail) {
        guard let png = TestLogPicture.png(d), let url = Self.temporary(d.test + ".png", png) else {
            store.toast = .init(message: "The picture couldn't be made.")
            return
        }
        shared = Shared(items: [url, TestLog.shareText(d)])
    }

    private func shareCsv() {
        Task { @MainActor in
            do {
                let folder = store.folder, id = workstream.id, test = model.detail?.test ?? ""
                let v = try await Task.detached(priority: .userInitiated) { () throws -> JSONValue in
                    try SharedBackend.shared.call("trialCsv", [("id", .string(id)), ("test", .string(test))], folder: folder)
                }.value
                guard let name = v["name"]?.string, let csv = v["csv"]?.string, let url = Self.temporary(name, Data(csv.utf8)) else { return }
                shared = Shared(items: [url])
            } catch { store.toast = .init(message: TestLogModel.words(error)) }
        }
    }

    private static func temporary(_ name: String, _ data: Data) -> URL? {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("test-log", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent(name)
        do { try data.write(to: url, options: .atomic) } catch { return nil }
        return url
    }

    // MARK: the tries

    @ViewBuilder
    private func list(_ d: TestLog.Detail) -> some View {
        if !d.tries.isEmpty {
            LazyVStack(spacing: 0) {
                ForEach(all ? d.tries : Array(d.tries.prefix(4))) { t in
                    if t.id != d.tries.first?.id { Kit.line.frame(height: 1) }
                    row(t, d)
                }
                if d.tries.count > 4 {
                    Kit.line.frame(height: 1)
                    Button(all ? "Show fewer" : "Show all \(TestLog.tries(d.tries.count))") { withAnimation(Kit.spring) { all.toggle() } }
                        .font(.nx(.subheadline, .medium))
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .accessibilityIdentifier("testlog-all")
                }
            }
            .kitSurface()
        }
    }

    private func row(_ t: TestLog.Try, _ d: TestLog.Detail) -> some View {
        let seen = TestLog.words(t.v, d.results), with = TestLog.words(t.v, d.settings)
        let day = Days.label(String(t.at.prefix(10))), time = String(t.at.dropFirst(11).prefix(5))
        return Button { opened = t } label: {
            HStack(alignment: .top, spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(seen.isEmpty ? (t.note.isEmpty ? "No result" : t.note) : seen).font(.nx(.body, .medium)).foregroundStyle(Kit.ink).lineLimit(2)
                    if !with.isEmpty { Text(with).font(.nx(.callout)).foregroundStyle(Kit.muted).lineLimit(2) }
                    if !t.note.isEmpty && !seen.isEmpty { Text(t.note).font(.nx(.callout)).foregroundStyle(Kit.muted).lineLimit(2) }
                    if t.out { Text(t.why.isEmpty ? "Left out of the chart" : "Left out of the chart: \(t.why)").font(.nx(.caption)).foregroundStyle(Kit.muted) }
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 8)
                if let p = t.photos.first { TestLogPhoto(path: p, side: 44) }
                VStack(alignment: .trailing, spacing: 2) {
                    Text(day)
                    Text(time)
                }
                .font(.nx(.caption)).monospacedDigit().foregroundStyle(Kit.muted)
            }
            .padding(.horizontal, 14).padding(.vertical, 10)
            .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
            .opacity(t.out ? 0.5 : 1)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("testlog-try")
    }
}
