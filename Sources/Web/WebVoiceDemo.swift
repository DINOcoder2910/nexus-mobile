import Foundation
import NexusCore

/// The UI check's voice in the Browser (UITests/WebVoiceTests, launched with -NexusWebVoiceDemo and -NexusTestBrowser): a sentence that
/// arrives word by word as Apple's recogniser gives it, a small page with a link, a box and Send, and a canned Claude. Nothing here
/// runs in a normal launch.
@MainActor
enum WebVoiceDemo {
    nonisolated static let active = ProcessInfo.processInfo.arguments.contains("-NexusWebVoiceDemo")

    /// The recogniser's texts, with the last words rewritten as Apple's are; he is in the middle of the last word for a while (the
    /// screenshot mid-sentence).
    static func speak(_ heard: @MainActor (String) -> Void) async {
        let start = ["Scroll", "Scroll town", "Scroll down", "Scroll down, click", "Scroll down, click the lab", "Scroll down, click the lab report", "Scroll down, click the lab report and"]
        let whole = start[start.count - 1] + " write it is ready to Maya"
        try? await Task.sleep(for: .milliseconds(900))
        for t in start { await say(t, 260, heard) }
        for i in 0..<24 { await say(start[start.count - 1] + (i % 2 == 0 ? " right" : " write"), 220, heard) }
        for t in [start[start.count - 1] + " write it is", start[start.count - 1] + " write it is ready", whole] { await say(t, 260, heard) }
    }
    private static func say(_ t: String, _ wait: Int, _ heard: @MainActor (String) -> Void) async {
        if Task.isCancelled { return }
        heard(t)
        try? await Task.sleep(for: .milliseconds(wait))
    }

    /// Claude's reply: the words into the box and Send, by the numbers the page was given with; then what came of it.
    static func reply(_ asked: String, onText: @escaping @Sendable (String) -> Void) async -> ClaudeReply {
        func ref(_ name: String) -> String {
            let line = asked.split(separator: "\n").last { $0.hasPrefix("[") && $0.contains("“\(name)”") } ?? ""
            return line.dropFirst().split(separator: "]").first.map(String.init) ?? "0"
        }
        let text = asked.contains("It is ready") || !asked.contains("“Message to Maya”") ? "say Sent to Maya.\ndone\n" : "type \(ref("Message to Maya")) It is ready\nclick \(ref("Send"))\nsay It is on its way to Maya.\ndone\n"
        try? await Task.sleep(for: .milliseconds(500))
        for l in text.split(separator: "\n") {
            onText(l + "\n")
            try? await Task.sleep(for: .milliseconds(120))
        }
        return ClaudeReply(text: text, model: "demo", mode: .api, msToFirstText: 500)
    }

    /// The page: long enough to scroll, everything the sentence names in sight.
    static let html = """
    <html><head><title>Chemistry lab</title><meta name=viewport content='width=device-width'></head>
    <body style='font:19px -apple-system;padding:24px;line-height:1.5'><h1>Chemistry lab</h1>
    <p><a href='#report' onclick="document.getElementById('open').textContent='Lab report: enzymes is open'">Lab report</a> &nbsp; <a href='#notes'>Notes</a></p>
    <p id=open></p>
    <form onsubmit="event.preventDefault();document.getElementById('sent').textContent='Sent: '+document.getElementById('m').value">
    <p><input id=m aria-label='Message to Maya' placeholder='Message to Maya' style='font:inherit;padding:8px;width:60%'> <button style='font:inherit;padding:8px 14px'>Send</button></p></form>
    <p id=sent></p>
    \((1...14).map { "<p>Step \($0): warm the enzyme for two minutes, add the substrate and note the time the colour takes to change.</p>" }.joined())
    </body></html>
    """
}
