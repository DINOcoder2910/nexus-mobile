import Foundation
import NexusCore
import UIKit

/// The UI check's Spanish (UITests/SpanishTests and SpanishPhoneTests, launched with -NexusSpanishDemo): a Spanish workstream set up in the
/// sample data with a few checks, a chat, a prompt and a note already there, and canned answers in place of Claude and LanguageTool, so
/// the simulator can photograph every Spanish screen going through real turns. Nothing here runs in a normal launch.
enum SpanishDemo {
    static let active = ProcessInfo.processInfo.arguments.contains("-NexusSpanishDemo")
    static let folder = "classes/spanish-ab"

    /// Three past orals for the Oral page: a practice oral Claude marked, with what the ears heard (three days ago), a session with
    /// the tutor and an oral the teacher marked.
    static func demoOrals(_ today: String) -> [(String, String)] {
        let d3 = Days.add(today, -3), d6 = Days.add(today, -6), d10 = Days.add(today, -10)
        return [
            ("\(d3) 1800", """
            id: \(d3) 1800
            kind: full
            by: practice
            started: \(d3)T18:00
            theme: experiencias
            otherTheme: identidades
            marks:
              A: 8
              B1: 4
              B2: 4
              C: 4
              total: 20
            summary: A clear description of the festival; the past tense slipped in Part 2 (fue for fui) and the answers in Part 3 were short.
            segments:
              - part: 1
                file: p1.wav
                ms: 62000
                q: ""
                heard: En la foto hay muchas personas en una fiesta. Llevan ropa de colores y bailan en la calle.
                said: En la foto hay mucha personas en una fiesta. Llevan ropa de colores y bailan en la calle.
              - part: 2
                file: p2.wav
                ms: 41000
                q: ¿Qué hiciste el verano pasado?
                heard: El verano pasado fue a la playa con mi familia y comimos paella.
                said: ""
            listening:
              talk:
                mine: 0.62
                me: 103
              diffs:
                - part: 1
                  said: mucha
                  meant: muchas
                  kind: ending
              sounds:
                r:
                  - pero
                  - calle
              soundCounts:
                r: 3
              delivery:
                - part: 1
                  wpm: 94
                  pauses: 3
                  longPauses: 1
                - part: 2
                  wpm: 81
                  pauses: 2
              ears:
                said: true
                sounds: true

            """),
            ("\(d6) 1900", """
            id: \(d6) 1900
            kind: session
            by: tutor
            recording: recording.m4a
            started: \(d6)T19:00
            given:
              total: 7
              max: 10
              comments: Más pasado, y frases más largas.
            turns:
              - start: 0
                end: 4
                who: examiner
                text: ¿Qué hiciste el fin de semana?
              - start: 4
                end: 11
                who: me
                text: El sábado fui al cine con mis amigos y después comimos pizza.
              - start: 11
                end: 15
                who: feedback
                text: Very good, the preterite is right.

            """),
            ("\(d10) 1630", """
            id: \(d10) 1630
            kind: full
            by: teacher
            title: Formative IO
            started: \(d10)T16:30
            theme: identidades
            given:
              A: 9
              B1: 5
              B2: 4
              C: 5
              total: 23
              max: 30
              comments: Good range of vocabulary. Work on the past tenses and on asking questions back.

            """),
        ]
    }

    /// After the sample data is made: the Spanish workstream, set up, with some history.
    @MainActor
    static func prepare(_ store: NexusStore) {
        guard active, store.snapshot.isDataFolder else { return }
        let root = store.folder
        let ws = root.appendingPathComponent(folder + "/workstream.yaml")
        let today = Days.today()
        // an oral three days ago (the laptop runs them), so Today's From Study shows Oral practice; written even when an earlier
        // test already set Spanish up
        let orals = root.appendingPathComponent(folder + "/study/spanish/oral/orals", isDirectory: true)
        writePictures(root)
        ListenDemo.prepare(root)
        if (try? FileManager.default.contentsOfDirectory(atPath: orals.path))?.isEmpty ?? true {
            try? FileManager.default.createDirectory(at: orals, withIntermediateDirectories: true)
            for (id, text) in demoOrals(today) { try? FolderAccess.write(orals.appendingPathComponent(id + "/oral.yaml"), text) }
            if FileManager.default.fileExists(atPath: ws.path) { writeGuide(root); store.reload(); return }
        }
        guard !FileManager.default.fileExists(atPath: ws.path) else { writeGuide(root); return }
        let month = String(today.prefix(7))
        let base = folder + "/"
        var files: [(String, String)] = [
            ("workstream.yaml", "id: spanish-ab\nname: Spanish ab initio\ncolor: orange\nstatus: active\n"),
            ("tasks.yaml", "tasks:\n  - id: es1\n    title: Spanish writing practice\n    due: \(Days.add(today, 3))\n"),
        ]
        files += Spanish.setupFiles().map { ($0.path, $0.text) }
        let at = { (h: Int, m: Int) in String(format: "%@T%02d:%02d:00.000", Days.add(today, -1), h, m) }
        let entries = [
            SpanishCheck.Entry(at: at(17, 2), text: "Mi hermana es muy cansada hoy.", fixed: "Mi hermana está muy cansada hoy.",
                               mistakes: [.init(skill: "ser-estar", wrong: "es", right: "está", why: "A temporary state takes estar.")], structures: ["presente"]),
            SpanishCheck.Entry(at: at(17, 5), text: "El fin de semana pasado fui al cine con mis primos.", good: ["tense.past"], structures: ["pretérito indefinido"]),
            SpanishCheck.Entry(at: at(17, 9), text: "Mañana voy a estudiar para el examen.", structures: ["ir a + infinitivo"]),
            SpanishCheck.Entry(at: at(17, 14), text: "Ayer compre una camiseta para mi madre.", fixed: "Ayer compré una camiseta para mi madre.",
                               mistakes: [.init(skill: "accent.verb", wrong: "compre", right: "compré", why: "The yo form of the preterite ends in -é.")], structures: ["pretérito indefinido"]),
            SpanishCheck.Entry(at: at(17, 20), text: "Me gusta los deportes.", fixed: "Me gustan los deportes.",
                               mistakes: [.init(skill: "gustar", wrong: "gusta", right: "gustan", why: "Gustar agrees with what is liked: los deportes is plural.")], structures: ["gustar-type"]),
        ]
        files.append((Spanish.P.log(month), SpanishCheck.serializeLog(entries)))
        files.append((Spanish.P.stats, SpanishCheck.serializeStats(SpanishCheck.skillStats(entries, now: Date().timeIntervalSince1970 * 1000), nowIso: SpanishLibrary.stamp())))
        let chat = SpanishMemory.Chat(title: "Ser and estar", started: at(18, 0), model: "sonnet", summary: "Practised ser and estar with states and places; mixed up es / está with feelings twice. Next: more feelings with estar.",
                                      skills: ["ser-estar"], taught: ["ser-estar: estar for states and places, ser for what something is"],
                                      messages: [.init(role: "user", text: "Can we practise ser and estar?"),
                                                 .init(role: "tutor", text: "Of course. **Ser** says what something *is*; **estar** says how or where it is right now.\n\n```check\n¿Cómo está tu hermana hoy?\n```"),
                                                 .init(role: "check", text: "My answer: Mi hermana es muy cansada hoy.\nThe checker's correction: Mi hermana está muy cansada hoy.\n- es -> está [ser-estar] A temporary state takes estar."),
                                                 .init(role: "tutor", text: "Close! Tired is a state, so it takes **estar**: *Mi hermana está muy cansada.*")])
        files.append((SpanishMemory.chatPath(base: "", started: chat.started, title: chat.title).dropFirst().description, SpanishMemory.serializeChat(chat)))
        let prompt = SpanishGrade.Prompt(id: "\(today)-1", text: "Acabas de volver de un viaje con tu familia. Escribe un correo electrónico a tu amigo/a contándole adónde fuiste, qué hiciste y qué te gustó más.",
                                         unit: Spanish.currentUnit?.code ?? "", types: ["correo electrónico", "blog", "diario"], source: "Ms. Panhausen, worksheet 3", added: today)
        files.append((Spanish.P.prompts, SpanishGrade.serializePrompts([prompt])))
        files.append((SpanishTextTypes.dir + "/correo-informal.md", guideText))
        files.append((Spanish.P.note("ser-estar"), SpanishMemory.addToNote("", id: "ser-estar", status: "taught", lines: ["Taught: estar for states and places", "Wrote \"es cansada\" for a feeling: está cansada"], day: today, link: "chat")))
        do {
            for (rel, text) in files {
                let u = root.appendingPathComponent(base + rel)
                try FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
                try FolderAccess.write(u, text)
            }
        } catch { store.problem = "The Spanish demo could not be written: \(error.localizedDescription)" }
        store.reload()
        store.didWrite(listChanged: true)
        StudyLibrary.shared.load(store)
    }

    // MARK: canned answers

    static func languageTool(_ text: String) -> [SpanishCheck.LTMatch] {
        let r = (text as NSString).range(of: "mi amigos")
        guard r.location != NSNotFound else { return [] }
        return [.init(offset: r.location, length: r.length, message: "Possible agreement error: the possessive should agree with the noun.", replacements: ["mis amigos"], ruleId: "AGREEMENT_POSTPONED_ADJ", category: "GRAMMAR")]
    }

    static func check(_ text: String) -> String {
        if text.contains("voy a la playa") {
            return #"""
            {"corrected": "Ayer yo fui a la playa con mis amigos y comí un helado.",
             "mistakes": [{"wrong": "voy", "right": "fui", "skill": "tense.past", "why": "Ayer needs the preterite: fui, not the present voy."},
                          {"wrong": "mi amigos", "right": "mis amigos", "skill": "agree.number", "why": "The possessive agrees with the plural noun: mis."},
                          {"wrong": "comi", "right": "comí", "skill": "accent.verb", "why": "The yo form of the preterite of -er verbs ends in -í."}],
             "good": [{"text": "un helado", "skill": "articles", "why": "Right article for a masculine noun."}],
             "structures": [{"name": "pretérito indefinido", "text": "comí"}, {"name": "posesivos", "text": "mis amigos"}],
             "words": [{"word": "Ayer", "lemma": "ayer", "form": "adverb of time", "meaning": "yesterday"},
                       {"word": "voy", "lemma": "ir", "form": "ir, presente, yo", "meaning": "I go"},
                       {"word": "playa", "lemma": "playa", "form": "feminine singular noun", "meaning": "beach"},
                       {"word": "amigos", "lemma": "amigo", "form": "masculine plural noun", "meaning": "friends"},
                       {"word": "comi", "lemma": "comer", "form": "comer, pretérito indefinido, yo", "meaning": "I ate"},
                       {"word": "helado", "lemma": "helado", "form": "masculine singular noun", "meaning": "ice cream"}]}
            """#
        }
        if text.contains("Ayer compre") {   // Writing's demo piece (the UI checks type it)
            return #"{"corrected": "\#(text.replacingOccurrences(of: "compre", with: "compré").replacingOccurrences(of: "\"", with: "'"))", "mistakes": [{"wrong": "compre", "right": "compré", "skill": "accent.verb", "why": "The yo preterite of -ar verbs ends in -é."}], "good": [], "structures": [], "words": []}"#
        }
        if text.contains("fui") {
            return #"{"corrected": "\#(text)", "mistakes": [], "good": [{"text": "fui", "skill": "tense.past", "why": "The preterite for a finished trip."}], "structures": [{"name": "pretérito indefinido", "text": "fui"}], "words": [{"word": "fui", "lemma": "ir", "form": "ir / ser, pretérito indefinido, yo", "meaning": "I went"}, {"word": "Madrid", "lemma": "Madrid", "form": "proper noun", "meaning": "Madrid"}]}"#
        }
        return #"{"corrected": "\#(text.replacingOccurrences(of: "\"", with: "'"))", "mistakes": [], "good": [], "structures": [], "words": []}"#
    }

    /// The tutor: streamed in small pieces.
    static func tutor(_ text: String, turn: Int, onText: @escaping (String) -> Void) async -> String {
        let reply: String
        if text.hasPrefix("My answer:") {
            reply = "¡Muy bien! **Fui** is exactly right for a trip that is over: the preterite tells a finished event.\n\nOne more, a little harder: use two verbs in the past.\n\n```check\n¿Qué hiciste allí? Escribe dos frases.\n```"
        } else if text.contains("structures for all three units") {
            // a reply the way a real one reads (Dec 16 2026): a heading, a table right under a sentence, steps, a quote, Choices
            reply = "## Six structures\nHere are structures that work in all three units. Learn the **bold** parts as set phrases.\n| Structure | Trabajo | Viajes |\n|---|---|---|\n| **Si tuviera la oportunidad,** + conditional (*if I had the chance*) | trabajaría en un hospital | viajaría a Perú |\n| **Espero que** + subjunctive | el trabajo **sea** interesante | **tengas** un buen viaje |\n| **Llevo** + time + *-ando/-iendo* | dos años trabajando aquí | una semana viajando |\n\nHow to form the present subjunctive:\n1. Take the *yo* form.\n2. Drop the **-o**.\n3. Swap the vowel: -ar takes **e**, -er/-ir take **a**.\n\n> Si tuviera la oportunidad, **visitaría** México.\n\n```ui\nroot = Stack([h, c])\nh = Heading(\"Which one is right?\")\nc = Choices([\"Si tuviera tiempo, viajaría\", \"Si tuviera tiempo, viajo\"])\n```"
        } else if text.hasPrefix("Si tuviera tiempo, viajaría") {
            reply = "¡Exacto! *Si tuviera* takes the conditional: **viajaría**."
        } else if text.hasPrefix("Here are some sentences") {
            reply = "Across these, the pattern is the **past tense with ayer** and **accents on the preterite**: *compré*, *comí*. The stress falls on the last syllable, so it needs the accent.\n\n```card\n{\"front\": \"la camiseta\", \"back\": \"the T-shirt\", \"deck\": \"es-nucleo\", \"tags\": [\"pos::sustantivo\"]}\n```\n\nLet's practise it:\n\n```check\n¿Adónde fuiste el verano pasado?\n```"
        } else {
            reply = "Let's work on the **preterite**, the past tense for finished actions. Regular -ar verbs take -é in the *yo* form (*hablé*), -er and -ir verbs take -í (*comí*); *ir* is irregular: *fui*.\n\n```card\n{\"front\": \"la playa\", \"back\": \"the beach\", \"deck\": \"es-viajes\", \"tags\": [\"pos::sustantivo\"], \"example\": \"Fui a la playa.\"}\n```\n\nYour turn:\n\n```check\n¿Adónde fuiste el fin de semana pasado?\n```"
        }
        try? await Task.sleep(for: .milliseconds(900))
        var i = reply.startIndex
        while i < reply.endIndex {
            let j = reply.index(i, offsetBy: 30, limitedBy: reply.endIndex) ?? reply.endIndex
            onText(String(reply[i..<j]))
            i = j
            try? await Task.sleep(for: .milliseconds(15))
        }
        return reply
    }

    static func memory(feedback: String) -> String {
        #"""
        {"title": "The preterite with ir", "summary": "Practised the preterite of ir and regular verbs; got fui right first time. Next: two past verbs in one sentence.",
         "skills": ["tense.past", "accent.verb"], "taught": [{"skill": "tense.past", "what": "the preterite for finished events; ir is irregular (fui)"}],
         "profile": {"strengths": "- The preterite of ir (fui) for a finished trip\n- Articles with nouns", "working": "- Accents on the preterite (compré, comí)\n- ser and estar with feelings",
                     "mistakes": "- Present instead of the preterite after ayer\n- es for a temporary state (está cansada)", "taught": "- The preterite: -é / -í, ir = fui",
                     "next": "- Two past verbs in one sentence\n- Feelings with estar", "learn": "- Short explanations, then a question to answer"},
         "notes": [{"skill": "tense.past", "lines": ["Got fui right for a finished trip", "Wrote voy after ayer: fui"]}]}
        """#
    }

    static func grade() -> String {
        #"""
        {"textType": "correo electrónico", "overall": "A clear, friendly email that answers all three parts; past tenses are mostly right, with a few accent slips.",
         "A": {"mark": 4, "met": ["Basic structures used accurately", "Vocabulary generally appropriate and varied"], "missed": ["Few complex structures"], "evidence": ["fuimos a la playa", "comí paella"], "next": ["Join ideas with porque and aunque."]},
         "B": {"mark": 5, "met": ["All three parts of the task covered", "Ideas developed with details"], "missed": [], "evidence": ["lo que más me gustó fue"], "next": ["Add one more detail to the last paragraph."]},
         "C": {"mark": 3, "met": ["Email conventions: greeting, sign-off", "Informal register suits a friend"], "missed": [], "evidence": ["¡Hola Marta!", "Un abrazo"], "next": []},
         "applied": [], "mistakes": [{"wrong": "compre", "right": "compré", "skill": "accent.verb", "why": "The yo preterite ends in -é."}]}
        """#
    }

    /// Claude's practice prompts (the practice paper's "Claude writes six prompts"), two personal and two mass media.
    static func prompts() -> String {
        #"""
        {"prompts": [
         {"text": "Has pasado un fin de semana en el campo con tu familia. Escribe un texto para contar qué hiciste y qué te gustó. Tipos de texto: blog, diario, correo electrónico", "unit": "G12.1", "kind": "personal"},
         {"text": "Tu amigo quiere visitar tu ciudad. Escribe un texto para invitarle y explicar qué vais a hacer. Tipos de texto: correo electrónico, postal, mensaje", "unit": "G11.2", "kind": "personal"},
         {"text": "Tu colegio organiza una semana de la salud. Escribe un texto para los estudiantes con consejos para comer bien. Tipos de texto: folleto, artículo, anuncio", "unit": "G12.2", "kind": "mass media"},
         {"text": "Has probado una aplicación nueva para estudiar. Escribe un texto para la revista del colegio con tu opinión. Tipos de texto: reseña, artículo, blog", "unit": "G12.3", "kind": "mass media"}]}
        """#
    }

    /// One text type guide, as the laptop writes it (nexus desktop/backend/texttypes/correo-informal.md), for Writing's guide and Text
    /// types: with the rest of the demo, or on its own when an earlier test already set Spanish up (never before workstream.yaml is
    /// there, so the folder is a workstream from its first file on).
    /// Two tagged pictures for a practice oral (drawn here: a beach day and a family meal), when the oral folder has none.
    @MainActor
    static func writePictures(_ root: URL) {
        let dir = root.appendingPathComponent(folder + "/study/spanish/oral/images", isDirectory: true)
        guard !FileManager.default.fileExists(atPath: dir.appendingPathComponent("playa.png").path) else { return }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        func picture(_ sky: UIColor, _ ground: UIColor, _ words: String) -> Foundation.Data? {
            UIGraphicsImageRenderer(size: CGSize(width: 640, height: 420)).image { c in
                sky.setFill(); c.fill(CGRect(x: 0, y: 0, width: 640, height: 260))
                ground.setFill(); c.fill(CGRect(x: 0, y: 260, width: 640, height: 160))
                (words as NSString).draw(at: CGPoint(x: 24, y: 24), withAttributes: [.font: UIFont.boldSystemFont(ofSize: 34), .foregroundColor: UIColor.white])
            }.pngData()
        }
        try? picture(.systemTeal, .systemYellow, "Un día en la playa")?.write(to: dir.appendingPathComponent("playa.png"))
        try? picture(.systemOrange, .brown, "Una comida en familia")?.write(to: dir.appendingPathComponent("familia.png"))
        let yaml = "# The oral's pictures (Spanish › Oral).\nimages:\n  - file: playa.png\n    theme: experiencias\n    topic: Vacaciones\n    about: A family on a beach in summer, with umbrellas and the sea behind.\n  - file: familia.png\n    theme: identidades\n    topic: Comer y beber\n    about: Three generations of a family eating paella at a long table outside.\n"
        try? FolderAccess.write(root.appendingPathComponent(folder + "/study/spanish/oral/images.yaml"), yaml)
    }

    static func writeGuide(_ root: URL) {
        let u = root.appendingPathComponent(folder + "/" + SpanishTextTypes.dir + "/correo-informal.md")
        guard !FileManager.default.fileExists(atPath: u.path) else { return }
        try? FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? FolderAccess.write(u, guideText)
    }

    static let guideText = #"""
    ---
    title: Correo electrónico informal
    english: Informal email
    group: personal
    register: Informal, tú
    matches: [correo electrónico, email, correo, e-mail]
    ---

    ## Structure
    1. **Asunto** (subject line): three to six words that say what the email is about.
    2. **Saludo** (greeting): *Hola, Lucía:* or *Querida Lucía:* (a colon after the name is the Spanish way).
    3. **Opening**: ask how they are, or react to their last message, then say why you are writing.
    4. **Body**: two or three short paragraphs, one idea each (what happened, how it went, what you think).
    5. **Plans or a question**: what you will do next, a suggestion, a question back to your friend.
    6. **Closing line**: ask them to write back.
    7. **Despedida** (sign-off) and your first name: *Un abrazo, Alex*.

    ## Rules
    - Use tú all the way through: te, tu, contigo, ¿y tú? Never switch to usted halfway.
    - A real conversation: ask your friend at least one question and react to things (¡Qué bien! ¡Qué pena!).
    - Open questions and exclamations with ¿ and ¡.
    - Short paragraphs with a blank line between them. Paper 1 takes one mark off B when there are no paragraphs.
    - Mix your tenses on purpose: the past for what happened, the present for how things are, the future or ir a for plans.
    - No address or date: the email adds those itself.
    - 70 to 150 words. The subject, greeting, sign-off and name do not count.
    - Emojis and text-speak (xq, tb) lose marks in an exam: write the words out.

    ## Vocabulary
    ### The email
    - el correo (electrónico) · the email
    - el asunto · the subject line
    - el archivo adjunto · the attachment
    - enviar / mandar · to send
    - responder / contestar · to reply
    - las noticias · news
    ### Greetings and sign-offs
    - Hola, Ana: / Querida Ana: / Querido Pablo: · Hi Ana / Dear Ana / Dear Pablo
    - ¿Qué tal? / ¿Cómo estás? · How are things? / How are you?
    - Un abrazo · A hug (the usual friendly sign-off)
    - Besos / Un beso · Love (close friends, family)
    - Hasta pronto · See you soon
    - Escríbeme pronto · Write soon
    ### Reacting
    - ¡Qué bien! / ¡Qué guay! · How great! / Cool!
    - ¡Qué pena! · What a shame!
    - ¡Qué vergüenza! · How embarrassing!
    - ¡Qué ganas de verte! · I can't wait to see you!

    ## Sentence stems
    ### Opening
    - ¿Qué tal todo? Yo estoy muy bien. · How's everything? I'm very well.
    - Muchas gracias por tu correo. · Thanks a lot for your email.
    - Te escribo para contarte que… · I'm writing to tell you that…
    - ¡Tengo una noticia increíble! · I've got some amazing news!
    - Espero que estés bien. · I hope you're well. [verb.subjuntivo]
    ### What happened
    - El fin de semana pasado fui a… · Last weekend I went to…
    - Esta semana he… · This week I have…
    - Lo mejor fue… / Lo peor fue… · The best thing was… / The worst thing was…
    - Al principio… pero al final… · At first… but in the end…
    ### Opinions and feelings
    - Me encantó porque… · I loved it because…
    - Creo que… / En mi opinión… · I think that… / In my opinion…
    - Estoy muy contento de… · I'm really happy to…
    ### Plans and suggestions
    - El mes que viene voy a… · Next month I'm going to…
    - ¿Te gustaría venir conmigo? · Would you like to come with me?
    - ¿Por qué no vamos a…? · Why don't we go to…?
    - Podríamos… · We could…
    ### Closing
    - ¿Y tú? ¿Qué tal te va? · And you? How's it going?
    - Escríbeme pronto y cuéntame tus noticias. · Write soon and tell me your news.
    - Que lo pases bien. · Have a good time. [verb.subjuntivo]
    - No te olvides de escribirme. · Don't forget to write to me. [verb.imperativo-neg]

    ## Exemplar
    > Has empezado un trabajo a tiempo parcial. Escribe un correo electrónico a tu amiga para contarle cómo es.

    Asunto: ¡Mi primer trabajo!

    Hola, Lucía:

    ¿Qué tal? Te escribo para contarte una noticia: ¡tengo mi primer trabajo! Desde hace dos semanas trabajo en una cafetería cerca de mi casa los sábados y los domingos.

    El primer día fue un poco difícil porque llegaron muchos clientes a la vez y rompí dos tazas. ¡Qué vergüenza! Sin embargo, mis compañeros son muy simpáticos y me han ayudado mucho. Ahora preparo cafés muy rápido.

    Me gusta el trabajo porque hablo con gente nueva y gano mi propio dinero. Con el dinero voy a comprar un billete de avión para visitarte en verano. ¿Qué te parece?

    ¿Y tú? ¿Trabajarías en una cafetería? Escríbeme pronto y cuéntame tus noticias.

    Un abrazo,
    Alex

    ### Why it works
    - Every convention is there: subject, greeting with a colon, paragraphs, a question back, a sign-off and a name (C).
    - tú from start to finish: te escribo, visitarte, ¿y tú?, escríbeme (C, register).
    - Four tenses used on purpose: present (trabajo), indefinido (rompí), perfecto (me han ayudado), ir a (voy a comprar), plus the conditional (¿Trabajarías?) (A).
    - Each paragraph has one job: the news, how it went, why they like it, the question back (B).
    """#
}
