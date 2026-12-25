import NexusCore
import SwiftUI

/// How someone gets on with a course he gave them, as on the laptop's Health tab (nexus `desktop/src/clients/Progress.tsx`): topics done, the
/// time, what was right first time, each test's mark, and its lessons one by one behind a press.
struct ClientCourseCard: View {
    let course: ClientCourse
    @State private var each = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 1) {
                Text(course.name).font(.nx(.headline, .semibold)).foregroundStyle(Kit.ink).accessibilityAddTraits(.isHeader)
                if let d = course.date { Text("Last heard \(MadeAgo.ago(min(d, Date()), now: Date()))").font(.nx(.footnote)).foregroundStyle(Kit.muted) }
            }
            VStack(alignment: .leading, spacing: 6) {
                Text("\(course.topicsDone) of \(course.topicsTotal) topics done").font(.nx(.body, .semibold)).foregroundStyle(Kit.ink)
                    .accessibilityIdentifier("client-course-topics")
                ProgressView(value: course.share).tint(Theme.accent).accessibilityHidden(true)
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 110), spacing: 12, alignment: .topLeading)], alignment: .leading, spacing: 10) {
                ForEach(course.facts) { f in
                    VStack(alignment: .leading, spacing: 1) {
                        Text(f.name).font(.nx(.footnote)).foregroundStyle(Kit.muted)
                        Text(f.value).font(.nx(.subheadline, .medium)).foregroundStyle(Kit.ink)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            if !course.lessons.isEmpty {
                Button { withAnimation(Kit.spring) { each.toggle() } } label: {
                    HStack(spacing: 6) {
                        Text("Each lesson")
                        Image(systemName: each ? "chevron.up" : "chevron.down").imageScale(.small)
                    }
                }
                .buttonStyle(.kit)
                .accessibilityValue(each ? "Open" : "Closed")
                .accessibilityIdentifier("client-course-each")
                if each {
                    ForEach(Array(course.lessons.enumerated()), id: \.offset) { _, l in lesson(l) }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .kitSurface()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("client-course")
    }

    private func lesson(_ l: ClientCourse.Lesson) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: "checkmark").imageScale(.small).foregroundStyle(Theme.accent).opacity(l.done ? 1 : 0).frame(width: 18)
            VStack(alignment: .leading, spacing: 1) {
                Text(l.topic == nil ? "\(l.title), extra" : l.title).font(.nx(.subheadline)).foregroundStyle(l.done ? Kit.ink : Kit.muted)
                if !l.words.isEmpty { Text(l.words).font(.nx(.footnote)).foregroundStyle(Kit.muted) }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([l.title, l.done ? "done" : "not done yet", l.words].filter { !$0.isEmpty }.joined(separator: ", "))
        .accessibilityIdentifier("client-course-lesson")
    }
}
