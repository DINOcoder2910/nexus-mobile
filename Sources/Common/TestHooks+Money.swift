import Foundation
import NexusCore
import UIKit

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

    /// `-NexusTestSpending` (SpendingTests, with -NexusTestTravel's fixed rates): a trip to Japan he is on, five things bought and one
    /// of the month before. Every name and amount is made up.
    static func spending(_ store: NexusStore) {
        if !store.snapshot.isDataFolder { store.makeSample() }
        func d(_ n: Int) -> String { Days.add(store.today, n) }
        try? FileManager.default.removeItem(at: store.folder.appendingPathComponent("income/receipts"))
        try? FolderAccess.write(store.folder.appendingPathComponent(Spending.trips), """
            trips:
              - {id: japan, name: Japan, start: \(d(-3)), end: \(d(7)), currency: JPY}

            """)
        try? FolderAccess.write(store.folder.appendingPathComponent(UniMoney.file), """
            spending:
              - {id: p1, date: \(d(-45)), amount: 640, currency: INR, what: cinema, category: fun}
              - {id: p2, date: \(d(-2)), amount: 3200, currency: JPY, what: train pass, category: transport, trip: japan, worth: {amount: 1841.23, currency: INR, day: \(d(-2))}}
              - {id: p3, date: \(d(-1)), amount: 980, currency: JPY, what: ramen, category: food, trip: japan, worth: {amount: 563.88, currency: INR, day: \(d(-1))}}
              - {id: p4, date: \(d(-1)), amount: 1500, currency: JPY, what: museum, category: fun, trip: japan, worth: {amount: 863.08, currency: INR, day: \(d(-1))}}
              - {id: p5, date: \(store.today), amount: 450, currency: JPY, what: tea, category: food, trip: japan, worth: {amount: 258.92, currency: INR, day: \(store.today)}}

            """)
        SharedBackend.shared.changed(nil)
        store.reload()
    }

    /// A made-up receipt's words, in place of what Vision would read (`-NexusTestReceipt`); nil outside the test.
    static var receiptText: String? {
        guard ProcessInfo.processInfo.arguments.contains("-NexusTestReceipt") else { return nil }
        let day = Days.today().split(separator: "-").map(String.init)
        return "喫茶 かぜまち\n\(day[0])年\(Int(day[1]) ?? 1)月\(Int(day[2]) ?? 1)日 12:41\nブレンドコーヒー ¥550\nチーズケーキ ¥650\n小計 ¥1,200\n合計 ¥1,200\nお預り ¥2,000\nお釣り ¥800"
    }

    /// the same receipt as a picture
    static func receiptPicture() -> UIImage {
        let size = CGSize(width: 600, height: 800)
        return UIGraphicsImageRenderer(size: size).image { c in
            UIColor(white: 0.96, alpha: 1).setFill()
            c.fill(CGRect(origin: .zero, size: size))
            let style: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 34), .foregroundColor: UIColor.black]
            for (i, l) in (receiptText ?? "").split(separator: "\n").enumerated() {
                (String(l) as NSString).draw(at: CGPoint(x: 50, y: 60 + CGFloat(i) * 78), withAttributes: style)
            }
        }
    }

    /// `-NexusTestMoney`: sample data with fourteen money streams on every verdict: some Claude's, one waiting on others, three without
    /// a next step, one paused, two gone quiet, one cut (MoneyTests.testWithStreams).
    /// `-NexusTestMoney`: sample data with fifteen money streams on every verdict: some Claude's, one waiting on others, four without
    /// a next step, one paused, one gone quiet, one cut, one with only a title; two of them with
    /// samples (pictures drawn here), an email, bids and a folder of files, all made up (MoneyTests.testWithStreams).
    static func money(_ store: NexusStore) {
        if !store.snapshot.isDataFolder { store.makeSample() }
        func d(_ n: Int) -> String { Days.add(store.today, n) }
        let streams: [String] = [
            "id: websites-for-shops-you-know, title: Sites for shops you know, tier: go, rank: 1, who: you, next: List 10 shops near home with no website, mins: 20, worth: 9000, touched: \(d(-2)), note: One page and monthly upkeep, kill: ten shops say no, what: A one-page site for a shop that has none, make: The page and its monthly upkeep, buyer: Shops near home, where: By email and one job site, price: ₹9000 once, due: \(d(1)), unlocks: Two bids can not go in without it, folder: projects/money-ideas/shop-sites, think: Worth going on with. The sample is good., thought: \(d(-1))",
            "id: ad-remakes, title: Ad remakes for brands, tier: go, rank: 2, who: you, next: Pick 5 brands with weak ads, mins: 30, worth: 8000, touched: \(d(-1))",
            "id: data-tools, title: Paid data tools, tier: go, rank: 3, who: parent, next: Open the seller account, mins: 15, worth: 3000, touched: \(d(-3))",
            "id: portal, title: Tutor company portal, tier: go, rank: 4, who: other, next: Hear back on the draft, waits: the owner, worth: 6000, touched: \(d(-18))",
            "id: guides, title: Printed guides, tier: go, rank: 5, who: claude, next: Draft the first guide, worth: 4000, touched: \(d(-1))",
            "id: packs, title: Study packs, tier: check, rank: 1, who: claude, next: Check what others charge, worth: 2000, touched: \(d(0))",
            "id: templates, title: Notion templates for dentists, tier: check, rank: 2, who: you, state: paused, next: Ask one dentist, worth: 1200, touched: \(d(-9))",
            "id: market-app, title: Wix app market app, tier: check, rank: 3, who: you, touched: \(d(-3))",
            "id: extension, title: Chrome extension with a paid tier, tier: bet, rank: 1, who: claude, next: Build the free one, worth: 1500, touched: \(d(-4))",
            "id: channel, title: STEM explainer channel, tier: bet, rank: 2, who: you, state: moving, next: Record one minute, mins: 45, worth: 500, touched: \(d(-5))",
            "id: prints, title: Print shop designs, tier: bet, rank: 3, who: you, touched: \(d(-16))",
            "id: diagrams, title: Licensing lab diagrams, tier: watch, who: you, next: Look at one licence, worth: 700, touched: \(d(-30))",
            "id: chat-apps, title: Chat apps, tier: watch, who: you",
            "id: telescope, title: Rent out a telescope",
            "id: resale, title: Book resale, tier: watch, state: cut, touched: \(d(-40))",
        ]
        let yaml = "reviewed: \(store.today)\nstreams:\n" + (streams + emailedStreams(store)).map { "  - { \($0) }\n" }.joined()
        try? FolderAccess.write(store.folder.appendingPathComponent("projects/money-ideas/streams.yaml"), yaml)
        tried(store)
        emailed(store)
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

    /// a made-up file of emails for What works (MoneyTests.testWithTried): NexusCore's Fixtures/money-emails.json
    private static var emails: String? { ProcessInfo.processInfo.environment["NEXUS_TEST_MONEY_EMAILS"].flatMap { try? String(contentsOfFile: $0, encoding: .utf8) } }

    /// the two streams those emails belong to
    private static func emailedStreams(_ store: NexusStore) -> [String] {
        guard emails != nil else { return [] }
        func d(_ n: Int) -> String { Days.add(store.today, n) }
        return [
            "id: 3d-product-pages-for-machine, title: 3D product pages for machine makers, tier: go, rank: 6, who: you, next: Send the last email of the price test, mins: 10, worth: 5000, touched: \(d(-1)), note: A machine people can take apart on the maker's own page, kill: twenty emails and no good reply, think: The one good reply came from a small maker. Worth ten more emails before deciding; the price is still a guess., thought: \(d(-1))",
            "id: festival-games-for-sweet-and, title: Festival games for sweet shops, tier: check, rank: 4, who: claude, next: Finish the kite game, worth: 2500, touched: \(d(-2)), think: Shops buy late, thought: \(d(-2))",
        ]
    }

    /// those emails instead of the two small ones, moved so that their Dec 11 2026 is today, and what else happened on one of the streams
    private static func emailed(_ store: NexusStore) {
        guard var moved = emails else { return }
        func d(_ n: Int) -> String { Days.add(store.today, n) }
        // by way of a mark, so a day moved is never moved again
        let days = (1...31).map { String(format: "2026-12-%02d", $0) }
        for day in days { moved = moved.replacingOccurrences(of: day, with: "@\(Days.between("2026-12-11", day))@") }
        for day in days {
            let n = Days.between("2026-12-11", day)
            moved = moved.replacingOccurrences(of: "@\(n)@", with: d(n))
        }
        let dir = store.folder.appendingPathComponent("projects/money-ideas"), log = dir.appendingPathComponent("tried.yaml")
        try? FolderAccess.write(dir.appendingPathComponent("emails.json"), moved)
        let was = (try? String(contentsOf: log, encoding: .utf8)) ?? "entries:\n"
        try? FolderAccess.write(log, was + """
              - {id: t1, stream: 3d-product-pages-for-machine, day: \(d(-6)), kind: made, text: Built the chuck sample people can take apart., link: "https://sample.example/chuck"}
              - {id: t2, stream: 3d-product-pages-for-machine, day: \(d(-3)), kind: talk, text: Rang to ask if it works on a phone., with: Northvice Tools, from: them}
              - {id: t3, stream: 3d-product-pages-for-machine, day: \(d(-2)), kind: result, text: The sample opens in two seconds on an old tablet.}

            """)
    }

    /// what is made, written and sent for two of them
    private static func tried(_ store: NexusStore) {
        func d(_ n: Int) -> String { Days.add(store.today, n) }
        let dir = store.folder.appendingPathComponent("projects/money-ideas")
        func put(_ rel: String, _ text: String) { try? FolderAccess.write(dir.appendingPathComponent(rel), text) }
        put("tried.yaml", """
            entries:
              - {id: s1, stream: websites-for-shops-you-know, day: \(d(-1)), kind: made, title: Bakery page, text: A page for a made-up bakery, link: "https://example.com/bakery", picture: projects/money-ideas/samples/bakery.png}
              - {id: s2, stream: websites-for-shops-you-know, day: \(d(-2)), kind: made, title: Bike shop page, text: A page for a made-up bike shop, picture: projects/money-ideas/samples/bikes.png}
              - {id: s3, stream: packs, day: \(d(-3)), kind: made, title: Forces pack, text: Four pages on forces, picture: projects/money-ideas/samples/forces.png}
              - {id: s4, stream: websites-for-shops-you-know, day: \(d(-1)), kind: learned, text: Three shops asked for opening hours first}

            """)
        put("bids.yaml", """
            bids:
              - {id: b1, stream: websites-for-shops-you-know, title: A page for a garden shop, site: Joblist, poster: A garden shop, link: "https://example.com/job", budget: ₹10000 to ₹20000, price: ₹12000, bids: 18, closes: "\(d(1))T18:00", state: ready, text: "Hello, I can make this page in three days. Here is one like it."}
              - {id: b2, stream: websites-for-shops-you-know, title: A menu page, site: Joblist, price: ₹8000, closes: \(d(9)), state: ready, text: "Hello, a menu page takes me two days."}

            """)
        put("emails.json", """
            {"rev":1,"total":{"written":2,"sent":1},"emails":[
              {"id":"e1","company":"Tinder & Peg","person":"Asha","to":"hello@example.com","stream":"ad-remakes","price":12000,"subject":"Your spin top, step by step","state":"sent","said":"No answer yet","tone":"out","sent":"\(d(-2))","text":"Hello Asha"},
              {"id":"e2","company":"Fernhill Rooms","to":"rooms@example.com","stream":"websites-for-shops-you-know","subject":"Your quote form","planned":"\(d(5))","tone":"none","text":"Hello, I made you a page."}],
             "lessons":[{"id":"l1","says":"Short first lines get read","sure":"hint"}]}
            """)
        put("shop-sites/emails.md", "# Emails\n\nThe words that go out.\n")
        put("shop-sites/bakery/index.html", "<h1>Bakery</h1>\n")
        picture(dir, "bakery", .systemOrange, .systemTeal)
        picture(dir, "bikes", .systemIndigo, .systemYellow)
        picture(dir, "forces", .systemGreen, .systemPink)
    }

    /// a small made-up sample: a shop front in two colours
    private static func picture(_ dir: URL, _ name: String, _ wall: UIColor, _ roof: UIColor) {
        let samples = dir.appendingPathComponent("samples")
        try? FileManager.default.createDirectory(at: samples, withIntermediateDirectories: true)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let data = UIGraphicsImageRenderer(size: CGSize(width: 680, height: 400), format: format).pngData { c in
            UIColor(white: 0.93, alpha: 1).setFill()
            c.fill(CGRect(x: 0, y: 0, width: 680, height: 400))
            wall.setFill()
            c.fill(CGRect(x: 140, y: 150, width: 400, height: 210))
            roof.setFill()
            c.fill(CGRect(x: 120, y: 110, width: 440, height: 50))
            UIColor.white.setFill()
            c.fill(CGRect(x: 180, y: 200, width: 150, height: 110))
            c.fill(CGRect(x: 390, y: 200, width: 90, height: 160))
        }
        try? data.write(to: samples.appendingPathComponent(name + ".png"))
    }
}
