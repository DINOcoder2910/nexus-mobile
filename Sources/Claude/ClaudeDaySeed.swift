import Foundation
import NexusCore

/// Claude's day for its UI tests (ClaudeDayTests): `-NexusTestClaudeDay` a full one (with `-NexusTestMail` its first draft can be sent), `-NexusTestNoClaudeDay` the first day, with no brief
/// and nothing done. Both replace what is in the sample's folder, so earlier classes' files on the same simulator don't show.
@MainActor
enum ClaudeDaySeed {
    static func run(_ store: NexusStore) {
        clear(store)
        let today: String = store.today, yesterday: String = Days.add(store.today, -1)
        let ms = Int(Date().timeIntervalSince1970 * 1000)
        // with the pretend mailbox (`-NexusTestMail`) the first reply is the draft that waits in it, to read and send
        let mail: String = MailService.test ? "https://mail.google.com/mail/u/0/#all/t1" : "nexus://mail"
        // (the ids of changes nobody made: the rows show Undo, and pressing it says it can't)
        let did = [
            #"{"id":"cd2","at":\#(ms - 2_400_000),"what":"task","words":"Added “Send Mr K the integration set” to Maths AA HL","from":"WhatsApp · Maths AA HL","link":"nexus://today","why":"he asked for it by Friday","change":"seed-task"}"#,
            #"{"id":"cd3","at":\#(ms - 1_800_000),"what":"reply","words":"Drafted a reply to Ms Rao in Gmail","from":"Email · Ms Rao: Redox worksheet","link":"\#(mail)","why":"she asked if Monday works","text":"Monday works, thank you! I will bring it to class."}"#,
            #"{"id":"cd4","at":\#(ms - 600_000),"what":"reply","words":"Drafted a reply to Robotics club in Gmail","from":"Email · Robotics club: Saturday","link":"nexus://mail/robotics","why":"they asked who is coming","text":"I can make it from 10."}"#,
        ]
        let before = #"{"id":"cd1","at":\#(ms - 86_400_000),"what":"date","words":"Put “Redox test” on 8 January","from":"Email · Ms Rao: Test dates","link":"nexus://calendar","why":"the test’s date","change":"seed-date"}"#
        let sweep = #"{"day":"\#(today)","slot":"07:30","at":\#(ms - 3_000_000),"headline":"Ms Rao wants the redox worksheet on Monday, and your Physics IA draft is due today.","needs":[{"title":"Answer Ms Rao about Monday","why":"Email at 6:50 AM, she asked if Monday works","kind":"reply","link":"\#(mail)"},{"title":"Finish the Physics IA draft","why":"Due today","kind":"do","link":null},{"title":"Pick a slot for the college call","why":"Two times offered, Tuesday or Thursday","kind":"decide","link":"nexus://calendar"}],"tasks":[],"fyi":["Chemistry moved to 5 PM tomorrow (Rohan Sir, WhatsApp).","School is closed on Friday."]}"#
        let cloud = #"{"updated":"\#(today)T02:00:00Z","jobs":[{"name":"Daily run","what":"checks the asks, the Roadmap and the ships","when":"5:53 AM","last":"\#(today)","ok":true,"model":"Plan"},{"name":"Watch for releases","when":"15th at 11:23 AM","last":"\#(yesterday)","ok":false,"model":"Plan"},{"name":"Old briefing copy","when":"6:44 PM","enabled":false,"model":"Plan"}]}"#
        let auto = #"{"id":"week-ahead","name":"The week ahead","words":"Every day at 6 PM, tell me what the week looks like","on":true,"when":{"kind":"time","at":"18:00","days":"day"},"steps":[{"do":"tell"}],"made":\#(ms - 86_400_000),"since":\#(ms - 86_400_000)}"#
        write(store, ["claude/did/\(today).jsonl": did.joined(separator: "\n") + "\n", "claude/did/\(yesterday).jsonl": before + "\n",
                      "claude/sweep/\(today)-0730.json": sweep + "\n", "claude/cloud-jobs.json": cloud + "\n", "automations/week-ahead.json": auto + "\n"])
    }

    static func none(_ store: NexusStore) {
        clear(store)
        write(store, [:])
    }

    private static let places = ["claude/did", "claude/sweep", "automations", "claude/cloud-jobs.json"]

    private static func clear(_ store: NexusStore) {
        if !store.snapshot.isDataFolder { store.makeSample() }
        for p in places { try? FileManager.default.removeItem(at: store.folder.appendingPathComponent(p)) }
    }

    private static func write(_ store: NexusStore, _ files: [String: String]) {
        for (rel, text) in files {
            let url = store.folder.appendingPathComponent(rel)
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? Data(text.utf8).write(to: url, options: .atomic)
        }
        SharedBackend.shared.changed(["claude/", "automations/"])
        store.reload()
    }
}
