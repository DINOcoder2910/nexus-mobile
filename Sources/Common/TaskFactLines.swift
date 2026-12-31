import SwiftUI
import NexusCore

/// The opened task's facts (the laptop's TaskPanel.tsx panel-facts): Planned, Due, Takes and Repeats as quiet lines, and any rarer one
/// the file has; the empty rare ones wait under More about it. Pressing a line opens its editor under it, one at a time, and picking
/// something shuts it. Which stand where, and their words: NexusCore TaskFacts.swift.
struct TaskFactLines: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.openURL) private var openURL
    @Environment(\.space) private var space
    let task: NexusTask
    let editable: Bool
    /// the name typed under Waiting on: the panel keeps it, so it is saved however the panel goes
    @Binding var waiting: String
    var focus: FocusState<TaskDetailView.Field?>.Binding
    /// what is half typed anywhere in the panel, saved now
    let save: () -> Void

    @State private var open: TaskFactLine?
    @State private var more = false
    @State private var dueText = ""
    @State private var planText = ""
    @State private var untilText = ""
    @State private var tagText = ""
    @State private var badDate: String?
    @State private var pickDue = false

    var body: some View {
        let rare = TaskFactLine.rare(has: has, open: open, more: more)
        VStack(alignment: .leading, spacing: 0) {
            ForEach(TaskFactLine.usual, id: \.self) { fact($0) }
            ForEach(rare.said, id: \.self) { fact($0) }
            if !rare.rest.isEmpty {
                Button { withAnimation(Kit.snap) { more.toggle() } } label: {
                    HStack(spacing: 5) {
                        Text(more ? "Less" : "More about it")
                        Image(systemName: more ? "chevron.up" : "chevron.down").font(.nx(.caption2, .semibold))
                    }
                    .font(.nx(.subheadline)).foregroundStyle(Kit.muted)
                    .frame(minHeight: space.factLine)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(more ? .isSelected : [])
                .accessibilityIdentifier("panel-more")
                if more { ForEach(rare.rest, id: \.self) { fact($0) } }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .task(id: task.id) { if task.waitingOn != nil { await WaitReplies.shared.look() } }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("panel-facts")
    }

    private var has: Set<TaskFactLine> {
        var s: Set<TaskFactLine> = []
        if task.waitingOn != nil { s.insert(.wait) }
        if task.sometime != nil { s.insert(.sometime) }
        if !task.remind.isEmpty { s.insert(.remind) }
        if task.event != nil { s.insert(.event) }
        if !task.tags.isEmpty { s.insert(.tags) }
        if task.sourceURL?.isEmpty == false { s.insert(.from) }
        if task.email != nil { s.insert(.email) }
        if task.ownSomeday { s.insert(.someday) }
        return s
    }

    @ViewBuilder
    private func fact(_ f: TaskFactLine) -> some View {
        switch f {
        case .plan: line(f, planned) { planEditor }
        case .due: line(f, due) { dueEditor }
        case .est: line(f, takes) { estimateEditor }
        case .every: line(f, repeats) { repeatEditor }
        case .wait:
            line(f, waitingOn) { waitingEditor }
            if task.waitingOn != nil, let r = WaitReplies.shared.byTask[task.id] { replied(r) }
        case .sometime: line(f, sometime) { sometimeEditor }
        case .tags: line(f, tags) { tagsEditor }
        case .remind: FactRow(f.name) { list(task.remind.compactMap(PlanEntry.init)) }
        case .event: FactRow(f.name) { TaskEventRow(task: task).disabled(!editable) }
        case .from: if let u = task.sourceURL { FactRow(f.name) { source(u) } }
        case .email: FactRow(f.name) { Text(Self.mail(task.email ?? "")) }
        case .someday: FactRow(f.name) { someday.disabled(!editable) }
        }
    }

    private func line<E: View>(_ f: TaskFactLine, _ value: Text, @ViewBuilder editor: () -> E) -> some View {
        let on = open == f
        return VStack(alignment: .leading, spacing: 0) {
            Button { press(f) } label: {
                FactRow(f.name) { value.multilineTextAlignment(.leading) }.contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .hoverEffect()
            .accessibilityLabel(f.name)
            .accessibilityValue(value)
            .accessibilityAddTraits(on ? .isSelected : [])
            .accessibilityIdentifier("fact-\(f.rawValue)")
            if on {
                VStack(alignment: .leading, spacing: 8) { editor() }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 2).padding(.bottom, 12)
                    .transition(.opacity)
            }
        }
    }

    private func press(_ f: TaskFactLine) {
        save()
        focus.wrappedValue = nil
        let opens = open != f
        badDate = nil
        pickDue = false
        withAnimation(Kit.snap) { open = opens ? f : nil }
        // (its only box: ready to type; the others have something to pick, which the keyboard would cover)
        if opens, f == .wait, editable { DispatchQueue.main.async { focus.wrappedValue = .waiting } }
    }

    /// he chose: the editor goes
    private func shut() {
        badDate = nil
        withAnimation(Kit.snap) { open = nil; pickDue = false }
    }

    // MARK: what each line says

    private func none(_ words: String) -> Text { Text(words).foregroundColor(Kit.faint) }
    private func hint(_ words: String) -> Text { Text("  " + words).foregroundColor(Kit.muted) }

    private func planLabel(_ e: PlanEntry) -> String {
        let day = TimeWords.dayName(e.day, today: store.today)
        return day.prefix(1).uppercased() + day.dropFirst() + (e.time.flatMap { TodayPlan.clock($0) }.map { " " + TimeWords.clockAp($0) } ?? "")
    }

    /// days one after another, one gone by faint
    private func list(_ days: [PlanEntry]) -> Text {
        var out = Text("")
        for (i, e) in days.sorted(by: { $0.raw < $1.raw }).enumerated() {
            out = out + Text((i == 0 ? "" : ", ") + planLabel(e)).foregroundColor(e.day < store.today ? Kit.faint : Kit.ink)
        }
        return out
    }

    private var planned: Text { task.plan.isEmpty ? none("No day yet") : list(task.plan) }

    private var due: Text {
        guard let d = task.due else { return none("No deadline") }
        let near = !task.done && Days.between(store.today, d) <= 2
        return Text(TaskFactWords.longDate(d)).foregroundColor(near ? Theme.late : Kit.ink) + hint(TaskFactWords.away(d, today: store.today))
    }

    private var takes: Text {
        let m = Self.minutes(task.est)
        let spent = TimeTracker.shared.seconds(task.id, in: store.snapshot)
        let said = m > 0 ? Text(TimeWords.dur(m)) : task.est.map { Text($0) } ?? none("Not said")
        return spent > 0 ? said + hint(TimeLog.spent(spent) + " tracked") : said
    }

    private var repeats: Text {
        if let r = task.every { return Text(TaskFactWords.repeats(r)) }
        return task.everyRaw.map { Text("As written: \($0)") } ?? none("Never")
    }

    private var waitingOn: Text {
        guard let who = task.waitingOn else { return none("Nobody") }
        return task.waitingSince.map { Text(who) + hint("since " + Days.label($0)) } ?? Text(who)
    }

    private var sometime: Text {
        guard let v = task.sometime else { return none("No week or month") }
        return Text(Sometime.info(v, today: store.today)?.label ?? v)
    }

    private var tags: Text { task.tags.isEmpty ? none("None") : Text(task.tags.map { "#" + $0 }.joined(separator: " ")) }

    private static func mail(_ e: String) -> String {
        e.hasPrefix("gmail/") ? "From a Gmail message" : e.hasPrefix("outlook/") ? "From an Outlook message" : e
    }

    private static func minutes(_ s: String?) -> Int {
        var t = NexusTask(id: "x", title: "x", file: "", workstream: nil)
        t.est = s
        return TodayPlan.minutes(t)
    }

    // MARK: small parts of the editors

    private func input(_ text: Binding<String>, _ placeholder: String, id: String, onSubmit: @escaping () -> Void) -> some View {
        TextField(placeholder, text: text)
            .font(.nx(.subheadline)).autocorrectionDisabled().textInputAutocapitalization(.never)
            .submitLabel(.done).onSubmit(onSubmit)
            .padding(.horizontal, 12).frame(minHeight: max(36, space.tap))
            .background(badDate == id ? Theme.late.opacity(0.10) : Kit.rests, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .disabled(!editable)
            .accessibilityIdentifier(id)
    }

    private func option(_ title: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.nx(.subheadline, on ? .medium : .regular)).foregroundStyle(on ? Theme.accent : Kit.ink)
                .padding(.horizontal, 11).frame(minHeight: space.tap)
                .background(on ? Kit.accentWash : Color.clear, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!editable)
    }

    /// something set, with × to take it off
    private func chip(_ words: Text, off: String, remove: @escaping () -> Void) -> some View {
        HStack(spacing: 0) {
            words.padding(.leading, 10)
            Button(action: remove) {
                Image(systemName: "xmark").font(.nx(.caption2, .semibold)).foregroundStyle(Kit.faint)
                    .frame(width: space.tap, height: space.tap).contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityLabel(off)
        }
        .font(.nx(.subheadline))
        .background(Kit.rests, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .disabled(!editable)
    }

    private func small(_ title: String, _ kind: KitButtonStyle.Kind = .plain, icon: String? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Group { if let icon { Label(title, systemImage: icon) } else { Text(title) } }.frame(minHeight: space.tap)
        }
        .buttonStyle(KitButtonStyle(kind: kind, small: true))
        .disabled(!editable)
    }

    /// What a typed date means, as capture reads it: "x by <text>" for a deadline, "x on <text>" for a planned day.
    private func readDate(_ text: String, due: Bool) -> String? {
        let p = CaptureParse.parseLine("x \(due ? "by" : "on") \(text)", in: nil, today: store.today, commands: false)
        guard p.kind == .task else { return nil }
        return due ? p.facts.due : p.facts.plan.first
    }

    private func blank(_ s: String) -> Bool { s.trimmingCharacters(in: .whitespaces).isEmpty }

    // MARK: the editors

    @ViewBuilder private var planEditor: some View {
        FlowRow(spacing: 6) {
            ForEach(task.plan.sorted { $0.raw < $1.raw }, id: \.raw) { e in
                chip(Text(planLabel(e)).foregroundColor(e.day < store.today ? Kit.faint : Kit.ink), off: "Take off this day") { store.unplan(task, from: e.day) }
            }
            if !task.plannedDays.contains(store.today) {
                small("Today", .tone) { store.plan(task, on: store.today); shut() }.accessibilityIdentifier("panel-plan-today")
            }
            if !task.plannedDays.contains(Days.add(store.today, 1)) {
                small("Tomorrow", .tone) { store.plan(task, on: Days.add(store.today, 1)); shut() }
            }
        }
        input($planText, task.plan.isEmpty ? "today, thu 4pm…" : "Add a day: today, thu 4pm…", id: "panel-plan-in") {
            guard !blank(planText) else { return }
            if let raw = readDate(planText, due: false), let e = PlanEntry(raw) {
                store.setPlan(task, task.plan.filter { $0.day != e.day } + [e])
                planText = ""
                shut()
            } else { badDate = "panel-plan-in" }
        }
    }

    @ViewBuilder private var dueEditor: some View {
        input($dueText, task.due == nil ? "fri, 12 nov, next week…" : "Change: fri, 12 nov…", id: "panel-due-in") {
            guard !blank(dueText) else { return }
            if let d = readDate(dueText, due: true) { store.setDue(task, d); dueText = ""; shut() } else { badDate = "panel-due-in" }
        }
        FlowRow(spacing: 6) {
            small("Pick a day", .tone, icon: "calendar") { withAnimation(Kit.snap) { pickDue.toggle() } }
                .accessibilityIdentifier("panel-due-pick")
            if task.due != nil {
                small("No deadline") { store.setDue(task, nil); shut() }.accessibilityIdentifier("panel-due-none")
            }
        }
        if pickDue {
            DatePicker("Due", selection: Binding(get: { task.due.flatMap(Days.date) ?? Date() }, set: { store.setDue(task, Days.iso($0)); shut() }),
                       displayedComponents: .date)
                .datePickerStyle(.graphical).labelsHidden().frame(maxWidth: 340)
                .disabled(!editable)
                .transition(.opacity)
        }
    }

    @ViewBuilder private var estimateEditor: some View {
        let cur = Self.minutes(task.est)
        FlowRow(spacing: 4) {
            ForEach(TaskDetailView.estimates, id: \.self) { e in
                let m = Self.minutes(e)
                option(TimeWords.dur(m), on: cur == m) { store.setEstimate(task, cur == m ? nil : e); shut() }
            }
            if cur > 0 && !TaskDetailView.estimates.contains(where: { Self.minutes($0) == cur }) {
                option(TimeWords.dur(cur), on: true) { store.setEstimate(task, nil); shut() }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("panel-est")
        TaskTimeSection(task: task)
    }

    private static let week = ["mon", "tue", "wed", "thu", "fri", "sat", "sun"]

    /// "Monday", "thu" → the short names the chips use, in the order written.
    private static func weekDays(_ on: [String]) -> [String] {
        var out: [String] = []
        for d in on {
            let short: String = String(d.lowercased().prefix(3))
            if week.contains(short) && !out.contains(short) { out.append(short) }
        }
        return out
    }

    /// (a weekly one's days are picked next, so it stays open)
    private func setRepeat(_ freq: String, _ days: [String], _ until: String?) {
        store.setRepeat(task, freq == "never" ? nil : NexusCore.Repeat(freq: freq, on: freq == "week" ? Self.week.filter { days.contains($0) } : [], until: until))
        if freq != "week" { shut() }
    }

    /// How often, then (weekly) the days it falls on and (any) the day it ends, as the laptop's RepeatField; each change has Undo on the bar.
    private var repeatEditor: some View {
        let freq = task.every?.freq ?? "never"
        let on = Self.weekDays(task.every?.on ?? [])
        let until = task.every?.until
        return VStack(alignment: .leading, spacing: 6) {
            FlowRow(spacing: 4) {
                ForEach([("never", "Never"), ("day", "Daily"), ("weekdays", "Weekdays"), ("week", "Weekly")], id: \.0) { k, l in
                    option(l, on: freq == k) { if k != freq { setRepeat(k, on, k == "never" ? nil : until) } }
                        .accessibilityIdentifier("repeat-\(k)")
                }
            }
            if freq == "week" {
                FlowRow(spacing: 4) {
                    ForEach(Self.week, id: \.self) { d in
                        option(String(d.prefix(2)).capitalized, on: on.contains(d)) {
                            setRepeat("week", on.contains(d) ? on.filter { $0 != d } : on + [d], until)
                        }
                        .accessibilityIdentifier("repeat-on-\(d)")
                        .accessibilityAddTraits(on.contains(d) ? .isSelected : [])
                    }
                }
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("repeat-days")
            }
            if freq != "never" {
                if let u = until {
                    HStack(spacing: 4) {
                        Text("until \(Days.label(u))").font(.nx(.footnote)).foregroundStyle(Kit.ink)
                        Button { setRepeat(freq, on, nil) } label: {
                            Image(systemName: "xmark.circle.fill").foregroundStyle(Kit.faint).frame(width: space.tap, height: space.tap).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain).disabled(!editable)
                        .accessibilityLabel("Keep repeating").accessibilityIdentifier("repeat-until-clear")
                    }
                    .accessibilityElement(children: .contain).accessibilityIdentifier("repeat-until")
                } else {
                    input($untilText, "Ends: 19 dec, end of term…", id: "repeat-until-in") {
                        guard !blank(untilText) else { return }
                        if let d = readDate(untilText, due: true) { setRepeat(freq, on, String(d.prefix(10))); untilText = ""; badDate = nil }
                        else { badDate = "repeat-until-in" }
                    }
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("panel-repeat")
    }

    private var waitingEditor: some View {
        TextField("Nobody: type a name", text: $waiting)
            .font(.nx(.subheadline)).focused(focus, equals: .waiting).submitLabel(.done).onSubmit { save(); shut() }
            .padding(.horizontal, 12).frame(minHeight: max(36, space.tap))
            .background(Kit.rests, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .disabled(!editable)
            .accessibilityIdentifier("panel-wait")
    }

    /// The answer came (WaitReplies, the laptop's waitReplies): who, their line, Open it (the mail) and Stop waiting.
    private func replied(_ r: WaitReplies.Reply) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label {
                (Text("\(r.from) replied").fontWeight(.semibold) + Text(r.line.isEmpty ? "" : ": \(r.line)"))
                    .font(.nx(.footnote)).foregroundStyle(Kit.ink).lineLimit(2)
            } icon: {
                Image(systemName: r.kind == "mail" ? "envelope" : "bubble.left").foregroundStyle(Theme.accent)
            }
            HStack(spacing: 8) {
                if let thread = r.thread {
                    Button("Open it") {
                        MailLinks.open(id: thread)
                        store.openTaskId = nil
                    }
                    .buttonStyle(KitButtonStyle(kind: .tone, small: true))
                    .accessibilityIdentifier("panel-replied-open")
                }
                Button("Stop waiting") {
                    waiting = ""
                    store.setWaiting(task, on: nil, since: nil)
                    WaitReplies.shared.forget(task.id)
                }
                .buttonStyle(KitButtonStyle(kind: .plain, small: true))
                .disabled(!editable)
                .accessibilityIdentifier("panel-replied-stop")
            }
        }
        .padding(10)
        .background(Theme.accent.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .padding(.bottom, 8)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("panel-replied")
    }

    /// a week or a month instead of a day (Sometime.swift): it waits in Today's This week fold until it gets a day
    private var sometimeEditor: some View {
        let choices = Sometime.choices(today: store.today)
        return FlowRow(spacing: 4) {
            ForEach(choices, id: \.value) { c in
                option(c.label, on: task.sometime == c.value) { store.setSometime(task, task.sometime == c.value ? nil : c.value); shut() }
            }
            if let v = task.sometime, !choices.contains(where: { $0.value == v }), let i = Sometime.info(v, today: store.today) {
                option(i.label, on: true) { store.setSometime(task, nil); shut() }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("panel-sometime")
    }

    private var tagsEditor: some View {
        FlowRow(spacing: 6) {
            ForEach(task.tags, id: \.self) { g in
                chip(Text("#" + g), off: "Remove \(g)") { store.setTags(task, task.tags.filter { $0 != g }) }
            }
            TextField("+ tag", text: $tagText)
                .font(.nx(.subheadline)).autocorrectionDisabled().textInputAutocapitalization(.never).submitLabel(.done)
                .onSubmit {
                    let g = tagText.trimmingCharacters(in: CharacterSet(charactersIn: "# ")).split(separator: " ").joined(separator: "-")
                    tagText = ""
                    if !g.isEmpty && !task.tags.contains(g) { store.setTags(task, task.tags + [g]) }
                }
                .padding(.horizontal, 10).frame(width: 120).frame(minHeight: space.tap)
                .background(Kit.rests, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .disabled(!editable)
                .accessibilityIdentifier("panel-tag")
        }
    }

    private var someday: some View {
        HStack(spacing: 10) {
            Toggle("Someday", isOn: Binding(get: { task.ownSomeday }, set: { store.setSomeday(task, $0) }))
                .labelsHidden().tint(Theme.accent).fixedSize()
                .accessibilityIdentifier("panel-someday")
            Text(task.ownSomeday ? "Parked: off Today, the Planner and the other lenses" : "Park it out of the way")
                .font(.nx(.footnote)).foregroundStyle(Kit.muted)
        }
    }

    /// Where the task came from (`source:`): a place in Nexus opens here (a board at its spot, a school's essays, a recording, an
    /// idea, the Calendar on an event's day, a file; NexusCore NexusLinkTarget), a web page or a mail in the browser.
    private func source(_ u: String) -> some View {
        let target = NexusLinkTarget.read(u)
        let own = task.sourceLabel?.trimmingCharacters(in: .whitespaces) ?? ""
        let words: String = own.isEmpty ? (target?.words ?? (URL(string: u)?.host ?? u)) : own
        return Button {
            save()
            guard let url = URL(string: u) else { return }
            // what only the laptop opens (a WhatsApp chat, a school mail) is said here, the panel left open, since nothing opens on
            // this device (closing it first took the words away with the panel's own Undo bar: train 4 runs 9-11)
            if let words = TaskDetailView.laptopOnly(target) { store.toast = .init(message: words); return }
            // a nexus:// link that names nothing it may open (a file outside the data folder) opens nothing, as on the laptop
            if target != nil { WindowRouter.shared.link = url; store.openTaskId = nil }
            // an email: the conversation in Mail (Gmail on the web only when Mail isn't set up), the panel out of its way
            else if MailLinks.open(url) { store.openTaskId = nil }
            else if url.scheme != "nexus" { openURL(url) }
        } label: {
            Label(words, systemImage: GmailLink.thread(u) != nil ? "envelope" : TaskDetailView.sourceIcon(target)).lineLimit(1)
        }
        .buttonStyle(KitButtonStyle(kind: .tone, small: true))
        .accessibilityIdentifier("panel-source")
        .accessibilityValue(GmailLink.thread(u) != nil ? "mail" : "")
    }
}

extension LayoutSpace {
    /// one fact's line in the opened task: closer than a list's rows, never under what a finger needs
    var factLine: CGFloat { max(tap, row - 10) }
}

/// A fact's name and what it says, on one line (under each other at the largest text): DetailFacts' columns, each line tall enough to
/// press. Its own row, because DetailFacts' lines are only read.
struct FactRow<Value: View>: View {
    private let name: String
    private let value: Value
    @ScaledMetric(relativeTo: .subheadline) private var names: CGFloat = 92
    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.space) private var space

    init(_ name: String, @ViewBuilder value: () -> Value) {
        self.name = name
        self.value = value()
    }

    var body: some View {
        let big = type.isAccessibilitySize
        let across = big ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2)) : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 12))
        across {
            Text(name).foregroundStyle(Kit.muted).frame(width: big ? nil : names, alignment: .leading)
            value.foregroundStyle(Kit.ink).frame(maxWidth: .infinity, alignment: .leading)
        }
        .font(.nx(.subheadline))
        .frame(maxWidth: .infinity, minHeight: space.factLine, alignment: .leading)
    }
}

extension TaskDetailView {
    static func sourceIcon(_ target: NexusLinkTarget?) -> String {
        switch target {
        case .board?: return "rectangle.and.pencil.and.ellipsis"
        case .recording?: return "mic"
        case .idea?: return "lightbulb"
        case .school?: return "graduationcap"
        case .whatsapp?: return "bubble.left"
        case .schoolMail?: return "envelope"
        case .calendar?, .dayPage?: return "calendar"
        case .card?: return "note.text"
        case .file?: return "doc"
        case .design?: return "rectangle.on.rectangle.angled"
        case .task?, .subject?, .project?, .place?: return "arrow.up.right.square"
        case nil: return "globe"
        }
    }

    /// The words for a From that only the laptop opens (RootView.openLink says the same for such a link from outside the app).
    static func laptopOnly(_ target: NexusLinkTarget?) -> String? {
        switch target {
        case .whatsapp?: return "WhatsApp chats open in Nexus on the laptop."
        case .schoolMail?: return "School mail opens in Nexus on the laptop."
        default: return nil
        }
    }
}
