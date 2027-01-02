import Foundation
import MediaPlayer

/// A Study walk on the lock screen and the AirPods' buttons: the topic with the counts under it; play and pause, next skips, previous
/// says it again. `stop` takes all of it down.
@MainActor
final class StudyWalkRemote {
    enum Press { case play, pause, toggle, next, previous }

    private var targets: [(MPRemoteCommand, Any)] = []
    private var shown = ""

    func start(_ press: @escaping @MainActor (Press) -> Void) {
        stop()
        let c = MPRemoteCommandCenter.shared()
        let all: [(MPRemoteCommand, Press)] = [(c.playCommand, .play), (c.pauseCommand, .pause), (c.togglePlayPauseCommand, .toggle), (c.nextTrackCommand, .next), (c.previousTrackCommand, .previous)]
        for (command, what) in all {
            command.isEnabled = true
            let t: Any = command.addTarget { _ in
                Task { @MainActor in press(what) }
                return .success
            }
            targets.append((command, t))
        }
    }

    func show(title: String, under: String, seconds: Double, playing: Bool) {
        let key = "\(title)|\(under)|\(playing)"
        if key == shown { return }
        shown = key
        MPNowPlayingInfoCenter.default().nowPlayingInfo = [
            MPMediaItemPropertyTitle: title, MPMediaItemPropertyArtist: under, MPMediaItemPropertyAlbumTitle: "Nexus",
            MPNowPlayingInfoPropertyElapsedPlaybackTime: seconds, MPNowPlayingInfoPropertyPlaybackRate: playing ? 1.0 : 0.0, MPNowPlayingInfoPropertyIsLiveStream: false,
        ]
    }

    func stop() {
        for (command, t) in targets { command.removeTarget(t); command.isEnabled = false }
        if !targets.isEmpty { MPNowPlayingInfoCenter.default().nowPlayingInfo = nil }
        targets = []
        shown = ""
    }
}
