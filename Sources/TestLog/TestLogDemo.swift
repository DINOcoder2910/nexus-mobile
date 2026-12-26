import Foundation
import NexusCore

/// The UI check's test log (UITests/TestLogTests.swift, `-NexusTestTrials`): the sample project of `-NexusTestProject` with a
/// made-up leaf picker's tries in it, in the backend's own file (nexus docs/data-format.md "Test log"). Written afresh each launch.
extension TestHooks {
    static func trials(_ store: NexusStore) {
        sideProject(store)
        let dir = store.folder.appendingPathComponent("projects/nexus/test-log", isDirectory: true)
        try? FileManager.default.removeItem(at: dir)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let day = Days.add(store.today, -1)
        var rows: [String] = []
        // Foam lifts one leaf 18 times in 20, Rubber 11 in 20, Cork twice in 3
        let pads: [(name: String, n: Int, one: Int)] = [("Foam", 20, 18), ("Rubber", 20, 11), ("Cork", 3, 2)]
        for p in pads {
            for i in 0..<p.n {
                let id = "t" + String(format: "%03d", rows.count)
                let at = "\(day)T16:" + String(format: "%02d", min(59, rows.count))
                let note = i == p.one ? #","note":"Picked up two, stuck together""# : ""
                let out = p.name == "Rubber" && i == p.n - 1 ? #","out":true,"why":"Bumped the table""# : ""
                rows.append(#"- {"id":"\#(id)","at":"\#(at)","v":{"pad":"\#(p.name)","lifted":"\#(i < p.one ? "One" : "Two")"}\#(note)\#(out)}"#)
            }
        }
        let lift = #"""
        format: nexus-test/1
        about: {"title":"Lift one leaf","ask":"Which pad lifts exactly one?","fields":[{"id":"pad","name":"Pad","role":"set","kind":"choice","options":["Foam","Rubber","Cork"]},{"id":"lifted","name":"Lifted","role":"result","kind":"choice","options":["One","Two"],"good":["One"]}]}
        chart: {"of":"lifted","by":"pad"}
        tries:

        """#
        try? FolderAccess.write(dir.appendingPathComponent("lift-one-leaf.yaml"), lift + rows.joined(separator: "\n") + "\n")

        let volts: [Double] = [3, 3, 3, 4.5, 4.5, 4.5, 4.5, 4.5, 9, 9, 9, 9, 9]
        let grip: [Double] = [2.1, 2.4, 2.2, 3.1, 3.3, 3.3, 3.0, 3.4, 5.8, 6.1, 6.0, 5.5, 6.3]
        var pulls: [String] = []
        for i in volts.indices {
            pulls.append(#"- {"id":"g\#(100 + i)","at":"\#(Days.add(store.today, -3))T17:\#(10 + i)","v":{"volt":\#(volts[i]),"grip":\#(grip[i])}}"#)
        }
        let pull = #"""
        format: nexus-test/1
        about: {"title":"Grip at each voltage","fields":[{"id":"volt","name":"Voltage","role":"set","kind":"number","unit":"V"},{"id":"grip","name":"Grip","role":"result","kind":"number","unit":"N"}]}
        chart: {"of":"grip","by":"volt"}
        tries:

        """#
        try? FolderAccess.write(dir.appendingPathComponent("grip-at-each-voltage.yaml"), pull + pulls.joined(separator: "\n") + "\n")
        SharedBackend.shared.changed(nil)
        store.reload()
        store.toast = nil
    }
}
