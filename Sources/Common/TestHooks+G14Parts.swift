import Foundation
import NexusCore

/// The UI check's G14 (UITests/G14UpdatesTests, G14UpdatesPhoneTests): what it says it runs, written as the page opens, once a launch.
/// - `-NexusTestG14PartsMixed`: one updating, some with a newer version, one that failed and came back, one not known;
/// - `-NexusTestG14PartsCurrent`: everything up to date;
/// - `-NexusTestWhatsNew` without either: no word from the G14 (what another test left is cleared).
extension TestHooks {
    private static var g14PartsDone = false

    static func g14Parts(_ store: NexusStore) {
        let args = ProcessInfo.processInfo.arguments
        let mixed = args.contains("-NexusTestG14PartsMixed"), current = args.contains("-NexusTestG14PartsCurrent")
        guard !g14PartsDone, mixed || current || args.contains("-NexusTestWhatsNew") else { return }
        g14PartsDone = true
        for f in [G14Parts.file, G14Parts.partsFile] { try? FileManager.default.removeItem(at: store.folder.appendingPathComponent(f)) }
        guard mixed || current else { return }
        let now = Date()
        func iso(_ hours: Double) -> String { ISO8601DateFormatter().string(from: now.addingTimeInterval(-hours * 3600)) }
        /// what a part says beyond "current"
        struct More { var newer = "null", state = "ok", note = "", last = "null", known = true }
        func newer(_ changes: Int, _ hours: Double = 1) -> String { #"{"sha":"b81c6d2e","at":"\#(iso(hours))","changes":\#(changes)}"# }
        var more: [String: More] = ["queue": More(state: "self")]
        if mixed {
            let failed = #"{"at":"\#(iso(1))","ok":false,"sha":"b81c6d2e","back":true,"why":"it didn’t answer within a minute"}"#
            more["hub"] = More(newer: newer(4), note: "Goes in when nobody is using the G14")
            more["helpers"] = More(newer: newer(1, 26))
            more["connector"] = More(newer: newer(2), state: "building")
            more["search"] = More(newer: newer(3), state: "failed", last: failed)
            more["nexus"] = More(newer: newer(2), note: "Goes in the next time Nexus is closed on the G14")
            more["keepalive"] = More(known: false)
        }
        let names: [(key: String, label: String, what: String)] = [
            ("hub", "Sync hub", "Keeps your devices in step"),
            ("helpers", "Hub helpers", "The small programs the hub runs"),
            ("connector", "Claude connector", "Lets Claude read and change your Nexus"),
            ("search", "Search by meaning", "Finds things by what they mean"),
            ("schoology", "Mail and Schoology helper", "Brings your mail and schoolwork in"),
            ("nexus", "Nexus on the G14", "The app itself"),
            ("sync", "Sync agent", "Moves files between the G14 and the hub"),
            ("keepalive", "Keep-alive", "Starts the others again if they stop"),
            ("queue", "Ship queue", "Tests and lands ships"),
        ]
        var parts: [String] = []
        for n in names {
            let m = more[n.key] ?? More()
            let version = m.known ? #""sha":"3e35d701","built":"\#(iso(30))""# : #""sha":null,"built":null"#
            parts.append(#"{"key":"\#(n.key)","label":"\#(n.label)","what":"\#(n.what)",\#(version),"newer":\#(m.newer),"state":"\#(m.state)","up":true,"note":"\#(m.note)","last":\#(m.last)}"#)
        }
        try? FolderAccess.write(store.folder.appendingPathComponent(G14Parts.partsFile),
                                #"{"format":"nexus-parts/1","at":"\#(iso(0))","waits":"","parts":[\#(parts.joined(separator: ","))]}"#)
    }
}
