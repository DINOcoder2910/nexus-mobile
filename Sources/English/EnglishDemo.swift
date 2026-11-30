import Foundation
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
        ]
        do {
            for (rel, text) in files {
                let u = root.appendingPathComponent(folder + "/" + rel)
                try FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
                try FolderAccess.write(u, text)
            }
        } catch { store.problem = "The English demo could not be written: \(error.localizedDescription)" }
        store.reload()
        store.didWrite(listChanged: true)
        StudyLibrary.shared.load(store)
        EnglishLibrary.shared.refreshIfChanged(store)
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
