import Foundation
import NexusCore
import Observation
import SwiftUI

/// A class's Learn course as the laptop's `learn` command reads it (nexus desktop/backend/src/learn.rs `learn_map`, run here by the
/// shared backend with `peek`, so nothing is written): its units and lessons with what is done, and the lesson to go on with. The
/// rest of the app reads it to point into Learn as the laptop does (nexus desktop/src/learn/entry.ts): Study's "Learn the course"
/// line, a unit's "Learn this unit", Go anywhere's lessons. One read per class and data folder change; a core without Learn has none.
@Observable
final class LearnMap {
    static let shared = LearnMap()

    struct Lesson: Hashable { var id: String; var title: String; var unit: String; var done: Bool }
    struct Unit: Hashable { var code: String; var title: String; var lessons: [Lesson] }
    struct Course: Hashable {
        var units: [Unit] = []
        var done = 0
        var total = 0
        /// the lesson to go on with (the laptop's Continue)
        var next: Lesson?
        var lessons: [Lesson] { units.flatMap(\.lessons) }
        func unit(_ code: String) -> Unit? { units.first { $0.code.caseInsensitiveCompare(code) == .orderedSame && !$0.lessons.isEmpty } }
        /// the unit a bank question sorted under `code` is in: that unit, or the one it sits inside (the laptop's LearnTopicLink)
        func unit(near code: String) -> Unit? {
            let c = code.uppercased()
            return unit(code) ?? units.first { u in
                let x = u.code.uppercased()
                return !u.lessons.isEmpty && (c.hasPrefix(x + ".") || x.hasPrefix(c + "."))
            }
        }
        /// Study's line under "Learn the course", in the laptop's words
        var line: String {
            if let next { return "\(done) of \(total) lessons · next: \(next.title)" }
            return total > 0 ? "all \(total) lessons done" : "every unit: lessons, live figures, checks"
        }
    }

    private(set) var courses: [String: Course] = [:]
    @ObservationIgnored private var read: [String: String] = [:]
    @ObservationIgnored private var busy: Set<String> = []

    /// the university courses Nexus teaches from scratch, by a word in the class's name (the laptop's `UNI` in learn/registry.ts and learn.rs)
    static let university = ["multivariable", "linear algebra", "differential equation", "mechanics of materials", "circuits and electronics", "programming in python"]
    static func isUniversity(_ w: Workstream) -> Bool { isUniversity(w.name + " " + w.folder) }
    static func isUniversity(_ name: String) -> Bool {
        let s = name.lowercased()
        return university.contains { s.contains($0) }
    }
    /// the class has a Learn course (the backend's subject_of: economics, maths, chemistry, physics or a university course, by its name or folder)
    static func learnable(_ w: Workstream) -> Bool {
        let s = (w.name + " " + w.folder).lowercased()
        return isUniversity(w) || ["econ", "math", "chem", "phys"].contains { s.contains($0) }
    }

    /// Reads the class's course for this version of the folder, unless it was read for it or is being read.
    @MainActor
    func load(_ w: Workstream, version: String, folder: URL) async {
        guard Self.learnable(w), read[w.id] != version, !busy.contains(w.id) else { return }
        busy.insert(w.id)
        defer { busy.remove(w.id) }
        let id = w.id
        let v = try? await Task.detached(priority: .utility) {
            try SharedBackend.shared.call("learn", [("ws", .string(id)), ("peek", .bool(true))], folder: folder)
        }.value
        read[id] = version
        guard let v else { return }
        courses[id] = Self.parse(v)
    }

    /// a string or a number as text ("3.1", 3 -> "3")
    static func text(_ x: JSONValue?) -> String {
        if let s = x?.string { return s }
        guard let n = x?.number else { return "" }
        let whole: Double = n.rounded()
        if n == whole { return String(Int(n)) }
        return String(n)
    }

    /// read again next time (the Learn page was left: a lesson may be done now)
    func forget(_ id: String) { read[id] = nil }

    static func parse(_ v: JSONValue) -> Course {
        var c = Course()
        for u in v["units"]?.array ?? [] {
            let code: String = text(u["code"])
            var lessons: [Lesson] = []
            for l in u["lessons"]?.array ?? [] {
                lessons.append(Lesson(id: text(l["id"]), title: text(l["title"]), unit: code, done: l["done"]?.bool ?? false))
            }
            c.units.append(Unit(code: code, title: text(u["title"]), lessons: lessons))
        }
        let all: [Lesson] = c.lessons
        var doneHere = 0
        for l in all where l.done { doneHere += 1 }
        if let n = v["counts"]?["lessons"]?.number { c.total = Int(n) } else { c.total = all.count }
        if let n = v["counts"]?["done"]?.number { c.done = Int(n) } else { c.done = doneHere }
        if let n = v["continue"], n != .null, !text(n["id"]).isEmpty {
            c.next = Lesson(id: text(n["id"]), title: text(n["title"]), unit: text(n["unit"]), done: false)
        }
        return c
    }
}

extension View {
    /// Keeps the class's Learn course read (LearnMap) for the data folder as it is now: on a List or a page, never on a section that
    /// may be empty (a .task on an empty Group never runs, docs/ci-lessons.md).
    func readsLearn(_ w: Workstream?, store: NexusStore) -> some View {
        task(id: "\(w?.id ?? "") \(store.snapshot.loadedAt.timeIntervalSince1970)") {
            if let w { await LearnMap.shared.load(w, version: "\(store.snapshot.loadedAt.timeIntervalSince1970)", folder: store.folder) }
        }
    }
}

/// "Learn this unit" on a unit's page (the laptop's LearnUnitLink beside the unit's In class switch): the unit's Learn lessons done
/// of all and the next one, opening Learn on the unit's lessons. Nothing when the unit has no lessons.
struct LearnUnitSection: View {
    @Environment(NexusStore.self) private var store
    let workstreamId: String
    let code: String

    var body: some View {
        Group {
            if let w = store.workstream(workstreamId), let u = LearnMap.shared.courses[workstreamId]?.unit(code) {
                Section {
                    NavigationLink { LearnView(workstream: w, at: "unit:" + u.code) } label: {
                        HStack(spacing: 12) {
                            LearnRing(done: Self.done(u), total: u.lessons.count).frame(width: 22, height: 22)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Learn this unit")
                                Text(Self.line(u)).font(.nx(.caption)).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .accessibilityIdentifier("learn-unit")
                }
            }
        }
    }
}

extension LearnUnitSection {
    static func done(_ u: LearnMap.Unit) -> Int {
        var n = 0
        for l in u.lessons where l.done { n += 1 }
        return n
    }

    /// "2 of 5 lessons done · next: Electrode potentials"
    static func line(_ u: LearnMap.Unit) -> String {
        let total: Int = u.lessons.count
        let head = "\(done(u)) of \(total) lessons done"
        guard let next = u.lessons.first(where: { !$0.done }) else { return head }
        return "\(head) · next: \(next.title)"
    }
}

/// Lessons done of all, as a ring (the laptop's LearnRing).
struct LearnRing: View {
    let done: Int
    let total: Int

    private var share: Double {
        guard total > 0 else { return 0 }
        let d: Double = Double(done)
        let t: Double = Double(total)
        return d / t
    }

    var body: some View {
        let f: Double = share
        ZStack {
            Circle().stroke(.primary.opacity(0.15), lineWidth: 2.5)
            Circle().trim(from: 0, to: f).stroke(Theme.accent, style: StrokeStyle(lineWidth: 2.5, lineCap: .round)).rotationEffect(.degrees(-90))
        }
        .accessibilityLabel("\(done) of \(total) done")
    }
}

/// "Learn <unit>: <the next lesson>" under a bank question marked Hard (the laptop's LearnTopicLink on its bank card): the first lesson
/// not done of the unit the question is sorted under, else the unit's lessons. Nothing when Learn has none for it.
struct LearnTopicLink: View {
    @Environment(NexusStore.self) private var store
    let workstreamId: String
    let code: String

    var body: some View {
        Group {
            if let w = store.workstream(workstreamId), let u = LearnMap.shared.courses[workstreamId]?.unit(near: code) {
                let next: LearnMap.Lesson? = u.lessons.first(where: { !$0.done })
                NavigationLink { LearnView(workstream: w, at: Self.place(u, next)) } label: {
                    Label(Self.words(u, next), systemImage: "graduationcap")
                        .font(.nx(.caption, .semibold)).foregroundStyle(Theme.accent).lineLimit(1)
                }
                .buttonStyle(.borderless)
                .accessibilityIdentifier("bank-card-learn")
            }
        }
    }
}

extension LearnTopicLink {
    static func place(_ u: LearnMap.Unit, _ next: LearnMap.Lesson?) -> String {
        if let next { return next.id }
        return "unit:\(u.code)"
    }

    static func words(_ u: LearnMap.Unit, _ next: LearnMap.Lesson?) -> String {
        if let next { return "Learn \(u.code): \(next.title)" }
        return "Learn \(u.code)"
    }
}
