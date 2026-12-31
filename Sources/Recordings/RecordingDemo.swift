import UIKit
import NexusCore

/// `-NexusTestRecordings` (UITests/RecordingsTests): sample data with a class and a meeting already recorded and prepared by Claude,
/// waiting for review, and recording that needs no microphone, speech model or Claude (a canned transcript and proposal).
@MainActor
enum RecordingDemo {
    static var on: Bool { ProcessInfo.processInfo.arguments.contains("-NexusTestRecordings") }
    /// the stand-in microphone hears nothing (the pill's "No sound" warning, RecordingChip.swift)
    static var silent: Bool { ProcessInfo.processInfo.arguments.contains("-NexusTestSilentMic") }
    /// how long a recording has run when the demo starts it, in seconds (over an hour: the longest time the iPhone's card has to fit)
    static var already: Double { ProcessInfo.processInfo.arguments.contains("-NexusTestLongRecording") ? 3754 : 754 }

    static let transcript = Recordings.Transcript(language: "en-US", engine: "demo", segments: [
        .init(start: 2, end: 9, text: "Thanks for coming in. So you wanted to talk about the counsellor letter?", speaker: "S1"),
        .init(start: 10, end: 16, text: "Yes, I need it for the Common App, ideally before the end of the month.", speaker: "S2"),
        .init(start: 17, end: 30, text: "That's fine. Send me your activities list and a short paragraph on your essay by Friday, and I'll have it done for the twenty-eighth.", speaker: "S1"),
        .init(start: 31, end: 36, text: "Great, I'll send both on Friday.", speaker: "S2"),
    ])

    static var meetingProposal: Recordings.Proposal {
        let today = Days.today()
        return .init(title: "Counsellor letter with Ms Rivera", subject: "overview", people: ["Ms Rivera"], speakers: ["S1": "Ms Rivera", "S2": "You"],
                     summary: "Ms Rivera will write the counsellor letter for the Common App. She needs your **activities list** and a short paragraph on your essay first.",
                     decisions: ["The letter is done by the 28th"],
                     tasks: [.init(title: "Send Ms Rivera the activities list", due: Days.add(today, 2), at: 17),
                             .init(title: "Write a paragraph on the personal statement for Ms Rivera", due: Days.add(today, 2), at: 20)],
                     dates: [.init(what: "Counsellor letter ready", date: Days.add(today, 7))],
                     model: "claude-sonnet-5-5", made: Recordings.iso(Date()),
                     waiting: [.init(title: "Write the counsellor letter for the Common App", who: "Ms Rivera", due: Days.add(today, 7), at: 17)])
    }

    static let lessonTranscript = Recordings.Transcript(language: "en-US", engine: "demo", segments: [
        .init(start: 4, end: 14, text: "Right, today we're doing half-equations. Remember, oxidation states are just bookkeeping."),
        .init(start: 300, end: 318, text: "Atoms first, then oxygens with water, then hydrogens with H plus, then the charge with electrons. Say it with me."),
        .init(start: 754, end: 760, text: "Don't forget, this comes up every year in Paper 2."),
        .init(start: 1500, end: 1512, text: "Let's do permanganate going to manganese two plus, in acid."),
        .init(start: 2810, end: 2830, text: "For homework, questions one to six on the sheet. Quiz next Friday."),
    ])

    /// What Claude would say about each pin (the demo has no Claude).
    static func moments(_ pins: [Recordings.Pin]) -> [Recordings.Moment] {
        pins.map { p in
            let what: String
            switch p.kind {
            case "lost": what = "Balancing the charge: count the charges on each side, then add electrons to the more positive side until they match. In MnO₄⁻ + 8H⁺ → Mn²⁺ + 4H₂O the left is +7 and the right +2, so 5e⁻ go on the left."
            case "exam": what = "Mr Hale said balancing a half-equation in acid comes up every year in Paper 2, usually for 2 marks."
            case "homework": what = "Questions 1–6 on the half-equations sheet, before the quiz next Friday."
            default: what = "The order for every half-equation: atoms, then O with water, then H with H⁺, then charge with electrons."
            }
            return .init(at: p.at, kind: p.kind, what: what)
        }
    }

    /// The seeded class's pins: two from the buttons, one found by what was said.
    static let classPins: [Recordings.Pin] = [
        .init(at: 310, kind: "important", picture: "pictures/0310.jpg"),
        .init(at: 1505, kind: "lost", picture: "pictures/1505.jpg"),
        .init(at: 2810, kind: "homework", by: "auto", said: "For homework, questions one to six on the sheet."),
    ]

    static var classProposal: Recordings.Proposal {
        .init(title: "Redox: writing half-equations", subject: "chemistry-hl", people: ["Mr Hale"],
              summary: "How to write and balance half-equations in acidic solution, then combine them into a full redox equation.",
              tasks: [.init(title: "Do the half-equations sheet, Q1–6", due: Days.add(Days.today(), 3), at: 2810)],
              dates: [.init(what: "Redox quiz", date: Days.add(Days.today(), 6), time: "09:10", at: 2860)],
              classNotes: .init(unit: "R3.2", taught: "1. Oxidation states as bookkeeping\n2. Half-equations: atoms, then O with water, then H with H⁺, then charge with electrons\n3. Combining two half-equations",
                                examples: ["MnO₄⁻ → Mn²⁺ in acid", "Fe²⁺ → Fe³⁺, then combined with the permanganate"],
                                teaching: "Mr Hale uses the order **atoms, O, H, charge** every time and makes the class say it out loud. He checks each half-equation by adding up the charges on both sides, and warns that the electrons go on the left for a reduction.",
                                cards: [.init(front: "The order for balancing a half-equation in acid", back: "Atoms, then O with H₂O, then H with H⁺, then charge with e⁻"),
                                        .init(front: "Which side do the electrons go on in a reduction?", back: "The left: the species gains electrons"),
                                        .init(front: "MnO₄⁻ → Mn²⁺ in acid, balanced", back: "MnO₄⁻ + 8H⁺ + 5e⁻ → Mn²⁺ + 4H₂O")]),
              model: "claude-sonnet-5-5", made: Recordings.iso(Date()))
    }

    /// At launch: the recordings, and `-NexusTestQuick` opens the quick page as the Action button does.
    static func atStart(_ store: NexusStore) {
        guard on else { return }
        seed(store)
        if ProcessInfo.processInfo.arguments.contains("-NexusTestReadAgain") { readAgain(store) }
        if ProcessInfo.processInfo.arguments.contains("-NexusTestSameMeeting") { sameMeeting(store) }
        if ProcessInfo.processInfo.arguments.contains("-NexusTestRecSnip") { snipped(store) }
        if ProcessInfo.processInfo.arguments.contains("-NexusTestWorking") { working(store) }
        if ProcessInfo.processInfo.arguments.contains("-NexusTestLongRecording") { long(store) }
        RecordingService.shared.changed()
        if ProcessInfo.processInfo.arguments.contains("-NexusTestQuick") { WindowRouter.shared.quick = true }
    }

    /// Two recordings waiting for review (made once per data folder).
    static func seed(_ store: NexusStore) {
        guard on else { return }
        if !store.snapshot.isDataFolder { store.makeSample() }
        let root = store.folder
        guard Recordings.list(root).isEmpty else { return }
        let now = Date()
        func put(_ kind: Recordings.Kind, ago: Double, duration: Double, proposal: Recordings.Proposal, pictures: [(Double, String)], t: Recordings.Transcript,
                 pins: [Recordings.Pin] = []) {
            let start = now.addingTimeInterval(-ago)
            let path = Recordings.dir + "/" + Recordings.folderName(started: start, kind: kind)
            let folder = root.appendingPathComponent(path)
            var m = Recordings.Meta(id: Recordings.newId(), kind: kind, started: start, device: Device.name)
            m.duration = duration; m.state = "done"; m.language = "en-US"
            for (at, label) in pictures {
                let file = Recordings.pictureFile(at: at, taken: Set(m.pictures.map(\.file)))
                if let data = board(label) { try? FolderAccess.writeData(folder.appendingPathComponent(file), data) }
                m.pictures.append(.init(file: file, at: at))
            }
            m.pins = pins
            var proposal = proposal
            proposal.moments = moments(pins)
            try? FolderAccess.write(folder.appendingPathComponent(Recordings.metaFile), m.json.pretty + "\n")
            try? FolderAccess.write(folder.appendingPathComponent(Recordings.transcriptFile), t.json.pretty + "\n")
            try? FolderAccess.write(folder.appendingPathComponent(Recordings.transcriptText), t.markdown(title: m.title))
            try? FolderAccess.write(folder.appendingPathComponent(Recordings.proposalFile), proposal.json.pretty + "\n")
        }
        put(.lesson, ago: 3 * 3600, duration: 2940, proposal: classProposal, pictures: [(310, "Atoms → O (H₂O) → H (H⁺) → charge (e⁻)"), (1505, "MnO₄⁻ + 8H⁺ + 5e⁻ → Mn²⁺ + 4H₂O")],
            t: lessonTranscript, pins: classPins)
        put(.meeting, ago: 26 * 60, duration: 36, proposal: meetingProposal, pictures: [], t: transcript)
        AppServices.store.didWrite(touched: [Recordings.dir])
        store.reload()
    }

    /// `-NexusTestRecSnip` (UITests/SnipStudyTests): a snip the laptop put into the class while it recorded, as it leaves one: only a
    /// file in snips/, named by its moment, nothing in recording.json.
    static func snipped(_ store: NexusStore) {
        // (the class with his pins: another test's class can stand before it)
        guard let lesson = Recordings.list(store.folder).first(where: { $0.meta.kind == .lesson && !$0.meta.pins.isEmpty }), let data = board("E° cell = E° cathode − E° anode") else { return }
        try? FolderAccess.writeData(store.folder.appendingPathComponent(lesson.path + "/snips/0012.jpg"), data)
    }

    /// `-NexusTestWorking`: a meeting the laptop recorded and is still turning into words.
    static func working(_ store: NexusStore) {
        let start = Date().addingTimeInterval(-12 * 60)
        let folder = store.folder.appendingPathComponent(Recordings.dir + "/" + Recordings.folderName(started: start, kind: .meeting))
        var m = Recordings.Meta(id: "working-demo", kind: .meeting, started: start, device: "Laptop")
        m.duration = 610; m.state = "transcribing"
        try? FolderAccess.write(folder.appendingPathComponent(Recordings.metaFile), m.json.pretty + "\n")
        store.reload()
    }

    /// `-NexusTestLongRecording`: three hours with three voices and thousands of lines, to see that the page stays quick.
    static func long(_ store: NexusStore) {
        let start = Date().addingTimeInterval(-5 * 3600)
        let folder = store.folder.appendingPathComponent(Recordings.dir + "/" + Recordings.folderName(started: start, kind: .meeting))
        guard !FileManager.default.fileExists(atPath: folder.path) else { return }
        var m = Recordings.Meta(id: "long-demo", kind: .meeting, started: start, device: Device.name)
        m.duration = 10800; m.state = "done"; m.language = "en-US"
        let lines = ["Let's go through the budget for the summer trip line by line.", "The coach is the biggest cost, then the hostel.",
                     "I can ask two more companies for a price before Monday.", "Yes.", "What did we pay last year for the museum tickets?",
                     "We decided to keep the group at twenty four, so one coach is enough."]
        let segments: [Recordings.Segment] = (0..<3600).map { i in
            let turn = (i / 3) % 5
            return .init(start: Double(i) * 3, end: Double(i) * 3 + 2.6, text: lines[(i * 7) % lines.count], speaker: turn < 2 ? "S1" : turn < 4 ? "S2" : "S3")
        }
        let t = Recordings.Transcript(language: "en-US", engine: "demo", segments: segments)
        let day = Days.today()
        let p = Recordings.Proposal(title: "Summer trip planning", subject: nil, people: ["Maya", "Mr Okafor"], speakers: ["S1": "Mr Okafor", "S2": "Maya", "S3": "You"],
                                    summary: "The trip keeps to twenty four people on one coach. Two more prices are needed before Monday.",
                                    decisions: ["Keep the group at twenty four, one coach is enough"],
                                    tasks: [.init(title: "Ask two more coach companies for a price", due: Days.add(day, 4), at: 2400),
                                            .init(title: "Find last year's museum tickets", due: nil, at: 2460),
                                            .init(title: "Send the budget to Mr Okafor", due: Days.add(day, 5), at: 7400)],
                                    dates: [.init(what: "Trip meeting", date: Days.add(day, 7), time: "16:00", at: 10500)],
                                    model: "claude-sonnet-5-5", made: Recordings.iso(Date()),
                                    waiting: [.init(title: "Send the hostel's offer", who: "Maya", due: Days.add(day, 3), at: 2520)])
        try? FolderAccess.write(folder.appendingPathComponent(Recordings.metaFile), m.json.pretty + "\n")
        try? FolderAccess.write(folder.appendingPathComponent(Recordings.transcriptFile), t.json.pretty + "\n")
        try? FolderAccess.write(folder.appendingPathComponent(Recordings.proposalFile), p.json.pretty + "\n")
        store.reload()
    }

    /// `-NexusTestReadAgain` (UITests/RecordingsTests): a meeting filed two days ago, and Claude's new notes on it after its words
    /// changed (proposal-update.json: a new task and a new promise from Mr Hale), for the read-again card. Put back at every launch.
    static func readAgain(_ store: NexusStore) {
        let root = store.folder
        guard let day = Days.date(Days.add(Days.today(), -2)) else { return }
        let start = day.addingTimeInterval(10 * 3600)
        let path = Recordings.dir + "/" + Recordings.folderName(started: start, kind: .meeting)
        let folder = root.appendingPathComponent(path)
        var m = Recordings.Meta(id: "read-again-demo", kind: .meeting, started: start, device: Device.name)
        m.duration = 36
        m.state = "done"
        m.language = "en-US"
        let due: String = Days.add(Days.today(), 5)
        let old = Recordings.Proposal(title: "Redox catch-up with Mr Hale", subject: "overview", people: ["Mr Hale"], summary: "Half-equations.",
                                      decisions: ["Quiz on Friday"], tasks: [.init(title: "Do the sheet", due: due, at: 12)],
                                      model: "claude-sonnet-5-5", made: Recordings.iso(start),
                                      waiting: [.init(title: "Post the quiz", who: "Ms Ito", take: true)])
        // filed, so it is listed by the title filing gave it (RecordingFiler), not "Meeting" (train 4 run 8: no row of that name)
        m.title = old.title
        var again = old
        again.summary = "Half-equations; the deadline for the sheet is Friday."
        again.tasks.append(.init(title: "Email Mr Hale about the deadline", at: 30))
        again.waiting.append(.init(title: "Send the mark scheme", who: "Mr Hale", due: due, at: 40))
        let filed = Recordings.Filed(accepted: Recordings.iso(start.addingTimeInterval(3600)), device: Device.name, subject: "overview")
        try? FolderAccess.write(folder.appendingPathComponent(Recordings.metaFile), m.json.pretty + "\n")
        try? FolderAccess.write(folder.appendingPathComponent(Recordings.transcriptFile), transcript.json.pretty + "\n")
        try? FolderAccess.write(folder.appendingPathComponent(Recordings.proposalFile), old.json.pretty + "\n")
        try? FolderAccess.write(folder.appendingPathComponent(Recordings.filedFile), filed.json.pretty + "\n")
        try? FolderAccess.write(folder.appendingPathComponent(RecordingUpdate.file), again.json.pretty + "\n")
        AppServices.store.didWrite(touched: [path])
        store.reload()
    }

    /// `-NexusTestSameMeeting` (UITests/RecordingsTests.testSameMeeting): one counsellor meeting recorded on the iPhone (the whole
    /// room, but it missed a stretch) and on the laptop (only that stretch heard), both waiting for review. Put back at every launch.
    static func sameMeeting(_ store: NexusStore) {
        let root = store.folder
        let start = Date().addingTimeInterval(-3 * 3600)
        func put(_ minute: Int, device: String, title: String, _ segs: [Recordings.Segment]) {
            let at = start.addingTimeInterval(Double(minute) * 60)
            let path = Recordings.dir + "/" + Recordings.folderName(started: at, kind: .meeting)
            let folder = root.appendingPathComponent(path)
            try? FileManager.default.removeItem(at: folder)
            var m = Recordings.Meta(id: "same-\(minute)", kind: .meeting, started: start, device: device)
            m.duration = 600; m.state = "done"; m.language = "en-US"
            let t = Recordings.Transcript(language: "en-US", engine: "apple-speechtranscriber", segments: segs)
            try? FolderAccess.write(folder.appendingPathComponent(Recordings.metaFile), m.json.pretty + "\n")
            try? FolderAccess.write(folder.appendingPathComponent(Recordings.transcriptFile), t.json.pretty + "\n")
            try? FolderAccess.write(folder.appendingPathComponent(Recordings.proposalFile),
                                    Recordings.Proposal(title: title, summary: "Essay next steps.").json.pretty + "\n")
            AppServices.store.didWrite(touched: [path])
            SharedBackend.shared.changed([path])
        }
        put(0, device: "iPhone", title: "Essay meeting (phone)", [
            .init(start: 5, end: 60, text: "Let us start with the Columbia list of short answers.", speaker: "S1"),
            .init(start: 60, end: 190, text: "Your why essay needs one concrete class you would take.", speaker: "S2"),
            .init(start: 420, end: 590, text: "Then Cornell, the engineering prompt. Send me drafts by the weekend.", speaker: "S2"),
        ])
        put(1, device: "Laptop", title: "Essay meeting (laptop)", [
            .init(start: 250, end: 330, text: "The Columbia why essay is due Friday, first draft only.", speaker: "S1"),
        ])
        store.reload()
    }

    /// A picture of a whiteboard with one line on it.
    static func board(_ text: String) -> Data? {
        let size = CGSize(width: 1200, height: 800)
        let f = UIGraphicsImageRendererFormat.default(); f.scale = 1
        let img = UIGraphicsImageRenderer(size: size, format: f).image { ctx in
            UIColor(white: 0.96, alpha: 1).setFill(); ctx.fill(CGRect(origin: .zero, size: size))
            UIColor(white: 0.75, alpha: 1).setStroke(); ctx.stroke(CGRect(x: 30, y: 30, width: 1140, height: 740))
            let p = NSMutableParagraphStyle(); p.alignment = .center
            (text as NSString).draw(in: CGRect(x: 60, y: 330, width: 1080, height: 200), withAttributes: [
                .font: UIFont.systemFont(ofSize: 54, weight: .medium), .foregroundColor: UIColor(red: 0.1, green: 0.25, blue: 0.6, alpha: 1), .paragraphStyle: p,
            ])
        }
        return img.jpegData(compressionQuality: 0.8)
    }
}
