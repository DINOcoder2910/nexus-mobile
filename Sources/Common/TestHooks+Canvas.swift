import Foundation
import NexusCore

extension TestHooks {
    /// `-NexusTestCanvas` (UITests/CanvasPadTests, CanvasPhoneTests): sample data with two university courses, and the ledger a laptop
    /// that keeps Canvas would have synced (nexus docs/data-format.md "Canvas's assignments"; made up): a new course, a problem set
    /// Canvas moved, one gone from it, one thrown away here, one course left out. Made again at every launch.
    /// `-NexusTestNoCanvas`: the same courses, Canvas never set up.
    static func canvas(_ store: NexusStore, on: Bool) {
        if !store.snapshot.isDataFolder { store.makeSample() }
        func day(_ n: Int) -> String { Days.add(store.today, n) }
        let site = "https://canvas.example.edu/courses/123/assignments"
        var files: [(String, String)] = [
            ("classes/linear-algebra/workstream.yaml", "id: linear-algebra\nname: Linear Algebra\ncolor: blue\nstatus: active\n"),
            ("classes/linear-algebra/tasks.yaml", """
            tasks:
              - id: cnv1
                title: Problem set 3
                due: \(day(5))
                note: Due at 17:00.
                source: {url: '\(site)/31', label: Canvas}
              - id: cnv2
                title: Problem set 4
                due: \(day(10))
                source: {url: '\(site)/32', label: Canvas}
              - id: cnv3
                title: Midterm review sheet
                due: \(day(13))
                source: {url: '\(site)/33', label: Canvas}

            """),
            ("classes/mechanics/workstream.yaml", "id: mechanics\nname: Mechanics\ncolor: teal\nstatus: active\n"),
            ("classes/mechanics/tasks.yaml", "tasks: []\n"),
            ("classes/mechanics/study/course.yaml", "code: PHYS 150\n"),
        ]
        if on {
            files.append(("study/canvas.yaml", """
            by: 'zephyrus-duo'
            courses:
              - {id: 'canvas.example.edu/course_123', code: 'Fall27-MATH-221-01', subject: 'linear-algebra'}
              - {id: 'canvas.example.edu/course_124', code: 'F27 Library orientation', leave: true}
              - {id: 'canvas.example.edu/course_125', code: 'PHYS-150-LEC'}
            assignments:
              - {id: 'canvas.example.edu/assignment_31', course: 'canvas.example.edu/course_123', task: 'cnv1', title: 'Problem set 3', due: \(day(5)), time: '17:00', url: '\(site)/31'}
              - {id: 'canvas.example.edu/assignment_32', course: 'canvas.example.edu/course_123', task: 'cnv2', title: 'Problem set 4', due: \(day(9)), url: '\(site)/32', nowDue: \(day(12)), nowTime: '17:00'}
              - {id: 'canvas.example.edu/assignment_33', course: 'canvas.example.edu/course_123', task: 'cnv3', title: 'Midterm review sheet', due: \(day(13)), url: '\(site)/33', gone: 'yes'}
              - {id: 'canvas.example.edu/assignment_36', course: 'canvas.example.edu/course_123', task: 'cnv6', title: 'Problem set 6', due: \(day(25)), time: '17:00', url: '\(site)/36'}

            """))
        } else {
            try? FileManager.default.removeItem(at: store.folder.appendingPathComponent("study/canvas.yaml"))
        }
        for (rel, text) in files { try? FolderAccess.write(store.folder.appendingPathComponent(rel), text) }
        SharedBackend.shared.changed(nil)
        store.didWrite(listChanged: true)
        store.reload()
    }
}
