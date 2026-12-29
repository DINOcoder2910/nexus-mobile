import Foundation
import NexusCore

/// `-NexusTestBankMany` with `-NexusTestBankDemo`: twelve more papers in Chemistry HL's bank, so its list looks like a real one
/// (UITests/BankLayoutTests, BankLayoutPhoneTests). Every name, question and mark here is made up. Each paper is one page of questions
/// of four lines (SampleFolder.pdf: the title at 770 of 842 points, then a line every 26), so where each question starts is known.
extension TestHooks {
    /// a made-up paper: its folder and name, the year it is for, each question's unit, type, marks and words, and how the first ones went
    private struct Made {
        let folder: String, name: String, paper: String
        /// days since it was added, and since it was last practised (nil: never)
        let added: Int, last: Int?
        let asks: [(unit: String, type: String, marks: Int, words: String)]
        /// d done, h hard, r review later, a letter a question
        let marks: String
    }

    private static let bankMany: [Made] = [
        Made(folder: "01 Structure 1", name: "Isotopes and masses worksheet", paper: "1A", added: 40, last: 9,
             asks: [("S1.2", "mcq", 1, "Which pair of atoms are isotopes?"), ("S1.2", "mcq", 1, "How many neutrons are in the ion shown?"), ("S1.4", "mcq", 1, "What amount is in 4.0 g of the oxide?"),
                    ("S1.4", "mcq", 1, "Which sample holds most atoms?"), ("S1.2", "mcq", 1, "What is the mean relative mass?")], marks: "ddddd"),
        Made(folder: "01 Structure 1", name: "Electron levels quiz", paper: "1A", added: 33, last: 6,
             asks: [("S1.3", "mcq", 1, "Which jump gives the shortest wavelength?"), ("S1.3", "mcq", 1, "Which sublevel fills next?"), ("S1.3", "mcq", 1, "How many electrons are unpaired?"),
                    ("S1.3", "mcq", 1, "Which ion has a full d sublevel?")], marks: "ddh"),
        Made(folder: "01 Structure 1", name: "Gas laws practice", paper: "2", added: 21, last: nil,
             asks: [("S1.5", "structured", 3, "Calculate the volume the gas takes up."), ("S1.5", "structured", 2, "Suggest why the reading is low."), ("S1.5", "structured", 4, "Determine the molar mass of the vapour.")], marks: ""),
        Made(folder: "02 Structure 2", name: "Bonding and shapes test", paper: "2", added: 18, last: 2,
             asks: [("S2.2", "structured", 2, "Draw the shape around the central atom."), ("S2.2", "structured", 1, "State the bond angle."), ("S2.1", "structured", 3, "Explain the melting points in the table."),
                    ("S2.3", "structured", 2, "Describe the bonding in the metal."), ("S2.2", "structured", 3, "Compare the two boiling points.")], marks: "ddh"),
        Made(folder: "02 Structure 2", name: "Polymers short questions", paper: "2", added: 12, last: nil,
             asks: [("S2.4", "structured", 2, "Draw the repeating unit."), ("S2.4", "structured", 1, "State the type of polymer.")], marks: ""),
        Made(folder: "03 Structure 3", name: "Periodic trends worksheet", paper: "1A", added: 30, last: 14,
             asks: [("S3.1", "mcq", 1, "Which atom has the largest radius?"), ("S3.1", "mcq", 1, "Which oxide is most acidic?"), ("S3.1", "mcq", 1, "Which element forms coloured ions?"),
                    ("S3.1", "mcq", 1, "Which change needs most energy?"), ("S3.1", "mcq", 1, "Which trend goes across a period?")], marks: "dddrd"),
        Made(folder: "04 Reactivity 1", name: "Calorimetry lab questions", paper: "1B", added: 11, last: 1,
             asks: [("R1.1", "data", 2, "Read the greatest temperature from the graph."), ("R1.1", "data", 3, "Calculate the energy released."), ("R1.1", "data", 1, "State one loss of heat."),
                    ("R1.2", "data", 3, "Use the cycle to find the missing value.")], marks: "dh"),
        Made(folder: "05 Reactivity 2", name: "Rates and graphs revision", paper: "1B", added: 9, last: 3,
             asks: [("R2.2", "data", 2, "Find the starting rate from the curve."), ("R2.2", "data", 2, "Deduce the order for the second reactant."), ("R2.2", "data", 1, "State the units of k."),
                    ("R2.2", "data", 3, "Work out the activation energy.")], marks: "dd"),
        Made(folder: "05 Reactivity 2", name: "Equilibrium mixed set", paper: "2", added: 7, last: nil,
             asks: [("R2.3", "structured", 1, "Write the expression for K."), ("R2.3", "structured", 3, "Calculate K at this temperature."), ("R2.3", "structured", 2, "Predict what a higher pressure does.")], marks: ""),
        Made(folder: "06 Reactivity 3", name: "Buffers and pH worksheet", paper: "2", added: 5, last: 0,
             asks: [("R3.1", "structured", 2, "Calculate the pH of the solution."), ("R3.1", "structured", 3, "Explain how the buffer works."), ("R3.1", "structured", 2, "Sketch the titration curve."),
                    ("R3.1", "structured", 1, "Pick an indicator for it.")], marks: "dh"),
        Made(folder: "06 Reactivity 3", name: "Redox titration problems", paper: "2", added: 4, last: 0,
             asks: [("R3.2", "structured", 1, "Deduce the change in oxidation state."), ("R3.2", "structured", 2, "Balance the half equations."), ("R3.2", "structured", 3, "Find the percentage of iron."),
                    ("R3.2", "structured", 2, "Explain the colour at the end point."), ("R3.2", "structured", 2, "Suggest one improvement.")], marks: "dd"),
        Made(folder: "06 Reactivity 3", name: "Organic mechanisms drill", paper: "2", added: 1, last: nil,
             asks: [("R3.4", "structured", 3, "Draw the mechanism with curly arrows."), ("R3.4", "structured", 1, "Name the kind of attack."), ("R3.4", "structured", 2, "Explain which product is favoured.")], marks: ""),
    ]

    /// (called by bankDemo once its own three are in, before the store reads the folder again)
    static func moreBankPapers(_ store: NexusStore, _ chem: String) {
        let today = Days.today(), root: URL = store.folder
        func quoted(_ s: String) -> String { JSONValue.string(s).text }
        func at(_ line: Int) -> String { String(format: "%.4f", Double(56 + 26 * line) / 842) }
        var questions = "", marks = "", paths: [String: String] = [:]
        for p in bankMany {
            let path = chem + "/files/Sheets/" + p.folder + "/" + p.name + ".pdf"
            paths[p.name] = path
            var lines = [p.name]
            questions += "  \(quoted(path)):\n    facts: {\"paper\":\"\(p.paper)\",\"level\":\"HL\",\"use\":\"practice\",\"sorted\":\"\(Days.add(today, -p.added))\"}\n    questions:\n"
            for (i, a) in p.asks.enumerated() {
                lines += ["\(i + 1).  " + a.words + (a.type == "mcq" ? "" : "  [\(a.marks)]")]
                lines += a.type == "mcq" ? ["A. The first      B. The second", "C. The third      D. The fourth", ""] : ["", "", ""]
                let from = 1 + i * 4
                questions += "      \"\(i + 1)\": {\"topics\":[\"\(a.unit)\"],\"type\":\"\(a.type)\",\"marks\":\(a.marks),\"difficulty\":\(2 + (i * 3) % 5).5,\"sure\":0.92,\"by\":\"decider\","
                questions += "\"from\":{\"page\":0,\"y\":\(at(from))},\"to\":{\"page\":0,\"y\":\(at(from + 4))}}\n"
            }
            for (i, m) in p.marks.enumerated() {
                let of = p.asks[i].marks, day = Days.add(today, -(p.last ?? 0))
                let kind = m == "d" ? "done" : m == "h" ? "hard" : "review"
                marks += "  \(quoted(path + "#\(i + 1)")): {\"mark\":\"\(kind)\",\"at\":\"\(day)\",\"got\":\(m == "d" ? of : of / 2),\"of\":\(of)}\n"
            }
            try? FolderAccess.writeData(root.appendingPathComponent(path), SampleFolder.pdf(lines))
        }
        add(questions, to: root.appendingPathComponent(chem + "/study/questions.yaml"))
        let redox = quoted(paths["Redox titration problems"] ?? ""), buffers = quoted(paths["Buffers and pH worksheet"] ?? "")
        marks += "pins:\n  \(redox): \"\(today)\"\n  \(buffers): \"\(today)\"\nbookmarks:\n  \(redox): \"3\"\n"
        add(marks, to: root.appendingPathComponent(chem + "/study/question-marks.yaml"))
    }

    private static func add(_ more: String, to url: URL) {
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return }
        try? FolderAccess.write(url, text + (text.hasSuffix("\n") ? "" : "\n") + more)
    }
}
