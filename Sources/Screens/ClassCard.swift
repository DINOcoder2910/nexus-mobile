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
    @State private var ticked: Set<String> = []
    /// the lessons of the unit taught with an explainer video here (Learn's clips, synced from the laptop), for Watch
    @State private var videos: [LessonVideos.Lesson] = []
    @State private var playing: LessonVideos.Lesson?

    // (the minute's refresh is on Today's and Home's page, which are always there: an empty card would never run a .task)
    var body: some View { content }

    @ViewBuilder
    private var content: some View {
        let s = DayLibrary.shared.school
        let phase = s?["current"]?["ws"]?["id"]?.string != nil ? "now" : s?["ended"]?["ws"]?["id"]?.string != nil ? "ended" : "next"
        if let s, let l = s[phase == "now" ? "current" : phase], let ws = l["ws"], let wsId = ws["id"]?.string {
            let color = store.color(workstream: wsId)
            let later = l["day"]?.string != s["today"]?.string
            let unitCode: String? = l["unit"]?["code"]?.string
            let videoKey: String = "\(wsId)|\(unitCode ?? "")"
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .center, spacing: 16) { words(s, l, phase, later, color); Spacer(minLength: 8); actions(l, phase, later, wsId) }
                VStack(alignment: .leading, spacing: 12) { words(s, l, phase, later, color); actions(l, phase, later, wsId) }
            }
            .padding(.horizontal, 20).padding(.vertical, 14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(phase == "now" ? color.opacity(0.10) : Color.clear, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(color.opacity(phase == "now" ? 0 : 0.35), lineWidth: 1))
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("class-card-\(phase)")
            .task(id: videoKey) { await loadVideos(wsId, unitCode) }
            .fullScreenCover(item: $playing) { lesson in LessonPlayerView(lesson: lesson, root: store.folder) }
        }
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

    private static func minutes(_ hm: String?) -> Int? {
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

    private func words(_ s: JSONValue, _ l: JSONValue, _ phase: String, _ later: Bool, _ color: Color) -> some View {
        let hw = ((phase == "ended" ? l["after"]?["added"]?.array : l["homework"]?.array) ?? []).filter { !ticked.contains($0["id"]?.string ?? "") }
        let unit = l["unit"]
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                if phase == "now" { Circle().fill(Theme.late).frame(width: 7, height: 7) }
                Text(when(s, l, phase, later)).font(.nx(.footnote, .semibold)).foregroundStyle(color)
            }
            Text(l["ws"]?["name"]?.string ?? "").font(.nx(size: 20, .semibold, display: true)).foregroundStyle(Kit.ink)
            HStack(spacing: 12) {
                if let a = Self.minutes(l["start"]?.string) { Text(Self.span(a, Self.minutes(l["end"]?.string))) }
                if let w = l["where"]?.string, !w.isEmpty { Label(w, systemImage: "mappin").labelStyle(.titleAndIcon) }
                if let c = unit?["code"]?.string { Label("\(c) \(unit?["title"]?.string ?? "")", systemImage: "graduationcap").lineLimit(1) }
            }
            .font(.nx(.footnote)).foregroundStyle(Kit.muted)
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
    private func setUnit(_ l: JSONValue, _ code: String, _ status: String) {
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
