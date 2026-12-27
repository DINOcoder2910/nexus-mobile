import Foundation
import NexusCore

extension TestHooks {
    /// `-NexusTestMoney`: sample data with fifteen money streams on every verdict: some Claude's, one waiting on others, four without
    /// a next step, one paused, one gone quiet, one cut, one with only a title (MoneyTests.testWithStreams).
    static func money(_ store: NexusStore) {
        if !store.snapshot.isDataFolder { store.makeSample() }
        func d(_ n: Int) -> String { Days.add(store.today, n) }
        let streams: [String] = [
            "id: websites-for-shops-you-know, title: Sites for shops you know, tier: go, rank: 1, who: you, next: List 10 shops near home with no website, mins: 20, worth: 9000, touched: \(d(-2)), note: One page and monthly upkeep, kill: ten shops say no",
            "id: ad-remakes, title: Ad remakes for brands, tier: go, rank: 2, who: you, next: Pick 5 brands with weak ads, mins: 30, worth: 8000, touched: \(d(-1))",
            "id: data-tools, title: Paid data tools, tier: go, rank: 3, who: parent, next: Open the seller account, mins: 15, worth: 3000, touched: \(d(-3))",
            "id: portal, title: Tutor company portal, tier: go, rank: 4, who: other, next: Hear back on the draft, waits: the owner, worth: 6000, touched: \(d(-18))",
            "id: guides, title: Printed guides, tier: go, rank: 5, who: claude, next: Draft the first guide, worth: 4000, touched: \(d(-1))",
            "id: packs, title: Study packs, tier: check, rank: 1, who: claude, next: Check what others charge, worth: 2000, touched: \(d(0))",
            "id: templates, title: Notion templates for dentists, tier: check, rank: 2, who: you, state: paused, next: Ask one dentist, worth: 1200, touched: \(d(-9))",
            "id: market-app, title: Wix app market app, tier: check, rank: 3, who: you, touched: \(d(-3))",
            "id: extension, title: Chrome extension with a paid tier, tier: bet, rank: 1, who: claude, next: Build the free one, worth: 1500, touched: \(d(-4))",
            "id: channel, title: STEM explainer channel, tier: bet, rank: 2, who: you, next: Record one minute, mins: 45, worth: 500, touched: \(d(-5))",
            "id: prints, title: Print shop designs, tier: bet, rank: 3, who: you, touched: \(d(-16))",
            "id: diagrams, title: Licensing lab diagrams, tier: watch, who: you, next: Look at one licence, worth: 700, touched: \(d(-30))",
            "id: chat-apps, title: Chat apps, tier: watch, who: you",
            "id: telescope, title: Rent out a telescope",
            "id: resale, title: Book resale, tier: watch, state: cut, touched: \(d(-40))",
        ]
        let yaml = "reviewed: \(store.today)\nstreams:\n" + streams.map { "  - { \($0) }\n" }.joined()
        try? FolderAccess.write(store.folder.appendingPathComponent("projects/money-ideas/streams.yaml"), yaml)
        // two ventures of his own and what they brought in so far (Money in)
        let ventures: [(String, String, String)] = [("small-web-tools", "Small web tools", "tools"), ("study-packs", "Study packs", "packs")]
        try? FolderAccess.write(store.folder.appendingPathComponent("income/group.yaml"), "label: Side income\nkind: income\n")
        for (id, name, key) in ventures {
            try? FolderAccess.write(store.folder.appendingPathComponent("income/\(id)/workstream.yaml"), "id: \(id)\nname: \(name)\nkind: project\nstatus: active\nventure: \(key)\n")
            try? FolderAccess.write(store.folder.appendingPathComponent("income/\(id)/tasks.yaml"), "tasks: []\n")
        }
        try? FolderAccess.write(store.folder.appendingPathComponent(MoneyInSection.file), """
            earnings:
              - {id: e1, date: \(d(-12)), venture: packs, amount: 12, currency: USD, what: First pack sale}
              - {id: e2, date: \(d(-4)), venture: tools, amount: 450, currency: INR, what: A tip}

            """)
        SharedBackend.shared.changed(nil)
        store.reload()
    }
}
