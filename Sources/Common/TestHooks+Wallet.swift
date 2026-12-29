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
    /// `-NexusTestWalletPhoto`: a paper pass as a camera would have it, made up, with a real Aztec code of a flight today in it: the one
    /// the test Wallet has already, now at another gate.
    static func pass() -> UIImage {
        let size = CGSize(width: 1500, height: 1000)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { c in
            UIColor(white: 0.93, alpha: 1).setFill()
            c.fill(CGRect(origin: .zero, size: size))
            boardingPass(c.cgContext, ["NX 412", "24A", "14", "20:55", "21:40"], from: "DEL", to: "HND", name: "SAMPLE/SOMEONE", code: WalletSample.barcode(day: Days.today()), size: size)
        }
    }

    /// `-NexusTestWalletFile pdf|two|pkpass`: what comes back from Files. nil: the real picker.
    static func files() -> [WalletShot]? {
        let a = ProcessInfo.processInfo.arguments
        guard let i = a.firstIndex(of: "-NexusTestWalletFile"), a.indices.contains(i + 1) else { return nil }
        let bytes: Data
        switch a[i + 1] {
        case "pkpass": bytes = WalletSample.pkpass
        case "two": bytes = twoPeople()
        default: bytes = hotelMail()
        }
        return WalletShot.of(bytes).map { [$0] } ?? []
    }

    /// Two people on one flight home, a page each
    private static func twoPeople() -> Data {
        let page = CGRect(x: 0, y: 0, width: 842, height: 595), day = Days.add(Days.today(), 8)
        return UIGraphicsPDFRenderer(bounds: page).pdfData { c in
            for (name, seat) in [("SAMPLE/SOMEONE", "31A"), ("SAMPLE/OTHER", "31B")] {
                c.beginPage()
                let code = WalletSample.barcode(day: day, name: name, from: "HND", to: "DEL", line: "0413", seat: "0" + seat)
                boardingPass(c.cgContext, ["NX 413", seat, "22", "10:15", "11:00"], from: "HND", to: "DEL", name: name, code: code, size: page.size)
            }
        }
    }
    private static func boardingPass(_ c: CGContext, _ values: [String], from: String, to: String, name: String, code: String, size: CGSize) {
        let k = size.width / 1500
        func say(_ t: String, _ x: CGFloat, _ y: CGFloat, _ tall: CGFloat) {
            (t as NSString).draw(at: CGPoint(x: x * k, y: y * k), withAttributes: [.font: UIFont.boldSystemFont(ofSize: tall * k), .foregroundColor: UIColor.darkGray])
        }
        say("BOARDING PASS", 80, 60, 44)
        say(name, 80, 140, 40)
        say(from, 80, 230, 84)
        say(to, 420, 230, 84)
        for (i, label) in ["FLIGHT", "SEAT", "GATE", "BOARDING", "DEPARTURE"].enumerated() {
            let x = 80 + CGFloat(i % 3) * 260, y = 420 + CGFloat(i / 3) * 170
            say(label, x, y, 28)
            say(values[i], x, y + 44, 52)
        }
        guard let art = WalletCode(code, format: "aztec") else { return }
        let each = 12 * k, at = CGPoint(x: 980 * k, y: 380 * k), white = CGFloat(WalletCode.quiet) * each
        c.setFillColor(UIColor.white.cgColor)
        c.fill(CGRect(x: at.x - white, y: at.y - white, width: CGFloat(art.columns) * each + 2 * white, height: CGFloat(art.rows) * each + 2 * white))
        c.setFillColor(UIColor.black.cgColor)
        for r in art.runs { c.fill(CGRect(x: at.x + CGFloat(r.x) * each, y: at.y + CGFloat(r.y) * each, width: CGFloat(r.width) * each, height: CGFloat(r.height) * each)) }
    }

    /// A hotel's mail as a PDF: words only, no code
    private static func hotelMail() -> Data {
        let page = CGRect(x: 0, y: 0, width: 595, height: 842)
        func on(_ days: Int) -> String {
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_GB")
            f.timeZone = WalletTimes.utc
            f.dateFormat = "EEE, d MMM yyyy"
            return WalletTimes.date(Days.add(Days.today(), days)).map { f.string(from: $0) } ?? ""
        }
        let lines = [("Hotel name", "Sample Garden Hotel"), ("Address", "2 Sample Street, Kyoto"), ("Check-in", on(5) + " from 15:00"), ("Check-out", on(8) + " until 11:00"),
                     ("Guest", "Someone Sample"), ("Confirmation number", "SAMPLE77")]
        return UIGraphicsPDFRenderer(bounds: page).pdfData { c in
            c.beginPage()
            ("Your booking is confirmed" as NSString).draw(at: CGPoint(x: 50, y: 60), withAttributes: [.font: UIFont.boldSystemFont(ofSize: 22)])
            for (i, l) in lines.enumerated() {
                let y = 130 + CGFloat(i) * 34
                (l.0 as NSString).draw(at: CGPoint(x: 50, y: y), withAttributes: [.font: UIFont.systemFont(ofSize: 13), .foregroundColor: UIColor.gray])
                (l.1 as NSString).draw(at: CGPoint(x: 230, y: y), withAttributes: [.font: UIFont.systemFont(ofSize: 13)])
            }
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
