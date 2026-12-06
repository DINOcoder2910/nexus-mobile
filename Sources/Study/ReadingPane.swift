import SwiftUI
import NexusCore

/// Smart reading, as the laptop's (nexus desktop/src/board/reading.tsx, backend reading.rs `readingPage`): beside a PDF, the
/// syllabus points the page in view covers and the question bank's questions most like it. Worked out on the iPad from the bank's
/// own sorted questions, with no Claude. It follows the page as you scroll; a question opens on its own page of the bank.
struct ReadingPane: View {
    @Environment(NexusStore.self) private var store
    let path: String
    /// the page in view, from 0
    let page: Int
    let close: () -> Void

    /// the subject picked from the menu (nil: the one the PDF is filed under, else the bank most like the page)
    @State private var subject: String?
    @State private var got: JSONValue?
    @State private var failed: String?

    private static let markNames: [String: String] = ["done": "Done", "hard": "Hard", "review": "Review later"]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            head.padding(.horizontal, 14).padding(.vertical, 10)
            Divider()
            ScrollView {
                content.frame(maxWidth: .infinity, alignment: .leading).padding(14)
            }
        }
        .background(Kit.paper)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("reading-pane")
        .task(id: "\(path)#\(page)#\(subject ?? "")") { await load() }
    }

    // MARK: pieces

    private var head: some View {
        HStack(spacing: 8) {
            Label("Syllabus", systemImage: "list.bullet.rectangle").font(.nx(.headline)).foregroundStyle(Kit.ink)
            Text("page \(page + 1)").font(.nx(.caption)).foregroundStyle(.secondary).accessibilityIdentifier("reading-page")
            Spacer(minLength: 4)
            let subjects = got?["subjects"]?.array ?? []
            if subjects.count > 1 {
                Menu {
                    ForEach(Array(subjects.enumerated()), id: \.offset) { _, s in
                        Button(s["name"]?.string ?? "") { subject = s["id"]?.string }
                    }
                } label: {
                    Text(subjectName).font(.nx(.caption, .medium)).lineLimit(1)
                }
                .accessibilityIdentifier("reading-subject")
            }
            Button { close() } label: { Image(systemName: "xmark").font(.nx(.footnote, .semibold)) }
                .buttonStyle(.borderless)
                .accessibilityLabel("Close Syllabus")
                .accessibilityIdentifier("reading-close")
        }
    }

    private var subjectName: String {
        let id = got?["subject"]?.string
        let s = (got?["subjects"]?.array ?? []).first { $0["id"]?.string == id }
        return s?["name"]?.string ?? "Subject"
    }

    @ViewBuilder
    private var content: some View {
        if let failed {
            Text(failed).font(.nx(.footnote)).foregroundStyle(.secondary)
        } else if let v = got {
            result(v)
        } else {
            ProgressView().frame(maxWidth: .infinity).padding(.top, 20)
        }
    }

    @ViewBuilder
    private func result(_ v: JSONValue) -> some View {
        let units = v["units"]?.array ?? []
        let here = v["here"]?.array ?? []
        let like = v["questions"]?.array ?? []
        let sid = v["subject"]?.string ?? ""
        VStack(alignment: .leading, spacing: 14) {
            if (v["subjects"]?.array ?? []).isEmpty {
                Text("No subject has a question bank yet. Once a paper's questions are sorted in Study › Bank, this shows the syllabus points each page covers and the questions on them.")
                    .font(.nx(.footnote)).foregroundStyle(.secondary)
                    .accessibilityIdentifier("reading-none")
            } else if let b = v["building"], b.object != nil {
                building(b)
            } else {
                if units.isEmpty && here.isEmpty && like.isEmpty {
                    Text(emptyLine(v)).font(.nx(.footnote)).foregroundStyle(.secondary).accessibilityIdentifier("reading-empty")
                }
                if !units.isEmpty {
                    section("Syllabus points")
                    ForEach(Array(units.enumerated()), id: \.offset) { _, u in unitRow(u) }
                }
                if !here.isEmpty {
                    section("On this page")
                    ForEach(Array(here.enumerated()), id: \.offset) { _, q in questionRow(q, subject: sid, own: true) }
                }
                if !like.isEmpty {
                    section("Questions like it")
                    ForEach(Array(like.enumerated()), id: \.offset) { _, q in questionRow(q, subject: sid, own: false) }
                }
            }
        }
    }

    private func emptyLine(_ v: JSONValue) -> String {
        let words = Int(v["words"]?.number ?? 0)
        if words == 0 { return "This page has no words to read (a picture, or a scan without text)." }
        return "Nothing in the \(subjectName) bank is like this page."
    }

    private func building(_ b: JSONValue) -> some View {
        let done = b["done"]?.number ?? 0
        let total = max(b["total"]?.number ?? 0, 1)
        return VStack(alignment: .leading, spacing: 8) {
            Text("Reading the \(subjectName) bank's papers the first time: \(Int(done)) of \(Int(total)). It's kept after this.")
                .font(.nx(.footnote)).foregroundStyle(.secondary)
            ProgressView(value: min(done, total), total: total)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("reading-building")
    }

    private func section(_ t: String) -> some View {
        Text(t.uppercased()).font(.nx(.caption2, .semibold)).foregroundStyle(.secondary).padding(.top, 2)
    }

    private func unitRow(_ u: JSONValue) -> some View {
        let code = u["code"]?.string ?? ""
        let title = u["title"]?.string ?? ""
        let own = u["own"]?.bool == true
        let share = u["share"]?.number ?? 0
        let status = u["status"]?.string ?? ""
        let pct = own ? "its own" : "\(Int((share * 100).rounded()))%"
        return HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(code).font(.nx(.subheadline, .semibold)).foregroundStyle(Theme.accent)
            Text(title.isEmpty ? code : title).font(.nx(.subheadline)).foregroundStyle(Kit.ink).lineLimit(2)
            Spacer(minLength: 4)
            if !status.isEmpty { Text(statusName(status)).font(.nx(.caption2)).foregroundStyle(.secondary) }
            Text(pct).font(.nx(.caption)).foregroundStyle(.secondary).monospacedDigit()
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("reading-unit")
    }

    private func statusName(_ s: String) -> String {
        switch s {
        case "done": return "covered"
        case "partial": return "partly"
        case "not-yet": return "not yet"
        default: return s
        }
    }

    private func questionRow(_ q: JSONValue, subject sid: String, own: Bool) -> some View {
        let paper = q["paper"]?.string ?? ""
        let key = q["q"]?.string ?? ""
        let title = q["title"]?.string ?? ((paper as NSString).lastPathComponent as NSString).deletingPathExtension
        let topics = (q["topics"]?.array ?? []).compactMap(\.string).joined(separator: ", ")
        let marks = q["marks"]?.number
        let mark = q["mark"]?.string.flatMap { Self.markNames[$0] }
        let name = own ? BankRow.qName(key) : "\(title) · \(BankRow.qName(key))"
        var facts: [String] = []
        if !topics.isEmpty { facts.append(topics) }
        if let marks { facts.append("\(Int(marks)) marks") }
        if let mark { facts.append(mark) }
        let line = facts.joined(separator: " · ")
        return NavigationLink {
            BankQuestionView(workstreamId: sid, paper: paper, q: key)
        } label: {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(name).font(.nx(.subheadline, .medium)).foregroundStyle(Kit.ink).lineLimit(2)
                    if !line.isEmpty { Text(line).font(.nx(.caption)).foregroundStyle(.secondary).lineLimit(1) }
                }
                Spacer(minLength: 4)
                Image(systemName: "chevron.right").font(.nx(.caption)).foregroundStyle(.tertiary)
            }
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(sid.isEmpty || paper.isEmpty)
        .accessibilityIdentifier(own ? "reading-here" : "reading-question")
    }

    // MARK: asking the backend

    /// The page's reading; while the subject's bank is first being read, asked again until it is ready. Scrolling past pages
    /// quickly asks only for the one you stop on.
    private func load() async {
        try? await Task.sleep(for: .milliseconds(250))
        let folder = store.folder
        var args: [(String, JSONValue)] = [("path", .string(path)), ("page", .number(Double(page)))]
        if let subject { args.append(("subject", .string(subject))) }
        let asked = args
        while !Task.isCancelled {
            do {
                let v = try await Task.detached(priority: .userInitiated) { try SharedBackend.shared.call("readingPage", asked, folder: folder) }.value
                if Task.isCancelled { return }
                got = v
                failed = nil
                if v["building"]?.object == nil { return }
            } catch let e {
                if Task.isCancelled { return }
                failed = "Couldn't read this page: \(e.localizedDescription)"
                return
            }
            try? await Task.sleep(for: .milliseconds(1200))
        }
    }
}
