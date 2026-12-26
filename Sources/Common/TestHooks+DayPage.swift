import UIKit
import NexusCore

/// `-NexusTestDayPage` (UITests/DayPageTests, DayPagePhoneTests): the card library's cards and board (`-NexusTestCardBoard` opens it), then
/// today with an evening check-in, a page of his own that links to yesterday, a lesson in the timetable, two tasks done, a recording and
/// the card kept today; yesterday has only a check-in, the day before only a page. Its page opens unless `-NexusTestDayStay`.
extension TestHooks {
    static func dayPage(_ store: NexusStore) {
        cardLibrary(store)
        let root: URL = store.folder, today: String = store.today
        let args: [String] = ProcessInfo.processInfo.arguments
        func put(_ path: String, _ text: String) {
            let u: URL = root.appendingPathComponent(path)
            try? FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
            do { try FolderAccess.write(u, text) } catch { print("DAY PAGE seed: \(error)") }
        }
        try? FileManager.default.removeItem(at: root.appendingPathComponent("journal"))
        let before: String = Days.add(today, -1), third: String = Days.add(today, -2)
        put("journal/\(today).md", "# \(today)\n\nA calm day: the redox set is done.\n\nMood: calm\n\nYou said the lab went well.\n\n## My page\n\nThe lab was **better** than \(DayPageFile.link(before)).\n\n- Ask about the second trial\n")
        put("journal/\(before).md", "# \(before)\n\nA long day at school.\n\nMood: tired\n")
        put("journal/\(third).md", "# \(third)\n\n## My page\n\nStarted reading Kuhn.\n")
        put(Timetable.file, #"{"slots": [{"days": [1, 2, 3, 4, 5, 6, 7], "start": "09:00", "end": "10:00", "title": "Chemistry lab"}]}"# + "\n")
        let dir = "recordings/\(today) 1000 Class"
        put(dir + "/recording.json", #"{"format": "nexus-recordings/1", "id": "day-page-class", "kind": "class", "title": "Cells and electrodes", "started": "\#(today)T10:00:00Z", "duration": 600, "device": "ipad", "state": "done", "audio": "audio.m4a", "pictures": []}"# + "\n")
        SharedBackend.shared.changed(nil)
        store.reload()
        for title in ["Finish the redox set", "Return the library book"] where !store.snapshot.tasks.values.contains(where: { $0.title == title }) {
            guard let id = store.add(title: title, workstream: "chemistry-hl"), let t = store.snapshot.tasks[id] else { continue }
            store.toggleDone(t)
        }
        store.reload()
        store.toast = nil
        store.didWrite(listChanged: true)
        guard !args.contains("-NexusTestDayStay"), !args.contains("-NexusTestCardBoard") else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { PagePushes.ask(.dayPage(today)) }
    }
}
