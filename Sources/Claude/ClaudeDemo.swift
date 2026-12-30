import Foundation
import NexusCore

/// The screenshots' Claude (UITests/ClaudeChatUITests and ClaudeChatPhoneTests, launched with -NexusClaudeDemo): canned replies in place
/// of Claude, made from what the app sends, so the simulator photographs real turns on the sample data: a look-up, a proposed change,
/// Plan with Claude placing a slipped task, the day brief. Nothing here runs in a normal launch.
enum ClaudeDemo {
    static let active = ProcessInfo.processInfo.arguments.contains("-NexusClaudeDemo")
    /// Its conversations aren't kept, unless a check looks at what is (WalletClaudeTests).
    static let keeps = !active || ProcessInfo.processInfo.arguments.contains("-NexusTestClaudeKept")

    static func stream(_ req: ClaudeRequest, onText: @escaping (String) -> Void) async -> ClaudeReply {
        let text = reply(req)
        try? await Task.sleep(for: .milliseconds(700))
        var i = text.startIndex
        while i < text.endIndex {
            let j = text.index(i, offsetBy: 24, limitedBy: text.endIndex) ?? text.endIndex
            onText(String(text[i..<j]))
            i = j
            try? await Task.sleep(for: .milliseconds(15))
        }
        return ClaudeReply(text: text, model: "demo", mode: .api, msToFirstText: 700, stopReason: "end_turn")
    }

    /// Economics' Paper 1 marking and drill (EconPaper1.swift, UITests/EconTests), as the marking prompt asks for them.
    static let econGrade = #"{"a": {"mark": 7, "band": "7-8", "met": ["Defines aggregate demand and inflation accurately", "An AD/AS diagram, labelled"], "missed": ["The diagram's shift isn't explained in the text"], "next": ["Name the new equilibrium (P2, Y2) and walk through it"]}, "b": {"mark": 10, "band": "10-12", "met": ["Two sides weighed", "A real example (India's 2022 rate rises)"], "missed": ["The judgement doesn't say what it depends on"], "next": ["End with what the answer depends on: time lags, the size of the output gap"]}, "elements": [{"part": "a", "key": "terms", "verdict": "strong", "comment": "Both terms defined"}, {"part": "a", "key": "diagram", "verdict": "partial", "comment": "Drawn, not explained"}, {"part": "b", "key": "evaluation", "verdict": "partial", "comment": "One-sided in places"}, {"part": "b", "key": "judgement", "verdict": "missing", "comment": "No final judgement"}], "notes": [], "habits": [], "overall": "A clear part (a); part (b) needs a judgement that says what it depends on."}"#
    static let econExamples = #"{"examples": [{"title": "RBI holds the repo rate at 6.5%", "country": "India", "year": "2024", "what": "The Reserve Bank of India kept its policy rate at 6.5% through 2024 to bring inflation back towards its 4% target while growth stayed strong.", "numbers": "repo 6.5%; CPI inflation 5.1% (2024)", "use": ["monetary policy", "inflation targeting"], "source": "Reserve Bank of India", "url": "https://www.rbi.org.in"}]}"#
    static let econDrill = #"{"score": 3, "used": ["short run vs long run", "stakeholders"], "missed": ["priorities"], "comment": "Balanced, with an example; the judgement could say what it depends on.", "next": "Finish with 'it depends on…' and name the condition."}"#

    static func reply(_ req: ClaudeRequest) -> String {
        if req.system == DayBrief.system { return brief }
        // Nexus PDF's All tools (PdfToolsReading.swift, UITests/PdfToolsTests)
        if req.system == PdfTClaude.askSystem { return "A catalyst gives the reaction a route with a lower activation energy, so more collisions succeed [p. 1]. The Arrhenius plot gives the activation energy [p. 2]." }
        if req.system == PdfTClaude.translateSystem { return "Hoja de trabajo de cinética\n\n1. Define la constante de velocidad k y da sus unidades para una reacción de segundo orden." }
        // its mind map and its translation in the page's layout (PdfMindMapView, PdfTranslation; the laptop's own questions)
        if req.system.contains("mind maps for a student") { return pdfMap }
        if req.system.contains("translate documents faithfully") { return pdfPieces(req.messages.last?.text ?? "") }
        if req.system == PdfTClaude.cardsSystem { return "What does a catalyst do? — Gives a route with a lower activation energy\nWhat is the rate-determining step? — The slowest step of a mechanism" }
        let last = req.messages.last?.text ?? ""
        if last.contains(ClaudeChat.planHead) { return plan(last) }
        if last.contains("(Nexus Econ grade)") { return econGrade }
        if last.contains("(Nexus Econ drill)") { return econDrill }
        if last.contains("(Nexus Econ examples)") { return econExamples }
        if let said = inWallet(req) { return said }
        if let did = acting(req) { return did }
        // Claude's answers with Nexus parts (Dec 15 2026): told about ```ui blocks it answers with one; off, in words
        if last.contains("How did my week go") { return req.system.contains("```ui") ? weekParts : "A steady week: 11.5 hours, most of it Chemistry. Shall I plan next week?" }
        if last.contains("Plan next week") && !last.contains("<result") { return "I'll plan next week around Chemistry when you open Plan with Claude on Today." }
        if let inbox = result("read inbox.yaml", in: last) { return fileInbox(inbox) }
        return "I'll look at your Inbox first.\n<read path=\"inbox.yaml\"/>"
    }

    /// Claude in the made-up Wallet: reads the insurance's hidden number (after a file of his when the message says "Inbox", which makes the
    /// conversation one that has read from outside), renames a card, or says what it still sees.
    static func inWallet(_ req: ClaudeRequest) -> String? {
        let last = req.messages.last?.text ?? ""
        let asked = req.messages.last { $0.role == "user" && !$0.text.hasPrefix("<result of=") }?.text ?? ""
        if asked.contains("still see the number") {
            return req.messages.contains { $0.text.contains("SAMPLE-policy") } ? "Yes, I still see it." : "No, there are only dots now."
        }
        let rename = asked.contains("Rename the bank card")
        guard asked.contains("insurance number") || rename else { return nil }
        guard req.system.contains("wallet_find") else { return "There is no Wallet here." }
        if last.contains("The Wallet is closed") { return "I’d look for the travel insurance. Open the Wallet, then ask me again." }
        if last.contains("He pressed Not now") { return "All right, I’ll leave it." }
        if last.contains("<result of=\"do wallet_change\">") { return "It’s called Main card now." }
        if let read = result("do wallet_read", in: last) {
            guard let v = try? JSONValue.parse(read), let n = v["hidden"]?.string else { return "I couldn’t read it. \(read)" }
            // (as a person would write it out, so the dots have spaces to see through)
            return "The number is \(n.replacingOccurrences(of: "-", with: " - "))."
        }
        if let found = result("do wallet_find", in: last) {
            guard let v = try? JSONValue.parse(found.components(separatedBy: "\n")[0]), let id = v["id"]?.string else { return "I can’t find it. \(found)" }
            return rename ? "<do action=\"wallet_change\">{\"id\": \"\(id)\", \"name\": \"Main card\"}</do>" : "<do action=\"wallet_read\">{\"id\": \"\(id)\", \"secret\": \"hidden\"}</do>"
        }
        // (not "Inbox" alone: the first message carries how many are in the Inbox)
        if asked.contains("Look at my Inbox"), !last.contains("<result of=") { return "<read path=\"inbox.yaml\"/>" }
        return "<do action=\"wallet_find\">{\"words\": \"\(rename ? "Sample Bank" : "insurance")\"}</do>"
    }

    /// Claude doing things in Nexus (ClaudeDo, Dec 23 2026): it finds a task and ticks it, looks whether it is open, or proposes an event;
    /// nil for any other message. What the user asked is their last message that isn't a tool's answer.
    static func acting(_ req: ClaudeRequest) -> String? {
        let last = req.messages.last?.text ?? ""
        let asked = req.messages.last { $0.role == "user" && !$0.text.hasPrefix("<result of=") }?.text ?? ""
        if asked.contains("dentist") {
            if last.contains("<result of=\"do calendar_add\">") { return "It’s on the card: accept it and it goes on your calendar." }
            let day = Days.add(Days.today(), 1)
            return "I’ll put it in.\n<do action=\"calendar_add\">{\"events\": [{\"title\": \"Dentist\", \"day\": \"\(day)\", \"start\": \"15:00\", \"end\": \"15:30\", \"where\": \"High Street\"}]}</do>"
        }
        let tick = asked.contains("Tick the redox"), look = asked.contains("redox worksheet still open")
        guard tick || look else { return nil }
        if last.contains("<result of=\"do task_change\">") {
            return last.contains("It didn't work") ? "I couldn’t tick it. \(last)" : "Done, the Redox worksheet is ticked."
        }
        if let found = result("do task_find", in: last) {
            let line = found.components(separatedBy: "\n").first { $0.contains("edox worksheet") } ?? ""
            if look { return line.isEmpty ? "No, it is ticked." : "Yes, it is still open." }
            guard let colon = line.firstIndex(of: ":") else { return "I can’t find it. \(found)" }
            return "<do action=\"task_change\">{\"action\": \"done\", \"id\": \"\(line[..<colon])\"}</do>"
        }
        return "<do action=\"task_find\">{\"q\": \"redox worksheet\"}</do>"
    }

    static let pdfMap = #"{"subject":"Rates of reaction","branches":[{"text":"Rate law","page":1,"children":[{"text":"Rate constant k","page":1,"children":[{"text":"Units depend on the order","page":1}]},{"text":"Order from initial rates","page":1,"children":[]}]},{"text":"Catalysts","page":1,"children":[{"text":"Lower activation energy","page":1,"children":[]},{"text":"Another route","page":1,"children":[]}]},{"text":"Arrhenius plot","page":2,"children":[{"text":"Gradient is -Ea/R","page":2,"children":[]},{"text":"ln k against 1/T","page":2,"children":[]}]},{"text":"Mechanisms","page":2,"children":[{"text":"Rate-determining step","page":2,"children":[]}]}]}"#

    /// each numbered piece answered with Spanish words about as long as it is
    static func pdfPieces(_ prompt: String) -> String {
        let spanish = "la velocidad de la reacción depende de la temperatura y de la concentración de cada reactivo en la mezcla".split(separator: " ").map(String.init)
        var out: [String] = []
        for line in prompt.components(separatedBy: "\n") where line.hasPrefix("[") {
            guard let end = line.firstIndex(of: "]"), let n = Int(line[line.index(after: line.startIndex)..<end]) else { continue }
            let count = max(1, line[line.index(after: end)...].split(separator: " ").count)
            let words = (0..<count).map { spanish[$0 % spanish.count] }.joined(separator: " ")
            out.append("[\(n)] \(words.prefix(1).uppercased() + words.dropFirst()).")
        }
        return (out + ["[end]"]).joined(separator: "\n")
    }

    static let weekParts = """
    A steady week. Chemistry took the most time.
    ```ui
    root = Stack([h, nums, t, c, tasks, pick])
    h = Heading("This week")
    nums = Row([Stat("Studied", "11.5 h", "2 h more than last week"), Progress("Tasks done", 9, 12)])
    t = Table(["Subject", "Hours", "Tasks done"], [["Chemistry", 4.5, 3], ["Maths", 3, 4], ["Physics", 2.5, 1], ["English", 1.5, 1]])
    c = Chart("bar", ["Mon", "Tue", "Wed", "Thu", "Fri"], [Series("Hours", [2, 1.5, 3, 2.5, 2.5])])
    tasks = Tasks([Task("Redox worksheet")])
    pick = Choices(["Plan next week", "Leave it"])
    ```
    Shall I plan next week around Chemistry?
    """

    static let brief = "Redox worksheet and the physics questions make up your day, with the Physics HW sheet due in two days. Reading 4.2 on waves slipped from two days ago; I can place it this afternoon with you. Ms Sutton has had the lab report for three days."

    /// The text of a `<result of="…">` block in a message.
    static func result(_ of: String, in text: String) -> String? {
        guard let a = text.range(of: "<result of=\"\(of)\">\n"), let b = text.range(of: "\n</result>", range: a.upperBound..<text.endIndex) else { return nil }
        return String(text[a.upperBound..<b.lowerBound])
    }

    static func fileInbox(_ inbox: String) -> String {
        let lines = inbox.components(separatedBy: "\n")
        let starts = lines.indices.filter { lines[$0].trimmingCharacters(in: .whitespaces).hasPrefix("- id:") }
        // the first task with no deadline yet (adding a second `due:` would break the file: train 4 run 9, the sample's first
        // Inbox task came with one)
        let undated = starts.first { k in
            let next = starts.first { $0 > k } ?? lines.count
            return !lines[(k + 1)..<next].contains { $0.trimmingCharacters(in: .whitespaces).hasPrefix("due:") }
        }
        guard let k = undated ?? starts.first, k + 1 < lines.count else {
            return "Your Inbox is empty, so there is nothing to file."
        }
        if undated == nil { return "Everything in your Inbox already has a deadline, so there is nothing to file." }
        let title = lines[k + 1].trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "title: ", with: "")
        let indent = String(lines[k + 1].prefix { $0 == " " })
        let tomorrow = Days.add(Days.today(), 1)
        return """
        One thing is waiting to be filed: **\(title)**. It doesn't belong to a class yet, so I'd keep it in the Inbox and give it a deadline of tomorrow, so it shows on Today:
        <edit path="inbox.yaml">
        <old>
        \(lines[k])
        \(lines[k + 1])
        </old>
        <new>
        \(lines[k])
        \(lines[k + 1])
        \(indent)due: \(tomorrow)
        </new>
        </edit>
        *Learn to juggle* stays in Someday.
        """
    }

    /// Plan with Claude: each slipped task gets the next free half hour (or its length) today.
    static func plan(_ prompt: String) -> String {
        let today = prompt.components(separatedBy: "Today is ").dropFirst().first.map { String($0.prefix(10)) } ?? Days.today()
        var start = 16 * 60 + 30
        if let free = prompt.components(separatedBy: "Free today: ").dropFirst().first, let first = free.split(separator: ",").first,
           let dash = first.firstIndex(of: "-"), let m = DayLayout.minutes(String(first[..<dash])) { start = max(m, 9 * 60) }
        var out: [String] = []
        var placed: [String] = []
        for line in prompt.components(separatedBy: "\n") where line.hasPrefix("- ") {
            // - <id> "<title>" in <path>, about <n>m
            let parts = line.dropFirst(2).split(separator: " ", maxSplits: 1)
            guard parts.count == 2, let inAt = line.range(of: "\" in "), let about = line.range(of: ", about ") else { continue }
            let id = String(parts[0])
            let path = String(line[inAt.upperBound..<about.lowerBound])
            let mins = Int(line[about.upperBound...].dropLast()) ?? 30
            guard let file = result("read \(path)", in: prompt), let edit = placeEdit(id: id, file: file, at: "\(today) \(DayLayout.hhmm(start))") else { continue }
            out.append("<edit path=\"\(path)\">\n<old>\n\(edit.old)\n</old>\n<new>\n\(edit.new)\n</new>\n</edit>")
            placed.append(String(line[line.index(after: line.firstIndex(of: "\"")!)..<inAt.lowerBound]) + " at " + DayLayout.hhmm(start))
            start += max(30, (mins + 4) / 5 * 5)
        }
        if out.isEmpty { return "Nothing slipped that I could place today." }
        return "I put \(placed.joined(separator: " and ")) into today's free time.\n" + out.joined(separator: "\n") + "\nEverything fitted."
    }

    /// The lines of task `id` up to its plan (or its title), and the same with `entry` added to its plan.
    static func placeEdit(id: String, file: String, at entry: String) -> (old: String, new: String)? {
        let lines = file.components(separatedBy: "\n")
        guard let k = lines.firstIndex(where: { $0.trimmingCharacters(in: .whitespaces) == "- id: \(id)" }) else { return nil }
        let field = String(repeating: " ", count: lines[k].prefix { $0 == " " }.count + 2)
        var end = k
        var j = k + 1
        while j < lines.count, lines[j].hasPrefix(field), !lines[j].hasPrefix(field + " ") || lines[j].trimmingCharacters(in: .whitespaces).isEmpty {
            if lines[j].hasPrefix(field + "plan: [") {
                let old = lines[k...j].joined(separator: "\n")
                var newPlan = lines[j]
                if let close = newPlan.lastIndex(of: "]") { newPlan.insert(contentsOf: ", " + entry, at: close) }
                return (old, (Array(lines[k..<j]) + [newPlan]).joined(separator: "\n"))
            }
            if lines[j].hasPrefix(field + "title:") { end = j }
            if lines[j].hasPrefix(field + "subtasks:") { break }
            j += 1
        }
        let old = lines[k...end].joined(separator: "\n")
        return (old, old + "\n" + field + "plan: [\(entry)]")
    }
}
