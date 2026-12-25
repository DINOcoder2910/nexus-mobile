import Foundation
import NexusCore

/// The UI check's listening paper (UITests/ListenTests, launched with -NexusSpanishDemo): one whole paper with one marked exam, and
/// what "Claude" answers when a new paper is asked for or written answers are read. No voice is used: a line takes under a second.
enum ListenDemo {
    @MainActor private static var written = false

    /// Once a launch, over what an earlier test left (a sitting, a paper made): the simulator keeps the folder between test classes.
    @MainActor
    static func prepare(_ root: URL) {
        guard !written else { return }
        written = true
        let rel = SpanishDemo.folder + "/study/spanish/listening"
        let dir = root.appendingPathComponent(rel, isDirectory: true)
        try? FileManager.default.removeItem(at: dir)
        let day = Days.add(Days.today(), -2)
        let id = "\(day) 1810"
        let files: [(String, String)] = [
            ("\(id)/paper.yaml", "made: \"\(day)T18:10\"\n" + paper),
            ("\(id)/attempts/\(day) 1902.yaml", "at: \"\(day)T19:02\"\n" + attempt),
        ]
        for (path, text) in files {
            let u = dir.appendingPathComponent(path)
            try? FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? FolderAccess.write(u, text)
        }
        for k in UserDefaults.standard.dictionaryRepresentation().keys where k.hasPrefix("listenSitting:") { UserDefaults.standard.removeObject(forKey: k) }
        SharedBackend.shared.changed(files.map { rel + "/" + $0.0 })
    }

    static let paper = """
    title: "Un verano diferente"
    kind: full
    theme: experiencias
    texts:
      - letter: A
        title: "Una reserva"
        about: "Vas a escuchar una conversación entre una clienta y el recepcionista de un albergue."
        speakers:
          - { name: "Marta", voice: f, accent: es }
          - { name: "Diego", voice: m, accent: es }
        lines:
          - { who: "Diego", text: "Albergue El Faro, buenos días. ¿En qué puedo ayudarle?" }
          - { who: "Marta", text: "Buenos días. Quiero reservar una habitación para tres personas." }
          - { who: "Diego", text: "Muy bien. ¿Para qué fecha?" }
          - { who: "Marta", text: "Para el quince de julio. Vamos a quedarnos cuatro noches." }
          - { who: "Diego", text: "Perfecto. Son treinta euros por persona y el desayuno está incluido." }
          - { who: "Marta", text: "Estupendo. Llegamos en tren, por la tarde." }
        words:
          - { es: "el albergue", en: "hostel" }
          - { es: "reservar", en: "to book" }
        questions:
          - type: gaps
            ask: "Completa el formulario. Usa un máximo de tres palabras en cada espacio."
            items:
              - { n: 1, text: "Nombre del albergue: ___", marks: 1, answers: ["El Faro"], why: "Albergue El Faro, buenos días" }
              - { n: 2, text: "Número de personas: ___", marks: 1, answers: ["tres", "3"], why: "una habitación para tres personas" }
              - { n: 3, text: "Fecha de llegada: el ___ de julio", marks: 1, answers: ["quince", "15"], why: "Para el quince de julio" }
              - { n: 4, text: "Comida incluida: el ___", marks: 1, answers: ["desayuno"], why: "el desayuno está incluido" }
              - { n: 5, text: "Transporte: en ___", marks: 1, answers: ["tren"], why: "Llegamos en tren" }
      - letter: B
        title: "Voluntarios en la playa"
        about: "Vas a escuchar una entrevista con dos jóvenes voluntarios."
        speakers:
          - { name: "Lucía", voice: f, accent: latam }
          - { name: "Andrés", voice: m, accent: latam }
        lines:
          - { who: "Lucía", text: "Este verano limpié la playa de mi pueblo con un grupo de amigos." }
          - { who: "Andrés", text: "Yo enseñé a nadar a los niños. Trabajaba todas las mañanas." }
          - { who: "Lucía", text: "Lo más difícil fue el calor, pero aprendí mucho sobre el mar." }
          - { who: "Andrés", text: "A mí me gustó conocer gente nueva. El año que viene quiero volver." }
          - { who: "Lucía", text: "Yo también quiero volver, y quiero invitar a mi hermana." }
        words:
          - { es: "limpiar", en: "to clean" }
          - { es: "enseñar", en: "to teach" }
        questions:
          - type: who
            ask: "¿Quién lo dice? Elige Lucía, Andrés o los dos."
            options: [{ k: "A", t: "Lucía" }, { k: "B", t: "Andrés" }, { k: "C", t: "Los dos" }]
            items:
              - { n: 6, text: "Limpió la playa.", marks: 1, answers: ["A"], why: "limpié la playa de mi pueblo" }
              - { n: 7, text: "Trabajó con niños.", marks: 1, answers: ["B"], why: "enseñé a nadar a los niños" }
              - { n: 8, text: "Quiere volver.", marks: 1, answers: ["C"], why: "El año que viene quiero volver … Yo también quiero volver" }
              - { n: 9, text: "Conoció a gente nueva.", marks: 1, answers: ["B"], why: "me gustó conocer gente nueva" }
          - type: short
            ask: "Contesta las preguntas."
            items:
              - { n: 10, text: "¿Cuándo trabajaba Andrés?", marks: 1, answers: ["todas las mañanas", "por la mañana"], why: "Trabajaba todas las mañanas" }
              - { n: 11, text: "¿Qué fue lo más difícil para Lucía?", marks: 1, answers: ["el calor"], why: "Lo más difícil fue el calor" }
              - { n: 12, text: "¿A quién quiere invitar Lucía?", marks: 1, answers: ["a su hermana", "su hermana"], why: "quiero invitar a mi hermana" }
          - type: choice
            ask: "Elige la respuesta correcta."
            items:
              - { n: 13, text: "Lucía trabajó con…", marks: 1, options: [{ k: "A", t: "su familia" }, { k: "B", t: "sus amigos" }, { k: "C", t: "sus profesores" }], answers: ["B"], why: "con un grupo de amigos" }
              - { n: 14, text: "Andrés enseñó a…", marks: 1, options: [{ k: "A", t: "nadar" }, { k: "B", t: "cocinar" }, { k: "C", t: "pintar" }], answers: ["A"], why: "enseñé a nadar" }
              - { n: 15, text: "Lucía aprendió sobre…", marks: 1, options: [{ k: "A", t: "la historia" }, { k: "B", t: "el clima" }, { k: "C", t: "el mar" }], answers: ["C"], why: "aprendí mucho sobre el mar" }
      - letter: C
        title: "Radio Joven: un festival en el pueblo"
        about: "Vas a escuchar un programa de radio sobre un festival."
        speakers:
          - { name: "Presentadora", voice: f, accent: es }
        lines:
          - { who: "Presentadora", text: "Hoy hablamos del festival de música de San Mateo, que empieza el viernes." }
          - { who: "Presentadora", text: "La entrada es gratis para los menores de dieciséis años." }
          - { who: "Presentadora", text: "Hay conciertos por la noche y talleres de baile por la tarde." }
          - { who: "Presentadora", text: "Se puede comer comida típica en la plaza, pero no se puede aparcar en el centro." }
          - { who: "Presentadora", text: "Si llueve, los conciertos van a ser en el polideportivo." }
        words:
          - { es: "el taller", en: "workshop" }
          - { es: "aparcar", en: "to park" }
        questions:
          - type: "true"
            ask: "Elige las cinco frases verdaderas."
            pick: 5
            options:
              - { k: "A", t: "El festival es de música." }
              - { k: "B", t: "El festival empieza el domingo." }
              - { k: "C", t: "Los jóvenes de quince años no pagan." }
              - { k: "D", t: "Los conciertos son por la mañana." }
              - { k: "E", t: "Hay clases de baile." }
              - { k: "F", t: "Se puede comer en la plaza." }
              - { k: "G", t: "Es fácil aparcar en el centro." }
              - { k: "H", t: "Hay otro lugar si llueve." }
              - { k: "I", t: "Todos pagan diez euros." }
              - { k: "J", t: "El festival es en la playa." }
            items:
              - { n: 16, text: "", marks: 5, answers: ["A", "C", "E", "F", "H"], why: "A: festival de música · C: gratis para los menores de dieciséis años · E: talleres de baile · F: comer comida típica en la plaza · H: Si llueve" }
          - type: choice
            ask: "Elige la respuesta correcta."
            items:
              - { n: 17, text: "El festival empieza el…", marks: 1, options: [{ k: "A", t: "viernes" }, { k: "B", t: "sábado" }, { k: "C", t: "lunes" }], answers: ["A"], why: "empieza el viernes" }
              - { n: 18, text: "Los talleres son…", marks: 1, options: [{ k: "A", t: "de cocina" }, { k: "B", t: "por la tarde" }, { k: "C", t: "por la noche" }], answers: ["B"], why: "talleres de baile por la tarde" }
              - { n: 19, text: "La comida es…", marks: 1, options: [{ k: "A", t: "cara" }, { k: "B", t: "rápida" }, { k: "C", t: "típica" }], answers: ["C"], why: "comida típica" }
              - { n: 20, text: "Los conciertos son…", marks: 1, options: [{ k: "A", t: "por la noche" }, { k: "B", t: "por la tarde" }, { k: "C", t: "al mediodía" }], answers: ["A"], why: "conciertos por la noche" }
              - { n: 21, text: "Si llueve, los conciertos son en…", marks: 1, options: [{ k: "A", t: "la plaza" }, { k: "B", t: "el polideportivo" }, { k: "C", t: "el instituto" }], answers: ["B"], why: "en el polideportivo" }

    """

    static let attempt = """
    mode: exam
    minutes: 43
    answers:
      "1": "el faro"
      "2": "tres"
      "3": "quince"
      "4": "el desalluno"
      "5": "tren"
      "6": "A"
      "7": "B"
      "8": "A"
      "9": "B"
      "10": "por la mañana"
      "11": "la comida"
      "12": "su hermana"
      "13": "B"
      "14": "A"
      "15": "C"
      "16": ["A", "C", "E", "G", "H"]
      "17": "A"
      "18": "B"
      "19": "C"
      "20": "B"
      "21": "B"
    items:
      "1": { got: 1, max: 1, by: code, note: "" }
      "2": { got: 1, max: 1, by: code, note: "" }
      "3": { got: 1, max: 1, by: code, note: "" }
      "4": { got: 0, max: 1, by: claude, note: "Close, but the word was not clear enough." }
      "5": { got: 1, max: 1, by: code, note: "" }
      "6": { got: 1, max: 1, by: code, note: "" }
      "7": { got: 1, max: 1, by: code, note: "" }
      "8": { got: 0, max: 1, by: code, note: "" }
      "9": { got: 1, max: 1, by: code, note: "" }
      "10": { got: 1, max: 1, by: code, note: "" }
      "11": { got: 0, max: 1, by: claude, note: "Lucía talks about the heat, not the food." }
      "12": { got: 1, max: 1, by: code, note: "" }
      "13": { got: 1, max: 1, by: code, note: "" }
      "14": { got: 1, max: 1, by: code, note: "" }
      "15": { got: 1, max: 1, by: code, note: "" }
      "16": { got: 4, max: 5, by: code, note: "" }
      "17": { got: 1, max: 1, by: code, note: "" }
      "18": { got: 1, max: 1, by: code, note: "" }
      "19": { got: 1, max: 1, by: code, note: "" }
      "20": { got: 0, max: 1, by: code, note: "" }
      "21": { got: 1, max: 1, by: code, note: "" }
    got: 20
    max: 25

    """

    // MARK: "Claude"

    /// The answer for a backend prompt about listening, or nil when it isn't one. A new paper is Text A whatever was asked for (the
    /// check asks for that one), with a script long enough for the backend's own check.
    static func reply(_ prompt: String) -> String? {
        if prompt.contains("(Nexus Spanish listening paper)") { return made }
        guard prompt.contains("(Nexus Spanish listening marks)") else { return nil }
        // every answer left to read gets its mark
        var marks: [String] = []
        for piece in prompt.components(separatedBy: "\"n\":").dropFirst() {
            let n = String(piece.drop(while: { $0 == " " }).prefix(while: { $0.isNumber }))
            if !n.isEmpty && piece.contains("\"student\"") { marks.append("{\"n\": \(n), \"got\": 1, \"note\": \"The meaning is clear.\"}") }
        }
        return "{\"marks\": [" + marks.joined(separator: ", ") + "]}"
    }

    static let made = """
    {"title": "Un curso de cocina", "texts": [{"letter": "A", "title": "Un curso de cocina", "about": "Vas a escuchar una llamada a una escuela de cocina.",
      "speakers": [{"name": "Elena", "voice": "f", "accent": "es"}, {"name": "Pablo", "voice": "m", "accent": "latam"}],
      "lines": [
        {"who": "Elena", "text": "Escuela de cocina La Cuchara, buenas tardes. Soy Elena. ¿En qué puedo ayudarle?"},
        {"who": "Pablo", "text": "Buenas tardes. Me llamo Pablo y quiero información sobre el curso de cocina mexicana para principiantes."},
        {"who": "Elena", "text": "Claro que sí. El curso empieza el lunes, tres de marzo, y dura seis semanas. Hay una clase cada semana."},
        {"who": "Pablo", "text": "Muy bien. ¿A qué hora son las clases? Es que yo trabajo por la mañana en una oficina."},
        {"who": "Elena", "text": "No hay problema, porque las clases son por la tarde, a las siete. Cada clase dura dos horas."},
        {"who": "Pablo", "text": "Perfecto. ¿Y cuánto cuesta el curso completo?"},
        {"who": "Elena", "text": "Cuesta noventa euros, con todos los ingredientes. Solo tiene que traer un delantal."},
        {"who": "Pablo", "text": "Estupendo, quiero apuntarme ahora mismo. Muchas gracias por su ayuda."}],
      "words": [{"es": "el delantal", "en": "apron"}, {"es": "apuntarse", "en": "to sign up"}],
      "questions": [{"type": "gaps", "ask": "Completa la ficha. Usa un máximo de tres palabras.", "items": [
        {"text": "Tipo de cocina: ___", "answers": ["mexicana"], "why": "el curso de cocina mexicana"},
        {"text": "Duración del curso: ___", "answers": ["seis semanas"], "why": "dura seis semanas"},
        {"text": "Hora de las clases: a las ___", "answers": ["siete"], "why": "por la tarde, a las siete"},
        {"text": "Precio: ___ euros", "answers": ["noventa"], "why": "Cuesta noventa euros"},
        {"text": "Hay que traer: un ___", "answers": ["delantal"], "why": "traer un delantal"}]}]}]}
    """
}
