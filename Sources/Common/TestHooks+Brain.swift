import Foundation
import NexusCore

/// `-NexusTestBrainLinks` (UITests/BrainLinksTests): sample data, then a subject, Geography HL, with four units and what is in
/// their folders, an exam and a task that revises for it, a note kept about its teacher, one link the decision model made, and a
/// weekly tidy-up: enough for the linked Brain's hubs, rows and map to have something to show. The core works out the links.
extension TestHooks {
    static func brainLinks(_ store: NexusStore) {
        if !store.snapshot.isDataFolder { store.makeSample() }
        let root = store.folder
        let today = Days.today()
        let g = "classes/geography-hl"
        try? FileManager.default.removeItem(at: root.appendingPathComponent("links"))
        let names: [(code: String, title: String, things: [String])] = [
            ("1.1", "Population", ["Population pyramids", "Ageing in Japan", "Megacities"]),
            ("1.2", "Climate change", ["Feedback loops", "Tuvalu case study"]),
            ("1.3", "Resources", ["Water security", "The nexus of food and water", "Circular economy"]),
            ("2.1", "Rivers", ["Fieldwork plan", "Bradshaw model", "Flood hydrographs"]),
        ]
        var units: String = "units:\n"
        for u in names { units += "  - {code: \"\(u.code)\", title: \"\(u.title)\"}\n" }
        var files: [(String, String)] = [
            (g + "/workstream.yaml", "id: geography-hl\nname: Geography HL\ncolor: teal\nstatus: active\n"),
            (g + "/tasks.yaml", """
            tasks:
              - {id: geo-exam, title: Geography paper 1 exam, due: \(Days.add(today, 20)), tags: [exam]}
              - {id: geo-revise, title: Revise rivers for paper 1, due: \(Days.add(today, 9)), tags: [revision]}
              - {id: geo-essay, title: Climate essay plan, due: \(Days.add(today, 4))}

            """),
            (g + "/study/units.yaml", units),
            (g + "/Course outline.md", "# Course outline\n"),
            ("brain/\(today) Ms Okafor on the fieldwork.md", "---\nid: bl1\ntitle: Ms Okafor on the fieldwork\nadded: \"\(today)T09:10\"\nfrom: iPad\nkind: note\ntopics: [Ms Okafor]\nplace: Geography HL\nsorted: true\n---\n\nBring boots on Friday.\n"),
            ("brain/topics/Ms Okafor.md", "---\nkind: person\n---\n\n# Ms Okafor\n\nTeaches Geography.\n"),
            ("links/made.jsonl", "{\"from\":\"file:\(g)/Course outline.md\",\"to\":\"unit:geography-hl/1.1\",\"type\":\"explains\",\"by\":\"decider\",\"why\":\"It starts with population\",\"sure\":0.93,\"since\":\"\(today)\"}\n"),
            ("links/lint.json", """
            {"day":"\(today)","orphans":[],"duplicates":[],"gone":[],"links":40,"things":24,"hubs":8,
             "loose":[{"subject":{"key":"ws:geography-hl","kind":"subject","title":"Geography HL","hub":true,"open":{"kind":"subject","id":"geography-hl"}},"count":1}]}
            """),
        ]
        for u in names {
            for t in u.things { files.append(("\(g)/\(u.code) \(u.title)/\(t).md", "# \(t)\n")) }
        }
        for (rel, text) in files { try? FolderAccess.write(root.appendingPathComponent(rel), text) }
        SharedBackend.shared.changed(nil)
        store.reload()
        store.didWrite(listChanged: true)
    }
}
