import Foundation
import NexusCore

/// A screen by its View map name (tools/viewmap: "screen/today" is "today"), for the link `nexus://screen/<name>`: the UI check's
/// width test (UITests/WidthTests) opens every screen this way, and any link can name a screen the same way. Screens of one
/// class or project take the first one there is ("subject" a class, "project" a side project), or the class the link names
/// (`nexus://screen/bank?class=chemistry-hl`). Unknown names open nothing.
extension Screen {
    @MainActor
    static func named(_ name: String, _ store: NexusStore, of classId: String? = nil) -> Screen? {
        let streams = store.snapshot.workstreams.values.sorted { $0.id < $1.id }
        let aClass = streams.first { $0.kind == "class" && (classId == nil || $0.id == classId) }?.id
        let aProject = streams.first { $0.kind == "project" }?.id
        switch name {
        case "today": return .today
        case "planner": return .planner
        case "calendar": return .calendar
        case "tasks": return .tasks
        case "someday": return .someday
        case "inbox": return .inbox
        case "settings": return .settings
        case "study": return .study
        case "ideas": return .ideas
        case "time": return .time
        case "home": return .home
        case "guide": return .guide
        case "files": return .files("")
        case "claude": return .claude
        case "applications": return .applications
        case "recordings": return .recordings
        case "drop": return .drop
        case "mail": return .mail
        case "youtube": return .youtube
        case "browser": return .browser
        case "messages": return .messages
        case "courses": return .courses
        case "canvas": return .canvas
        case "syllabus": return .syllabus
        case "exams": return .exams
        case "studyWalk": return .studyWalk(classId ?? "")
        case "habits": return .habits
        case "sticky", "stickies": return .stickyNotes
        case "ias": return .ias
        case "printer": return .printer
        case "smarthome": return .smartHome
        case "wallet": return .wallet
        case "travel": return .travel
        case "workshop": return .workshop("")
        case "reports": return .reports
        case "clients": return .clients
        case "history": return .history
        case "notices": return .notices
        case "money": return .money
        case "paying": return .paying
        case "spending": return .spending
        case "invoices": return .invoices
        case "budget": return .budget
        case "books": return .books
        case "library": return .library
        case "cards": return .cards(.all)
        case "card": return BrainFiles.read(store.folder).items.first.map { .card($0.id) }
        case "dayPage": return .dayPage(store.today)
        case "voice": return .voice
        case "studio": return .studio("")
        case "second": return .second
        case "mytools": return .mytools("")
        case "brainMap": return .brainMap("")
        case "brainList": return .brainList
        case "subject": return aClass.map { .subject($0) }
        case "project": return aProject.map { .subject($0) }
        case "studyPage": return aClass.map { .studyPage($0) }
        case "bank": return aClass.map { .bank($0, nil) }
        case IntroCourse.id: return store.snapshot.introCourse ? .learn(name, "") : nil
        case "learn": return aClass.map { .learn($0, "") }
        default: return nil
        }
    }
}
