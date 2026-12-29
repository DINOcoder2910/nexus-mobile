import SwiftUI
import ImageIO
import PhotosUI
import UniformTypeIdentifiers
import NexusCore

/// A photo or a file on its way into the Wallet. It is in memory only: never in Photos, and in no file.
struct WalletShot: Identifiable, Sendable {
    let id = UUID()
    /// "photo", "photo2", …, "file"
    var field = ""
    /// the form it goes with, where a file held several passes
    var form = 0
    /// "image/jpeg", "application/pdf" or `pkpass`
    var type = "image/jpeg"
    var bytes: Data
    /// small, for the form; nil for a PDF
    var small: UIImage?

    static let pkpass = "application/vnd.apple.pkpass"
    /// kept as it is, not a photo
    var isFile: Bool { type != "image/jpeg" }

    /// A photo made anew as JPEG, at most 2400 pixels long: where and with what it was taken stays behind.
    nonisolated static func of(_ image: UIImage) -> WalletShot? {
        let w = image.size.width * image.scale, h = image.size.height * image.scale
        guard w > 0, h > 0 else { return nil }
        let k = min(1, longest / max(w, h))
        return jpeg(drawn(image, CGSize(width: (w * k).rounded(), height: (h * k).rounded())))
    }
    /// A picture's file, whatever kind the device reads; a PDF and a .pkpass as they are.
    nonisolated static func of(_ data: Data) -> WalletShot? {
        if data.prefix(5) == Data("%PDF-".utf8) { return WalletShot(type: "application/pdf", bytes: data, small: nil) }
        if WalletPassFile.isPass(data) { return WalletShot(type: pkpass, bytes: data, small: nil) }
        let how: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: Int(longest)]
        guard let s = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              let cg = CGImageSourceCreateThumbnailAtIndex(s, 0, how as CFDictionary) else { return nil }
        // (drawn again, so a see-through one gets white behind it and nothing of the file comes along)
        return jpeg(drawn(UIImage(cgImage: cg), CGSize(width: cg.width, height: cg.height)))
    }

    private static let longest: CGFloat = 2400
    private nonisolated static func drawn(_ image: UIImage, _ size: CGSize) -> UIImage {
        let f = UIGraphicsImageRendererFormat()
        f.scale = 1
        f.opaque = true
        return UIGraphicsImageRenderer(size: size, format: f).image { c in
            UIColor.white.setFill()
            c.fill(CGRect(origin: .zero, size: size))
            image.draw(in: CGRect(origin: .zero, size: size))
        }
    }
    private nonisolated static func jpeg(_ image: UIImage) -> WalletShot? {
        guard let d = image.jpegData(compressionQuality: 0.85) else { return nil }
        let k = min(1, 400 / max(image.size.width, image.size.height))
        return WalletShot(bytes: d, small: drawn(image, CGSize(width: max(1, image.size.width * k), height: max(1, image.size.height * k))))
    }
}

/// Where the Wallet's photos come from: the camera, Photos, Files.
@MainActor
enum WalletCamera {
    /// The scanner cuts the edges and takes a card's two sides in one go; a paper pass is one plain photo.
    static func scans(_ kind: String) -> Bool { kind != "pass" && ScanCamera.isSupported }
    static func canTake(_ kind: String) -> Bool {
        if stand { return true }
        return scans(kind) || UIImagePickerController.isSourceTypeAvailable(.camera)
    }

    static func scan(done: @escaping ([UIImage]) -> Void) { ScanCamera.present(from: nil, done: done) }

    static func shots(_ images: [UIImage]) async -> [WalletShot] {
        await Task.detached(priority: .userInitiated) { images.compactMap { WalletShot.of($0) } }.value
    }

    /// From Photos: the bytes come in memory. The original stays there, and the form says so.
    static func picked(_ items: [PhotosPickerItem]) async -> [WalletShot] {
        var out: [WalletShot] = []
        for i in items {
            guard let d = try? await i.loadTransferable(type: Data.self) else { continue }
            if let s = await Task.detached(priority: .userInitiated, operation: { WalletShot.of(d) }).value { out.append(s) }
        }
        return out
    }

    /// From Files: the copy the picker made is deleted once it is read.
    static func files(_ kind: String, done: @escaping ([WalletShot], _ unread: Int) -> Void) {
        #if targetEnvironment(simulator)
        if let made = WalletTest.files() { done(made, 0); return }
        #endif
        FilePicker.pick([.image, .pdf] + (kind == "pass" ? ["pkpass", "pkpasses"].compactMap { UTType(filenameExtension: $0) } : [])) { urls in
            guard !urls.isEmpty else { return }
            Task {
                let shots = await Task.detached(priority: .userInitiated) { urls.map { take($0) } }.value
                let read = shots.compactMap { $0 }
                done(read, shots.count - read.count)
            }
        }
    }
    private nonisolated static func take(_ url: URL) -> WalletShot? {
        defer {
            try? FileManager.default.removeItem(at: url)
            // its own folder, where the picker made one
            let dir = url.deletingLastPathComponent()
            if dir.lastPathComponent.hasPrefix("picked-") { try? FileManager.default.removeItem(at: dir) }
        }
        return (try? Data(contentsOf: url)).flatMap { WalletShot.of($0) }
    }

    /// `-NexusTestWalletPhoto` (UITests/WalletAddTests): the simulator has no camera, so a drawn made-up pass comes back as if it was taken.
    static var stand: Bool {
        #if targetEnvironment(simulator)
        return ProcessInfo.processInfo.arguments.contains("-NexusTestWalletPhoto")
        #else
        return false
        #endif
    }
}
