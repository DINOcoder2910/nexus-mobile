import AVFoundation
import Foundation
import NexusCore

/// A film made smaller with AVFoundation: read a picture at a time, encoded by the device's own encoder and written straight to a file
/// in the temporary folder, so an hour of film never fills memory. H.264 in an MP4, which plays everywhere (WhatsApp, every phone,
/// every portal). Its shape and rate are NexusCore's (Smaller.plan, the laptop's film.ts).
enum SmallerFilm {
    typealias Failure = SmallerWork.Failure

    static func run(_ file: URL, name: String, before: Int, mb: Double?, stop: SmallerStop, said: @escaping SmallerSaid) async throws -> (Smaller.Out, URL?) {
        try said(0, "Reading the video…", nil)
        let asset = AVURLAsset(url: file, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
        let cantRead = Failure("This \(await deviceName()) can’t read this video, so it was left as it is.")
        guard let video = try? await asset.loadTracks(withMediaType: .video).first, try await video.load(.isDecodable) else { throw cantRead }
        if try await asset.load(.hasProtectedContent) { throw cantRead }
        let sounds = (try? await asset.loadTracks(withMediaType: .audio)) ?? []
        var sound: AVAssetTrack?
        for t in sounds where sound == nil { if try await t.load(.isEnabled) { sound = t } }
        let (natural, turn, rate) = try await video.load(.naturalSize, .preferredTransform, .nominalFrameRate)
        let seconds = try await asset.load(.duration).seconds
        guard seconds.isFinite, seconds > 0 else { throw cantRead }
        let seen = CGRect(origin: .zero, size: natural).applying(turn)
        let hdr = !((try? await asset.loadTracks(withMediaCharacteristic: .containsHDRVideo)) ?? []).isEmpty
        let ears: Double
        if let sound { ears = Double(try await sound.load(.estimatedDataRate)) / 1e6 } else { ears = 0 }
        let fps = rate > 0 ? min(120, max(1, Int(rate.rounded()))) : 30
        let film = Smaller.Film(w: Int(abs(seen.width).rounded()), h: Int(abs(seen.height).rounded()), fps: fps, seconds: seconds, bytes: before, sound: ears, hdr: hdr)
        guard film.w > 0, film.h > 0 else { throw cantRead }

        var shape: Smaller.Shape, heavy: Bool
        switch Smaller.plan(film, mb: mb) {
        case .none(let why, let after): return (.none(why, before: before, after: after), nil)
        case .make(let s, let h): shape = s; heavy = h
        }
        // its sound is copied as it is, unless it takes much of the room or its kind doesn't play in an MP4 on a phone
        var format: CMFormatDescription?
        if let sound { format = try await sound.load(.formatDescriptions).first }
        let kind = format.map { CMFormatDescriptionGetMediaSubType($0) }
        let plays: Set<FourCharCode> = [kAudioFormatMPEG4AAC, kAudioFormatMPEG4AAC_HE, kAudioFormatMPEG4AAC_HE_V2, kAudioFormatMPEGLayer3]
        let odd = kind.map { !plays.contains($0) } ?? false
        let ear: Ear = sound == nil ? .none : heavy ? .make(96_000) : odd ? .make(mb == nil ? 192_000 : 128_000) : .copy(format)
        let source = Source(asset: asset, video: video, sound: sound, natural: natural, turn: turn, seconds: seconds, film: film, ear: ear)

        let most = mb.map(Smaller.bytes)
        var out = try await once(source, shape, turnNo: 0, stop: stop, said: said)
        var size = bytes(out)
        do {
            var n = 1
            while let most, size > most, n < Smaller.turns {
                try? FileManager.default.removeItem(at: out)
                shape = Smaller.again(shape, size: size, most: most, turn: n)
                out = try await once(source, shape, turnNo: n, stop: stop, said: said)
                size = bytes(out)
                n += 1
            }
        }
        if let most, size > most { try? FileManager.default.removeItem(at: out); return (.none(.cant, before: before, after: size), nil) }
        if most == nil, !Smaller.worth(before: before, after: size) { try? FileManager.default.removeItem(at: out); return (.none(.same, before: before), nil) }
        let at = try SmallerWork.beside(file, name: name, ext: "mp4", from: out)
        var r = Smaller.Out(made: at.lastPathComponent, before: before, after: size)
        if shape.w < film.w - 1 { r.w = shape.w; r.h = shape.h }
        if shape.fps < fps { r.fps = shape.fps }
        return (r, at)
    }

    enum Ear { case none, copy(CMFormatDescription?), make(Int) }
    private struct Source {
        let asset: AVURLAsset, video: AVAssetTrack, sound: AVAssetTrack?
        let natural: CGSize, turn: CGAffineTransform, seconds: Double
        let film: Smaller.Film, ear: Ear
    }

    @MainActor private static func deviceName() -> String { Device.name }
    private static func bytes(_ u: URL) -> Int {
        var u = u
        u.removeAllCachedResourceValues()
        return (try? u.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
    }

    /// the film encoded once, into a file of its own
    private static func once(_ s: Source, _ shape: Smaller.Shape, turnNo: Int, stop: SmallerStop, said: @escaping SmallerSaid) async throws -> URL {
        let cantMake = Failure("This \(await deviceName()) can’t make this video smaller, so it was left as it is.")
        let to = SmallerWork.scratch("mp4")
        do {
            let reader = try AVAssetReader(asset: s.asset), writer = try AVAssetWriter(outputURL: to, fileType: .mp4)
            writer.metadata = (try? await s.asset.load(.metadata)) ?? []

            // the picture. An HDR film under a size becomes an ordinary one: the system's own compositor turns its colours, and draws it
            // the way it is seen; any other keeps its pictures as they lie and its note to turn them
            let yuv: [String: Any] = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange]
            let pictures: AVAssetReaderOutput
            var w = shape.w, h = shape.h, turn = CGAffineTransform.identity
            let thin = !s.film.hdr && shape.fps < s.film.fps
            if s.film.hdr {
                let look = try await composition(s.asset)
                look.colorPrimaries = AVVideoColorPrimaries_ITU_R_709_2
                look.colorTransferFunction = AVVideoTransferFunction_ITU_R_709_2
                look.colorYCbCrMatrix = AVVideoYCbCrMatrix_ITU_R_709_2
                look.frameDuration = CMTime(value: 1, timescale: CMTimeScale(shape.fps))
                let o = AVAssetReaderVideoCompositionOutput(videoTracks: [s.video], videoSettings: yuv)
                o.videoComposition = look
                pictures = o
            } else {
                pictures = AVAssetReaderTrackOutput(track: s.video, outputSettings: yuv)
                // (kept on its side: the encoder's width is the one it lies in)
                if abs(s.turn.b) > abs(s.turn.a) { swap(&w, &h) }
                turn = s.turn
            }
            pictures.alwaysCopiesSampleData = false
            guard reader.canAdd(pictures) else { throw cantMake }
            reader.add(pictures)

            func settings(_ codec: AVVideoCodecType) -> [String: Any] {
                var c: [String: Any] = [AVVideoAverageBitRateKey: Int(shape.mbps * 1e6), AVVideoMaxKeyFrameIntervalKey: shape.fps * 4, AVVideoExpectedSourceFrameRateKey: shape.fps]
                if codec == .h264 { c[AVVideoProfileLevelKey] = AVVideoProfileLevelH264HighAutoLevel }
                return [AVVideoCodecKey: codec, AVVideoWidthKey: w, AVVideoHeightKey: h, AVVideoScalingModeKey: AVVideoScalingModeResize, AVVideoCompressionPropertiesKey: c]
            }
            // (H.264 stops at 4096 pixels across)
            var set = settings(max(w, h) > 4096 ? .hevc : .h264)
            if !writer.canApply(outputSettings: set, forMediaType: .video) { set = settings(.hevc) }
            guard writer.canApply(outputSettings: set, forMediaType: .video) else { throw cantMake }
            let eye = AVAssetWriterInput(mediaType: .video, outputSettings: set)
            eye.expectsMediaDataInRealTime = false
            eye.transform = turn
            guard writer.canAdd(eye) else { throw cantMake }
            writer.add(eye)

            // the sound
            var ear: (AVAssetReaderTrackOutput, AVAssetWriterInput)?
            if let t = s.sound {
                let o: AVAssetReaderTrackOutput, i: AVAssetWriterInput
                switch s.ear {
                case .copy(let f):
                    o = AVAssetReaderTrackOutput(track: t, outputSettings: nil)
                    i = AVAssetWriterInput(mediaType: .audio, outputSettings: nil, sourceFormatHint: f)
                case .make(let bits):
                    o = AVAssetReaderTrackOutput(track: t, outputSettings: [AVFormatIDKey: kAudioFormatLinearPCM, AVNumberOfChannelsKey: 2, AVSampleRateKey: 48_000,
                                                                             AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: false])
                    i = AVAssetWriterInput(mediaType: .audio, outputSettings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVNumberOfChannelsKey: 2, AVSampleRateKey: 48_000, AVEncoderBitRateKey: bits])
                case .none: throw cantMake
                }
                i.expectsMediaDataInRealTime = false
                o.alwaysCopiesSampleData = false
                // (never a film that quietly lost its sound)
                guard reader.canAdd(o), writer.canAdd(i) else { throw Failure("This \(await deviceName()) can’t make this video smaller with its sound, so it was left as it is.") }
                reader.add(o); writer.add(i)
                ear = (o, i)
            }

            guard writer.startWriting() else { throw writer.error ?? cantMake }
            guard reader.startReading() else { writer.cancelWriting(); throw reader.error ?? cantMake }
            writer.startSession(atSourceTime: .zero)
            let since = Date(), all = s.seconds, note = turnNo > 0 ? "A little over: once more, to fit…" : "Making the video…"
            let beats = Beats(fps: shape.fps)
            async let eyes: Void = pump(pictures, eye, writer, stop) { b in
                let at = CMSampleBufferGetPresentationTimeStamp(b).seconds
                let k = min(0.99, max(0, at / all))
                try? said(k, note, k > 0.03 ? Date().timeIntervalSince(since) * (1 / k - 1) : nil)
                return !thin || beats.keeps(at)
            }
            if let ear { await pump(ear.0, ear.1, writer, stop) { _ in true } }
            await eyes
            if stop.pressed { reader.cancelReading(); writer.cancelWriting(); throw CancellationError() }
            if reader.status == .failed || writer.status == .failed {
                let e = reader.error ?? writer.error
                reader.cancelReading()
                if writer.status == .writing { writer.cancelWriting() }
                throw e ?? cantMake
            }
            await writer.finishWriting()
            guard writer.status == .completed else { throw writer.error ?? cantMake }
            return to
        } catch {
            try? FileManager.default.removeItem(at: to)
            if stop.pressed || error is CancellationError { throw CancellationError() }
            if let f = error as? Failure { throw f }
            // (iOS takes the encoder away from an app that isn't in front)
            throw Failure("The video couldn’t be finished (\(error.localizedDescription)). Keep Nexus open while it is made. The video itself is as it was.")
        }
    }

    /// what the asset's pictures look like put together (turned the way they are seen)
    private static func composition(_ asset: AVAsset) async throws -> AVMutableVideoComposition {
        try await withCheckedThrowingContinuation { c in
            AVMutableVideoComposition.videoComposition(withPropertiesOf: asset) { v, e in
                if let v { c.resume(returning: v) } else { c.resume(throwing: e ?? Failure("This video’s colours couldn’t be read.")) }
            }
        }
    }

    /// which pictures stay (Smaller.Beat), for the one queue that asks
    private final class Beats: @unchecked Sendable {
        private var beat: Smaller.Beat
        init(fps: Int) { beat = Smaller.Beat(fps: fps) }
        func keeps(_ at: Double) -> Bool { beat.keeps(at) }
    }

    /// One track from the reader to the writer, as fast as the writer takes it; ends when the track does, when the writer fails or when
    /// Cancel is pressed. (It looks whether the writer is ready instead of being called back: a writer that has failed calls nobody.)
    private static func pump(_ from: AVAssetReaderOutput, _ to: AVAssetWriterInput, _ writer: AVAssetWriter, _ stop: SmallerStop, keep: @escaping (CMSampleBuffer) -> Bool) async {
        await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
            DispatchQueue(label: "nexus.smaller", qos: .userInitiated).async {
                while !stop.pressed, writer.status == .writing {
                    guard to.isReadyForMoreMediaData else { usleep(2000); continue }
                    let more: Bool = autoreleasepool {
                        guard let b = from.copyNextSampleBuffer() else { return false }
                        return keep(b) ? to.append(b) : true
                    }
                    if !more { break }
                }
                if writer.status == .writing { to.markAsFinished() }
                c.resume()
            }
        }
    }
}
