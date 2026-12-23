import Foundation
import NexusCore

/// `-NexusTestHabits` (with `-NexusTestManyHabits`: fifteen of them): sample data, then the laptop pictures' habits with five weeks
/// behind them, fourteen nights (one missing, one with only its hours) and study each day (UITests/HabitsLookTests).
enum HabitsSeed {
    @MainActor
    static func run(_ store: NexusStore, many: Bool) {
        if !store.snapshot.isDataFolder { store.makeSample() }
        let today: String = store.today
        let since: String = Days.add(today, -36)
        var list: [(String, String)] = [
            ("sleep", #""name":"Sleep 8 hours","kind":"sleep","goal":480,"when":"morning""#),
            ("stretch", #""name":"Stretch","kind":"check","when":"morning""#),
            ("water", #""name":"Drink water","kind":"count","goal":8,"unit":"glasses","when":"anytime""#),
            ("run", #""name":"Run","kind":"minutes","goal":30,"week":3,"when":"anytime""#),
            ("study", #""name":"Study 3 hours","kind":"study","goal":180,"when":"anytime""#),
            ("phone", #""name":"Phone in bed","kind":"check","avoid":true,"when":"evening""#),
        ]
        if many {
            for (i, name) in ["Fruit and veg", "Outside", "Read before bed", "Spanish words", "Tidy the desk", "Journal", "Vitamins", "Screens off by 11", "Call home"].enumerated() {
                let part: String = ["morning", "anytime", "evening"][i % 3]
                list.append(("more\(i)", "\"name\":\"\(name)\",\"kind\":\"check\",\"when\":\"\(part)\""))
            }
        }
        var yaml = "format: nexus-habits/1\nhabits:\n"
        for (id, rest) in list { yaml += "  - {\"id\":\"\(id)\",\(rest),\"since\":\"\(since)\"}\n" }
        write(store, "habits/habits.yaml", yaml)

        var months: [String: String] = [:]
        for back in stride(from: 36, through: 0, by: -1) {
            let d: String = Days.add(today, -back)
            var v: [String] = []
            if back == 0 { v = ["\"stretch\":1", "\"water\":5"] } else {
                v.append("\"water\":\(back % 6 == 0 ? 4 : 8)")
                if back % 9 != 0 { v.append("\"stretch\":1") } else { v.append("\"skip\":[\"stretch\"]") }
                if back % 3 == 0 { v.append("\"run\":35") }
                if back == 6 { v.append("\"phone\":1") }
            }
            for (id, _) in list where id.hasPrefix("more") {
                let gap: Int = 5 + (Int(id.suffix(1)) ?? 0)
                if back % gap != 0 { v.append("\"\(id)\":1") }
            }
            if let n = night(back) { v.append("\"sleep\":\(n)") }
            months[String(d.prefix(7)), default: "format: nexus-habit-log/1\n"] += "\(d): {\(v.joined(separator: ","))}\n"
        }
        for (m, text) in months { write(store, "habits/laptop/\(m).yaml", text) }
        study(store)
        SharedBackend.shared.changed(["habits/", "time/"])
        store.reload()
    }

    /// The night that ended `back` days ago; the one five days ago was never logged, the one before it has only its hours.
    private static func night(_ back: Int) -> String? {
        if back == 5 { return nil }
        if back == 6 { return "{\"min\":450,\"from\":\"hand\"}" }
        let bed: [String] = ["23:20", "23:10", "00:25", "23:45", "23:05", "23:30", "00:10"]
        let wake: [String] = ["07:05", "06:00", "07:35", "06:40", "07:30", "06:10", "08:00"]
        let b: String = bed[back % 7]
        let w: String = wake[back % 7]
        let min: Int = Int(HabitBoard.slept(bed: b, wake: w) ?? 0)
        return "{\"bed\":\"\(b)\",\"wake\":\"\(w)\",\"min\":\(min),\"from\":\"\(back % 2 == 0 ? "health" : "hand")\"}"
    }

    /// Study each afternoon of the two weeks before today.
    private static func study(_ store: NexusStore) {
        var files: [String: String] = [:]
        for back in stride(from: 13, through: 1, by: -1) {
            guard let day = Days.date(Days.add(store.today, -back)),
                  let from = Calendar.current.date(bySettingHour: 15, minute: 0, second: 0, of: day) else { continue }
            let minutes: Double = [95, 40, 130, 185, 60][back % 5]
            let rel: String = TimeLog.file(device: "habits-test", start: from)
            let e = TimeLog.Entry(task: "smp8", title: "Redox worksheet", start: TimeLog.stamp(from), end: TimeLog.stamp(from.addingTimeInterval(minutes * 60)))
            files[rel] = TimeLog.append(files[rel], device: "habits-test", e)
        }
        for (rel, text) in files { write(store, rel, text) }
    }

    private static func write(_ store: NexusStore, _ rel: String, _ text: String) {
        let url = store.folder.appendingPathComponent(rel)
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? FolderAccess.write(url, text)
    }
}
