import Foundation
import UIKit
import NexusCore

/// The UI check's English (UITests/EnglishPadTests and EnglishPhoneTests, launched with -NexusEnglishDemo): an English workstream in the
/// sample data with its works, a few quotes, the marking's and the teacher's feedback, a focus and one marked essay, so the simulator can
/// photograph every English screen. The quotes are made up for the demo, not lines from the books. Nothing here runs in a normal launch.
enum EnglishDemo {
    static let active = ProcessInfo.processInfo.arguments.contains("-NexusEnglishDemo")
    static let folder = "classes/english-sl"

    @MainActor static func prepare(_ store: NexusStore) {
        guard active, store.snapshot.isDataFolder else { return }
        let root = store.folder
        guard !FileManager.default.fileExists(atPath: root.appendingPathComponent(folder + "/workstream.yaml").path) else { return }
        let today = Days.today(), d2 = Days.add(today, -2), d5 = Days.add(today, -5)
        let files: [(String, String)] = [
            ("workstream.yaml", "id: english-sl\nname: English SL\ncolor: blue\nstatus: active\n"),
            ("tasks.yaml", "tasks:\n  - id: en1\n    title: Paper 2 practice\n    due: \(Days.add(today, 4))\n"),
            ("study/study.yaml", "# Study settings (Nexus).\n"),
            (English.works, works),
            (English.quotes, quotes),
            (English.feedback, feedback(d5, d2)),
            (English.skillsFile, English.focusText(["question"])),
            (English.essays + "/\(d2) Paper 2 How do two works show servitude.md", essay(d2)),
            (EnglishP1.practice, practice(today, d2)),
            (EnglishP1.plans + "/\(today) A mayor's speech.md", plan(today)),
            (English.dir + "/texts/white-tiger.txt", copy),
        ] + guides.map { (EnglishP1.typesDir + "/\($0.slug).md", $0.text) }
        do {
            for (rel, text) in files {
                let u = root.appendingPathComponent(folder + "/" + rel)
                try FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
                try FolderAccess.write(u, text)
            }
            let pic = root.appendingPathComponent(folder + "/" + appealPicture)
            try FileManager.default.createDirectory(at: pic.deletingLastPathComponent(), withIntermediateDirectories: true)
            try poster().write(to: pic)
        } catch { store.problem = "The English demo could not be written: \(error.localizedDescription)" }
        store.reload()
        store.didWrite(listChanged: true)
        StudyLibrary.shared.load(store)
        EnglishLibrary.shared.refreshIfChanged(store)
    }

    static let appealPicture = "study/english/paper1/demo appeal/1.png"

    /// Two Paper 1 texts as the laptop keeps them: a campaign poster read from a photo, and a speech found on the web.
    static func practice(_ today: String, _ d2: String) -> String {
        """
        # English practice (Study › English).
        tasks:
          - id: t-demo-1
            paper: 1
            title: "Every drop counts: a clean water appeal"
            kind: charity appeal
            literary: false
            passage: "[A girl of about eight holds a cracked plastic jug, looking straight at the camera.]\\nSHE WALKS 6 KM FOR THIS.\\nYou walk to the tap.\\n£3 a month gives a family clean water for a year. Text WATER to 70070."
            guiding: How does the appeal use the image and the words to move the reader to give?
            source: a charity poster
            images: [\(folder)/\(appealPicture)]
            added: \(today)
          - id: t-demo-2
            paper: 1
            title: A mayor's speech after the flood
            kind: speech
            literary: false
            passage: "Friends, neighbours, people of this city.\\nThree weeks ago the river came into our homes. It took our streets, our shops, our sleep. It did not take us.\\nWe will rebuild. Not the city we had, but a better one: higher walls, wider drains, and neighbours who know each other's names.\\nSo tonight I ask you for one thing. Not money. Not time. Your hand, held out to the person beside you."
            guiding: How does the speaker turn a disaster into a call to unite?
            source: "Found by Claude: a city council's speech, 2025 (demo)"
            url: https://example.com/rebuild
            added: \(d2)
          - id: q-demo-1
            paper: 2
            text: How do two of the works you have studied present the struggle for freedom?
            added: \(d2)

        """
    }

    static func plan(_ today: String) -> String {
        """
        ---
        task: t-demo-2
        paper: 1
        written: \(today)
        minutes: 14
        verdict: workable
        ---

        # A mayor's speech after the flood

        ## Plan
        The mayor turns loss into pride: "It did not take us".

        ## Feedback
        Line (workable): a clear how; say why the city needs to hear it now.
        - Caught: the inclusive "we", the tricolon of loss
        - Missed: the shift to "Not money. Not time." What does refusing money do to the ask?
        Next: plan the ending's turn before the opening.

        """
    }

    /// The appeal as a poster, drawn here so the demo needs no picture file.
    @MainActor static func poster() -> Foundation.Data {
        let size = CGSize(width: 700, height: 900)
        let img = UIGraphicsImageRenderer(size: size).image { ctx in
            UIColor(red: 0.12, green: 0.16, blue: 0.2, alpha: 1).setFill()
            ctx.fill(CGRect(origin: .zero, size: size))
            UIColor(red: 0.2, green: 0.55, blue: 0.85, alpha: 1).setFill()
            ctx.cgContext.fillEllipse(in: CGRect(x: 250, y: 170, width: 200, height: 260))
            func draw(_ s: String, _ y: CGFloat, _ font: UIFont, _ color: UIColor) {
                let p = NSMutableParagraphStyle()
                p.alignment = .center
                (s as NSString).draw(in: CGRect(x: 40, y: y, width: 620, height: 200), withAttributes: [.font: font, .foregroundColor: color, .paragraphStyle: p])
            }
            draw("SHE WALKS 6 KM FOR THIS.", 480, .systemFont(ofSize: 44, weight: .heavy), .white)
            draw("You walk to the tap.", 560, .systemFont(ofSize: 30, weight: .regular), UIColor(white: 0.85, alpha: 1))
            draw("£3 a month gives a family clean water for a year.", 660, .systemFont(ofSize: 24, weight: .semibold), UIColor(red: 1, green: 0.8, blue: 0.3, alpha: 1))
            draw("Text WATER to 70070", 780, .systemFont(ofSize: 28, weight: .bold), .white)
        }
        return img.pngData() ?? Foundation.Data()
    }

    static let works = """
    # English A: the works you study.
    course: language and literature
    level: SL
    works:
      - id: white-tiger
        title: The White Tiger
        author: Aravind Adiga
        parts: Night
        themes: [the Rooster Coop, servitude, light and darkness, corruption]
        characters: [Balram, Ashok, the Stork]
      - id: reluctant-fundamentalist
        title: The Reluctant Fundamentalist
        author: Mohsin Hamid
        parts: Chapter
        themes: [identity, belonging, America]
        characters: [Changez, Erica, Jim]

    """

    /// a made-up copy of the book (the laptop's study/english/texts/<work>.txt), long enough for the backend to take it: Find in your
    /// copy and Find with Claude read it
    static let copy = "The First Night\nFor the Desk of:\nHis Excellency\n(demo) The roosters in the coop smell the blood from above. They see the organs of their brothers lying around them. They know they're next. Yet they do not rebel. They do not try to get out of the coop.\n\n"
        + String(repeating: "(demo) Balram drives the car through the city at night and thinks about the village he left behind. ", count: 30)
        + "\n\nThe Second Night\n(demo) A servant who steals nothing is a servant who stays a servant forever.\n"
        + String(repeating: "(demo) The Stork's sons argue about money while the driver waits outside in the heat. ", count: 30)

    static let quotes = """
    quotes:
      - id: q1
        work: white-tiger
        text: (demo) The hens watch the blade and never try the door of the coop.
        where: Night 2
        page: 147
        speaker: Balram
        themes: [the Rooster Coop, servitude]
        characters: [Balram]
        techniques: [extended metaphor]
        note: The coop as the whole servant class.
      - id: q2
        work: white-tiger
        text: (demo) In the city the lights never go out; the dark is only moved somewhere else.
        where: Night 3
        themes: [light and darkness]
        characters: [Balram]
        techniques: [antithesis]
      - id: q3
        work: white-tiger
        text: (demo) The master smiled, and I bowed lower than I had ever bowed.
        where: Night 4
        themes: [servitude]
        characters: [Balram, Ashok]
      - id: q4
        work: reluctant-fundamentalist
        text: (demo) I had become a stranger in a city I had called my own.
        where: Chapter 9
        cue: how Changez feels about New York
        themes: [identity, belonging]
        characters: [Changez]
        techniques: [dramatic monologue]
      - id: q5
        work: reluctant-fundamentalist
        text: (demo) She lived in a past that would not let her go.
        where: Chapter 6
        themes: [belonging]
        characters: [Erica]

    """

    static func feedback(_ d5: String, _ d2: String) -> String {
        """
        # English skills
        items:
          - date: \(d5)
            source: claude
            piece: \(folder)/study/english/essays/\(d2) Paper 2 How do two works show servitude.md
            skill: question
            kind: weakness
            quote: In this essay I will talk about both novels.
            note: Answer the question in your first paragraph, in a sentence that names both works.
          - date: \(d2)
            source: claude
            piece: \(folder)/study/english/essays/\(d2) Paper 2 How do two works show servitude.md
            skill: question
            kind: weakness
            note: Answer the question in your first paragraph, in a sentence that names both works.
          - date: \(d2)
            source: claude
            piece: \(folder)/study/english/essays/\(d2) Paper 2 How do two works show servitude.md
            skill: evidence
            kind: strength
            note: Short, exact quotes worked into your own sentences.
          - date: \(d2)
            source: teacher
            piece: \(folder)/study/english/samples/class essay.md
            skill: balance
            kind: weakness
            note: Give Hamid as much depth as Adiga.
          - date: \(d2)
            source: teacher
            piece: \(folder)/study/english/samples/class essay.md
            skill: register
            kind: strength
            note: A clear, formal style.

        """
    }

    static func essay(_ day: String) -> String {
        """
        ---
        task: demo-p2
        paper: 2
        written: \(day)
        words: 812
        minutes: 98
        marks:
          A: 7
          B: 6
          C: 3
          D: 4
          total: 20
          max: 30
        ---

        # Paper 2

        **20/30**

        Both novels show servitude as something the servant learns to want, and both narrators tell their story to a silent listener.

        ## Notes

        The comparison is clearest in the second half; the opening paragraph talks about the books without answering the question.

        """
    }
}
