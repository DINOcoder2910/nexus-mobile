import Foundation
import NexusCore

/// The UI check's set-up for the Second screen (UITests/SecondScreenPrintTests.swift), by launch argument:
/// - `-NexusTestSecond`: a print that is running now, as the laptop would tell it (no camera set up, so no network), and two saved
///   Tasks views, "Chemistry by day" and "No physics";
/// - with `-NexusTestSecondFailed`: that print failed five minutes ago instead.
/// What the Second screen remembers starts anew. `-NexusTestSecondClean` takes the print and the views away again.
extension TestHooks {
    static func secondScreen(_ store: NexusStore) {
        if !store.snapshot.isDataFolder { store.makeSample() }
        let args = ProcessInfo.processInfo.arguments
        for k in ["secondTasksView", "secondPrintClosed", "printerIP"] { UserDefaults.standard.removeObject(forKey: k) }
        let root = store.folder
        for f in ["printer/now.json", "printer/prints", "views/tasks.json"] { try? FileManager.default.removeItem(at: root.appendingPathComponent(f)) }
        SharedBackend.shared.changed(["printer/", "views/tasks.json"])
        if args.contains("-NexusTestSecondClean") { store.reload(); return }

        func put(_ rel: String, _ text: String) {
            let u = root.appendingPathComponent(rel)
            try? FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? FolderAccess.writeData(u, Data(text.utf8))
        }
        let failed = args.contains("-NexusTestSecondFailed")
        let stamp = { (minutes: Double) in String(TimeLog.stamp(Date().addingTimeInterval(minutes * 60)).prefix(16)) }
        let told: String = stamp(failed ? -5 : -1), done: String = stamp(40)
        let state: String = failed ? #""state": "FAILED", "words": "Failed", "left": 0, "eta": null"#
            : #""state": "RUNNING", "words": "Printing", "left": 41, "eta": {"day": "\#(done.prefix(10))", "time": "\#(done.suffix(5))"}"#
        put("printer/now.json", ##"{"at": "\##(told)", \##(state), "job": "Desk hook", "percent": 58, "layer": 88, "layers": 150, "nozzle": 220, "nozzleTarget": 220, "bed": 65, "bedTarget": 65, "error": null, "filament": [{"slot": "A1", "type": "PLA", "name": "", "color": "#161616", "remain": 70, "active": true}], "hms": [], "spot": false, "problems": []}"##)
        if failed {
            put("printer/prints/\(told.prefix(7)).yaml", "format: nexus-prints/1\nprints:\n"
                + #"- {"name":"Desk hook","end":"\#(told)","result":"failed","min":64,"error":"0300800A"}"# + "\n")
        }
        let views = [TaskView(name: "Chemistry by day", lens: .all, view: "list", group: "when", ws: ["chemistry-hl"], tags: [], short: false),
                     TaskView(name: "No physics", lens: .all, view: "cards", group: "subject", ws: [], tags: [], short: true, hideWs: ["physics-hl"])]
        for v in views { _ = try? SharedBackend.shared.call("taskViewSave", [("view", v.json)], folder: root) }
        store.reload()
    }
}
