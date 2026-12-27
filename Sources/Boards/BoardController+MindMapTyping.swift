import UIKit
import NexusCore

/// The node typed in: a new one is only drawn until it has words, so making it and typing in it is one step of Undo, and one left empty
/// was never there.
@MainActor
final class MindMapTyping {
    let item: String
    let node: String
    /// a node not in the map yet, and where it goes
    var add: (parent: String, before: String?)?
    /// a map not kept yet: the board before it
    var fresh: (map: BoardItem, before: ([BoardItem], [String: String]))?
    var text: String
    var ending = false
    let box = MindMapText()

    init(item: String, node: String, text: String) {
        self.item = item
        self.node = node
        self.text = text
    }
}

/// The box over a node while its words are typed, at the board's zoom.
final class MindMapText: UITextView, UITextViewDelegate {
    weak var board: BoardController?
    let hint = UILabel()

    init() {
        super.init(frame: .zero, textContainer: nil)
        backgroundColor = .clear
        isScrollEnabled = false
        textContainer.lineFragmentPadding = 0
        delegate = self
        accessibilityIdentifier = "map-words"
        accessibilityLabel = "Words of the idea"
        hint.alpha = 0.45
        hint.isAccessibilityElement = false
        addSubview(hint)
        let bar = UIToolbar(frame: CGRect(x: 0, y: 0, width: 320, height: 44))
        func button(_ title: String, _ symbol: String, _ id: String, _ act: Selector) -> UIBarButtonItem {
            let b = UIBarButtonItem(image: UIImage(systemName: symbol), style: .plain, target: self, action: act)
            b.accessibilityLabel = title
            b.accessibilityIdentifier = id
            return b
        }
        let space = UIBarButtonItem(barButtonSystemItem: .flexibleSpace, target: nil, action: nil)
        let done = UIBarButtonItem(title: "Done", style: .done, target: self, action: #selector(escapeKey))
        done.accessibilityIdentifier = "map-type-done"
        bar.items = [button("Up a level", "decrease.indent", "map-type-out", #selector(backTab)),
                     button("A branch under it", "increase.indent", "map-type-in", #selector(tabKey)), space, done]
        inputAccessoryView = bar
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override var keyCommands: [UIKeyCommand]? {
        let all: [UIKeyCommand] = [
            UIKeyCommand(input: "\t", modifierFlags: [], action: #selector(tabKey)),
            UIKeyCommand(input: "\t", modifierFlags: .shift, action: #selector(backTab)),
            UIKeyCommand(input: "\r", modifierFlags: .shift, action: #selector(aboveKey)),
            UIKeyCommand(input: UIKeyCommand.inputEscape, modifierFlags: [], action: #selector(escapeKey)),
            UIKeyCommand(input: "b", modifierFlags: .command, action: #selector(boldKey)),
        ]
        for c in all { c.wantsPriorityOverSystemBehavior = true }
        return all
    }
    @objc func tabKey() { board?.mapTypingTab(out: false) }
    @objc func backTab() { board?.mapTypingTab(out: true) }
    @objc func aboveKey() { board?.mapTypingReturn(above: true) }
    @objc func escapeKey() { board?.endMapTyping() }
    @objc func boldKey() {
        guard let r = selectedTextRange else { return }
        let s: String = text(in: r) ?? ""
        replace(r, withText: s.hasPrefix("**") && s.hasSuffix("**") && s.count > 4 ? String(s.dropFirst(2).dropLast(2)) : "**\(s)**")
    }

    func textViewDidChange(_ textView: UITextView) { board?.mapTyped(text) }
    func textViewDidEndEditing(_ textView: UITextView) { board?.endMapTyping() }
    func textView(_ textView: UITextView, shouldChangeTextIn range: NSRange, replacementText s: String) -> Bool {
        if s == "\n" { board?.mapTypingReturn(above: false); return false }
        if s == "\t" { board?.mapTypingTab(out: false); return false }
        guard s.contains("\n") else { return true }
        // a list pasted: branches; a line with a break at its end is only that line
        let lines: [String] = s.components(separatedBy: .newlines).filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        if lines.count > 1 { board?.mapTypingPaste(s) } else if let l = lines.first, let r = selectedTextRange {
            replace(r, withText: l.trimmingCharacters(in: .whitespaces))
        }
        return false
    }
}

extension BoardController {
    // MARK: starting

    /// Insert › Mind map: one in the middle of what is seen, its root typed at once.
    func insertMindMap() {
        guard !readOnly else { return }
        if writing != nil { endWriting() }
        endMapTyping()
        let v: CGRect = visibleBoard
        let root = MapNode(id: freshNode(), text: "")
        let id: String = BoardFormat.newId(taken: allIds)
        let it: BoardItem = MindMap.item(id: id, root: root, x: Double(v.minX + v.width * 0.3), y: Double(v.minY + v.height * 0.35), size: mapSize(nil))
        let before: ([BoardItem], [String: String]) = (content.items, content.texts)
        content.items.append(it)
        let t = MindMapTyping(item: id, node: root.id, text: "")
        t.fresh = (it, before)
        startTyping(t)
    }
    /// A new branch under the picked node, or beside it.
    func addChild() {
        guard let p = pickedNode else { return }
        makeNode(p.it.id, under: p.node.id, before: nil)
    }
    func addSibling(above: Bool = false) {
        guard let p = pickedNode else { return }
        makeBeside(p.it, p.root, p.node.id, above: above)
    }
    private func makeBeside(_ it: BoardItem, _ root: MapNode, _ node: String, above: Bool) {
        if let up = MindMap.find(root, node)?.up {
            makeNode(it.id, under: up.id, before: above ? node : MindMap.next(root, node))
        } else {
            makeNode(it.id, under: root.id, before: above ? root.kids.first?.id : nil)
        }
    }
    private func makeNode(_ item: String, under parent: String, before: String?) {
        guard !readOnly else { return }
        endMapTyping()
        let t = MindMapTyping(item: item, node: freshNode(), text: "")
        t.add = (parent, before)
        startTyping(t)
    }
    /// Typing in the picked node: `words` in place of its own, or its own with the caret at their end.
    func typeInMap(_ words: String? = nil) {
        guard !readOnly, let p = pickedNode, p.node.card == nil else { return }
        endMapTyping()
        let t = MindMapTyping(item: p.it.id, node: p.node.id, text: words ?? p.node.text)
        startTyping(t)
    }

    private func startTyping(_ t: MindMapTyping) {
        maps.typing = t
        maps.picked = t.node
        if selected != t.item { selected = t.item; maps.picked = t.node }
        rebuildItems()
        t.box.board = self
        t.box.text = t.text
        t.box.returnKeyType = t.add != nil || t.fresh != nil ? .next : .done
        view.insertSubview(t.box, aboveSubview: canvas)
        placeMapTools()
        t.box.becomeFirstResponder()
        t.box.selectedRange = NSRange(location: (t.text as NSString).length, length: 0)
        showNode(t.item, t.node)
        // and over the keyboard, once that is up
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
            if let self, self.maps.typing === t { self.showNode(t.item, t.node) }
        }
    }

    // MARK: while typing

    func mapTyped(_ s: String) {
        guard let t = maps.typing else { return }
        t.text = s
        refreshMap(t.item) // the others make room
        placeMapTools()
        paintLinks()
        showNode(t.item, t.node)
    }

    func mapTypingTab(out: Bool) {
        guard let t = maps.typing, let it = mapItem(t.item), let root = MindMap.root(it) else { return }
        let empty: Bool = t.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        if let a = t.add, empty || out {
            // a new one: in under the one above it, or out a level
            guard let up = MindMap.find(root, a.parent) else { return }
            let kids: [MapNode] = up.node.kids
            let i: Int = a.before.flatMap { b in kids.firstIndex { $0.id == b } } ?? kids.count
            if !out, i > 0 { t.add = (kids[i - 1].id, nil) } else if out, let over = up.up { t.add = (over.id, MindMap.next(root, up.node.id)) }
            mapTyped(t.text)
            return
        }
        guard endMapTyping() else { return }
        if out { outdentNode(); typeInMap() } else { addChild() }
    }

    func mapTypingReturn(above: Bool) {
        guard let t = maps.typing else { return }
        let new: Bool = t.add != nil || t.fresh != nil
        // (a name changed is done with Return; a new node goes on to the next)
        if endMapTyping(), new || above { addSibling(above: above) }
    }

    func mapTypingPaste(_ s: String) {
        guard let t = maps.typing else { return }
        if !t.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            if endMapTyping() { pasteBranches(s) }
        } else if let f = t.fresh {
            guard let root = MindMap.mapFrom(s, fresh: freshNode) else { return }
            endMapTyping()
            let it: BoardItem = MindMap.saved(f.map, root: root, size: mapSize(nil))
            editMaps("Mind map") { $0.items.append(it) }
            pick(root.id, in: it.id)
        } else if let a = t.add {
            endMapTyping()
            if let it = mapItem(t.item) { addBranches(MindMap.parseList(s, fresh: freshNode), to: it, under: a.parent, before: a.before) }
        }
    }

    // MARK: done

    /// What was typed is kept; a new node without words goes. False when there is no such node then.
    @discardableResult
    func endMapTyping() -> Bool {
        guard let t = maps.typing, !t.ending else { return false }
        t.ending = true
        let words: String = MindMap.chemistry(t.box.text.trimmingCharacters(in: .whitespacesAndNewlines))
        t.box.delegate = nil
        maps.typing = nil
        let had: Bool = t.box.isFirstResponder
        t.box.removeFromSuperview()
        if had, !readOnly { canvas.becomeFirstResponder() }
        if let f = t.fresh {
            guard !words.isEmpty, let root = MindMap.root(f.map) else {
                content.items.removeAll { $0.id == t.item }
                selected = nil
                rebuildItems()
                changed() // (a save meanwhile may have kept it)
                return false
            }
            // (where it is now: it may have been read again, or gone, meanwhile)
            let done: BoardItem = MindMap.saved(mapItem(t.item) ?? f.map, root: MindMap.patch(root, root.id, "text", .string(words)), size: mapSize(nil))
            content.items.removeAll { $0.id == t.item }
            content.items.append(done)
            landMaps("Mind map", f.before)
            keepPicked(t.node, t.item)
            return true
        }
        guard let it = mapItem(t.item), let root = MindMap.root(it) else { rebuildItems(); return false }
        if let a = t.add {
            guard !words.isEmpty, MindMap.find(root, a.parent) != nil else { keepPicked(a.parent, t.item); return false }
            saveMap(it, MindMap.insert(root, MapNode(id: t.node, text: words), under: a.parent, before: a.before), "Add branch")
        } else if !words.isEmpty, let was = MindMap.find(root, t.node)?.node, was.text != words {
            saveMap(it, MindMap.patch(root, t.node, "text", .string(words)), "Typing")
        }
        keepPicked(t.node, t.item)
        return true
    }
    /// Picked still, unless something else was selected meanwhile.
    private func keepPicked(_ node: String, _ item: String) {
        if selected == item { maps.picked = node; showSelection() }
        refreshMap(item)
    }

    /// The box over its node, at the board's zoom.
    func placeMapText() {
        guard let t = maps.typing, let it = mapItem(t.item), let v = mapView(t.item), let s = v.laid.spot(t.node) else { return }
        let z: CGFloat = canvas.zoomScale, l: MindMapLook.Level = MindMapLook.level(s.level)
        let ink: UIColor = MindMapLook.ink(s.color, level: s.level, dark: paperView.dark)
        let at: CGPoint = viewPoint(board: CGPoint(x: it.x + s.x, y: it.y + s.y))
        let a: [NSAttributedString.Key: Any] = MindMapLook.typed(s.level, ink: ink, zoom: z)
        let font: UIFont? = a[.font] as? UIFont
        if t.box.font != font || t.box.textColor != ink {
            // (not in the middle of a character being put together)
            if t.box.markedTextRange == nil {
                let r: NSRange = t.box.selectedRange
                t.box.textStorage.setAttributes(a, range: NSRange(location: 0, length: t.box.textStorage.length))
                t.box.selectedRange = r
            }
            t.box.font = font
            t.box.textColor = ink
            t.box.typingAttributes = a
        }
        let gap: CGFloat = max(0, l.line - l.font.lineHeight) / 2
        let inset = UIEdgeInsets(top: (l.top + gap) * z, left: l.side * z, bottom: 0, right: l.side * z)
        if t.box.textContainerInset != inset { t.box.textContainerInset = inset }
        t.box.frame = CGRect(x: at.x, y: at.y, width: CGFloat(s.w) * z + 2, height: CGFloat(s.h) * z + 2)
        t.box.hint.isHidden = !t.box.text.isEmpty
        t.box.hint.text = MindMapView.hint(s.level)
        t.box.hint.font = font
        t.box.hint.textColor = ink
        t.box.hint.frame = CGRect(x: inset.left, y: inset.top, width: CGFloat(s.w) * z, height: font?.lineHeight ?? 20)
    }
}
