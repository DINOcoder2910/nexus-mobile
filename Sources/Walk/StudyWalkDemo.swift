import Foundation
import NexusCore

/// The UI check's walk: `-NexusWalkDemo` runs a short fixed walk through by itself, `-NexusWalkDemo telling` stands still there, so a
/// picture is always the same. No microphone, voice, Claude or backend, nothing is saved.
enum StudyWalkDemo {
    enum Stage: String { case run, before, asking, listening, checking, telling, right, dontknow, offline, paused, done }

    static let stage: Stage? = {
        let a = ProcessInfo.processInfo.arguments
        guard let i = a.firstIndex(of: "-NexusWalkDemo") else { return nil }
        return a.dropFirst(i + 1).first.flatMap(Stage.init) ?? .run
    }()
    static var active: Bool { stage != nil }

    struct Question {
        var ws, name, unit, topic, lesson, q: String
        /// what a full answer needs, and whether his has it
        var points: [(String, Bool)]
        var model, said, say, add: String
    }

    static let questions: [Question] = [
        Question(ws: "chemistry-hl", name: "Chemistry HL", unit: "S2.1", topic: "Ionic bonding", lesson: "s2-1", q: "Why does magnesium oxide have a higher melting point than sodium chloride?",
                 points: [("The ions have higher charges", true), ("So the attraction between them is stronger", true)],
                 model: "Its ions carry two charges each, so they attract each other more strongly.",
                 said: "the ions have higher charges so the attraction between them is stronger", say: "", add: ""),
        Question(ws: "economics-hl", name: "Economics HL", unit: "2.5", topic: "Elasticity of demand", lesson: "e2-5", q: "Explain why demand for petrol is price inelastic in the short run.",
                 points: [("There are few close substitutes", true), ("It is a necessity for many people", true)],
                 model: "Drivers have few close substitutes and still need to travel.",
                 said: "there are few close substitutes and for many people it is a necessity", say: "", add: ""),
        Question(ws: "chemistry-hl", name: "Chemistry HL", unit: "R2.3", topic: "Dynamic equilibrium", lesson: "r2-3", q: "What is true of a reaction at dynamic equilibrium?",
                 points: [("The forward and reverse rates are equal", true), ("The concentrations stay constant", false), ("The system is closed", false)],
                 model: "In a closed system the forward and reverse rates are equal, so the concentrations stay constant.",
                 said: "it's when the forward and reverse rates are equal so it looks like nothing happens", say: "You had the rates, but not what stays the same.",
                 add: "Because both directions run at the same rate, the concentrations stay constant. That only works in a closed system."),
        Question(ws: "physics-hl", name: "Physics HL", unit: "B.1", topic: "Specific heat capacity", lesson: "b-1", q: "What does a high specific heat capacity mean for how a material warms up?",
                 points: [("It takes more energy for each degree", true)], model: "It takes more energy to warm each kilogram by one degree.",
                 said: "it takes more energy for each degree", say: "", add: ""),
    ]

    static var items: [StudyWalk.Item] {
        questions.compactMap { q in
            StudyWalk.Item(.object([
                ("key", .string("\(q.ws)|\(q.lesson)|q1")), ("ws", .string(q.ws)), ("name", .string(q.name)), ("kind", .string("check")),
                ("lesson", .object([("id", .string(q.lesson)), ("title", .string(q.topic))])), ("check", .string("q1")),
                ("unit", .object([("code", .string(q.unit)), ("title", .string(q.topic))])), ("topic", .string(q.topic)), ("q", .string(q.q)),
                ("marks", .number(Double(q.points.count))), ("points", .array(q.points.map { .object([("text", .string($0.0))]) })), ("exact", .bool(true)),
                ("model", .string(q.model)), ("seconds", .number(45)), ("reason", .string("Weak: 41% on the Mastery map")),
            ]))
        }
    }

    static func said(_ item: StudyWalk.Item) -> String { questions.first { $0.q == item.q }?.said ?? "" }

    static func result(_ item: StudyWalk.Item, rough: Bool = false) -> StudyWalk.Result? {
        guard let q = questions.first(where: { $0.q == item.q }) else { return nil }
        let points: [JSONValue] = q.points.map { .object([("text", .string($0.0)), ("got", .bool($0.1))]) }
        return StudyWalk.Result(.object([("points", .array(points)), ("say", .string(q.say)), ("add", .string(q.add)), ("rough", .bool(rough))]))
    }

    static let subjects: [StudyWalk.Subject] = [
        .init(id: "chemistry-hl", name: "Chemistry HL", count: 142, minutes: 130), .init(id: "economics-hl", name: "Economics HL", count: 191, minutes: 210),
        .init(id: "physics-hl", name: "Physics HL", count: 54, minutes: 48),
    ]

    /// The walk brought to where a picture is taken, on a clock of its own: two right answers, 11 minutes, then the third question.
    @MainActor static func play(_ walk: StudyWalk, _ hands: Hands, to stage: Stage) {
        var now = 0.0
        func pass(_ seconds: Double, step: Double = 5) { let end = now + seconds; while now < end { now += step; walk.tick(now: now) } }
        func spoken() { now += 1; if let id = hands.saying { hands.saying = nil; walk.spoke(id, now: now) } }
        func answer(rough: Bool = false) {
            guard let item = walk.item else { return }
            walk.heard(said(item), now: now)
            pass(3, step: 0.5)
            if let id = hands.checking { walk.checked(id, result(item, rough: rough), quick: rough ? .offline : nil, now: now) }
        }
        walk.begin(items, now: now)
        if stage == .right { pass(300); spoken(); answer(); return }
        for _ in 0..<2 { pass(330); spoken(); answer(); spoken(); pass(3, step: 0.5) }
        guard let item = walk.item, stage != .asking else { return }
        spoken()
        switch stage {
        case .listening: walk.heard(said(item), now: now)
        case .checking: walk.heard(said(item), now: now); pass(3, step: 0.5)
        case .telling: answer()
        case .offline: answer(rough: true)
        case .dontknow: walk.heard("I don't know", now: now); pass(2, step: 0.5)
        case .paused: walk.heard(said(item), now: now); walk.pause(now: now)
        case .done: answer(); walk.end(aloud: false, now: now)
        default: break
        }
    }

    /// Stands in for the voice, the microphone and the check.
    @MainActor final class Hands: StudyWalkHands {
        var saying: Int?
        var checking: Int?
        func say(_ lines: [String], id: Int) { saying = id }
        func hush() { saying = nil }
        func fresh() {}
        func check(_ item: StudyWalk.Item, said: String, id: Int) { checking = id }
        func forget(_ id: Int) { checking = nil }
        func keep(_ record: StudyWalkRecord) {}
        func more(than keys: [String]) {}
        func stopped() {}
    }
}
