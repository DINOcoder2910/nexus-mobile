import SwiftUI
import UIKit
import NexusCore

/// Your devices together, Phone Link-style (the laptop's docs/sync.md "Between your devices"; NexusCore DeviceFile.swift): this
/// iPhone or iPad writes only its own `devices/<slug>.device`, and sync carries it to the laptop, which pastes, rings or shows the
/// battery. iOS lets an app read the pasteboard only while it is on screen, so Send clipboard to laptop and Paste from laptop open
/// Nexus for a moment (Settings › Laptop, the Control Center buttons, Shortcuts, `nexus://devices/send` and `/paste`); Ring my
/// laptop also runs in the background (Siri, Shortcuts, the Action button). The laptop's alerts reach this phone through ntfy.
@MainActor
@Observable
final class DeviceLinkService {
    static let shared = DeviceLinkService()

    /// What the last button did, in words (Settings › Laptop shows it).
    private(set) var note: String?
    /// Goes up after each write, so Settings › Laptop reads the files again.
    private(set) var version = 0

    private var store: NexusStore { AppServices.store }
    private var me: String { AppServices.sync.thisDevice }

    /// The laptop's file, as last synced here.
    func laptop() -> DeviceInfo? { DeviceLink.laptop(store.folder, me: me) }
    /// every other device's file, laptops first (What's new › What you're on)
    func others() -> [DeviceInfo] {
        var laptops: [DeviceInfo] = []
        var rest: [DeviceInfo] = []
        for d in DeviceLink.all(store.folder) where d.device.caseInsensitiveCompare(me) != .orderedSame {
            if d.isLaptop { laptops.append(d) } else { rest.append(d) }
        }
        return laptops + rest
    }
    /// This device's own file.
    func mine() -> DeviceInfo? {
        (try? Data(contentsOf: store.folder.appendingPathComponent(DeviceLink.filePath(me)))).flatMap(DeviceInfo.parse)
    }

    // MARK: the three buttons

    /// What is on this device's clipboard, for the laptop (it lands on the laptop's clipboard with a notice).
    @discardableResult
    func sendClipboard() async -> String {
        if WalletClipboard.holds { return said(WalletClipboard.refusal) }
        let pb = UIPasteboard.general
        var written: [String] = []
        var clip: [String: Any]?
        var what = ""
        if pb.hasImages, let png = pb.image?.pngData() {
            guard png.count <= DeviceLink.imageMax else { return said("That picture is too big to send (12 MB at most).") }
            let rel = DeviceLink.clipPath(me)
            do { try FolderAccess.writeData(store.folder.appendingPathComponent(rel), png) } catch { return said("Couldn't save the picture: \(error.localizedDescription)") }
            written.append(rel)
            clip = DeviceLink.imageClip(device: me)
            what = "A picture"
        } else if let text = pb.string {
            clip = DeviceLink.textClip(text)
            if clip == nil { return said(text.utf8.count > DeviceLink.textMax ? "That's too long to send (256 KB of text at most)." : "Nothing to send: the clipboard is empty.") }
            what = "“\(Self.gist(text))”"
        } else {
            return said("Nothing to send: the clipboard is empty.")
        }
        guard let clip else { return said("Nothing to send: the clipboard is empty.") }
        guard write({ $0["clip"] = clip }, also: written) else { return note ?? "" }
        await AppServices.sync.backgroundCycle(store)
        return said("\(what) is on its way to \(laptop()?.device ?? "the laptop").")
    }

    /// The laptop's newest copy onto this device's clipboard (synced first, so it is the one just copied).
    @discardableResult
    func pasteFromLaptop() async -> String {
        await AppServices.sync.backgroundCycle(store)
        guard let hit = DeviceLink.newestClip(store.folder, me: me) else {
            return said(laptop() == nil ? Self.noLaptop : "Nothing copied on the laptop yet. Copy something there first (with sharing on in its Settings › Phone and iPad).")
        }
        let from = hit.from, clip = hit.clip
        if clip.kind == "image" {
            guard let rel = clip.safeFile, let d = try? Data(contentsOf: store.folder.appendingPathComponent(rel)), let img = UIImage(data: d) else {
                return said("The picture copied on \(from.device) hasn't arrived yet. Try again in a moment.")
            }
            UIPasteboard.general.image = img
            return said("The picture copied on \(from.device) \(DeviceLink.ago(clip.at)) is ready to paste.")
        }
        UIPasteboard.general.string = clip.text ?? ""
        return said("“\(Self.gist(clip.text ?? ""))” from \(from.device), copied \(DeviceLink.ago(clip.at)), is ready to paste.")
    }

    /// Rings the laptop: its window comes up, the sound goes up, and it rings until Stop there.
    @discardableResult
    func ringLaptop() async -> String {
        let to = laptop()?.device
        guard write({ $0["ring"] = DeviceLink.ring(to: to) }) else { return note ?? "" }
        await AppServices.sync.backgroundCycle(store)
        guard let to else { return said("Ringing your laptop. " + Self.noLaptop) }
        return said("Ringing \(to). Press Stop there to stop it.")
    }

    // MARK: rounds 2 and 3: Continue, a photo for a board, the remote

    /// What the laptop has open, to continue here: a board opened there in the last 15 minutes that this folder has.
    func laptopHere() -> DeviceHere? {
        guard let h = laptop()?.here, h.kind == "board", DeviceLink.isWithin(h.at, seconds: DeviceLink.hereSeconds),
              FileManager.default.fileExists(atPath: store.folder.appendingPathComponent(h.path).path) else { return nil }
        return h
    }

    /// The laptop's ask for a photo for one of its boards, while it stands and this device hasn't answered it.
    func laptopAsk() -> DeviceAsk? {
        guard let a = laptop()?.ask, a.kind == "camera", DeviceLink.isWithin(a.at, seconds: DeviceLink.askSeconds), mine()?.photoAsk != a.id else { return nil }
        return a
    }

    /// What is open here, for Continue on the laptop: written when it changes, or again after 5 minutes on the same one.
    func sayHere(kind: String, path: String, title: String) {
        guard AppServices.sync.enabled || Self.testing, DeviceLink.safePath(path) else { return }
        if let h = mine()?.here, h.path == path, DeviceLink.isWithin(h.at, seconds: 5 * 60) { return }
        write { $0["here"] = DeviceLink.here(kind: kind, path: path, title: title) }
    }

    /// The photo taken for the laptop's ask: saved beside this device's file, the laptop puts it on its board.
    @discardableResult
    func sendPhoto(_ image: UIImage, for ask: DeviceAsk) async -> String {
        guard let jpg = image.jpegData(compressionQuality: 0.85) else { return said("Couldn't read that photo.") }
        let rel = DeviceLink.photoPath(me)
        do { try FolderAccess.writeData(store.folder.appendingPathComponent(rel), jpg) } catch { return said("Couldn't save the photo: \(error.localizedDescription)") }
        guard write({ $0["photo"] = DeviceLink.photo(ask: ask.id, device: me) }, also: [rel]) else { return note ?? "" }
        await AppServices.sync.backgroundCycle(store)
        return said("The photo is on its way to “\(ask.title)” on \(laptop()?.device ?? "the laptop").")
    }

    /// One press on the remote (next page, play, scroll, a place): the laptop does it within a second or two.
    @discardableResult
    func remote(_ action: String) async -> String {
        guard let r = DeviceLink.remote(action, to: laptop()?.device) else { return said("The laptop doesn't know that one.") }
        guard write({ $0["remote"] = r }) else { return note ?? "" }
        await AppServices.sync.backgroundCycle(store)
        return said(laptop() == nil ? Self.noLaptop : "Sent to \(laptop()!.device).")
    }

    /// This device's battery, for the laptop's Settings › Phone and iPad (when Nexus comes on screen; written only when it moved).
    func noteBattery() {
        guard AppServices.sync.enabled || Self.testing else { return }
        let dev = UIDevice.current
        dev.isBatteryMonitoringEnabled = true
        let level = Double(dev.batteryLevel)
        guard level >= 0 else { return } // the simulator has none
        let charging = dev.batteryState == .charging || dev.batteryState == .full
        guard DeviceLink.batteryChanged(mine()?.battery, level: level, charging: charging) else { return }
        write { $0["battery"] = DeviceLink.battery(level: level, charging: charging) }
    }

    // MARK: browser round 9 (Dec 12 2026): tabs between devices (the laptop's devices.rs devicesTabs / devicesSend)

    /// what this device's file last said was open in the Browser, so it is written only when that changes
    @ObservationIgnored private var lastTabs = ""

    /// The page open in the Browser here, for the laptop's "On your iPad" (web pages only; written only when it changes).
    func shareTabs(_ items: [DeviceTab]) {
        guard store.snapshot.isDataFolder, store.snapshot.readOnlyReason == nil else { return }
        let key = items.filter { DeviceLink.webURL($0.url) }.map { $0.url + "\t" + $0.title }.joined(separator: "\n")
        guard key != lastTabs else { return }
        lastTabs = key
        write { $0["tabs"] = DeviceLink.tabs(items) }
    }

    /// Send to your laptop: the page opens there within a minute or so (sync carries this device's file).
    @discardableResult
    func sendTab(url: String, title: String) async -> String {
        guard let send = DeviceLink.send(url: url, title: title, to: laptop()?.device) else { return said("Only a web page can be sent.") }
        guard write({ $0["send"] = send }) else { return note ?? "" }
        await AppServices.sync.backgroundCycle(store)
        return said(laptop().map { "Sent to your \($0.device)" } ?? Self.noLaptop)
    }

    /// (Dec 15 2026) Close a tab open on the laptop: it closes there in a second or two while both are online (its devicesPoll
    /// reads this file only when it changed, so nothing new runs on either side until he taps).
    @discardableResult
    func closeLaptopTab(url: String) async -> String {
        guard let lap = laptop() else { return said(Self.noLaptop) }
        let rel = DeviceLink.filePath(me)
        let old = (try? Data(contentsOf: store.folder.appendingPathComponent(rel))).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
        guard let close = DeviceLink.close(old?["close"], url: url, to: lap.device) else { return said("Only a web page can be closed from here.") }
        guard write({ $0["close"] = close }) else { return note ?? "" }
        await AppServices.sync.backgroundCycle(store)
        return said("Closed on your \(lap.device)")
    }

    /// Pages other devices sent here in the last three days, the newest first ("Sent from your …").
    func sentHere() -> [(from: DeviceInfo, send: DeviceSend)] { DeviceLink.sentHere(DeviceLink.all(store.folder), me: me) }

    /// A page sent here under ten minutes ago that hasn't opened yet: it opens once (the ids opened are kept on this device).
    func takeFreshSend() -> (from: DeviceInfo, send: DeviceSend)? {
        let key = "devices.sentOpened"
        var opened = UserDefaults.standard.stringArray(forKey: key) ?? []
        guard let s = sentHere().first(where: { DeviceLink.isWithin($0.send.at, seconds: DeviceLink.sendSeconds) && !opened.contains($0.from.device + "|" + $0.send.id) })
        else { return nil }
        opened.append(s.from.device + "|" + s.send.id)
        UserDefaults.standard.set(Array(opened.suffix(50)), forKey: key)
        return s
    }

    /// `nexus://devices/send`, `/paste`, `/ring` (the Control Center buttons and Shortcuts open the app with these).
    func open(_ url: URL) async -> String? {
        switch url.lastPathComponent {
        case "send": return await sendClipboard()
        case "paste": return await pasteFromLaptop()
        case "ring": return await ringLaptop()
        default: return nil
        }
    }

    // MARK: helpers

    static let noLaptop = "The laptop shows up here once the new Nexus has run on it with sync on."

    static func gist(_ s: String) -> String {
        let one = s.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return one.count > 60 ? String(one.prefix(60)) + "…" : one
    }

    private func said(_ words: String) -> String {
        note = words
        return words
    }

    /// This device's file changed by `change`, written with the folder's .gitignore the first time, and sync told.
    @discardableResult
    private func write(_ change: (inout [String: Any]) -> Void, also: [String] = []) -> Bool {
        let rel = DeviceLink.filePath(me)
        let url = store.folder.appendingPathComponent(rel)
        let ignore = DeviceLink.folder + "/.gitignore"
        var touched = [rel] + also
        do {
            let ign = store.folder.appendingPathComponent(ignore)
            if !FileManager.default.fileExists(atPath: ign.path) {
                try FolderAccess.write(ign, DeviceLink.gitignore)
                touched.append(ignore)
            }
            let old = try? Data(contentsOf: url)
            // with what this app is (build and the day it was built), for the laptop's Roadmap › Ships "What you're on"
            let stamp = WhatYoureOn.stamp(build: LivePresence.build, built: LivePresence.built)
            try FolderAccess.write(url, DeviceLink.updated(old, device: me) { o in change(&o); o.merge(stamp) { $1 } })
        } catch {
            _ = said("Couldn't write to the Nexus folder: \(error.localizedDescription)")
            return false
        }
        version += 1
        store.didWrite(touched: touched)
        return true
    }

    // MARK: UI check

    static var testing: Bool { ProcessInfo.processInfo.arguments.contains("-NexusTestLaptop") }
    private static var seeded = false
    static let testBoard = "classes/chemistry/Redox laptop.board"

    /// `-NexusTestLaptop` (UITests/LaptopLinkTests): a laptop named Duo as sync would bring it, at 82% and charging, with
    /// "Room 204 at 3:15" copied a minute ago. Nothing reaches a hub (sync is off in the UI check).
    /// Once a launch, with an ask of its own: the last test answered the one before (testLaptopLight had none after testLaptopDark).
    func seedForTest() {
        guard Self.testing, store.snapshot.isDataFolder, !Self.seeded else { return }
        Self.seeded = true
        let now = Date()
        let at = DropFolder.stamp(now.addingTimeInterval(-60))
        let laptop: [String: Any] = [
            "version": 1, "device": "Duo", "app": DeviceLink.laptopApp, "at": at,
            "battery": ["level": 0.82, "charging": true, "at": at],
            "clip": ["id": "test1", "at": at, "kind": "text", "text": "Room 204 at 3:15"],
            // a board open on the laptop, and its ask for a photo for it (rounds 2 and 3)
            "here": ["id": "h1", "at": at, "kind": "board", "path": Self.testBoard, "title": "Redox"],
            "ask": ["id": "a\(Int(now.timeIntervalSince1970))", "at": at, "kind": "camera", "board": Self.testBoard, "title": "Redox"],
        ]
        // the board's folder, so Continue offers it (the UI check doesn't open it)
        try? FileManager.default.createDirectory(at: store.folder.appendingPathComponent(Self.testBoard), withIntermediateDirectories: true)
        guard let d = try? JSONSerialization.data(withJSONObject: laptop, options: [.prettyPrinted, .sortedKeys]) else { return }
        try? FolderAccess.writeData(store.folder.appendingPathComponent(DeviceLink.filePath("Duo")), d)
        version += 1
    }
}
