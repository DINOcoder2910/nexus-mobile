import Foundation
import NexusCore
import UIKit

/// The G14's half of the LaTeX editor, made up for the UI check (`-NexusTestIAs`, UITests/LatexTests): TeX is there, every compile
/// works, and the PDF is one page drawn here. With `-NexusTestNoG14` too it isn't there at all, as with no hub set up.
extension TestHooks {
    nonisolated static var latexDemo: Bool { ProcessInfo.processInfo.arguments.contains("-NexusTestIAs") && !ProcessInfo.processInfo.arguments.contains("-NexusTestNoG14") }

    /// A made-up report for the editor's symbols, algebra check, Listen and From Nexus: letters it defines, an align whose third line is
    /// wrong, and a Grapher sheet (nexus boardstudy.rs grapherSave's format). Written by `ias`.
    nonisolated static let latexReport: [(String, String)] = [
        ("reports/roof-garden/latex/main.tex", #"""
        \documentclass{article}
        \usepackage{amsmath}
        \begin{document}
        \section{Rain on the roof garden}
        The roof has to drain in a storm. Let $A$ be the area of the roof in square metres, $r$ the rainfall in millimetres an hour and $s$ the rate the soil soaks it up.
        The outflow $Q$ is never more than the drain can take, $C$:
        \[0 \le Q \le C\]
        \section{Outflow}
        \begin{align}
        Q &= A(r - s) \\
        &= Ar - As \\
        &= Ar + As
        \end{align}
        A larger roof needs a larger drain.
        \end{document}

        """#),
        ("Grapher/Outflow by rainfall.json", #"""
        {
          "format": "nexus-grapher/1",
          "state": {
            "lines": [
              "y = 2x - 3"
            ]
          }
        }

        """#),
    ]

    nonisolated static func latexAnswer(_ body: JSONValue?) -> JSONValue {
        func ok(_ v: [(String, JSONValue)]) -> JSONValue { .object([("ok", .object(v))]) }
        switch body?["cmd"]?.string ?? "" {
        case "latexTool":
            return ok([("state", .string("ready")), ("own", .bool(true))])
        case "latexCompile":
            return ok([("ok", .bool(true)), ("pdf", .object([("url", .string("")), ("at", .number(1)), ("pages", .number(1))])), ("ms", .number(900)),
                       ("issues", .array([])), ("installed", .array([])), ("pages", .number(1))])
        case "latexPdf":
            return ok([("data", .string(latexPdf().base64EncodedString()))])
        case "latexToPdf":
            return ok([("boxes", .array([]))])
        case "latexToSource":
            return .object([("ok", .null)])
        case "latexClaude":
            return ok([("job", .number(1))])
        case "latexClaudeAt":
            return ok([("done", .bool(true)), ("now", .object([("text", .string("Nothing to change here.")), ("steps", .array([])), ("changes", .array([])),
                                                               ("session", .string("demo")), ("kept", .array([])), ("model", .string("demo"))]))])
        case "latexLog":
            return ok([("text", .string("Output written on main.pdf (1 page)."))])
        default:
            return ok([("ok", .bool(true))])
        }
    }

    private nonisolated static func latexPdf() -> Data {
        UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 595, height: 842)).pdfData { c in
            c.beginPage()
            ("The volume of a cone" as NSString).draw(at: CGPoint(x: 72, y: 90), withAttributes: [.font: UIFont.boldSystemFont(ofSize: 24)])
            ("Made up for the test" as NSString).draw(at: CGPoint(x: 72, y: 130), withAttributes: [.font: UIFont.systemFont(ofSize: 14)])
        }
    }
}
