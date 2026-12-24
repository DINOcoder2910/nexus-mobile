import Foundation
import NexusCore

/// The UI check's tutor (UITests/TutorPanelTests, launched with -NexusTutorDemo): canned replies in place of Claude and a steady pace in
/// place of the voice, so the simulator can photograph the panel going through real turns (the drawing, the chat, your turn). Nothing
/// here runs in a normal launch.
@MainActor
enum TutorDemo {
    static let active = ProcessInfo.processInfo.arguments.contains("-NexusTutorDemo")

    /// Instead of saying a sentence: about as long as saying it would take.
    static func pace(_ sentence: String) async {
        try? await Task.sleep(for: .milliseconds(min(2600, 900 + sentence.count * 24)))
    }

    /// Instead of Claude: the canned reply, streamed in small pieces.
    static func stream(_ words: String, asking: TutorPrompt.Asking, model: String = "demo", onText: (String) -> Void) async -> ClaudeReply {
        let text = reply(words, asking: asking)
        try? await Task.sleep(for: .milliseconds(1200))
        var i = text.startIndex
        while i < text.endIndex {
            let j = text.index(i, offsetBy: 24, limitedBy: text.endIndex) ?? text.endIndex
            onText(String(text[i..<j]))
            i = j
            try? await Task.sleep(for: .milliseconds(20))
        }
        return ClaudeReply(text: text, model: model, mode: .api, msToFirstText: 1200) // (the model it would have asked: the panel shows it)
    }

    /// Instead of the microphone: the recogniser's results as you ask a question with a pause in it (milliseconds before each). After
    /// the pause its text starts over, as Apple's does, and the panel must still show the whole question.
    static let heard: [(Int, String)] = [
        (500, "What"), (400, "What is"), (400, "What is a mole"),
        (3000, "And"), (400, "And how do I"), (400, "And how do I use it?"),
    ]

    static func reply(_ words: String, asking: TutorPrompt.Asking) -> String {
        if asking.practice { return practice }
        if asking.check != nil { return check }
        if asking.hints { return hint }
        if words.lowercased().contains("circuit") { return circuit }
        if words.lowercased().contains("tax") { return tax }
        if words.lowercased().contains("rearrange") { return changing }
        if words.lowercased().contains("ladder") { return ladder }
        if words.lowercased().contains("water") { return water }
        return explain
    }

    static let explain = #"""
Let's solve two x plus six equals fourteen.
<step>{"type":"math","id":"eq1","tex":"2x + 6 = 14"}</step>
First we get the x term on its own, so we take six from both sides.
<step>{"type":"math","id":"eq2","tex":"2x = 8"}</step>
<step>{"type":"text","text":"− 6 both sides","color":"grey","size":"small","at":{"right":"eq2"}}</step>
That leaves two x equals eight.
<step>{"type":"point","target":{"in":"eq2","part":"8"}}</step>
Then we divide both sides by two, which undoes the times two.
<step>{"type":"math","id":"eq3","tex":"x = 4","color":"green"}</step>
<step>{"type":"text","text":"÷ 2 both sides","color":"grey","size":"small","at":{"right":"eq3"}}</step>
So x is four.
<step>{"type":"box","target":"eq3","color":"green"}</step>
You can check it: two times four plus six is fourteen.
"""#

    /// The picture widgets (UITests: a circuit and an economics diagram drawn by the laptop's code, pointed at by their own numbers).
    static let circuit = #"""
Here is the circuit: a twelve volt cell with internal resistance, and the two resistors in parallel.
<step>{"type":"widget","kind":"circuit","id":"c1","parts":[{"type":"cell","label":"ε = 12 V","r":"0.6 Ω"},{"par":[[{"type":"R","label":"4 Ω"}],[{"type":"R","label":"6 Ω"}]]}]}</step>
The parallel pair is two point four ohms.
<step>{"type":"math","id":"e1","tex":"\\frac{1}{R_p} = \\frac{1}{4} + \\frac{1}{6} \\Rightarrow R_p = 2.4\\ \\Omega","at":{"right":"c1"}}</step>
So the current is twelve over three, four amps.
<step>{"type":"math","id":"e2","tex":"I = \\frac{12}{2.4 + 0.6} = 4.0\\ \\text{A}","color":"green"}</step>
<step>{"type":"box","target":"e2","color":"green"}</step>
"""#

    static let tax = #"""
A tax shifts supply up by the tax, so the price rises and the quantity falls.
<step>{"type":"widget","kind":"econ","id":"m1","x":"Quantity","y":"Price","curves":[{"name":"D","from":[1,9],"to":[9,2],"color":"blue"},{"name":"S","from":[1,1],"to":[9,8],"color":"green"},{"name":"S + tax","from":[1,4],"to":[7.5,9.7],"color":"red"}],"points":[{"at":"D/S","label":"E1","xLabel":"Q1","yLabel":"P1"},{"at":"D/S + tax","label":"E2","xLabel":"Q2","yLabel":"Pc"}],"shade":[{"poly":["D/S + tax:y","D/S + tax","S@D/S + tax","S@D/S + tax:y"],"color":"orange","label":"tax revenue"}]}</step>
The new equilibrium is here.
<step>{"type":"point","target":{"in":"m1","at":[3.85,6.5]},"label":"new equilibrium"}</step>
"""#

    /// The equations that change (UITests: each line written from the last, one rewritten in place, the answer moved to its cell).
    static let changing = #"""
Let's rearrange it one line at a time.
<plan>working A6 down; answer E7</plan>
<step>{"type":"math","id":"q1","tex":"3x + 5 = 20","at":"A6"}</step>
Take five from both sides.
<step>{"type":"transform","from":"q1","tex":"3x = 15","id":"q2"}</step>
Then divide both sides by three.
<step>{"type":"transform","from":"q2","tex":"x = \\frac{15}{3}","id":"q3"}</step>
Fifteen over three is five.
<step>{"type":"morph","target":"q3","tex":"x = 5","color":"green"}</step>
And that's the answer, so it goes over here in a box.
<step>{"type":"move","target":"q3","to":"E7"}</step>
<step>{"type":"box","target":"q3","color":"green"}</step>
"""#

    /// The live cards (UITests: a drawing Claude writes itself, then one of the app's own, each moved while its sentence is said; the
    /// ladder's code is the guide's own example, nexus core tutor/steps.rs DRAW_GUIDE).
    static let ladder = #"""
<plan>drawing A1-H9; working A11 down</plan>
Here is a five metre ladder leaning on a wall, and you can drag its foot.
<draw id="w1" at="A1" title="A ladder sliding down a wall">
const L = 5, y = (x) => Math.sqrt(Math.max(0, L * L - x * x));
return {
  title: 'A ladder sliding down a wall',
  set: { x: { value: 3, min: 0.5, max: 4.9, step: 0.05, label: 'foot from the wall $x$', unit: 'm' } },
  parts: { wall: 'the wall and the floor', ladder: 'the ladder', speeds: 'how fast each end moves' },
  read: (v) => [['height $y$', y(v.x).toFixed(2) + ' m', 'blue'], ['$dy/dt$', (-v.x / y(v.x)).toFixed(2) + ' m/s', 'red']],
  draw(c) {
    const g = c.plot({ x: 150, y: 80, w: 1300, h: 720, view: [-0.4, 8.6, -0.3, 5.6], a: 0 }), h = y(c.v.x);
    c.alpha(c.shows('wall'), () => { c.line([g.at(0, 5.5), g.at(0, 0), g.at(8, 0)], { col: 'ink', w: 6 }); });
    c.line([g.at(0, h), g.at(c.v.x, 0)], { col: 'blue', w: 12, a: c.shows('ladder') });
    c.alpha(c.shows('speeds'), () => { c.arrow(g.at(c.v.x, 0.15), g.at(c.v.x + 1, 0.15), { col: 'green', w: 6 }); c.arrow(g.at(-0.15, h), g.at(-0.15, Math.max(-0.2, h - c.v.x / h)), { col: 'red', w: 6 }); });
    g.grab('x', c.v.x, 0, (X) => ({ x: X }));
  },
};
</draw>
Watch the red arrow as the foot slides out: the top falls faster and faster.
<step>{"type":"act","target":"w1","do":[{"do":"set","to":{"x":4.4},"secs":2}]}</step>
That is what the rates say too.
<step>{"type":"math","id":"e1","tex":"x^2 + y^2 = 25 \\Rightarrow \\frac{dy}{dt} = -\\frac{x}{y}\\frac{dx}{dt}","at":"A11"}</step>
"""#

    static let water = #"""
Here is water, and you can turn it.
<step>{"type":"widget","kind":"molecule","id":"m1","molecule":"H2O","title":"Water","at":"A1"}</step>
The two lone pairs, in purple, push the bonds together.
<step>{"type":"act","target":"m1","do":[{"do":"lonepairs"},{"do":"turn","yaw":-5,"pitch":20}]}</step>
So the angle is a hundred and four and a half degrees.
<step>{"type":"act","target":"m1","do":[{"do":"angle","atoms":["H1","O","H2"]}]}</step>
<step>{"type":"math","id":"e1","tex":"104.5^\\circ < 109.5^\\circ","color":"green","at":{"below":"m1"}}</step>
"""#

    static let practice = #"""
Here is one like it for you to try.
<step>{"type":"text","id":"t1","text":"Try one","size":"large"}</step>
<step>{"type":"math","id":"p1","tex":"3x - 5 = 16"}</step>
<step>{"type":"box","target":"p1","color":"blue"}</step>
It is the same idea: get the x term on its own first, then divide.
<step>{"type":"yourturn","ask":"Solve 3x − 5 = 16 on the board, then press Check my work."}</step>
"""#

    static let hint = #"""
Look at the minus five first.
<step>{"type":"underline","target":{"in":"p1","part":"- 5"},"brief":true,"color":"orange"}</step>
What would undo taking away five?
<step>{"type":"yourturn","ask":"Write the line you get after undoing the minus five."}</step>
"""#

    static let check = #"""
That's right, x is seven.
<step>{"type":"text","text":"x = 7 ✓","color":"green","size":"large"}</step>
Adding five gives three x equals twenty-one, and dividing by three gives seven.
"""#
}
