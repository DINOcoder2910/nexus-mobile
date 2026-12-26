import Foundation
import NexusCore

extension TestHooks {
    /// `-NexusTestUniversity`: sample data with four made-up schools (two with an offer, one waiting, one not sent), a budget and a
    /// month's spending (UniversityMoneyTests). Every price is made up.
    static func university(_ store: NexusStore) {
        if !store.snapshot.isDataFolder { store.makeSample() }
        func d(_ n: Int) -> String { Days.add(store.today, n) }
        // days of this month only, so the month's sums are the same on any date
        func inMonth(_ back: Int) -> String { d(-back).prefix(7) == store.today.prefix(7) ? d(-back) : store.today }
        let schools: [(String, String, String)] = [
            ("northfield", "Northfield Institute", "applied: \(d(-50))\ndecision: {result: admitted, at: \(d(-5))}\noffer: {cost: 60000, need: 20000, merit: 5000, loans: 3000, work: 2000}\n"),
            ("harbour", "Harbour University", "applied: \(d(-48))\ndecision: {result: admitted, at: \(d(-3))}\noffer: {cost: 52000, merit: 4000}\n"),
            ("elmwood", "Elmwood College", "applied: \(d(-20))\nresults_on: \(d(60))\n"),
            ("larkhill", "Larkhill Tech", ""),
        ]
        try? FolderAccess.write(store.folder.appendingPathComponent("applications/group.yaml"), "label: Applications\norder: 3\nkind: school\ndefault: overview\n")
        for (id, name, more) in schools {
            try? FolderAccess.write(store.folder.appendingPathComponent("applications/\(id)/workstream.yaml"), "id: \(id)\nname: \(name)\nkind: school\nstatus: active\napplying: true\n\(more)")
            try? FolderAccess.write(store.folder.appendingPathComponent("applications/\(id)/tasks.yaml"), "tasks: []\n")
        }
        // (the Money tests before this one leave earnings in the simulator's folder, and side income counts towards what pays)
        try? FileManager.default.removeItem(at: store.folder.appendingPathComponent(MoneyInSection.file))
        try? FolderAccess.write(store.folder.appendingPathComponent(UniMoney.file), """
            spending:
              - {id: s1, date: \(inMonth(3)), amount: 62.4, currency: USD, what: groceries, category: food}
              - {id: s2, date: \(inMonth(1)), amount: 18, currency: USD, what: bus pass, category: transport}
              - {id: s3, date: \(d(-40)), amount: 25, currency: USD, what: textbook, category: books}
            budget:
              - {id: rent, name: Rent, amount: 700, currency: USD}
              - {id: food, name: Food, amount: 300, currency: USD}
            pays:
              family: {amount: 15000, currency: USD}

            """)
        SharedBackend.shared.changed(nil)
        store.reload()
    }

    /// `-NexusTestMoney`: sample data with fourteen money streams on every verdict: some Claude's, one waiting on others, three without
    /// a next step, one paused, two gone quiet, one cut (MoneyTests.testWithStreams).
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
