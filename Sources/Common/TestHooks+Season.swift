import Foundation
import NexusCore

/// `-NexusTestSeason`: sample data, then a full application season (UITests/SeasonPadTests, SeasonPhoneTests): schools with invented
/// names sent, answered, due over the next months and with no deadline yet, each with some of its work done, beside the sample's own.
extension TestHooks {
    static func season(_ store: NexusStore) {
        if !store.snapshot.isDataFolder { store.makeSample() }
        // (Applications keeps the page it was left on: a test that ended on Research, on the same simulator, hid the season)
        UserDefaults.standard.removeObject(forKey: "apps.tab")
        func d(_ n: Int) -> String { Days.add(store.today, n) }
        func school(_ id: String, _ round: String?, _ due: Int?, _ more: String, done: Int = 0, of all: Int = 4) -> (String, String) {
            let name = id.prefix(1).uppercased() + id.dropFirst()
            var y = "id: \(id)\nname: \(name)\nstatus: active\napplying: true\n" + more
            if let round { y += "round: \(round)\n" }
            if let round, let due { y += "research:\n  rounds:\n    \(round): {dl: \(d(due))}\n" }
            y += "requirements:\n"
            for n in 1...all { y += n <= done ? "  - {t: Part \(n), done: true}\n" : "  - {t: Part \(n)}\n" }
            return (id, y)
        }
        let schools = [
            school("aldermoor", "ea", -45, "applied: \(d(-47))\n", done: 4), school("carrow", "ea", -38, "applied: \(d(-40))\nresults_on: \(d(37))\n", done: 4),
            school("elmstead", "ea", -38, "applied: \(d(-39))\ndecision: {result: deferred, at: \(d(-7)), round: ea}\n", done: 4),
            school("ashcombe", "ea", -50, "applied: \(d(-52))\nportal: https://portal.example.com\ndecision: {result: admitted, at: \(d(-7)), round: ea}\noffer: {cost: 60000, merit: 10000, deposit: 500}\n", done: 4),
            school("wexcombe", "ea", -50, "tier: target\ntier_level: 2\napplied: \(d(-51))\ndecision: {result: admitted, at: \(d(-5)), round: ea}\noffer: {cost: 82000, need: 36000, merit: 4000, loans: 5500, work: 3000, reply: \(d(5)), deposit: 400}\n", done: 4),
            school("brindle", "rd", 9, "", done: 3), school("delphin", "rd", 12, "", done: 1), school("fenwright", "rd", 12, "", done: 2),
            school("gorseley", "rd", 12, ""), school("hollin", "rd", 24, "internal: \(d(5))\n", done: 1), school("mossgate", nil, nil, ""),
        ]
        let work: [String: [(String, String?, String)]] = [
            "brindle": [("Brindle final read", nil, "1h")], "delphin": [("Delphin essays", nil, "3h"), ("Portfolio pictures", d(10), "2h")],
            "fenwright": [("Fenwright why essay", nil, "2h30m")], "gorseley": [("Gorseley short answers", nil, "2h")],
            "hollin": [("Hollin background essay", nil, "2h"), ("Hollin why essay", nil, "1h30m")],
        ]
        for (id, yaml) in schools {
            let dir = store.folder.appendingPathComponent("applications/\(id)", isDirectory: true)
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try? FolderAccess.write(dir.appendingPathComponent("workstream.yaml"), yaml)
            var tasks = ""
            for (i, t) in (work[id] ?? []).enumerated() {
                let due: String = t.1.map { ", due: \($0)" } ?? ""
                tasks += "  - {id: ssn\(id.prefix(3))\(i), title: \(t.0), est: \(t.2)\(due)}\n"
            }
            try? FolderAccess.write(dir.appendingPathComponent("tasks.yaml"), tasks.isEmpty ? "tasks: []\n" : "tasks:\n" + tasks)
            SharedBackend.shared.changed(["applications/\(id)/workstream.yaml", "applications/\(id)/tasks.yaml"])
        }
        try? FolderAccess.write(store.folder.appendingPathComponent("applications/wexcombe/notes.md"), "The robotics lab takes first years. Two trains from the airport.\n")
        store.reload()
        store.toast = nil
    }
}
