import SwiftUI
import AVFoundation
import Speech
import NexusCore

/// Where Study walk's page is: in front or not (its pill shows only when not), and whether a shortcut asked for a start.
@MainActor
@Observable
final class StudyWalkPlace {
    static let shared = StudyWalkPlace()
    /// how many of its pages are in front (one under each of two tabs: still one)
    var open = 0
    /// "Start a study walk" from Siri, Shortcuts or the Action button: the page starts it once Nexus is in front
    var startAsked = false
    private init() {}
}

enum StudyWalkText {
    /// A question's **bold** and *italic*, as its lesson writes them.
    static func marked(_ s: String) -> AttributedString {
        (try? AttributedString(markdown: s, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(s)
    }
}

/// His voice, or Nexus's, as bars: it follows `level`, and is a still line of dots while it is quiet. With Reduce Motion it doesn't move:
/// bars while there is sound, dots while there is none. A view of its own, so the page isn't drawn again with every sound.
struct StudyWalkWave: View {
    @Environment(\.accessibilityReduceMotion) private var still
    private static let shape: [Double] = [0.18, 0.4, 0.42, 0.26, 0.2, 0.3, 0.42, 0.2, 0.64, 0.78, 0.42, 0.38, 0.38, 0.28, 0.2, 0.7, 1, 0.5, 0.56, 0.92, 0.5, 0.18, 0.4, 0.74, 0.46, 0.6, 0.98, 0.68,
                                          0.22, 0.34, 0.28, 0.24, 0.42, 0.7, 0.54, 0.22, 0.4, 0.3, 0.2, 0.24, 0.34]

    var body: some View {
        let level = StudyWalkSession.shared.level
        let loud: Double = level <= 0.02 ? 0 : still ? 0.7 : min(1, 0.25 + level * 1.35)
        // (the bars change places as the sound does, so a steady voice isn't one picture growing and shrinking)
        let from = still || loud == 0 ? 0 : Int(level * 40) % Self.shape.count
        HStack(spacing: 3.4) {
            ForEach(0..<Self.shape.count, id: \.self) { i in
                Capsule().fill(loud == 0 ? Kit.faint : Theme.accent)
                    .frame(width: 4, height: 4 + 36 * loud * Self.shape[(i + from) % Self.shape.count])
            }
        }
        .frame(height: 40)
        .animation(still ? nil : .easeOut(duration: 0.22), value: level)
        .accessibilityHidden(true)
    }
}

// MARK: before the walk

struct StudyWalkStart: View {
    @Binding var chosen: String?
    /// the class the page was opened from
    let asked: String?
    /// the questions have been counted
    let read: Bool
    let start: () -> Void
    @Environment(NexusStore.self) private var store
    private var walk: StudyWalkSession { StudyWalkSession.shared }

    var body: some View {
        if walk.total == 0 {
            if read { nothing } else { ProgressView().controlSize(.large).accessibilityLabel("Reading the questions") }
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Answer exam questions out loud while you walk").font(.nx(.title2, .bold)).foregroundStyle(Kit.ink)
                            .fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
                        Text("AirPods in, press Start, lock the phone. Nexus asks, you answer, and it says what you missed.")
                            .font(.nx(.callout)).foregroundStyle(Kit.muted).fixedSize(horizontal: false, vertical: true)
                    }
                    if let none = without {
                        Text("\(none) has no questions to answer aloud: its questions need pen and paper.")
                            .font(.nx(.subheadline)).foregroundStyle(Kit.muted).fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("walk-none-here")
                    }
                    VStack(spacing: 0) {
                        row("All", nil, walk.total, walk.totalMinutes)
                        ForEach(walk.subjects) { s in
                            Divider().overlay(Kit.line).padding(.leading, 18)
                            row(s.name, s.id, s.count, s.minutes)
                        }
                    }
                    .background(Kit.rests, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
                .padding(.horizontal, 18).padding(.top, 10).padding(.bottom, 16)
            }
            .scrollBounceBehavior(.basedOnSize)
            .safeAreaInset(edge: .bottom, spacing: 0) { foot }
        }
    }

    /// The class he came from, when it has none.
    private var without: String? {
        guard let asked, !walk.subjects.contains(where: { $0.id == asked }) else { return nil }
        return store.workstream(asked)?.name
    }

    private var nothing: some View {
        EmptyNote(title: walk.problem.isEmpty ? "No questions to ask aloud yet" : "Study walk can't start",
                  detail: walk.problem.isEmpty ? "It asks the short questions of your classes' lessons. Maths has none: its questions need pen and paper." : walk.problem, icon: "figure.walk")
            .padding(.horizontal, 18)
            .accessibilityElement(children: .contain).accessibilityIdentifier("walk-empty")
    }

    private func row(_ name: String, _ id: String?, _ count: Int, _ minutes: Int) -> some View {
        let on = chosen == id
        return Button { chosen = id } label: {
            HStack(spacing: 12) {
                SubjectDot(color: id.map { store.color(workstream: $0) } ?? Kit.faint, size: 9).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(name).font(.nx(.body, on ? .semibold : .regular)).foregroundStyle(Kit.ink)
                    Text(StudyWalkWords.amount(count, minutes: minutes)).font(.nx(.footnote)).foregroundStyle(Kit.muted)
                }
                Spacer(minLength: 8)
                if on { Image(systemName: "checkmark").font(.nx(.callout, .semibold)).foregroundStyle(Theme.accent).accessibilityHidden(true) }
            }
            .multilineTextAlignment(.leading)
            .padding(.horizontal, 18).padding(.vertical, 10)
            .frame(minHeight: 56)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier("walk-pick-" + (id ?? "all"))
    }

    private var foot: some View {
        VStack(spacing: 10) {
            if !walk.problem.isEmpty {
                Text(walk.problem).font(.nx(.subheadline)).foregroundStyle(Theme.late).multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true).accessibilityIdentifier("walk-problem")
                if Self.refused {
                    Button("Open Settings") { if let u = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(u) } }
                        .font(.nx(.subheadline, .semibold)).foregroundStyle(Theme.accent).frame(minHeight: 44).accessibilityIdentifier("walk-settings")
                }
            }
            Text(ready).font(.nx(.footnote)).foregroundStyle(Kit.muted).multilineTextAlignment(.center).accessibilityIdentifier("walk-ready")
            StudyWalkBigButton(title: walk.starting ? "Starting" : "Start", id: "walk-start", press: start).disabled(walk.starting)
        }
        .padding(.horizontal, 18).padding(.top, 10).padding(.bottom, 12)
        .frame(maxWidth: .infinity)
        .background(Kit.page)
    }

    private var ready: String {
        let s = walk.subjects.first { $0.id == chosen }
        return StudyWalkWords.amount(s?.count ?? walk.total, minutes: s?.minutes ?? walk.totalMinutes) + ", all work offline"
    }

    /// The microphone or speech recognition was refused, which only iOS's Settings can change.
    private static var refused: Bool {
        AVAudioApplication.shared.recordPermission == .denied || SFSpeechRecognizer.authorizationStatus() == .denied
    }
}

/// The page's one large press at the foot (Start, Walk again).
struct StudyWalkBigButton: View {
    let title: String
    let id: String
    let press: () -> Void
    var body: some View {
        Button(action: press) {
            Text(title).font(.nx(.headline)).foregroundStyle(Kit.onAccent)
                .frame(maxWidth: .infinity, minHeight: 52)
                .background(Theme.accent, in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
    }
}

// MARK: after the walk

struct StudyWalkEnd: View {
    let start: () -> Void
    let choose: () -> Void
    @Environment(NexusStore.self) private var store
    @Environment(\.pushPage) private var pushPage
    private var walk: StudyWalkSession { StudyWalkSession.shared }

    var body: some View {
        let s = walk.summary
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(s.asked == 0 ? "Walk ended" : "\(s.right) of \(s.asked) right").font(.nx(.title, .bold)).foregroundStyle(Kit.ink)
                        .accessibilityAddTraits(.isHeader).accessibilityIdentifier("walk-score")
                    Text(line(s)).font(.nx(.callout)).foregroundStyle(Kit.muted).accessibilityIdentifier("walk-summary")
                }
                if !s.again.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Go back over").font(.nx(.headline)).foregroundStyle(Kit.ink).accessibilityAddTraits(.isHeader)
                        VStack(spacing: 0) {
                            ForEach(s.again) { m in
                                if m.id != s.again.first?.id { Divider().overlay(Kit.line).padding(.leading, 39) }
                                lesson(m)
                            }
                        }
                        .background(Kit.rests, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 18).padding(.top, 10).padding(.bottom, 16)
        }
        .scrollBounceBehavior(.basedOnSize)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 4) {
                StudyWalkBigButton(title: "Walk again", id: "walk-restart", press: start)
                Button("Choose a subject", action: choose).font(.nx(.subheadline, .semibold)).foregroundStyle(Kit.muted).buttonStyle(.plain)
                    .frame(minHeight: 44).accessibilityIdentifier("walk-choose")
            }
            .padding(.horizontal, 18).padding(.top, 10).padding(.bottom, 4)
            .frame(maxWidth: .infinity)
            .background(Kit.page)
        }
    }

    private func line(_ s: StudyWalk.Summary) -> String {
        let time = s.minutes < 1 ? "Under a minute" : s.minutes == 1 ? "1 minute" : "\(s.minutes) minutes"
        if s.asked == 0 { return "No question was answered this time." }
        return s.again.isEmpty ? time + ". You had every point." : time + "."
    }

    @ViewBuilder private func lesson(_ m: StudyWalk.Missed) -> some View {
        if let w = store.workstream(m.ws), !m.lessonID.isEmpty {
            Group {
                if pushPage != nil, !Device.isPhone {
                    NavigationLink(value: Screen.learn(m.ws, m.lessonID)) { face(m, opens: true) }
                } else {
                    NavigationLink { LearnView(workstream: w, at: m.lessonID) } label: { face(m, opens: true) }
                }
            }
            .buttonStyle(.plain)
            .accessibilityHint("Opens its lesson")
            .accessibilityIdentifier("walk-lesson")
        } else {
            face(m, opens: false)
        }
    }

    private func face(_ m: StudyWalk.Missed, opens: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            SubjectDot(color: store.color(workstream: m.ws), size: 9).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(m.topic.isEmpty ? m.lessonTitle : m.topic).font(.nx(.body, .semibold)).foregroundStyle(Kit.ink)
                Text(StudyWalkText.marked(m.missing.isEmpty ? m.q : m.missing.joined(separator: ". "))).font(.nx(.subheadline)).foregroundStyle(Kit.muted).lineLimit(3)
            }
            Spacer(minLength: 8)
            if opens { Image(systemName: "chevron.right").font(.nx(.caption, .semibold)).foregroundStyle(Kit.faint).accessibilityHidden(true) }
        }
        .multilineTextAlignment(.leading)
        .padding(.horizontal, 18).padding(.vertical, 12)
        .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
        .contentShape(Rectangle())
    }
}

// MARK: the voice, and the way back

/// Settings' own voices, over the walk.
struct StudyWalkVoice: View {
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            Form { TutorSettings() }
                .navigationTitle("Voice")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() }.accessibilityIdentifier("walk-voice-done") } }
        }
    }
}

/// A walk that goes on while another page is in front, in Nexus Live's pill (LivePill): what it is doing, pause, and a tap back to it.
struct StudyWalkPill: View {
    private var walk: StudyWalkSession { StudyWalkSession.shared }
    static var shows: Bool { StudyWalkSession.shared.on && StudyWalkPlace.shared.open == 0 }

    var body: some View {
        HStack(spacing: 10) {
            Button { back() } label: {
                HStack(spacing: 10) {
                    Image(systemName: "figure.walk").foregroundStyle(Theme.accent).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Study walk").font(.nx(.subheadline, .semibold)).foregroundStyle(Kit.ink)
                        Text(walk.doing).font(.nx(.footnote)).foregroundStyle(Kit.muted).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .accessibilityHint("Back to the walk")
            .accessibilityIdentifier("walk-pill")
            Button { walk.togglePause() } label: {
                Image(systemName: walk.phase == .paused ? "play.fill" : "pause.fill").foregroundStyle(Kit.ink).frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .accessibilityLabel(walk.phase == .paused ? "Carry on with the walk" : "Pause the walk")
            .accessibilityIdentifier("walk-pill-pause")
        }
        .buttonStyle(.plain)
    }

    private func back() {
        if Device.isPhone { WindowRouter.shared.link = URL(string: "nexus://studywalk") } else { PagePushes.ask(.studyWalk("")) }
    }
}

/// The way in from Study. On the iPad a page of the stack's path, as ExamsRow.
struct StudyWalkRow: View {
    @Environment(\.pushPage) private var pushPage

    var body: some View {
        Group {
            if pushPage != nil, !Device.isPhone {
                NavigationLink(value: Screen.studyWalk("")) { label }
            } else {
                NavigationLink(destination: { StudyWalkView() }) { label }
            }
        }
        .accessibilityIdentifier("study-walk")
    }

    private var label: some View {
        Label {
            VStack(alignment: .leading, spacing: 2) {
                Text("Study walk").font(.nx(.body))
                Text("Questions in your AirPods, answered out loud").font(.nx(.caption)).foregroundStyle(.secondary)
            }
        } icon: { Image(systemName: "figure.walk") }
    }
}
