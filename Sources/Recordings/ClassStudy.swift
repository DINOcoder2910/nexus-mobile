import SwiftUI
import NexusCore

/// A recorded class joined to Learn and the bank (Dec 9 2026, the laptop's learn/ClassLink.tsx; backend nexus classstudy.rs
/// `classStudy {path}` through SharedBackend): the Learn lesson that matches what the class taught, the unit's other lessons, and
/// the bank's questions on the unit still to try. On a class recording (Study it) and on Today's class card once it has ended
/// (Go over it, from `schoolDay`'s after.recording.study). Matched when read, never stored. The other way (a lesson's "Taught in
/// your class") is the laptop's Learn page itself (learn.html), which asks the app to open the recording.
enum ClassStudy {
    struct Lesson: Identifiable, Hashable { var id = "", title = ""; var done = false; var minutes: Int? }
    struct Bank: Hashable { var unit = ""; var questions = 0, left = 0 }
    struct Found: Hashable {
        var subject = "", subjectName = "", unit = ""
        var lesson: Lesson?
        var lessons: [Lesson] = []
        var bank: Bank?
    }

    static func lesson(_ v: JSONValue?) -> Lesson? {
        guard let v, let at = v["at"]?.string, at.hasPrefix("learn:") else { return nil }
        return Lesson(id: String(at.dropFirst(6)), title: v["title"]?.string ?? "", done: v["done"]?.bool ?? false, minutes: v["minutes"]?.number.map { Int($0) })
    }

    /// nil when the class matched nothing (no subject, or no lesson and no bank)
    static func read(_ v: JSONValue?, subject: String? = nil) -> Found? {
        guard let v, let s = v["subject"]?["id"]?.string ?? subject else { return nil }
        var f = Found(subject: s, subjectName: v["subject"]?["name"]?.string ?? "", unit: v["unit"]?.string ?? "")
        f.lesson = lesson(v["lesson"])
        f.lessons = (v["lessons"]?.array ?? []).compactMap { lesson($0) }
        if let b = v["bank"], let u = b["unit"]?.string { f.bank = Bank(unit: u, questions: Int(b["questions"]?.number ?? 0), left: Int(b["left"]?.number ?? 0)) }
        return f.lesson == nil && f.bank == nil ? nil : f
    }

    static func bankWords(_ b: Bank) -> String {
        b.left > 0 ? "\(b.left) bank question\(b.left == 1 ? "" : "s") on \(b.unit) to try" : "\(b.questions) bank question\(b.questions == 1 ? "" : "s") on \(b.unit)"
    }

    /// the bank opens on the unit's questions (not tried yet, when some are left)
    static func preset(_ f: Found) {
        guard let b = f.bank else { return }
        var x = BankFilter()
        x.unit = b.unit
        if b.left > 0 { x.mark = "none" }
        BankLibrary.shared.filters[f.subject + "|"] = x
    }
}

/// Study it, on a class recording's page
struct ClassStudySection: View {
    let path: String
    /// changes when the class notes do, so it matches again
    var key = ""
    @Environment(NexusStore.self) private var store
    @State private var found: ClassStudy.Found?

    var body: some View {
        Group {
            if let f = found {
                Section {
                    if let l = f.lesson, let w = store.workstream(f.subject) {
                        NavigationLink { LearnView(workstream: w, at: l.id) } label: {
                            Label {
                                HStack {
                                    Text("Learn: **\(l.title)**")
                                    Spacer()
                                    Text(l.done ? "done" : l.minutes.map { "\($0) min" } ?? "").font(.nx(.caption)).foregroundStyle(.secondary)
                                }
                            } icon: { Image(systemName: "graduationcap") }
                        }
                        .accessibilityIdentifier("rec-study-lesson")
                    }
                    if let b = f.bank {
                        NavigationLink { BankView(workstreamId: f.subject).onAppear { ClassStudy.preset(f) } } label: {
                            Label(ClassStudy.bankWords(b), systemImage: "rectangle.stack")
                        }
                        .accessibilityIdentifier("rec-study-bank")
                    }
                    if !f.lessons.isEmpty, let w = store.workstream(f.subject) {
                        ForEach(f.lessons) { l in
                            NavigationLink { LearnView(workstream: w, at: l.id) } label: {
                                Label(l.title, systemImage: l.done ? "checkmark.circle" : "circle.dashed").font(.nx(.subheadline))
                            }
                        }
                    }
                } header: {
                    Text("Study it" + (f.unit.isEmpty ? "" : ", unit \(f.unit) in \(f.subjectName)"))
                } footer: {
                    if !f.lessons.isEmpty { Text("Then the unit's other lessons.") }
                }
                .accessibilityIdentifier("rec-study")
            }
        }
        .task(id: "\(path)|\(key)") {
            let folder = store.folder, p = path
            let v = await Task.detached(priority: .utility) { try? SharedBackend.shared.call("classStudy", [("path", .string(p))], folder: folder) }.value
            found = ClassStudy.read(v)
        }
    }
}

/// Go over it, on Today's class card once the class has ended: its Learn lesson and the unit's bank questions
struct ClassGoOverIt: View {
    let found: ClassStudy.Found
    @Environment(NexusStore.self) private var store
    @State private var lesson: ClassStudy.Lesson?
    @State private var bank = false

    var body: some View {
        HStack(spacing: 8) {
            Text("Go over it:").font(.nx(.subheadline)).foregroundStyle(Kit.muted)
            if let l = found.lesson {
                Button { lesson = l } label: { Label("Learn: \(l.title)", systemImage: "graduationcap").lineLimit(1) }
                    .buttonStyle(KitButtonStyle(kind: .tone, small: true))
                    .accessibilityIdentifier("class-study-lesson")
            }
            if let b = found.bank {
                Button { ClassStudy.preset(found); bank = true } label: { Label(ClassStudy.bankWords(b), systemImage: "rectangle.stack").lineLimit(1) }
                    .buttonStyle(KitButtonStyle(kind: .tone, small: true))
                    .accessibilityIdentifier("class-study-bank")
            }
        }
        .padding(.top, 4)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("class-study")
        .sheet(item: $lesson) { l in
            NavigationStack {
                if let w = store.workstream(found.subject) {
                    LearnView(workstream: w, at: l.id)
                        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Done") { lesson = nil } } }
                }
            }
        }
        .sheet(isPresented: $bank) {
            NavigationStack {
                BankView(workstreamId: found.subject)
                    .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Done") { bank = false } } }
            }
        }
    }
}
