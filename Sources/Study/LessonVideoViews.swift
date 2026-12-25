import SwiftUI
import AVKit
import NexusCore

/// Learn's explainer videos on the iPad and iPhone (Dec 7 2026, round 6): Watch on a unit's page and on the class card opens a
/// lesson's clip (study/learn/clips/, synced from the laptop; NexusCore `LessonVideos`) full screen in the system player.
/// The lessons themselves (Learn the course, Sources/Learn) play the same clip in the same player from a lesson's Watch the video.
enum LessonVideoLoad {
    /// a class's lessons whose clip is here, read off the main thread
    static func of(_ root: URL, classFolder: String?) async -> [LessonVideos.Lesson] {
        guard let classFolder, !classFolder.isEmpty else { return [] }
        return await Task.detached(priority: .utility) { () -> [LessonVideos.Lesson] in
            LessonVideos.scan(root: root, classFolder: classFolder)
        }.value
    }
}

/// Watch: one lesson's clip, or a menu of the unit's lessons when it has several.
struct WatchLessonButton: View {
    let lessons: [LessonVideos.Lesson]
    @Binding var playing: LessonVideos.Lesson?
    var small = false
    var testId = "lesson-watch"
    /// Off where there is no room for the word: the picture alone.
    var named = true

    @ViewBuilder
    private var words: some View {
        let l = Label("Watch", systemImage: "play.rectangle").lineLimit(1).fixedSize()
        if named { l } else { l.labelStyle(.iconOnly) }
    }

    var body: some View {
        if lessons.count == 1, let only = lessons.first {
            Button { playing = only } label: { words }
                .buttonStyle(KitButtonStyle(kind: .tone, small: small))
                .accessibilityIdentifier(testId)
        } else if !lessons.isEmpty {
            Menu {
                ForEach(lessons) { l in
                    Button(l.title) { playing = l }
                }
            } label: { words }
                .buttonStyle(KitButtonStyle(kind: .tone, small: small))
                .accessibilityIdentifier(testId)
        }
    }
}

/// A unit page's lesson videos: a row per lesson with a clip, each opening it.
struct LessonVideosSection: View {
    let lessons: [LessonVideos.Lesson]
    @Binding var playing: LessonVideos.Lesson?

    var body: some View {
        if !lessons.isEmpty {
            Section {
                ForEach(lessons) { l in
                    Button { playing = l } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "play.rectangle.fill").foregroundStyle(Theme.accent).frame(width: 24)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(l.title).foregroundStyle(Kit.ink)
                                Text("Watch the lesson's video").font(.nx(.caption)).foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 6)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("unit-watch")
                }
            } header: {
                SectionTitle(title: "Lesson videos")
            } footer: {
                Text("Learn's explainer videos, from the laptop. The lessons themselves are in Learn on the laptop.")
            }
        }
    }
}

/// The clip, full screen in the system player (play, scrub, AirPlay, picture in picture), with Done.
struct LessonPlayerView: View {
    let lesson: LessonVideos.Lesson
    let root: URL
    @Environment(\.dismiss) private var dismiss
    @State private var player: AVPlayer?

    var body: some View {
        NavigationStack {
            ZStack {
                Color.black.ignoresSafeArea()
                if let player {
                    VideoPlayer(player: player)
                        .ignoresSafeArea(edges: .bottom)
                        .accessibilityIdentifier("lesson-player")
                } else {
                    Text("This lesson's video isn't on this device yet: it comes with the next sync.")
                        .font(.nx(.callout)).foregroundStyle(.white.opacity(0.8)).padding()
                        .accessibilityIdentifier("lesson-player-missing")
                }
            }
            .navigationTitle(lesson.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }.accessibilityIdentifier("lesson-player-done")
                }
            }
        }
        .onAppear { start() }
        .onDisappear { player?.pause() }
    }

    private func start() {
        guard player == nil else { return }
        let url = root.appendingPathComponent(lesson.clip)
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        try? AVAudioSession.sharedInstance().setCategory(.playback)
        let p = AVPlayer(url: url)
        player = p
        // a UI test only checks the player opened; it doesn't need the sound
        if !ProcessInfo.processInfo.arguments.contains("-NexusTestSchoolDay") { p.play() }
    }
}
