import CoreText
import UIKit
import NexusCore

/// `-NexusTestRedPen` (UITests/RedPenPadTests, RedPenPhoneTests), with `-NexusTestBank`: Claude's marks are made up (BackendClaude asks
/// here instead), and a photo of a made-up answer is ready in the photo sheet, as the simulator has no camera. Everything else is real:
/// the shared backend reads the board, checks the reply and keeps the marked answer. With `-NexusTestRedPenWords` the board's writing is two
/// lines in letters, the first one not read and one word of the second wrong: a question mark, and a ring round that word alone.
extension TestHooks {
    nonisolated static var redPen: Bool { ProcessInfo.processInfo.arguments.contains("-NexusTestRedPen") }

    nonisolated static var redPenWords: Bool { ProcessInfo.processInfo.arguments.contains("-NexusTestRedPenWords") }

    /// Two marks, one of them lost: what the bank check's question 2 is worth.
    nonisolated static func redPenReply(_ system: String) -> String? {
        guard redPen, system.contains("markscheme"), system.contains("\"follows\"") || system.contains("carried forward") else { return nil }
        if redPenWords {
            return #"""
            {"working": "checked", "answer": "strong acids ionise fully\nthe weak acid has more H+", "points": [
              {"need": "M1: strong acids ionise fully", "of": 1, "got": 0, "unsure": true, "why": "The word after ionise is hard to read.", "line": 1},
              {"need": "fewer H⁺ ions in the weak acid", "of": 1, "got": 0, "said": "more H+", "why": "It has less H⁺, as it ionises partly.", "wrong": "more", "line": 2}],
             "reason": "careless", "note": "One line could not be read."}
            """#
        }
        return #"""
        {"working": "checked", "answer": "pH = 3.0\nstrong acids ionise fully", "points": [
          {"need": "M1: strong acids ionise fully", "of": 1, "got": 1, "said": "strong acids ionise fully", "line": 1},
          {"need": "a weak acid ionises partly, so fewer H⁺ ions", "of": 1, "got": 0, "said": "weak acid has less H⁺", "why": "Say that the weak acid ionises only partly.", "slip": "missing-reason", "line": 2}],
         "reason": "careless", "note": "One mark lost: the reason was missing."}
        """#
    }

    /// Made-up marked answers to one question that isn't in the bank, both losing a mark for the same slip, the last five days ago (so it is
    /// due among the mistakes), and nothing else marked; with `-NexusTestRedPenBoard` the bank check's board opens.
    @MainActor static func redPenSeed(_ store: NexusStore) {
        guard redPen else { return }
        if ProcessInfo.processInfo.arguments.contains("-NexusTestDark") {
            BoardTools.shared.dark = .always
            // (again a moment later: the window may not be up yet)
            for wait in [0.0, 1.5] {
                DispatchQueue.main.asyncAfter(deadline: .now() + wait) {
                    for case let scene as UIWindowScene in UIApplication.shared.connectedScenes { scene.windows.forEach { $0.overrideUserInterfaceStyle = .dark } }
                }
            }
        }
        let dir = store.folder.appendingPathComponent("classes/chemistry-hl/study/marked", isDirectory: true)
        try? FileManager.default.removeItem(at: dir)
        for ago in [9, 5] {
            let day = Days.add(Days.today(), -ago)
            let text = """
            at: \(day)T09:14
            via: typed
            by: claude
            question: {"text": "Explain why a buffer resists a change in pH."}
            title: "How a buffer works"
            got: 1
            of: 2
            points:
              - {"need": "The weak acid reacts with added OH⁻", "of": 1, "got": 1, "said": "the acid uses up the OH⁻"}
              - {"need": "The salt's ion reacts with added H⁺", "of": 1, "got": 0, "why": "Say what happens when acid is added.", "slip": "missing-reason"}
            why: careless
            note: "One mark lost: only half of the buffer was explained."
            answer: "The acid uses up the OH⁻ so the pH stays the same."
            scheme: claude
            """
            try? FolderAccess.write(dir.appendingPathComponent("\(day)-09140000\(ago)-aaaa.yaml"), text + "\n")
        }
        guard ProcessInfo.processInfo.arguments.contains("-NexusTestRedPenBoard") else { return }
        let rel = "notebooks/Bank check/Papers/08 Reactivity 3 — Acids and bases/Acids paper 2.board"
        if redPenWords {
            let board = store.folder.appendingPathComponent(rel, isDirectory: true)
            if var c = try? BoardFiles.load(board) {
                c.strokes = redPenLetters("strong acids ionise fully", at: CGPoint(x: 90, y: 215), "a") + redPenLetters("the weak acid has more H+", at: CGPoint(x: 90, y: 262), "b")
                _ = try? BoardFiles.save(c, to: board, write: { u, t in try FolderAccess.write(u, t) })
            }
        }
        store.openBoard = .init(path: rel, focus: nil)
    }

    /// Words as pen strokes, one for each outline of a letter, `at` the left end of the line they stand on.
    @MainActor private static func redPenLetters(_ words: String, at: CGPoint, _ id: String) -> [BoardStroke] {
        let font = UIFont(name: "Noteworthy-Light", size: 26) ?? .systemFont(ofSize: 26)
        var out: [BoardStroke] = []
        var x: CGFloat = at.x
        for ch in words {
            let wide: CGFloat = (String(ch) as NSString).size(withAttributes: [.font: font]).width
            defer { x += wide + 1.5 }
            var unit: [UniChar] = Array(String(ch).utf16)
            var glyph: [CGGlyph] = [0]
            guard ch != " ", CTFontGetGlyphsForCharacters(font as CTFont, &unit, &glyph, 1), let path = CTFontCreatePathForGlyph(font as CTFont, glyph[0], nil) else { continue }
            var runs: [[CGPoint]] = []
            path.applyWithBlock { e in
                let p = e.pointee.points
                let last: CGPoint = runs.last?.last ?? .zero
                switch e.pointee.type {
                case .moveToPoint: runs.append([p[0]])
                case .addLineToPoint: runs[runs.count - 1].append(p[0])
                case .addQuadCurveToPoint:
                    let mid = CGPoint(x: (last.x + 2 * p[0].x + p[1].x) / 4, y: (last.y + 2 * p[0].y + p[1].y) / 4)
                    runs[runs.count - 1] += [mid, p[1]]
                case .addCurveToPoint:
                    let mid = CGPoint(x: (last.x + 3 * p[0].x + 3 * p[1].x + p[2].x) / 8, y: (last.y + 3 * p[0].y + 3 * p[1].y + p[2].y) / 8)
                    runs[runs.count - 1] += [mid, p[2]]
                default: break
                }
            }
            for r in runs where r.count > 2 {
                var pts: [[Double]] = []
                for (i, q) in (r + [r[0]]).enumerated() {
                    pts.append([Double(x + q.x), Double(at.y - q.y), 1, 0, Double.pi / 2, Double(i) * 0.01, 1.4, 1.4, 1])
                }
                out.append(BoardStroke(id: "\(id)\(out.count)", ink: "com.apple.ink.pen", color: "#1F3A93FF", points: pts))
            }
        }
        return out
    }

    /// A made-up answer on lined paper.
    @MainActor static var redPenPhoto: Data? {
        guard redPen else { return nil }
        let size = CGSize(width: 900, height: 620)
        let img = UIGraphicsImageRenderer(size: size).image { c in
            UIColor(white: 0.97, alpha: 1).setFill()
            c.fill(CGRect(origin: .zero, size: size))
            UIColor.systemBlue.withAlphaComponent(0.2).setFill()
            for y in stride(from: 90, to: 620, by: 70) { c.fill(CGRect(x: 0, y: y, width: 900, height: 2)) }
            let font = UIFont(name: "Noteworthy-Light", size: 42) ?? .systemFont(ofSize: 42)
            let words = ["Strong acids ionise fully.", "The weak acid has less H+", "so its pH is higher."]
            for (i, w) in words.enumerated() {
                (w as NSString).draw(at: CGPoint(x: 50, y: 100 + i * 140), withAttributes: [.font: font, .foregroundColor: UIColor(red: 0.1, green: 0.2, blue: 0.5, alpha: 1)])
            }
        }
        return img.jpegData(compressionQuality: 0.8)
    }
}
