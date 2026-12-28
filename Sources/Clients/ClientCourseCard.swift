import NexusCore
import SwiftUI

/// How someone gets on with a course he gave them, as on the laptop's Health tab (nexus `desktop/src/clients/Progress.tsx`): when it was begun
/// and last worked on, topics done, the time, what was right first time, each test's mark and moment, and its lessons one by one with when each
/// was, a press for each time it was worked on.
struct ClientCourseCard: View {
    let course: ClientCourse
    let look: ClientCourseLook
    /// the lessons that are open
    @State private var open: Set<Int> = []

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
            ClientFacts(facts: look.facts)
            if let missing = look.missing { ClientKnownLine(text: missing) }
            if !look.lessons.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    Text("Lessons").font(.nx(.subheadline, .semibold)).foregroundStyle(Kit.ink).accessibilityAddTraits(.isHeader)
                    ForEach(look.lessons) { l in lesson(l) }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .kitSurface()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("client-course")
    }

    @ViewBuilder private func lesson(_ l: ClientCourseLook.Lesson) -> some View {
        if l.sat.isEmpty {
            row(l, nil)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(l.spoken)
                .accessibilityIdentifier("client-course-lesson")
        } else {
            let shown = open.contains(l.id)
            Button { withAnimation(Kit.spring) { if shown { open.remove(l.id) } else { open.insert(l.id) } } } label: { row(l, shown).contentShape(Rectangle()) }
                .buttonStyle(.plain)
                .accessibilityLabel(l.spoken)
                .accessibilityValue(shown ? "Open" : "Closed")
                .accessibilityIdentifier("client-course-lesson")
            if shown {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(Array(l.sat.enumerated()), id: \.offset) { _, s in sat(s) }
                }
                .padding(.leading, 26)
                .padding(.bottom, 8)
            }
        }
    }

    private func row(_ l: ClientCourseLook.Lesson, _ shown: Bool?) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: "checkmark").imageScale(.small).foregroundStyle(Theme.accent).opacity(l.done ? 1 : 0).frame(width: 18)
            VStack(alignment: .leading, spacing: 1) {
                Text(l.extra ? "\(l.title), extra" : l.title).font(.nx(.subheadline)).foregroundStyle(l.done || shown != nil ? Kit.ink : Kit.muted)
                if !l.when.isEmpty { Text(l.when).font(.nx(.footnote)).foregroundStyle(Kit.ink) }
                if !l.words.isEmpty { Text(l.words).font(.nx(.footnote)).foregroundStyle(Kit.muted) }
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: 4)
            if let shown { Image(systemName: shown ? "chevron.down" : "chevron.right").font(.nx(.caption2)).foregroundStyle(Kit.muted) }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.vertical, 6)
        .frame(minHeight: shown == nil ? nil : 44)
    }

    /// "Fri 25 Dec, 8:10 to 8:28 PM" over "18m, 2 of 2 right first time"
    private func sat(_ s: ClientCourse.SatLine) -> some View {
        let how: [String] = [s.length, s.first.isEmpty ? "" : s.first + " right first time"].filter { !$0.isEmpty }
        return VStack(alignment: .leading, spacing: 1) {
            Text(s.when.isEmpty ? s.day : "\(s.day), \(s.when)").font(.nx(.footnote)).foregroundStyle(Kit.ink)
            if !how.isEmpty { Text(how.joined(separator: ", ")).font(.nx(.footnote)).foregroundStyle(Kit.muted) }
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(s.spoken)
        .accessibilityIdentifier("client-course-sat")
    }
}
