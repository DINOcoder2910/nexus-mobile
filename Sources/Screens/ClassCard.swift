import SwiftUI
import NexusCore

/// The school day as one card (Dec 5 2026), as the laptop's `SchoolDay.tsx`, from the same backend command (`schoolDay`,
/// nexus desktop/backend/src/schoolday.rs) through SharedBackend: before a class, its homework due by then; in class, Notes and
/// Record open the day's page in the class's notebook (made the first time, `classPage`), recording at once; just after, what
/// was added to the class today (Schoology's homework) and the unit taught, to mark covered. On Today above Next up and on Home.
/// Today and Home ask again each minute, so Next class turns into In class now by itself. Nothing shows on a day without classes.
struct ClassCard: View {
    @Environment(NexusStore.self) private var store
    var whereShown = "today"
    /// a half of Today's band (NowBandView): no surface of its own, its buttons at the right of its name
    var band = false
    /// a task stands beside it with Start, the one green button: Record is quiet then
    var beside = false
    /// the iPhone's Today (Dec 30 2026): one calm card, its name on one line, two buttons and what is due behind its count
    var calm = false
    @State private var dueOpen = false
    @Environment(\.dynamicTypeSize) private var type
    @State private var ticked: Set<String> = []
    /// the lessons of the unit taught with an explainer video here (Learn's clips, synced from the laptop), for Watch
    @State private var videos: [LessonVideos.Lesson] = []
    @State private var playing: LessonVideos.Lesson?

    // (the minute's refresh is on Today's and Home's page, which are always there: an empty card would never run a .task)
    var body: some View { content }

    /// Which class the card is about: the one that is on, else the one just over, else the next; nil when there is none.
    static func phase(_ s: JSONValue?) -> NowBand.ClassPhase? {
        if s?["current"]?["ws"]?["id"]?.string != nil { return .now }
        if s?["ended"]?["ws"]?["id"]?.string != nil { return .ended }
        return s?["next"]?["ws"]?["id"]?.string != nil ? .next : nil
    }

    static func lesson(_ s: JSONValue?) -> JSONValue? {
        guard let p = phase(s) else { return nil }
        return s?[p == .now ? "current" : p.rawValue]
    }

    @ViewBuilder
    private var content: some View {
        let s = DayLibrary.shared.school
        if let s, let phase = Self.phase(s)?.rawValue, let l = Self.lesson(s), let wsId = l["ws"]?["id"]?.string {
            let color = store.color(workstream: wsId)
            let later = l["day"]?.string != s["today"]?.string
            let unitCode: String? = l["unit"]?["code"]?.string
            let videoKey: String = "\(wsId)|\(unitCode ?? "")"
            Group {
                if calm { quiet(s, l, phase, later, color, wsId) } else if band { half(s, l, phase, later, color, wsId) } else { card(s, l, phase, later, color, wsId) }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("class-card-\(phase)")
            .task(id: videoKey) { await loadVideos(wsId, unitCode) }
            .fullScreenCover(item: $playing) { lesson in LessonPlayerView(lesson: lesson, root: store.folder) }
        }
    }

    /// on its own surface, where it stands alone (Home, the Browser's start, the Second screen)
    private func card(_ s: JSONValue, _ l: JSONValue, _ phase: String, _ later: Bool, _ color: Color, _ wsId: String) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .center, spacing: 16) { words(s, l, phase, later, color); Spacer(minLength: 8); actions(l, phase, later, wsId) }
            VStack(alignment: .leading, spacing: 12) { words(s, l, phase, later, color); actions(l, phase, later, wsId) }
        }
        .padding(.horizontal, 20).padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(phase == "now" ? color.opacity(0.10) : Color.clear, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(color.opacity(phase == "now" ? 0 : 0.35), lineWidth: 1))
    }

    // MARK: the iPhone's Today

    /// "Next class in 1h 31m", the name on one line, its hours and room, two buttons, and "2 due", which opens what is due for it
    private func quiet(_ s: JSONValue, _ l: JSONValue, _ phase: String, _ later: Bool, _ color: Color, _ wsId: String) -> some View {
        let due: [JSONValue] = homeworkLeft(l, phase)
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                if phase == "now" { Circle().fill(Theme.late).frame(width: 7, height: 7) }
                Text(quietWhen(s, l, phase, later)).font(.nx(.footnote, .semibold)).foregroundStyle(color).lineLimit(1).minimumScaleFactor(0.8)
            }
            Text(l["ws"]?["name"]?.string ?? "").font(.nx(size: 21, .semibold, display: true)).foregroundStyle(Kit.ink)
                .lineLimit(1).minimumScaleFactor(0.7)
                .accessibilityIdentifier("class-card-name")
            Text(quietFacts(l)).font(.nx(.footnote)).foregroundStyle(Kit.muted).lineLimit(1).minimumScaleFactor(0.8)
            Group {
                if type.isAccessibilitySize {
                    VStack(alignment: .leading, spacing: 6) { HStack(spacing: 8) { quietActions(l, phase, later, wsId, named: false) }; dueButton(due, phase) }
                } else {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 8) { quietActions(l, phase, later, wsId, named: true); Spacer(minLength: 4); dueButton(due, phase) }
                        HStack(spacing: 8) { quietActions(l, phase, later, wsId, named: false); Spacer(minLength: 4); dueButton(due, phase) }
                    }
                }
            }
            .padding(.top, 6)
            if dueOpen && !due.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(due.enumerated()), id: \.offset) { _, h in homeworkRow(h, color).frame(minHeight: 44) }
                }
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("class-card-homework")
            }
            if phase == "ended", let f = ClassStudy.read(l["after"]?["recording"]?["study"], subject: wsId) { ClassGoOverIt(found: f).padding(.vertical, 6) }
        }
        .padding(.horizontal, 16).padding(.top, 11).padding(.bottom, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(color.opacity(0.12), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    /// what is due for the class (just over: what was added today) and not ticked here
    private func homeworkLeft(_ l: JSONValue, _ phase: String) -> [JSONValue] {
        let all: [JSONValue] = (phase == "ended" ? l["after"]?["added"]?.array : l["homework"]?.array) ?? []
        return all.filter { !ticked.contains($0["id"]?.string ?? "") }
    }

    private func quietWhen(_ s: JSONValue, _ l: JSONValue, _ phase: String, _ later: Bool) -> String {
        let end: String = Self.minutes(l["end"]?.string).map { TimeWords.clockAp($0) } ?? ""
        if phase == "now" { return "In class now, until \(end)" }
        if phase == "ended" { return "Ended at \(end)" }
        let day: String = l["day"]?.string ?? ""
        if later { return "Next class " + (day == Days.add(s["today"]?.string ?? "", 1) ? "tomorrow" : Days.shortDay(day)) }
        let now: Int = Self.minutes(s["now"]?.string) ?? 0
        let d: Int = (Self.minutes(l["start"]?.string) ?? now) - now
        return "Next class in " + (d < 60 ? "\(d) min" : TimeWords.dur(d))
    }

    /// "8:30 – 9:45am, Room 204"
    private func quietFacts(_ l: JSONValue) -> String {
        let end: String? = Self.minutes(l["end"]?.string).map { TimeWords.clockAp($0) }
        let hours: String = Self.minutes(l["start"]?.string).map { PhoneToday.hours(TimeWords.clockAp($0), end) } ?? ""
        return [hours, l["where"]?.string ?? ""].filter { !$0.isEmpty }.joined(separator: ", ")
    }

    /// Two at most: Notes and Record; just over, the class's page and Mark covered. The rest is behind ⋯.
    @ViewBuilder
    private func quietActions(_ l: JSONValue, _ phase: String, _ later: Bool, _ wsId: String, named: Bool) -> some View {
        let locked: Bool = store.snapshot.readOnlyReason != nil
        let taught: Bool = phase == "ended" && Self.untaught(l["unit"])
        Button { open(l, wsId, record: false) } label: { quietLabel(phase == "ended" ? "Class page" : "Notes", "pencil.and.scribble", named) }
            .buttonStyle(KitButtonStyle(kind: .primary, small: true)).disabled(locked)
            .frame(minHeight: 44)
            .accessibilityIdentifier("class-card-page")
        if phase != "ended" && !later {
            Button { open(l, wsId, record: true) } label: { quietLabel("Record", "mic.fill", named) }
                .buttonStyle(KitButtonStyle(kind: .tone, small: true)).disabled(locked)
                .frame(minHeight: 44)
                .accessibilityIdentifier("class-card-record")
        } else if taught {
            Button { setUnit(l, l["unit"]?["code"]?.string ?? "", "done") } label: { quietLabel("Mark covered", "checkmark", named) }
                .buttonStyle(KitButtonStyle(kind: .tone, small: true)).disabled(locked)
                .frame(minHeight: 44)
                .accessibilityIdentifier("class-unit-done")
        }
        quietMore(l, taught: taught, locked: locked)
    }

    private func quietLabel(_ title: String, _ icon: String, _ named: Bool) -> some View {
        Group {
            if named { Label(title, systemImage: icon).lineLimit(1).fixedSize() } else { Label(title, systemImage: icon).labelStyle(.iconOnly) }
        }
        .frame(minHeight: 30)
    }

    /// The unit taught, its videos and Partly covered
    @ViewBuilder
    private func quietMore(_ l: JSONValue, taught: Bool, locked: Bool) -> some View {
        let code: String = l["unit"]?["code"]?.string ?? ""
        if !code.isEmpty || !videos.isEmpty {
            Menu {
                Section(code.isEmpty ? "" : "\(code) \(l["unit"]?["title"]?.string ?? "")") {
                    ForEach(videos) { v in
                        Button { playing = v } label: { Label(videos.count == 1 ? "Watch" : "Watch \(v.title)", systemImage: "play.rectangle") }
                            .accessibilityIdentifier("class-card-watch")
                    }
                    if taught && l["unit"]?["status"]?.string == "not-yet" {
                        Button { setUnit(l, code, "partial") } label: { Label("Partly covered", systemImage: "circle.lefthalf.filled") }.disabled(locked)
                            .accessibilityIdentifier("class-unit-partial")
                    }
                }
            } label: {
                Image(systemName: "ellipsis").font(.system(size: 15, weight: .medium)).foregroundStyle(Kit.muted)
                    .frame(width: 40, height: 44).contentShape(Rectangle())
            }
            .accessibilityLabel("More for this class")
            .accessibilityIdentifier("class-card-more")
        }
    }

    @ViewBuilder
    private func dueButton(_ due: [JSONValue], _ phase: String) -> some View {
        if !due.isEmpty {
            Button { withAnimation(Kit.snap) { dueOpen.toggle() } } label: {
                HStack(spacing: 6) {
                    Text("\(due.count) \(phase == "ended" ? "added" : "due")").font(.nx(.subheadline)).lineLimit(1).fixedSize()
                    Image(systemName: "chevron.down").font(.system(size: 11, weight: .semibold)).rotationEffect(.degrees(dueOpen ? 180 : 0)).accessibilityHidden(true)
                }
                .foregroundStyle(Kit.muted)
                .frame(minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint(phase == "ended" ? "What was added today" : "What is due for this class")
            .accessibilityValue(dueOpen ? "Open" : "Closed")
            .accessibilityIdentifier("class-card-due")
        }
    }

    /// Today's band: when and its name with its buttons beside them, then where, what is due and what was taught
    private func half(_ s: JSONValue, _ l: JSONValue, _ phase: String, _ later: Bool, _ color: Color, _ wsId: String) -> some View {
        let taught: Bool = phase == "ended" && Self.untaught(l["unit"])
        return VStack(alignment: .leading, spacing: 4) {
            BandHead {
                VStack(alignment: .leading, spacing: 2) {
                    whenLine(s, l, phase, later, color)
                    Text(l["ws"]?["name"]?.string ?? "").font(.nx(size: 20, .semibold, display: true)).foregroundStyle(Kit.ink).lineLimit(2)
                }
            } full: {
                bandActions(l, phase, later, wsId, named: true)
            } short: {
                bandActions(l, phase, later, wsId, named: false)
            }
            // just over, the line below says what was taught: once is enough
            facts(l, unit: !taught)
            homework(l, phase, color)
            if taught { taughtLine(l) }
            if phase == "ended", let f = ClassStudy.read(l["after"]?["recording"]?["study"], subject: wsId) { ClassGoOverIt(found: f) }
        }
        .padding(.horizontal, 18).padding(.top, 13).padding(.bottom, 12)
    }

    /// the unit taught isn't marked covered yet
    private static func untaught(_ unit: JSONValue?) -> Bool {
        guard unit?["code"]?.string != nil, let st = unit?["status"]?.string else { return false }
        return st != "done"
    }

    @ViewBuilder
    private func bandActions(_ l: JSONValue, _ phase: String, _ later: Bool, _ wsId: String, named: Bool) -> some View {
        HStack(spacing: 8) {
            Group {
                Button { open(l, wsId, record: false) } label: { BandLabel(title: phase == "ended" ? "Class page" : "Notes", icon: "pencil.and.scribble", named: named) }
                    .buttonStyle(.kit)
                    .accessibilityIdentifier("class-card-page")
                if phase != "ended" && !later {
                    Button { open(l, wsId, record: true) } label: { BandLabel(title: "Record", icon: "mic.fill", named: named) }
                        .buttonStyle(KitButtonStyle(kind: phase == "now" && !beside ? .primary : .tone))
                        .accessibilityIdentifier("class-card-record")
                }
            }
            .disabled(store.snapshot.readOnlyReason != nil)
            WatchLessonButton(lessons: videos, playing: $playing, small: Device.isPhone, testId: "class-card-watch",
                              // three buttons during a class: beside the word, "In class now · until 10am" broke in two
                              named: named || phase == "ended" || Device.isPhone)
        }
    }

    /// what is due for the class (just over: what was added today), each with its tick
    @ViewBuilder
    private func homework(_ l: JSONValue, _ phase: String, _ color: Color) -> some View {
        let all: [JSONValue] = (phase == "ended" ? l["after"]?["added"]?.array : l["homework"]?.array) ?? []
        let hw: [JSONValue] = Array(all.filter { !ticked.contains($0["id"]?.string ?? "") }.prefix(3))
        if !hw.isEmpty {
            HStack(alignment: .top, spacing: 10) {
                Text(phase == "ended" ? "Added today" : "Due for this class").font(.nx(.footnote)).foregroundStyle(Kit.muted).padding(.top, 7)
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(hw.enumerated()), id: \.offset) { _, h in homeworkRow(h, color) }
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("class-card-homework")
        }
    }

    private func homeworkRow(_ h: JSONValue, _ color: Color) -> some View {
        let id: String = h["id"]?.string ?? ""
        return HStack(spacing: 6) {
            Button { tick(id) } label: {
                Image(systemName: "circle").foregroundStyle(color).frame(width: 24, height: 32)
                    .contentShape(Rectangle().inset(by: -6))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Tick \(h["title"]?.string ?? "")")
            .accessibilityIdentifier("class-hw-tick")
            Text(h["title"]?.string ?? "").font(.nx(.subheadline)).foregroundStyle(Kit.ink).lineLimit(1)
                .contentShape(Rectangle())
                .onTapGesture { if let t = store.task(id) { store.open(t) } }
        }
    }

    /// Taught today, with Mark covered beside it, or under it where the half is narrow
    private func taughtLine(_ l: JSONValue) -> some View {
        let code: String = l["unit"]?["code"]?.string ?? "", partly: Bool = l["unit"]?["status"]?.string == "partial"
        let words = Text("Taught today: \(code), \(partly ? "partly covered" : "not covered yet").").font(.nx(.subheadline)).foregroundColor(Kit.muted)
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) { words.lineLimit(1); taughtButtons(l, code) }
            VStack(alignment: .leading, spacing: 6) { words; taughtButtons(l, code) }
        }
        .accessibilityElement(children: .contain)
    }

    private func taughtButtons(_ l: JSONValue, _ code: String) -> some View {
        HStack(spacing: 8) {
            if l["unit"]?["status"]?.string == "not-yet" {
                Button("Partly covered") { setUnit(l, code, "partial") }.buttonStyle(.kit)
                    .accessibilityIdentifier("class-unit-partial")
            }
            Button("Mark covered") { setUnit(l, code, "done") }.buttonStyle(.kit)
                .accessibilityIdentifier("class-unit-done")
        }
        .lineLimit(1).fixedSize()
    }

    /// the unit's lessons whose clip is in the class's study/learn/clips
    private func loadVideos(_ wsId: String, _ code: String?) async {
        guard let code, !code.isEmpty else { videos = []; return }
        let all: [LessonVideos.Lesson] = await LessonVideoLoad.of(store.folder, classFolder: store.workstream(wsId)?.folder)
        videos = LessonVideos.of(all, unit: code)
    }

    private static func span(_ a: Int, _ b: Int?) -> String {
        guard let b else { return TimeWords.clockAp(a) }
        return "\(TimeWords.clockAp(a))–\(TimeWords.clockAp(b))"
    }

    static func minutes(_ hm: String?) -> Int? {
        guard let hm, hm.count >= 5, let h = Int(hm.prefix(2)), let m = Int(hm.dropFirst(3).prefix(2)) else { return nil }
        return h * 60 + m
    }

    private func when(_ s: JSONValue, _ l: JSONValue, _ phase: String, _ later: Bool) -> String {
        let start = Self.minutes(l["start"]?.string), end = Self.minutes(l["end"]?.string), now = Self.minutes(s["now"]?.string) ?? 0
        let at = { (m: Int?) in m.map { TimeWords.clockAp($0) } ?? "" }
        switch phase {
        case "now": return "In class now · until \(at(end))"
        case "ended": return "Just ended · \(at(end))"
        default:
            if later {
                let d = l["day"]?.string ?? ""
                return "Next class · \(d == Days.add(s["today"]?.string ?? "", 1) ? "tomorrow" : Days.shortDay(d)) \(at(start))"
            }
            let d = (start ?? now) - now
            return "Next class · \(at(start)), in " + (d < 60 ? "\(d) min" : TimeWords.dur(d))
        }
    }

    private func whenLine(_ s: JSONValue, _ l: JSONValue, _ phase: String, _ later: Bool, _ color: Color) -> some View {
        HStack(spacing: 6) {
            if phase == "now" { Circle().fill(Theme.late).frame(width: 7, height: 7) }
            Text(when(s, l, phase, later)).font(.nx(.footnote, .semibold)).foregroundStyle(color)
        }
    }

    /// its hours, its room and the unit
    private func facts(_ l: JSONValue, unit shown: Bool) -> some View {
        let unit: JSONValue? = shown ? l["unit"] : nil
        return HStack(spacing: 12) {
            if let a = Self.minutes(l["start"]?.string) { Text(Self.span(a, Self.minutes(l["end"]?.string))).layoutPriority(2) }
            if let w = l["where"]?.string, !w.isEmpty { Label(w, systemImage: "mappin").labelStyle(.titleAndIcon).layoutPriority(1) }
            if let c = unit?["code"]?.string { Label("\(c) \(unit?["title"]?.string ?? "")", systemImage: "graduationcap").lineLimit(1) }
        }
        .lineLimit(1)
        .font(.nx(.footnote)).foregroundStyle(Kit.muted)
    }

    private func words(_ s: JSONValue, _ l: JSONValue, _ phase: String, _ later: Bool, _ color: Color) -> some View {
        let hw = ((phase == "ended" ? l["after"]?["added"]?.array : l["homework"]?.array) ?? []).filter { !ticked.contains($0["id"]?.string ?? "") }
        let unit = l["unit"]
        return VStack(alignment: .leading, spacing: 4) {
            whenLine(s, l, phase, later, color)
            Text(l["ws"]?["name"]?.string ?? "").font(.nx(size: 20, .semibold, display: true)).foregroundStyle(Kit.ink)
            facts(l, unit: true)
            if !hw.isEmpty {
                // a line each on the iPhone: three in one row had room for "Past…", "Revise…" and "Mark…"
                let row = Device.isPhone ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 12))
                row {
                    Text(phase == "ended" ? "Added today" : "Due for this class").font(.nx(.caption)).foregroundStyle(.secondary)
                    ForEach(Array(hw.prefix(3).enumerated()), id: \.offset) { _, h in
                        let id = h["id"]?.string ?? ""
                        HStack(spacing: 6) {
                            Button { tick(id) } label: { Image(systemName: "circle").foregroundStyle(color) }
                                .buttonStyle(.plain)
                                .accessibilityIdentifier("class-hw-tick")
                            Text(h["title"]?.string ?? "").lineLimit(1).foregroundStyle(Kit.ink)
                                .onTapGesture { if let t = store.task(id) { store.open(t) } }
                        }
                    }
                }
                .font(.nx(.subheadline))
                .padding(.top, 4)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("class-card-homework")
            }
            if phase == "ended", let code = unit?["code"]?.string, let st = unit?["status"]?.string, st != "done" {
                HStack(spacing: 8) {
                    Text("Taught today: \(code), \(st == "partial" ? "partly covered" : "not covered yet").").font(.nx(.subheadline)).foregroundStyle(Kit.muted)
                    if st == "not-yet" {
                        Button("Partly covered") { setUnit(l, code, "partial") }.buttonStyle(KitButtonStyle(kind: .tone, small: true))
                            .accessibilityIdentifier("class-unit-partial")
                    }
                    Button("Mark covered") { setUnit(l, code, "done") }.buttonStyle(KitButtonStyle(kind: .tone, small: true))
                        .accessibilityIdentifier("class-unit-done")
                }
                .padding(.top, 4)
                .accessibilityElement(children: .contain)
            }
            // the class was recorded: its Learn lesson and the unit's bank questions (ClassStudy.swift)
            if phase == "ended", let f = ClassStudy.read(l["after"]?["recording"]?["study"], subject: l["ws"]?["id"]?.string) { ClassGoOverIt(found: f) }
        }
    }

    @ViewBuilder
    private func actions(_ l: JSONValue, _ phase: String, _ later: Bool, _ wsId: String) -> some View {
        // three side by side: at full size on the iPhone the words broke in the middle ("Note-s", "Recor-d")
        HStack(spacing: Device.isPhone ? 8 : 10) {
            HStack(spacing: Device.isPhone ? 8 : 10) {
                Button { open(l, wsId, record: false) } label: { Label(phase == "ended" ? "Class page" : "Notes", systemImage: "pencil.and.scribble").lineLimit(1).fixedSize() }
                    .buttonStyle(KitButtonStyle(kind: .tone, small: Device.isPhone))
                    .accessibilityIdentifier("class-card-page")
                if phase != "ended" && !later {
                    Button { open(l, wsId, record: true) } label: { Label("Record", systemImage: "mic.fill").lineLimit(1).fixedSize() }
                        .buttonStyle(KitButtonStyle(kind: phase == "now" ? .primary : .tone, small: Device.isPhone))
                        .accessibilityIdentifier("class-card-record")
                }
            }
            .disabled(store.snapshot.readOnlyReason != nil)
            // the unit's explainer video (only reads, so not held back on a read-only folder)
            WatchLessonButton(lessons: videos, playing: $playing, small: Device.isPhone, testId: "class-card-watch")
        }
    }

    /// the day's page of the class (made the first time), opened, recording when asked
    private func open(_ l: JSONValue, _ wsId: String, record: Bool) {
        Task {
            var board = l["page"]?.string
            if board == nil {
                let r = await DayLibrary.shared.write("classPage", [("ws", .string(wsId)), ("day", .string(l["day"]?.string ?? store.today))], store: store)
                board = r?["board"]?.string
                if r?["made"]?.bool == true { store.toast = .init(message: "Made today's page in \(l["ws"]?["name"]?.string ?? "the class")'s notebook") }
            }
            guard let board else { return }
            store.openBoard = .init(path: board, focus: nil, record: record)
        }
    }

    private func tick(_ id: String) {
        guard !id.isEmpty else { return }
        ticked.insert(id)
        Task { await DayLibrary.shared.write("tick", [("id", .string(id)), ("done", .bool(true))], store: store) }
    }

    /// the unit taught marked covered (or partly) in the class's study/units.yaml, that one line (`studyUnitSet`); Undo on the bar
    /// puts the file back, as the laptop's toast does
    private func setUnit(_ l: JSONValue, _ code: String, _ status: String) { Self.setUnit(l, code, status, store) }

    /// Home's row for the class just ended: its unit covered
    static func markCovered(_ store: NexusStore) {
        guard let l = lesson(DayLibrary.shared.school), let code = l["unit"]?["code"]?.string else { return }
        setUnit(l, code, "done", store)
    }

    private static func setUnit(_ l: JSONValue, _ code: String, _ status: String, _ store: NexusStore) {
        guard let ws = l["ws"]?["id"]?.string else { return }
        let rel: String? = store.workstream(ws).map { $0.folder + "/study/units.yaml" }
        let url: URL? = rel.map { store.folder.appendingPathComponent($0) }
        Task {
            let before: String? = url.flatMap { try? FolderAccess.read($0) }
            let r = await DayLibrary.shared.write("studyUnitSet", [("id", .string(ws)), ("code", .string(code)), ("status", .string(status))], store: store)
            await DayLibrary.shared.refreshSchool(store)
            let words: String = "\(code) is \(status == "done" ? "covered" : "partly covered")"
            guard r != nil else {
                store.toast = .init(message: DayLibrary.shared.problem ?? "\(code) couldn't be marked")
                return
            }
            let wrote: String? = r?["changed"]?.array?.first?.string
            var change: Change? = nil
            if let rel, let url, let before, wrote == nil || wrote == rel, let after = try? FolderAccess.read(url), after != before {
                change = Change(file: rel, before: before, after: after, message: words)
            }
            store.toast = .init(message: words, change: change)
        }
    }
}
