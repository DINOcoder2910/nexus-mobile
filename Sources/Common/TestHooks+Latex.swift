import Foundation
import NexusCore
import UIKit

/// The G14's half of the LaTeX editor, made up for the UI check (`-NexusTestIAs`, UITests/LatexTests): TeX is there, every compile
/// works, and the PDF is one page drawn here.
extension TestHooks {
    nonisolated static var latexDemo: Bool { ProcessInfo.processInfo.arguments.contains("-NexusTestIAs") }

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
