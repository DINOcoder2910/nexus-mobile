import AVFoundation
import ImageIO
import NexusCore
import SwiftUI
import UIKit

/// One launch film or ad set open on this device: what the laptop sent with his picks and words in place, and the lines he adds to this
/// device's own notes (NexusCore StudioSet.swift). The laptop takes them when the project is next open there.
@MainActor
@Observable
final class StudioSetModel {
    let id: String
    private(set) var entry: StudioSetEntry?
    private(set) var looked = false
    /// the film playing on this page: one at a time
    private(set) var playing: String?
    /// the picture opened large
    var large: StudioLarge?
    /// the film is on the whole screen, over this page
    var full = false
    /// changes with each pick (a tap in the hand)
    private(set) var picks = 0
    private(set) var player: AVPlayer?

    @ObservationIgnored private var store: NexusStore?
    @ObservationIgnored private var writes = 0

    init(id: String) { self.id = id }

    var shown: StudioSet? { entry?.shown }
    var canWrite: Bool {
        guard let store else { return false }
        return store.snapshot.isDataFolder && store.snapshot.readOnlyReason == nil
    }

    func load(_ store: NexusStore) async {
        self.store = store
        let folder: URL = store.folder, id: String = self.id
        let before: Int = writes
        let fresh: StudioSetEntry? = await Task.detached(priority: .userInitiated) { StudioShelf.set(id, folder) }.value
        // (he picked something while it was being read)
        if before != writes { await load(store); return }
        looked = true
        if entry != fresh { entry = fresh }
    }

    // MARK: his picks and words

    func pick(way: String, of beat: StudioSet.Beat) {
        guard beat.way != way else { return }
        add([StudioLine.way(beat: beat.id, way: way, device: BoardLog.device)])
    }

    func makeTheFilm() {
        guard entry?.yes == .wanted else { return }
        add([StudioLine.make(device: BoardLog.device)])
    }

    /// Pressed again, a choice is taken off.
    func set(_ state: StudioSet.AdState, _ ad: StudioSet.Ad) {
        add([StudioLine.state(ad: ad.id, ad.state == state ? nil : state, device: BoardLog.device)])
    }

    /// The words beside an ad: a line for each field that is different.
    func write(_ words: [StudioSet.Field: String], _ ad: StudioSet.Ad) {
        var lines: [String] = []
        for f in StudioSet.Field.allCases {
            guard let t = words[f]?.trimmingCharacters(in: .whitespacesAndNewlines), t != ad[f] else { continue }
            lines.append(StudioLine.copy(ad: ad.id, f, t, device: BoardLog.device))
        }
        if !lines.isEmpty { add(lines) }
    }

    func say(_ text: String, on: String) {
        let t: String = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !t.isEmpty { add([StudioLine.say(t, on: on, device: BoardLog.device)]) }
    }

    func takeBack(_ line: StudioSetNotes.Line) {
        add([StudioLine.gone(line.id, device: BoardLog.device)])
    }

    private func add(_ lines: [String]) {
        guard canWrite, let store else { return }
        guard StudioWriter.add(lines, to: Studio.notesPath(film: id, device: BoardLog.device), store) else { return }
        writes += 1
        picks += 1
        entry = StudioShelf.set(id, store.folder) ?? entry
    }

    // MARK: films

    func play(_ piece: StudioSet.Piece) {
        guard let url = entry?.file(piece.file) else { return }
        // a recording going on keeps the sound as it has it
        if !RecordingService.shared.isRecording { try? AVAudioSession.sharedInstance().setCategory(.playback) }
        player?.pause()
        let p = AVPlayer(url: url)
        player = p
        playing = piece.id
        p.play()
    }

    func stop() {
        player?.pause()
        player = nil
        playing = nil
    }

    // MARK: sharing

    /// The real file under a name he can read, in the system's sheet: Instagram, Photos, Files.
    func share(_ piece: StudioSet.Piece) async {
        guard let entry, let url = entry.file(piece.file) else { return }
        player?.pause()
        let name: String = StudioModel.fileName(Self.shareName(piece, in: entry.shown))
        let ext: String = url.pathExtension
        let made: Result<URL, Error> = await Task.detached(priority: .userInitiated) {
            Result {
                let fm = FileManager.default
                let dir = fm.temporaryDirectory.appendingPathComponent("studio-set-share", isDirectory: true)
                try? fm.removeItem(at: dir)
                try fm.createDirectory(at: dir, withIntermediateDirectories: true)
                let out = dir.appendingPathComponent(name).appendingPathExtension(ext)
                try fm.copyItem(at: url, to: out)
                return out
            }
        }.value
        switch made {
        case .success(let out): PdfShare.present(out)
        case .failure(let error): store?.problem = "That couldn’t be shared: \(error.localizedDescription)"
        }
    }

    /// "Leaf, Winter tin, Story" for an ad; "Tide, Story film" for a launch.
    static func shareName(_ piece: StudioSet.Piece, in set: StudioSet) -> String {
        var parts: [String] = [set.name]
        if let ad = set.ads.first(where: { $0.id == piece.ad }) {
            parts.append(ad.name)
            parts.append(piece.sizeName)
        } else {
            parts.append(piece.name.isEmpty ? piece.sizeName : piece.name)
        }
        return parts.filter { !$0.isEmpty }.joined(separator: ", ").replacingOccurrences(of: ".", with: " ")
    }
}

/// Lines added to this device's own file in `Studio/`, the only file there it writes.
@MainActor
enum StudioWriter {
    static func add(_ lines: [String], to rel: String, _ store: NexusStore) -> Bool {
        guard store.snapshot.isDataFolder, store.snapshot.readOnlyReason == nil else { return false }
        do {
            let file: URL = store.folder.appendingPathComponent(rel)
            try FolderAccess.append(file, (StudioShelf.endsOpen(file) ? "\n" : "") + lines.joined())
            store.didWrite(touched: [rel])
            return true
        } catch {
            store.problem = "That couldn’t be kept: \(error.localizedDescription)"
            return false
        }
    }
}

/// Pictures opened large: which ones, and the one to begin at.
struct StudioLarge: Identifiable {
    struct Picture: Identifiable {
        let id: String
        let name: String
        let url: URL
        /// a finished picture can be shared; a storyboard's is only looked at
        var piece: StudioSet.Piece?
    }
    let id = UUID()
    var pictures: [Picture]
    var at: String
}

/// Pictures of a set, read off the main thread at the size they are shown, kept while there is room.
@MainActor
final class StudioStills {
    static let shared = StudioStills()
    private let kept = NSCache<NSString, UIImage>()
    private init() { kept.totalCostLimit = 60 * 1024 * 1024 }

    /// `most`: the longest side, in pixels. A file's name changes with its picture, so its path is enough to know it by.
    func picture(_ url: URL, most: Int) async -> UIImage? {
        let key = "\(most)|\(url.path)" as NSString
        if let had = kept.object(forKey: key) { return had }
        let made: UIImage? = await Task.detached(priority: .userInitiated) { Self.read(url, most) }.value
        if let made { kept.setObject(made, forKey: key, cost: Int(made.size.width * made.size.height) * 4) }
        return made
    }

    nonisolated private static func read(_ url: URL, _ most: Int) -> UIImage? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let how: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                                    kCGImageSourceShouldCacheImmediately: true, kCGImageSourceThumbnailMaxPixelSize: most]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, how as CFDictionary) else { return nil }
        return UIImage(cgImage: cg)
    }
}
