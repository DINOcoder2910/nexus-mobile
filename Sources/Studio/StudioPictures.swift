import AVFoundation
import NexusCore
import UIKit

/// Pictures out of the films he keeps here, each taken once: the tile in the list, the strip's small ones, and a whole one behind the
/// player while it changes to a film cut differently. Taken off the main thread (AVAssetImageGenerator's own), kept while there is room.
@MainActor
final class StudioPictures {
    static let shared = StudioPictures()

    private struct Maker {
        let small: AVAssetImageGenerator
        let whole: AVAssetImageGenerator
    }

    private let kept = NSCache<NSString, UIImage>()
    private var makers: [String: Maker] = [:]
    /// the films asked last, the newest at the end: only a few keep their file open
    private var order: [String] = []
    private var asked: [String: Task<UIImage?, Never>] = [:]

    private init() {
        kept.totalCostLimit = 60 * 1024 * 1024
    }

    /// The middle of a frame, so that rounding between two clocks never shows the one before.
    static func middle(_ frame: Int, _ film: StudioFilm) -> CMTime {
        let t = film.ticks(frame)
        let one = film.ticks(1)
        return CMTime(value: t.value * 2 + one.value, timescale: t.scale * 2)
    }

    private func key(_ url: URL, _ frame: Int, whole: Bool) -> String { "\(url.path)|\(frame)|\(whole ? "whole" : "small")" }

    /// A picture taken before, or nil.
    func ready(_ url: URL, frame: Int, whole: Bool = false) -> UIImage? {
        kept.object(forKey: key(url, frame, whole: whole) as NSString)
    }

    /// The picture at a frame of the film sent. Small ones may be a quarter of a second early (they come
    /// far quicker), never late: the frame after a clip's last is another clip's. A whole one is exact.
    func picture(_ url: URL, film: StudioFilm, frame: Int, whole: Bool = false) async -> UIImage? {
        let k: String = key(url, frame, whole: whole)
        if let had = kept.object(forKey: k as NSString) { return had }
        if let going = asked[k] { return await going.value }
        let maker = self.maker(url)
        let generator: AVAssetImageGenerator = whole ? maker.whole : maker.small
        let at: CMTime = Self.middle(frame, film)
        let task = Task<UIImage?, Never> {
            guard let cg = try? await generator.image(at: at).image else { return nil }
            return UIImage(cgImage: cg)
        }
        asked[k] = task
        let got: UIImage? = await task.value
        asked[k] = nil
        if let got {
            let pixels: Int = Int(got.size.width * got.size.height)
            kept.setObject(got, forKey: k as NSString, cost: pixels * 4)
        }
        return got
    }

    private func maker(_ url: URL) -> Maker {
        let k: String = url.path
        order.removeAll { $0 == k }
        order.append(k)
        if let had = makers[k] { return had }
        let asset = AVURLAsset(url: url)
        let small = AVAssetImageGenerator(asset: asset)
        small.appliesPreferredTrackTransform = true
        small.maximumSize = CGSize(width: 480, height: 480)
        small.requestedTimeToleranceBefore = CMTime(value: 1, timescale: 4)
        small.requestedTimeToleranceAfter = .zero
        let whole = AVAssetImageGenerator(asset: asset)
        whole.appliesPreferredTrackTransform = true
        whole.maximumSize = CGSize(width: 1280, height: 1280)
        whole.requestedTimeToleranceBefore = .zero
        whole.requestedTimeToleranceAfter = .zero
        let made = Maker(small: small, whole: whole)
        makers[k] = made
        while order.count > 6 { makers[order.removeFirst()] = nil }
        return made
    }
}
