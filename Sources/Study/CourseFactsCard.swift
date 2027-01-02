import SwiftUI
import QuickLook
import NexusCore

/// What a course's syllabus said, on the course's own page (the laptop's CourseFacts in SubjectFacts.tsx; backend `syllabusFacts`, from
/// `study/course.yaml`): when it meets, who teaches it, office hours, the rules, and the syllabus itself. SubjectPage reads it.
struct CourseFactsCard: View {
    @Environment(NexusStore.self) private var store
    let said: CourseSaid
    @State private var rules = false
    @State private var preview: URL?
    @Environment(\.horizontalSizeClass) private var across
    private var phone: Bool { Device.isPhonePage(across) }

    /// nil for a subject with no syllabus
    static func read(_ id: String, folder: URL) async -> CourseSaid? {
        guard let v = try? await Task.detached(priority: .userInitiated, operation: { try SharedBackend.shared.call("syllabusFacts", [("id", .string(id))], folder: folder) }).value else { return nil }
        return CourseSaid(v)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: phone ? 0 : 10) {
            PagePart("The course", page: "class", id: "course", count: said.head.isEmpty ? nil : said.head, startsOpen: true, gap: 10) {
                CourseHead(title: "The course", note: said.head.isEmpty ? nil : said.head)
            } content: {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(said.lines.enumerated()), id: \.offset) { i, l in
                    if i > 0 { Kit.line.frame(height: 1) }
                    row(l.kind) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(l.main).font(.nx(.callout, .medium)).foregroundStyle(Kit.ink)
                            if !l.rest.isEmpty { Text(l.rest).font(.nx(.footnote)).foregroundStyle(Kit.muted) }
                        }
                        .textSelection(.enabled)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("course-line")
                }
                if !said.rules.isEmpty {
                    if !said.lines.isEmpty { Kit.line.frame(height: 1) }
                    Button { withAnimation(Kit.snap) { rules.toggle() } } label: {
                        row("Rules") {
                            Text(said.rules.map(\.title).filter { !$0.isEmpty }.joined(separator: ", ")).font(.nx(.callout, .medium)).foregroundStyle(Kit.ink).multilineTextAlignment(.leading)
                            Spacer(minLength: 8)
                            Image(systemName: rules ? "chevron.up" : "chevron.down").font(.system(size: 12, weight: .medium)).foregroundStyle(Kit.muted)
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint(rules ? "Closes them" : "Opens them to read")
                    .accessibilityIdentifier("course-rules")
                    if rules {
                        VStack(alignment: .leading, spacing: 8) {
                            ForEach(Array(said.rules.enumerated()), id: \.offset) { _, r in
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(r.title).font(.nx(.callout, .medium)).foregroundStyle(Kit.ink)
                                    Text(r.text).font(.nx(.callout)).foregroundStyle(Kit.muted).fixedSize(horizontal: false, vertical: true)
                                }
                                .accessibilityElement(children: .combine)
                                .accessibilityIdentifier("course-rule")
                            }
                        }
                        .padding(.bottom, 12)
                    }
                }
                if let f = said.file {
                    Kit.line.frame(height: 1)
                    Button { show(f) } label: {
                        row("Syllabus") {
                            Text((f as NSString).lastPathComponent).font(.nx(.callout, .medium)).foregroundStyle(Kit.ink).multilineTextAlignment(.leading)
                            Spacer(minLength: 8)
                            if Days.isIso(said.read) { Text("read \(Days.past(said.read, today: store.today))").font(.nx(.footnote)).foregroundStyle(Kit.muted) }
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("course-syllabus")
                }
            }
            .cardOffPhone(phone, pad: 14)
            Text("A newer syllabus is read onto it on the laptop, from this page.").font(.nx(.footnote)).foregroundStyle(Kit.muted)
            }
        }
        .quickLookPreview($preview)
        .preferredColorScheme(ProcessInfo.processInfo.arguments.contains("-NexusTestDark") ? .dark : nil)
    }

    private func show(_ rel: String) {
        let url = store.folder.appendingPathComponent(rel)
        if PdfOpen.isPDF(url) { NexusPdf.shared.open(url, root: store.folder) } else { preview = url }
    }

    private func row<C: View>(_ kind: String, @ViewBuilder _ what: () -> C) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(kind).font(.nx(.footnote)).foregroundStyle(Kit.muted).frame(width: 64, alignment: .leading)
            what()
            Spacer(minLength: 0)
        }
        .padding(.vertical, 10)
        .frame(minHeight: 44)
        .contentShape(Rectangle())
    }
}
