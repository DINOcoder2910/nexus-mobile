import NexusCore
import SwiftUI
import UIKit

/// The UI checks' Wallets, all made up (NexusCore WalletSample), by launch argument:
/// - `-NexusTestWallet`: one with passes, cards, IDs, passwords, keys and notes, locked. Its recovery key is 25 zeros in five groups;
/// - with `-NexusTestWalletNoKey`: this device has no key to it yet;
/// - with `-NexusTestWalletNo`: the face says no (WalletVault's stand-in);
/// - `-NexusTestWalletNone`: a data folder with no Wallet, and a hub that is ready for one; `-NexusTestWalletOldHub`: a hub that isn't.
/// - `-NexusTestWalletPhoto`: Add's camera hands over a drawn pass (WalletTest.pass).
/// - `-NexusTestWalletLocks` beside `-NexusTestWallet`: the hub is there for a change of the locks; with `-NexusTestWalletLocksStop` the
///   first one stops once everything is sealed, as if he had left the app;
/// - `-NexusTestWalletLocksOld` beside it: another device has changed them (the new key is WalletSample.newKey), and this one changed a PIN
///   and added a note while it was offline.
/// - `-NexusTestClaudeKept` beside `-NexusClaudeDemo`: the pretend Claude's conversations are kept on the device, and the chat has a line
///   that says whether the secret it read is in any file of the app (WalletLeftBehind).
/// Days are relative to the one it was made on: `-NexusTestFresh <id>` makes it anew.
extension TestHooks {
    static func wallet(_ store: NexusStore) {
        #if targetEnvironment(simulator)
        let args = ProcessInfo.processInfo.arguments
        guard args.contains(where: { $0.hasPrefix("-NexusTestWallet") }) else { return }
        if !store.snapshot.isDataFolder { store.makeSample() }
        guard args.contains("-NexusTestWallet") else { WalletModel.shared.startAgain(); return }
        let at = WalletWhere(data: store.folder, keep: WalletModel.keep)
        let noKey = args.contains("-NexusTestWalletNoKey"), old = args.contains("-NexusTestWalletLocksOld")
        Task {
            await Task.detached(priority: .userInitiated) {
                do {
                    try WalletTest.make(at)
                    if old { try await WalletTest.changedElsewhere(at) }
                } catch { print("wallet test: \(error.localizedDescription)") }
                if noKey { WalletVault.removeRecovery(); WalletVault.removeSlot() }
            }.value
            WalletModel.shared.startAgain()
        }
        #endif
    }
}

#if targetEnvironment(simulator)
/// Looks for the hidden number of WalletSample's insurance in every file under the app's folders and in UserDefaults, by its letters and
/// digits alone, in one and in two bytes a letter. "clean", "found: <where>", or how many files there were.
struct WalletLeftBehind: View {
    @State private var says = "not looked"
    var body: some View {
        if ProcessInfo.processInfo.arguments.contains("-NexusTestClaudeKept") {
            Button(says) { Task { says = "looking"; says = await Task.detached { Self.look() }.value } }
                .font(.nx(.caption)).accessibilityIdentifier("wallet-left-behind")
        }
    }
    nonisolated static func look() -> String {
        let mark = Array("samplepolicy0000".utf8), home = URL(fileURLWithPath: NSHomeDirectory())
        func holds(_ d: Data) -> Bool {
            // (a file's last writing is under its own name, in a database's log or not: every file is read whole)
            let plain = d.compactMap { b -> UInt8? in
                switch b {
                case 48...57, 97...122: return b
                case 65...90: return b + 32
                default: return nil
                }
            }
            return Data(plain).range(of: Data(mark)) != nil
        }
        if holds(Data(String(describing: UserDefaults.standard.dictionaryRepresentation()).utf8)) { return "found: UserDefaults" }
        var n = 0, chats = 0
        for case let u as URL in FileManager.default.enumerator(at: home, includingPropertiesForKeys: [.isRegularFileKey]) ?? .init() {
            guard (try? u.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true, let d = try? Data(contentsOf: u, options: .mappedIfSafe) else { continue }
            n += 1
            if u.path.contains("claude-chats"), d.range(of: Data(WalletDots.dots.utf8)) != nil { chats += 1 }
            if holds(d) { return "found: \(u.lastPathComponent)" }
        }
        return chats == 0 ? "no chat with dots in \(n) files" : "clean"
    }
}

enum WalletTest {
    static let key = "00000-00000-00000-00000-00000"

    /// Before anything reads them (TestSpeed.start): this device's keys and its own copy, which would bring the last test's Wallet back.
    static func clear() {
        WalletVault.removeRecovery()
        WalletVault.removeSlot()
        try? FileManager.default.removeItem(at: WalletModel.keep)
        try? FileManager.default.removeItem(at: WalletModel.lookedFile)
        if ProcessInfo.processInfo.arguments.contains("-NexusTestClaudeKept") { try? FileManager.default.removeItem(at: ClaudeArchive.folder) }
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

    @MainActor private static var stopped = false
    /// once: what comes after it goes on
    @MainActor static func stopsLocks() -> Bool {
        guard !stopped, ProcessInfo.processInfo.arguments.contains("-NexusTestWalletLocksStop") else { return false }
        stopped = true
        return true
    }

    /// The other device's keys, for as long as its change takes.
    private final class Elsewhere: WalletKeeper, @unchecked Sendable {
        private var items: [WalletKept: String]
        private var place: WalletSlotKeys?
        init(_ key: String, _ s: WalletSlotKeys?) { items = [.recovery: key]; place = s }
        func read(_ which: [WalletKept], reason: String) async throws -> [WalletKept: String] { items.filter { which.contains($0.key) } }
        func keep(_ which: WalletKept, _ value: String) throws { items[which] = value }
        func remove(_ which: WalletKept) throws { items[which] = nil }
        func slot() throws -> WalletSlotKeys? { place }
        func setSlot(_ s: WalletSlotKeys) throws { place = s }
    }
    /// Another device changed the locks while this one was offline: the synced folder has the new ones only, this device's own copy the
    /// old ones, with a changed PIN and a new note.
    static func changedElsewhere(_ at: WalletWhere) async throws {
        guard let slot = try WalletVault.slot(), try WalletStore.epochs(at, of: slot.place.wallet) == [slot.place.epoch] else { return }
        let fm = FileManager.default, apart = fm.temporaryDirectory.appendingPathComponent("wallet-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: apart) }
        try fm.createDirectory(at: apart.appendingPathComponent("data"), withIntermediateDirectories: true)
        try fm.copyItem(at: at.synced, to: apart.appendingPathComponent("data/" + WalletFiles.folder))
        let here = try WalletStore.open(WalletWhere(data: apart.appendingPathComponent("data"), keep: at.keep), slot.place, recovery: key, device: "test")
        if let card = try here.list().first(where: { $0.kind == "card" }) { try here.edit(card.id, ["pin": "1111"]) }
        _ = try here.add("note", ["title": "Locker", "hidden": "SAMPLE-1111"])
        here.lock()

        let there = WalletWhere(data: at.synced.deletingLastPathComponent(), keep: apart.appendingPathComponent("keep"))
        let l = WalletLocks(there, device: "other", kept: Elsewhere(key, slot))
        let s = try WalletStore.open(there, slot.place, recovery: key, device: "other")
        let o = try await l.change(s, to: WalletSample.newKey, reason: "")
        _ = try await l.settle(o.store, o.olds)
        s.lock()
        o.store.lock()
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
