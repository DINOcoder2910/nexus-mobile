import Foundation
import NexusCore

/// `-NexusTestSyllabus`: two made-up university courses with marks (OwnCourseTests), and Claude's answer to a syllabus, so real Claude
/// is never asked. Everybody and everything in it is invented.
enum SyllabusDemo {
    static let active = ProcessInfo.processInfo.arguments.contains("-NexusTestSyllabus")

    /// weights that come to 95, a day with no year and one with no day: three things to look at
    static let reply = """
        ```json
        {"name": {"v": "Linear Systems", "page": 1}, "code": {"v": "ENGR 230", "page": 1}, "term": {"v": "Fall 2099", "page": 1}, "credits": {"v": 3, "page": 1},
         "teachers": [{"name": "Dr Lena Hart", "role": "Instructor", "email": "lhart@example.edu", "office": "Alder Hall 210", "page": 1}],
         "hours": [{"when": "Tue 14:00-15:30", "place": "Alder Hall 210", "who": "Dr Hart", "page": 1}],
         "classes": [{"kind": "Lecture", "days": [1, 3, 5], "start": "09:30", "end": "10:20", "place": "Birch 101", "page": 1}],
         "categories": [{"name": "Homework", "weight": 20, "drop": 2, "page": 1}, {"name": "Quizzes", "weight": 15, "drop": 1, "page": 1}, {"name": "Midterms", "weight": 30, "page": 1}, {"name": "Final exam", "weight": 30, "final": true, "page": 1}],
         "scale": [{"letter": "A", "from": 90, "page": 1}, {"letter": "B", "from": 80, "page": 1}, {"letter": "C", "from": 70, "page": 1}],
         "units": [{"code": "1", "title": "Signals", "when": "Weeks 1-3", "page": 1}, {"code": "2", "title": "Feedback", "when": "Weeks 4-9", "page": 1}],
         "deadlines": [{"title": "Homework 1", "date": "2099-09-04", "said": "Friday, September 4", "noYear": true, "time": "23:59", "category": "Homework", "page": 1},
                       {"title": "Homework 2", "date": "2099-09-11", "said": "September 11, 2099", "time": "23:59", "category": "Homework", "page": 1},
                       {"title": "Design project", "date": "", "said": "week 10", "category": "Homework", "page": 1}],
         "exams": [{"title": "Midterm 1", "date": "2099-10-07", "said": "October 7, 2099", "start": "18:00", "end": "19:30", "place": "Main Hall", "page": 1}],
         "policies": [{"title": "Late work", "text": "A day late costs 10%. Nothing is taken after three days.", "page": 1}]}
        ```
        """
}

extension TestHooks {
    /// `-NexusTestTaught`: two university courses Nexus teaches from scratch, not started (LearnUniTests)
    static func taughtCourses(_ store: NexusStore) {
        if !store.snapshot.isDataFolder { store.makeSample() }
        for (id, name) in [("programming-in-python", "Programming in Python"), ("circuits-and-electronics", "Circuits and electronics")] {
            let dir = store.folder.appendingPathComponent("classes/\(id)")
            // (what a lesson kept in an earlier test of the same simulator)
            try? FileManager.default.removeItem(at: dir)
            try? FolderAccess.write(dir.appendingPathComponent("workstream.yaml"), "id: \(id)\nname: \(name)\nkind: class\ncolor: slate\nstatus: active\n")
            try? FolderAccess.write(dir.appendingPathComponent("tasks.yaml"), "tasks: []\n")
            try? FolderAccess.write(dir.appendingPathComponent("study/units.yaml"), "units:\n  - {code: '1.1', title: 'The first unit'}\n")
        }
        SharedBackend.shared.changed(nil)
        store.reload()
    }

    static func ownCourses(_ store: NexusStore) {
        if !store.snapshot.isDataFolder { store.makeSample() }
        func d(_ n: Int) -> String { Days.add(store.today, n) }
        func write(_ path: String, _ text: String) { try? FolderAccess.write(store.folder.appendingPathComponent(path), text) }
        write("classes/calculus-ii/workstream.yaml", "id: calculus-ii\nname: Calculus II\nkind: class\ncolor: slate\nstatus: active\n")
        write("classes/calculus-ii/tasks.yaml", """
            tasks:
              - id: hw5
                title: Homework 5
                due: \(d(-1))
                done: true

            """)
        write("classes/calculus-ii/study/course.yaml", """
            course: own
            name: 'Calculus II'
            from: 'Its syllabus'
            code: 'MATH 221'
            term: 'Fall 2027'
            credits: 4
            teachers:
              - {name: 'Dr Lena Hart', role: 'Instructor', email: 'lhart@example.edu', office: 'Alder Hall 210'}
              - {name: 'Tom Okoro', role: 'TA', email: 'tokoro@example.edu'}
            office_hours:
              - {when: 'Tue 14:00-15:30', place: 'Alder Hall 210', who: 'Dr Hart'}
            class_times:
              - {kind: 'Lecture', days: [1, 3, 5], start: '09:30', end: '10:20', place: 'Birch 101'}
            policies:
              - {title: 'Late work', text: 'A day late costs 10%. Nothing is taken after three days.'}
              - {title: 'Working together', text: 'Talk about the problems with anyone; write up your own.'}
            syllabus:
              read: '\(d(-30))'
              file: 'files/Syllabus/MATH 221 syllabus.txt'
              tasks:
                - {said: 'Homework 5', task: 'hw5', category: 'Homework'}

            """)
        write("classes/calculus-ii/files/Syllabus/MATH 221 syllabus.txt", "MATH 221, Calculus II. A made-up syllabus.\n")
        write("classes/calculus-ii/study/units.yaml", "units:\n  - {code: '1', title: 'Integration', status: partial}\n  - {code: '2', title: 'Series'}\n")
        write("classes/calculus-ii/grades/grades.yaml", """
            courses:
              - id: own
                own: true
                name: 'Calculus II'
                categories:
                  - {name: 'Homework', weight: 20, drop: 2}
                  - {name: 'Quizzes', weight: 20, drop: 1}
                  - {name: 'Midterms', weight: 30}
                  - {name: 'Final exam', weight: 30, final: true}
                scale:
                  - {letter: 'A', from: 93}
                  - {letter: 'A-', from: 90}
                  - {letter: 'B+', from: 87}
                  - {letter: 'B', from: 83}
                  - {letter: 'C', from: 70}
                  - {letter: 'D', from: 60}
                periods:
                  - name: 'Fall 2027'
                    items:
                      - {id: m1, title: 'Homework 2', category: 'Homework', due: '\(d(-28))', score: 18, max: 20}
                      - {id: m2, title: 'Homework 3', category: 'Homework', due: '\(d(-21))', score: 9, max: 20}
                      - {id: m3, title: 'Homework 4', category: 'Homework', due: '\(d(-14))', score: 19, max: 20}
                      - {id: m4, title: 'Quiz 1', category: 'Quizzes', due: '\(d(-12))', score: 8, max: 10}
                      - {id: m5, title: 'Midterm 1', category: 'Midterms', due: '\(d(-7))', score: 90, max: 100}

            """)
        write("classes/engineering-drawing/workstream.yaml", "id: engineering-drawing\nname: Engineering Drawing\nkind: class\ncolor: slate\nstatus: active\n")
        write("classes/engineering-drawing/tasks.yaml", "tasks: []\n")
        write("classes/engineering-drawing/study/course.yaml", "course: own\nname: 'Engineering Drawing'\ncode: 'ENGR 101'\nterm: 'Fall 2027'\ncredits: 3\nsyllabus:\n  read: '\(d(-30))'\n")
        write("classes/engineering-drawing/grades/grades.yaml", """
            courses:
              - id: own
                own: true
                name: 'Engineering Drawing'
                categories:
                  - {name: 'Drawings', weight: 60}
                  - {name: 'Project', weight: 40}
                scale:
                  - {letter: 'A', from: 93}
                  - {letter: 'B', from: 83}
                periods:
                  - name: 'Fall 2027'
                    items:
                      - {id: m1, title: 'Sheet 1', category: 'Drawings', due: '\(d(-9))', score: 48, max: 50}

            """)
        write("nexus-gpa.yaml", "earlier:\n  - {term: 'Spring 2027', gpa: 3.8, credits: 12}\n")
        SharedBackend.shared.changed(nil)
        store.reload()
        store.toast = nil
    }
}
