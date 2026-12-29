import NexusCore
import UIKit

/// The UI checks' Wallets, all made up (NexusCore WalletSample), by launch argument:
/// - `-NexusTestWallet`: one with passes, cards, IDs, passwords, keys and notes, locked. Its recovery key is 25 zeros in five groups;
/// - with `-NexusTestWalletNoKey`: this device has no key to it yet;
/// - with `-NexusTestWalletNo`: the face says no (WalletVault's stand-in);
/// - `-NexusTestWalletNone`: a data folder with no Wallet, and a hub that is ready for one; `-NexusTestWalletOldHub`: a hub that isn't.
/// - `-NexusTestWalletPhoto`: Add's camera hands over a drawn pass (WalletTest.pass).
/// - `-NexusTestWalletShare`: another app shared a picture of a made-up card;
/// - `-NexusTestWalletLeak <word>`: says whether the word stands in plain in any file of the app (UITests/WalletCaptureTests).
/// Days are relative to the one it was made on: `-NexusTestFresh <id>` makes it anew.
extension TestHooks {
    static func wallet(_ store: NexusStore) {
        #if targetEnvironment(simulator)
        let args = ProcessInfo.processInfo.arguments
        guard args.contains(where: { $0.hasPrefix("-NexusTestWallet") }) else { return }
        if !store.snapshot.isDataFolder { store.makeSample() }
        guard args.contains("-NexusTestWallet") else { WalletModel.shared.startAgain(); return }
        let at = WalletWhere(data: store.folder, keep: WalletModel.keep)
        let noKey = args.contains("-NexusTestWalletNoKey")
        Task {
            await Task.detached(priority: .userInitiated) {
                do { try WalletTest.make(at) } catch { print("wallet test: \(error.localizedDescription)") }
                if noKey { WalletVault.removeRecovery(); WalletVault.removeSlot() }
            }.value
            WalletModel.shared.startAgain()
        }
        #endif
    }
}

#if targetEnvironment(simulator)
enum WalletTest {
    static let key = "00000-00000-00000-00000-00000"

    /// Before anything reads them (TestSpeed.start): this device's keys and its own copy, which would bring the last test's Wallet back.
    static func clear() {
        WalletVault.removeRecovery()
        WalletVault.removeSlot()
        try? FileManager.default.removeItem(at: WalletModel.keep)
        try? FileManager.default.createDirectory(at: WalletModel.keep, withIntermediateDirectories: true)
        try? FileManager.default.removeItem(at: FolderAccess.defaultFolder.appendingPathComponent(WalletFiles.folder))
    }
    static var none: Bool {
        let a = ProcessInfo.processInfo.arguments
        return a.contains("-NexusTestWalletNone") || a.contains("-NexusTestWalletOldHub")
    }

    static func make(_ at: WalletWhere) throws {
        guard try WalletStore.look(at).isEmpty else { return }
        let w = try WalletStore.make(at, recovery: key, device: "test")
        for i in WalletSample.items() {
            let photos = i.photo.map { [WalletPicture(type: "image/jpeg", bytes: drawn($0))] } ?? []
            _ = try w.add(i.kind, i.fields, photos: photos)
        }
        try WalletVault.keep(key)
        try WalletVault.setSlot(WalletSlotKeys.of(recovery: key, w.place()))
        w.lock()
    }

    private static func drawn(_ words: String) -> Data {
        let size = CGSize(width: 900, height: 600)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).jpegData(withCompressionQuality: 0.8) { c in
            UIColor(white: 0.88, alpha: 1).setFill()
            c.fill(CGRect(origin: .zero, size: size))
            UIColor(white: 0.7, alpha: 1).setFill()
            c.fill(CGRect(x: 60, y: 150, width: 220, height: 280))
            let font: [NSAttributedString.Key: Any] = [.font: UIFont.boldSystemFont(ofSize: 48), .foregroundColor: UIColor.darkGray]
            (words as NSString).draw(at: CGPoint(x: 60, y: 50), withAttributes: font)
            ("0000 0000 0000" as NSString).draw(at: CGPoint(x: 330, y: 260), withAttributes: font)
        }
    }
}
#endif

#if targetEnvironment(simulator)
extension WalletTest {
    /// `-NexusTestWalletPhoto`: a paper pass as a camera would have it, made up, with a real Aztec code of a flight today in it.
    static func pass() -> UIImage {
        let size = CGSize(width: 1500, height: 1000)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { c in
            UIColor(white: 0.93, alpha: 1).setFill()
            c.fill(CGRect(origin: .zero, size: size))
            let big: [NSAttributedString.Key: Any] = [.font: UIFont.boldSystemFont(ofSize: 64), .foregroundColor: UIColor.darkGray]
            ("SAMPLE PASS" as NSString).draw(at: CGPoint(x: 80, y: 80), withAttributes: big)
            ("DEL  HND  NX 412" as NSString).draw(at: CGPoint(x: 80, y: 220), withAttributes: big)
            guard let code = WalletCode(WalletSample.barcode(day: Days.today()), format: "aztec") else { return }
            let each: CGFloat = 12, at = CGPoint(x: 900, y: 420), white = CGFloat(WalletCode.quiet) * each
            UIColor.white.setFill()
            c.fill(CGRect(x: at.x - white, y: at.y - white, width: CGFloat(code.columns) * each + 2 * white, height: CGFloat(code.rows) * each + 2 * white))
            UIColor.black.setFill()
            for r in code.runs { c.fill(CGRect(x: at.x + CGFloat(r.x) * each, y: at.y + CGFloat(r.y) * each, width: CGFloat(r.width) * each, height: CGFloat(r.height) * each)) }
        }
    }
}
#endif

#if targetEnvironment(simulator)
extension WalletTest {
    static func shared() -> ShareIn {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let size = CGSize(width: 1500, height: 940)
        let card = UIGraphicsImageRenderer(size: size, format: format).pngData { c in
            UIColor(red: 0.1, green: 0.16, blue: 0.3, alpha: 1).setFill()
            c.fill(CGRect(origin: .zero, size: size))
            func say(_ words: String, _ y: CGFloat, _ height: CGFloat) {
                (words as NSString).draw(at: CGPoint(x: 100, y: y), withAttributes: [.font: UIFont.monospacedSystemFont(ofSize: height, weight: .bold), .foregroundColor: UIColor.white])
            }
            say("SAMPLE BANK", 90, 80)
            say("4111 1111 1111 1111", 420, 100)
            say("VALID THRU 03/99", 610, 60)
            say("SAMPLE PERSON", 760, 70)
        }
        return ShareIn.stash([("Screenshot.png", "public.png", card)])
    }

    /// Every file of the app looked through for a word, in the ways text is written.
    static func leaks(_ word: String) -> String {
        let home = URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true)
        let forms = [Data(word.utf8), word.data(using: .utf16LittleEndian) ?? Data(), Data(Data(word.utf8).base64EncodedString().prefix(12).utf8)]
        var found: [String] = [], looked = 0
        for case let u as URL in FileManager.default.enumerator(at: home, includingPropertiesForKeys: [.isRegularFileKey]) ?? .init() {
            guard (try? u.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true, let d = try? Data(contentsOf: u, options: .mappedIfSafe) else { continue }
            looked += 1
            if forms.contains(where: { d.range(of: $0) != nil }) { found.append(u.path.replacingOccurrences(of: home.path, with: "")) }
        }
        return found.isEmpty ? "Looked through \(looked > 20 ? "every file" : "too few files"): it is nowhere." : "In plain in: " + found.joined(separator: ", ")
    }
}
#endif
