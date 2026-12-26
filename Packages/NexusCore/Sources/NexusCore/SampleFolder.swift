import Foundation

/// A small data folder to try the app with before the real one is on the iPad, with dates around `today` so every screen has something.
public enum SampleFolder {
    public static func make(at root: URL, today: String) throws {
        let fm = FileManager.default
        func d(_ n: Int) -> String { Days.add(today, n) }
        // a Claude panel chat from the laptop (claude/chats; Earlier conversations lists it read-only): yesterday at 17:00
        let chatSeconds: Double = (Days.date(d(-1)) ?? Date()).timeIntervalSince1970 + 17 * 3600
        let chatMs = Int64(chatSeconds * 1000)
        let chatEnd = chatMs + 60000
        let chatId = "c\(chatMs)"
        let files: [String: String] = [
            "nexus.yaml": "nexus: 2\nfields: {}\nviewers: {}\n",
            "inbox.yaml": "tasks:\n  - id: smp1\n    title: Ask about the field trip form\n    added: \(today)\n  - id: smpib1\n    title: Return the phys lab goggles\n    added: \(today)\n  - id: smpib2\n    title: Chemistry HL mole worksheet copies\n    added: \(today)\n  - id: smp2\n    title: Learn to juggle\n    someday: true\n  - id: smpib3\n    title: Sign the trip permission slip\n    added: \(d(-24))\n    email: gmail/sample-slip\n  - id: smpib4\n    title: Email Ms Rivera about the letter\n    added: \(d(-2))\n  - id: smpib5\n    title: Email Ms Rivera about letter\n    added: \(today)\n",
            // what Claude Duet changed (Settings › Changed by Claude Duet; backend duet.rs's log)
            "claude/duet/claude-duet.jsonl": "{\"id\":\"dsmp1\",\"t\":\"\(today)T04:10:00Z\",\"by\":\"claude-duet\",\"action\":\"edit\",\"task\":\"smp3\",\"title\":\"Physics HW sheet\",\"words\":\"Changed the estimate of “Physics HW sheet”\",\"undo\":[{\"act\":\"set\",\"id\":\"smp3\",\"field\":\"est\",\"expect\":\"2h\",\"to\":null}]}\n{\"id\":\"dsmp2\",\"t\":\"\(today)T03:40:00Z\",\"by\":\"claude-duet\",\"action\":\"plan\",\"task\":\"smp4\",\"title\":\"Q1–5\",\"words\":\"Planned “Q1–5” for today at 16:00\",\"undo\":[{\"act\":\"set\",\"id\":\"smp4\",\"field\":\"plan\",\"expect\":null,\"to\":null}]}\n",
            "claude/chats/\(chatId).json": "{\"id\":\"\(chatId)\",\"kind\":\"main\",\"title\":\"Plan the physics homework\",\"started\":\(chatMs),\"at\":\(chatEnd),\"open\":false,\"msgs\":[{\"who\":\"you\",\"text\":\"Plan the physics homework\",\"at\":\(chatMs)},{\"who\":\"claude\",\"text\":\"Q1–5 today at 16:00 and Q6–10 tomorrow, about 45 minutes each.\",\"at\":\(chatEnd)}]}\n",
            "claude/chats/\(chatId).md": "# Plan the physics homework\n\nClaude panel chat · \(d(-1)) 17:00 · 1 asked\n\n<!-- A copy to read. Nexus keeps this chat in \(chatId).json beside it: a change here is not read back. -->\n\n## You · 17:00\n\nPlan the physics homework\n\n## Claude · 17:01\n\nQ1–5 today at 16:00 and Q6–10 tomorrow, about 45 minutes each.\n",
            "classes/group.yaml": "label: Classes\norder: 1\nkind: class\n",
            "classes/physics-hl/workstream.yaml": "id: physics-hl\nname: Physics HL\ncolor: blue\naliases: [phys]\nstatus: active\n",
            "classes/physics-hl/tasks.yaml": """
                tasks:
                  - id: smp3
                    title: Physics HW sheet
                    due: \(d(2))
                    key: true
                    est: 2h
                    note: "The questions: [[files/Physics HW sheet.pdf]]"
                    subtasks:
                      - id: smp4
                        title: Q1–5
                        plan: [\(today) 16:00]
                        est: 45m
                        note: "On [[files/Physics HW sheet.pdf]]"
                      - id: smp5
                        title: Q6–10
                        plan: [\(d(1))]
                        est: 45m
                  - id: smp6
                    title: Read 4.2 on waves
                    plan: [\(d(-2))]
                    est: 30m
                    source: {url: 'nexus://calendar/\(d(1))?event=sample-physics', label: Calendar}
                  - id: smp7
                    title: Lab report
                    due: \(d(9))
                    waiting: {on: Ms Sutton, since: \(d(-3))}

                """,
            "classes/physics-hl/notes.md": "# Physics HL\n\nUnit 4: waves. Test in two weeks.\n\n## Decisions\n\n- Do past papers on Sundays.\n- \(today) Do the waves questions before the mock.\n",
            "classes/chemistry-hl/workstream.yaml": "id: chemistry-hl\nname: Chemistry HL\ncolor: green\nstatus: active\n",
            "classes/chemistry-hl/tasks.yaml": """
                tasks:
                  - id: smp8
                    title: Redox worksheet
                    plan: [\(today)]
                    est: 1h
                  - id: smp9
                    title: Flashcards for R3.2
                    every: {freq: week, on: [\(["sun", "mon", "tue", "wed", "thu", "fri", "sat"][Days.weekday(today)])]}
                  - id: smpa
                    title: Unit test
                    due: \(d(5))
                    key: true
                    tags: [exam]
                    plan: [\(d(3)), \(d(4))]

                """,
            "projects/group.yaml": "label: Projects\norder: 2\nkind: project\n",
            "projects/nexus/workstream.yaml": "id: nexus\nname: Nexus\ncolor: violet\nstatus: active\n",
            // Money ideas (Money › What to do now, backend money.rs): its brief's Pending ideas become the streams at Set up, and a
            // link thrown into capture waits to be weighed
            "projects/money-ideas/workstream.yaml": "id: money-ideas\nname: Money ideas\ncolor: green\nstatus: active\nstage: idea\n",
            "projects/money-ideas/notes.md": "# Money ideas\n\n## Goal\n\nEarn online with Claude doing most of the work.\n\n## Pending ideas\n\n**Go**\n1. Websites for shops you know: a site and monthly updates.\n2. Study packs for younger students (sold online).\n\n**Bets (later)**\n- Chrome extension with a paid tier\n",
            "projects/money-ideas/\(today) A video on templates for dentists.md": "*idea · you*\n\nhttps://youtu.be/sample a video on selling Notion templates to dentists\n",
            // a made-up brand's page (Money › Brands, backend brands.rs): its research, linked to a stream, one file made for it
            "projects/money-ideas/brands/ember-roasters/brand.yaml": "name: Ember Roasters (sample)\nsite: example.com\nstatus: pitched\nchecked: 2026-01-02\nsummary: A made-up coffee roaster with two cafes, to show what a brand page holds.\nreach: Write to the owner by name at the shop's own address.\nmatch: [hello@example.com]\nstreams: [websites-for-shops-you-know]\nitems:\n  - sec: people\n    label: Asha (owner)\n    value: Founder\n    source: https://example.com/about\n    best: true\n    seen: 2026-01-02\n  - sec: contacts\n    label: Email\n    value: hello@example.com\n    url: mailto:hello@example.com\n    source: https://example.com/contact\n    seen: 2026-01-01\n  - sec: socials\n    label: Instagram\n    url: https://example.com/instagram\n    count: 2.4K followers\n    was: 2.1K followers\n    changed: 2026-01-02\n    seen: 2026-01-01\n  - sec: places\n    label: Second cafe\n    value: Opened this month\n    source: https://example.com/news\n    seen: 2026-01-02\nupdates:\n  - date: 2026-01-02\n    kind: research\n    text: \"Research: 2 new, 1 changed\"\n",
            "projects/money-ideas/brands/ember-roasters/pitch.md": "# First message (sample)\n",
            // Applications: two schools applying, a UC campus with its questions picked, one being considered, the overview and the Common App
            "applications/group.yaml": "label: Applications\norder: 3\nkind: school\ndefault: overview\n",
            "applications/overview/workstream.yaml": "id: overview\nname: Applications overview\nkind: project\nstatus: active\ninternal_rule: {for: \(d(20)), date: \(d(13))}\n",
            "applications/overview/tasks.yaml": "tasks:\n  - id: smap1\n    title: Ask Ms Rivera for the counsellor letter\n",
            "applications/common-app/workstream.yaml": "id: common-app\nname: Common App\nkind: project\nstatus: active\nessays:\n  - {id: ca1, title: Personal statement, lim: 650, fam: story}\n",
            "applications/common-app/tasks.yaml": "tasks:\n  - id: smap2\n    title: Finalise the personal statement\n    due: \(d(20))\n    est: 4h\n",
            "applications/northwestern/workstream.yaml": """
                id: northwestern
                name: Northwestern
                unitid: 147767
                tier: reach
                tier_level: 3
                status: active
                applying: true
                round: ed
                internal: \(d(13))
                results_on: \(d(30))
                research:
                  rounds:
                    ed: {dl: \(d(20)), rate: 23.4}
                    rd: {dl: \(d(66))}
                  choices:
                    - {id: optional, name: Optional prompts, min: 0, max: 2}
                  prompts:
                    - {t: A community you belong to, lim: 300, group: optional, short: Community, fam: comm, opt: true}
                    - {t: What would you paint on The Rock?, lim: 200, group: optional, short: The Rock, fam: fun, opt: true}
                    - {t: Describe your dream class., lim: 200, group: optional, short: Dream class, fam: curio, opt: true}
                  profile:
                    checked: \(d(-3))
                    brief: A top engineering school on Lake Michigan, with a co-op option, small classes in the first year and strong ties to Chicago.
                    city: {name: "Evanston, IL", about: "A leafy lakeside suburb with a busy downtown.", metro: "Chicago, 25 minutes by train", weather: "cold, snowy winters; warm summers", cost: high}
                    opportunities: [Walter P. Murphy co-op program, Research from the first year, Chicago's tech and finance firms]
                    todo: [The lakefill and its beaches, Downtown Evanston, Chicago by the L]
                    greek: {men: 28, women: 33, of: 2024-25, src: "https://www.northwestern.edu/cds"}
                    concerns:
                      - {l: Quarter system, v: "Ten-week terms move fast: midterms come early and often."}
                      - {l: Cost, v: High sticker price; aid is need-based only.}
                    v: 2
                    sources: ["https://www.northwestern.edu/cds"]
                essays:
                  - {id: nort1, title: Why Northwestern, lim: 300, fam: why}
                  - {id: nort2, title: A community you belong to, lim: 300, fam: comm}
                requirements:
                  - {t: Common App (shared), done: true}
                  - {t: Supplemental essays}
                  - {t: Counsellor recommendation}
                  - {t: Teacher recommendation, done: true}
                  - {t: Test scores sent, na: true}

                """,
            "applications/northwestern/tasks.yaml": "tasks:\n  - id: smap3\n    title: Northwestern supplemental essays\n    due: \(d(20))\n    source: {url: 'nexus://school/northwestern/essays?name=Northwestern', label: Northwestern's essays}\n    est: 3h\n    subtasks:\n      - {id: smap4, title: Why Northwestern draft, est: 90m}\n      - {id: smap5, title: Community essay draft}\n",
            "applications/columbia/workstream.yaml": "id: columbia\nname: Columbia\nunitid: 190150\ntier: dream\nstatus: active\napplying: true\nround: rd\nresearch:\n  rounds:\n    ed: {dl: \(d(20))}\n    rd: {dl: \(d(62))}\n  choices:\n    - {id: long, name: 500-word essay, min: 1, max: 1}\n  prompts:\n    - {t: What would you bring to your residence hall?, lim: 500, group: long, short: Residence hall, fam: comm}\n    - {t: Tell us about a change you led., lim: 500, group: long, short: A change you led, fam: comm}\n    - {t: What would you explore as an undeclared student?, lim: 150, na: undeclared applicants only}\nessays:\n  - {id: colu1, title: Why Columbia, lim: 150, fam: why}\n  - {id: colu2, title: A time you faced adversity, lim: 200, fam: story}\n  - {id: colu3, title: What would you bring to your residence hall?, lim: 500, fam: comm}\n  - {id: colu4, title: Tell us about a change you led., lim: 500, fam: comm}\n  - {id: colu5, title: Favourite snack, lim: 100, unit: characters, fam: fun, done: true}\n  - {id: colu6, title: Best movie of all time, lim: 100, unit: characters, fam: fun}\n  - {id: colu7, title: Dream trip, lim: 100, unit: characters, fam: fun}\nrequirements:\n  - {t: Common App (shared)}\n  - {t: Supplemental essays}\n",
            "applications/columbia/tasks.yaml": "tasks:\n  - id: smap6\n    title: Columbia short answers\n    est: 2h\n",
            "applications/ucla/workstream.yaml": "id: ucla\nname: UCLA\nunitid: 110662\ntier: target\nstatus: active\napplying: true\nround: rd\napplied: \(d(-3))\nfinal_docs:\n  - {url: 'https://docs.google.com/document/d/sample-uc-final/edit', title: UC essays}\nresearch:\n  rounds:\n    rd: {dl: \(d(28))}\nessays:\n  - {id: uc-piq1, title: Leadership, lim: 350, fam: comm, sys: uc, doc: 'https://docs.google.com/document/d/sample-uc-piq1/edit', docTitle: Leadership PIQ}\n  - {id: uc-piq6, title: Academic subject, lim: 350, fam: curio, sys: uc}\n",
            "applications/ucla/tasks.yaml": "tasks:\n  - id: smap7\n    title: UC Personal Insight Questions\n    est: 4h\n",
            "applications/tufts/workstream.yaml": "id: tufts\nname: Tufts\nunitid: 168148\ntier: target\nstatus: active\napplying: false\nresearch:\n  rounds:\n    ed: {dl: \(d(21))}\n    rd: {dl: \(d(66))}\n  prompts:\n    - {t: Why Tufts, lim: 150, unit: words, why: true}\n",
            "applications/tufts/tasks.yaml": "tasks: []\n",
            "projects/nexus/tasks.yaml": "tasks:\n  - id: smpb\n    title: Try the iPad planner\n    plan: [\(today)]\n    est: 15m\n  - id: smpc\n    title: Copy my real data folder over\n  - id: smpq\n    title: Should the iPad keep the laptop's order for Home?\n    tags: [question]\n    note: Asked by Nexus Claude while tidying Home.\n    added: \(today)\n",
        ]
        var all = files.mapValues { Data($0.utf8) }
        for (rel, data) in study(today: today) { all[rel] = data }
        // no habits here: Habits starts empty with its starters (UITests HabitsTests); `habits(today:)` is HabitBoardTests' fixture
        // what Nexus's Claude did on its own and its morning sweep (the laptop's watch.rs files; UITests NoticesTests)
        for (rel, text) in claude(today: today, now: Date()) { all[rel] = Data(text.utf8) }
        // the sheet the physics homework points at (Next up's file and Write on it)
        all["classes/physics-hl/files/Physics HW sheet.pdf"] = pdf(["Physics HW sheet: waves", "1. A wave has a frequency of 5 Hz and a wavelength of 2 m. Find its speed.",
                                                                   "2. Sketch a transverse wave and label its amplitude and wavelength."])
        for (rel, data) in all {
            let url = root.appendingPathComponent(rel)
            try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            if fm.fileExists(atPath: url.path) { continue } // never overwrite
            try data.write(to: url, options: .atomic)
        }
    }

    // MARK: Claude on its own (the laptop's watch.rs files)

    /// Two things Claude did by itself today (a task from a WhatsApp chat, a reply drafted to a mail, never sent) and the morning sweep.
    static func claude(today: String, now: Date) -> [String: String] {
        let ms = Int(now.timeIntervalSince1970 * 1000)
        let did = [
            #"{"id":"sd1","at":\#(ms - 3_600_000),"what":"task","title":"Send Mr K the integration set","words":"Added “Send Mr K the integration set” to the Inbox","from":"WhatsApp · Maths AA HL","link":"nexus://today","why":"Mr K asked for it by Friday","kind":"whatsapp"}"#,
            #"{"id":"sd2","at":\#(ms - 1_800_000),"what":"reply","title":"Draft a reply","words":"Drafted a reply to Ms Rao in Gmail","from":"Email · Ms Rao: Redox worksheet","link":"","why":"she asked if Monday works","text":"Monday works, thank you! I will bring it to class.","kind":"mail"}"#,
        ].joined(separator: "\n") + "\n"
        let sweep = #"{"day":"\#(today)","slot":"07:30","at":\#(ms - 5_400_000),"headline":"Ms Rao wants the redox worksheet Monday; Mr K wants the integration set by Friday.","needs":[{"title":"Answer Ms Rao about Monday","why":"she asked if Monday works","kind":"reply","link":null},{"title":"Finish the integration set","why":"Mr K, by Friday","kind":"do","link":null}],"tasks":[],"fyi":["Chemistry class moved to 5 pm tomorrow (Rohan Sir, WhatsApp)"]}"#
        // the Claude place's On its own (Dec 21 2026, the laptop's bgclaude.rs files): the background jobs on the API key with the
        // morning plan on the plan, what the G14 spent with the key this month, and the cloud's jobs the daily run lists
        let month = String(today.prefix(7))
        let background = #"{"mode":"api","cap":5,"g14First":true,"jobs":{"morning":"plan"},"notes":{"sweep":"Skip newsletters. Always mention chemistry."}}"#
        let spent = #"{"months":{"\#(month)":{"usd":0.42,"calls":61}}}"#
        let cloud = #"{"updated":"\#(today)T02:00:00Z","jobs":[{"id":"daily-run","name":"Daily run","what":"checks the asks, the Roadmap and the ships","when":"every day, 7:30 AM","last":"\#(today)","ok":true,"model":"Opus","prompt":"Go through every open ask. Say what shipped, what is stuck and what waits on him.","enabled":true},{"name":"Bedtime briefing","what":"what got done, what waits on you","when":"every day, 11:14 PM","model":"Sonnet"}]}"#
        let lastPrompt = #"{"at":\#(ms - 5_400_000),"device":"LostConnection","model":"haiku","system":"You write the user's morning brief: one headline, what needs them, what was done for them.","prompt":"Mail, WhatsApp and calendar since 9 PM yesterday:\n- Ms Rao: does Monday work for the redox worksheet?\n- Maths AA HL: Mr K asks for the integration set by Friday"}"#
        let windows = #"{"device":"Zephyrus Duo","runs":{"a":{"task":"\\Nexus\\Token log","start":"\#(today)T02:15:00Z","end":"\#(today)T02:16:00Z"}}}"#
        var out = ["claude/did/\(today).jsonl": did, "claude/sweep/\(today)-0730.json": sweep + "\n",
                   "claude/background.json": background + "\n", "usage/bg-lostconnection.json": spent + "\n", "claude/cloud-jobs.json": cloud + "\n",
                   "claude/last/sweep.json": lastPrompt + "\n", "usage/tokens/tasks/zephyrus-duo-\(month).json": windows + "\n"]
        out.merge(automations(today: today, ms: ms)) { a, _ in a }
        return out
    }

    /// Two automations (the laptop's automate.rs files): one for the tutor's worksheets, which the G14 has run twice (one it did, whose
    /// task Undo takes back through the change log; one it left alone), and one for Sundays, off.
    static func automations(today: String, ms: Int) -> [String: String] {
        let tutor = #"{"id":"tutor-worksheets-k3v9qa","name":"Tutor worksheets","words":"When Ms Rao emails a worksheet, file it, make flashcards and add a task","on":true,"when":{"kind":"mail","from":"Ms Rao","about":"worksheet","files":true},"steps":[{"do":"save","subject":"chemistry-hl"},{"do":"flashcards","subject":"chemistry-hl","how":"only the hard ones"},{"do":"task"}],"made":\#(ms - 600_000_000),"since":\#(ms - 600_000_000)}"#
        let sunday = #"{"id":"sunday-look-m2x7pd","name":"Sunday look","words":"Every Sunday at 6 PM, tell me what the week looks like","on":false,"when":{"kind":"time","at":"18:00","days":["sun"]},"steps":[{"do":"tell"}],"made":\#(ms - 600_000_000),"since":\#(ms - 600_000_000)}"#
        let runs = #"{"upto":\#(ms - 7_000_000),"runs":[{"id":"r1","at":\#(ms - 90_000_000),"label":"Ms Rao: Class photo","link":"","fits":false,"why":"a photo, not a worksheet","did":[],"left":[]},{"id":"r2","at":\#(ms - 7_200_000),"label":"Ms Rao: Redox worksheet","link":"nexus://today","fits":true,"why":"","did":[{"what":"task","words":"Added “Redox worksheet” to Chemistry HL","change":"asmp1"}],"left":["No flashcards: the worksheet has only questions"]}]}"#
        let log = #"{"id":"asmp1","t":"\#(today)T03:00:00Z","by":"nexus-claude","action":"add","task":"smp8","title":"Redox worksheet","words":"Added “Redox worksheet” to Chemistry HL","undo":[{"act":"delete","id":"smp8"}]}"#
        return ["automations/tutor-worksheets-k3v9qa.json": tutor + "\n", "automations/sunday-look-m2x7pd.json": sunday + "\n",
                "automations/runs/tutor-worksheets-k3v9qa-lostconnection.json": runs + "\n", "claude/duet/nexus-claude.jsonl": log + "\n"]
    }

    // MARK: habits (the laptop's habits.rs files)

    /// Three habits as the laptop keeps them, and three glasses of water the laptop logged today (a press here makes four):
    /// the tests' fixture (HabitBoardTests), not in the sample folder itself.
    static func habits(today: String) -> [String: String] {
        let month = String(today.prefix(7))
        let list = """
            # Your habits (Nexus writes this file): one habit a line, in your order (docs/data-format.md "Habits").
            format: nexus-habits/1
            habits:
              - {"id":"water","name":"Drink water","kind":"count","goal":8,"unit":"glasses","when":"anytime","since":"\(Days.add(today, -20))"}
              - {"id":"read","name":"Read before bed","kind":"check","when":"evening","since":"\(Days.add(today, -20))"}
              - {"id":"study-3-hours","name":"Study 3 hours","kind":"study","goal":180,"when":"anytime","since":"\(Days.add(today, -20))"}

            """
        let log = "# What was logged on this device (Nexus writes this file): one line a day.\nformat: nexus-habit-log/1\n\(today): {\"water\":3}\n"
        return ["habits/habits.yaml": list, "habits/laptop/\(month).yaml": log]
    }

    // MARK: Chemistry HL's study folder

    static let chem = "classes/chemistry-hl"
    static let sheetsDir = chem + "/files/Sheets"

    /// A study folder as the laptop's Study tab makes one: study.yaml (the sheets in files/Sheets), the syllabus units with how far
    /// each is covered, a deck of acids and bases with a practice list, and a few practice sheets filed in the folder's convention.
    static func study(today: String) -> [String: Data] {
        var out: [String: Data] = [:]
        func text(_ rel: String, _ t: String) { out[chem + "/" + rel] = Data(t.utf8) }
        text("study/study.yaml", "sheets: files/Sheets\n")
        let units: [(String, String, String)] = [
            ("S1.1", "Introduction to the particulate nature of matter", "done"), ("S1.2", "The nuclear atom", "done"),
            ("S1.3", "Electron configurations", "done"), ("S1.4", "Counting particles by mass: the mole", "done"),
            ("S1.5", "Ideal gases", "partial"),
            ("S2.1", "The ionic model", "done"), ("S2.2", "The covalent model", "done"), ("S2.3", "The metallic model", "partial"),
            ("S2.4", "From models to materials", "not-yet"),
            ("S3.1", "The periodic table: classification of elements", "partial"), ("S3.2", "Functional groups: classification of organic compounds", "not-yet"),
            ("R1.1", "Measuring enthalpy changes", "done"), ("R1.2", "Energy cycles in reactions", "done"),
            ("R1.3", "Energy from fuels", "not-yet"), ("R1.4", "Entropy and spontaneity", "partial"),
            ("R2.1", "How much? The amount of chemical change", "done"), ("R2.2", "How fast? The rate of chemical change", "partial"),
            ("R2.3", "How far? The extent of chemical change", "not-yet"),
            ("R3.1", "Proton transfer reactions", "done"), ("R3.2", "Electron transfer reactions", "partial"),
            ("R3.3", "Electron sharing reactions", "not-yet"), ("R3.4", "Electron-pair sharing reactions", "not-yet"),
        ]
        text("study/units.yaml", "units:\n" + units.map { u in
            "  - code: \(u.0)\n    title: '\(u.1.replacingOccurrences(of: "'", with: "''"))'\n    status: \(u.2)\n" + (u.0 == "R3.2" ? "    notes: Oxidation states done; electrochemical cells next.\n    evidence: Redox worksheet, class notes\n" : "")
        }.joined())
        let o = "[strong acid, weak acid, strong base, weak base]"
        text("study/decks/acids.yaml", """
            id: acids
            title: Acids and bases
            unit: R3.1
            description: Which acids and bases are strong, and which are weak.
            columns: [{key: name, label: Name}, {key: type, label: Type}]
            cards:
            - {id: hx, fields: {name: 'HCl, HBr, HI', type: strong acid}, front: 'hydrohalic acids (not HF)', back: strong acid, covers: [HCl, HBr, HI], options: \(o)}
            - {id: oxo, fields: {name: 'H₂SO₄, HNO₃', type: strong acid}, front: 'sulfuric and nitric acid', back: strong acid, covers: [H₂SO₄, HNO₃], options: \(o)}
            - {id: g1, fields: {name: group 1 hydroxides, type: strong base}, front: group 1 hydroxides, back: strong base, covers: [LiOH, NaOH, KOH], note: Fully dissociated in water., options: \(o)}
            - {id: carb, fields: {name: carboxylic acids, type: weak acid}, front: carboxylic acids, back: weak acid, covers: [ethanoic acid, methanoic acid], options: \(o)}
            - {id: hf, fields: {name: HF, type: weak acid}, front: 'hydrofluoric acid, HF', back: weak acid, note: The H–F bond is strong., options: \(o)}
            - {id: nh3, fields: {name: ammonia and amines, type: weak base}, front: 'ammonia and amines', back: weak base, covers: [NH₃, CH₃NH₂], options: \(o)}
            practice:
            - {id: p-hcl, level: required, name: hydrochloric acid, formula: HCl, answer: strong acid, rule: hx}
            - {id: p-h2so4, level: required, name: sulfuric acid, formula: H₂SO₄, answer: strong acid, rule: oxo}
            - {id: p-hno3, level: required, name: nitric acid, formula: HNO₃, answer: strong acid, rule: oxo}
            - {id: p-naoh, level: required, name: sodium hydroxide, formula: NaOH, answer: strong base, rule: g1}
            - {id: p-koh, level: common, name: potassium hydroxide, formula: KOH, answer: strong base, rule: g1}
            - {id: p-eth, level: required, name: ethanoic acid, formula: CH₃COOH, answer: weak acid, rule: carb, note: pKa 4.76.}
            - {id: p-meth, level: common, name: methanoic acid, formula: HCOOH, answer: weak acid, rule: carb}
            - {id: p-hf, level: common, name: hydrofluoric acid, formula: HF, answer: weak acid, rule: hf}
            - {id: p-nh3, level: required, name: ammonia, formula: NH₃, answer: weak base, rule: nh3}
            - {id: p-ma, level: extra, name: methylamine, formula: CH₃NH₂, answer: weak base, rule: nh3}

            """)
        // the sheets, in the folder's convention: unit folder / "Title — details [syllabus]" / the paper and its markscheme
        let sheets: [(String, String, [String])] = [
            ("01 Structure 1 — Models of matter/Mole & Atomic Structure — HL test, 40 mk, 60 min [pre-2025]", "Atomic structure test", ["Mole & atomic structure test", "1. Calculate the number of moles in 4.0 g of NaOH. [2]", "2. State the electron configuration of Fe3+. [1]"]),
            ("02 Structure 2 — Bonding/Bonding — HL test, 35 mk, 50 min, 9 pp [2025]", "Bonding", ["Bonding test", "1. Draw the Lewis structure of SO2 and predict its shape. [3]", "2. Explain why graphite conducts electricity. [2]"]),
            ("05 Reactivity 1 — Energetics/Hess — MCQ [2025]", "Hess MCQ", ["Hess's law: multiple choice", "1. Which is the enthalpy change of formation of CO2?", "2. Use the cycle to find the enthalpy of reaction."]),
            ("05 Reactivity 1 — Energetics/Energetics — HL test, 30 mk, no MS [2025]", "Energetics test", ["Energetics test", "1. Define standard enthalpy of combustion. [2]", "2. Draw a Born-Haber cycle for MgO. [4]"]),
            ("06 Reactivity 2 — Rates/Rates — quiz, 10 Q, 15 min [2025]", "Rates quiz", ["Rates of reaction quiz", "1. State two factors that increase the rate of a reaction.", "2. Sketch a Maxwell-Boltzmann distribution."]),
            ("08 Reactivity 3 — Acids and bases/Acids — Paper 2 structured, 40 mk [2025]", "Acids paper 2", ["Acids and bases: paper 2", "1. Calculate the pH of 0.010 mol dm-3 HCl. [1]", "2. Explain why ethanoic acid is a weak acid. [2]"]),
            ("09 Multi-Topic Papers/Kinetics + Equilibrium — SL MCQ, 30 mk, no MS [pre-2025]", "Kinetics MCQ", ["Kinetics and equilibrium MCQ", "1. Which change increases the value of Kc?", "2. Which is the rate expression?"]),
        ]
        for (dir, name, lines) in sheets {
            out[sheetsDir + "/" + dir + "/" + name + ".pdf"] = pdf(lines)
            if !dir.contains("no MS") { out[sheetsDir + "/" + dir + "/" + name + " MS.pdf"] = pdf(["Markscheme: " + lines[0], "1. Answers as in the mark scheme."]) }
        }
        let key = "05 Reactivity 1 — Energetics/Hess — MCQ [2025]"
        text("study/sheets.yaml", SheetIndex.serialize([key: SheetIndex.merge(nil, file: "Hess MCQ.pdf", notes: "Questions 7 and 12 need cycles we have not done yet.", units: ["R1.2"], filed: today)]))
        return out
    }

    /// A small text PDF (one A4 page, Helvetica, ASCII), for the sample sheets and the upload's demo.
    public static func pdf(_ lines: [String]) -> Data {
        func esc(_ s: String) -> String {
            String(s.unicodeScalars.map { $0.isASCII ? Character($0) : "?" }).replacingOccurrences(of: "\\", with: "\\\\")
                .replacingOccurrences(of: "(", with: "\\(").replacingOccurrences(of: ")", with: "\\)")
        }
        var stream = "BT /F1 18 Tf 56 770 Td (\(esc(lines.first ?? ""))) Tj /F1 12 Tf"
        for l in lines.dropFirst() { stream += " 0 -26 Td (\(esc(l))) Tj" }
        stream += " ET"
        let objects = [
            "<< /Type /Catalog /Pages 2 0 R >>",
            "<< /Type /Pages /Kids [3 0 R] /Count 1 >>",
            "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] /Contents 4 0 R /Resources << /Font << /F1 5 0 R >> >> >>",
            "<< /Length \(stream.utf8.count) >>\nstream\n\(stream)\nendstream",
            "<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>",
        ]
        var out = "%PDF-1.4\n"
        var offsets: [Int] = []
        for (i, o) in objects.enumerated() {
            offsets.append(out.utf8.count)
            out += "\(i + 1) 0 obj\n\(o)\nendobj\n"
        }
        let xref = out.utf8.count
        out += "xref\n0 \(objects.count + 1)\n0000000000 65535 f \n"
        for o in offsets { out += String(format: "%010d 00000 n \n", o) }
        out += "trailer\n<< /Size \(objects.count + 1) /Root 1 0 R >>\nstartxref\n\(xref)\n%%EOF\n"
        return Data(out.utf8)
    }
}
