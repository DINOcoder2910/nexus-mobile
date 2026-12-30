import SwiftUI
import NexusCore

/// A class's units by theme, at the left of its Study page (a sheet on a narrow iPad, part of the page on the iPhone): how far each is
/// covered, its code and title, "now" on the one being studied. A tap makes a unit the page; a theme's name opens every sheet in it.
struct StudyUnitsList: View {
    let study: StudyLibrary.Study
    /// the unit the page shows; nil on the iPhone, where the list is the page
    let picked: String?
    let pick: (String) -> Void
    let openTheme: (String) -> Void
    let update: () -> Void

    @Environment(NexusStore.self) private var store
    @Environment(\.space) private var space
    @Environment(\.horizontalSizeClass) private var size
    /// the units with a lesson video here
    @State private var withVideo: Set<String> = []

    var body: some View {
        let units = study.units ?? []
        let now = StudyUnits.current(units)
        let phone = Device.isPhone && size == .compact
        VStack(alignment: .leading, spacing: phone ? 0 : space.partGap) {
            head(units)
            ForEach(study.themes) { t in if phone { fold(t, now: now) } else { theme(t, now: now) } }
        }
        .task(id: study.id) {
            let all: [LessonVideos.Lesson] = await LessonVideoLoad.of(store.folder, classFolder: study.workstream.folder)
            withVideo = LessonVideos.units(all)
        }
    }

    private func head(_ units: [StudyUnits.Unit]) -> some View {
        HStack(spacing: 8) {
            Text(Self.line(units)).font(.nx(.footnote)).foregroundStyle(Kit.muted)
            Spacer(minLength: 4)
            // every unit at once, with what your classes covered (UnitsUpdate.swift)
            if StudyLibrary.shared.canWrite(store) {
                Button(action: update) { Image(systemName: "pencil").frame(minWidth: 20) }
                    .buttonStyle(StudyChipStyle(plain: true))
                    .accessibilityLabel("Update what's covered")
                    .accessibilityIdentifier("units-update-open")
            }
        }
    }

    /// "6 done, 5 partly, 11 to go"
    static func line(_ units: [StudyUnits.Unit]) -> String {
        let done = units.filter { $0.status == "done" }.count, part = units.filter { $0.status == "partial" }.count
        let left = units.count - done - part
        var parts = ["\(done) done"]
        if part > 0 { parts.append("\(part) partly") }
        if left > 0 { parts.append("\(left) to go") }
        return parts.joined(separator: ", ")
    }

    /// A theme on the iPhone: it folds, the one he is in open, and its own page is its first row.
    private func fold(_ t: StudyUnits.Theme, now: String?) -> some View {
        let done = t.units.filter { $0.status == "done" }.count
        return PhoneFold(t.name.main, page: "study.\(study.id)", id: "theme-\(t.code)", count: "\(done) of \(t.units.count) done",
                         startsOpen: t.units.contains { $0.code == now }) {
            VStack(alignment: .leading, spacing: 0) {
                Button { openTheme(t.code) } label: {
                    HStack(spacing: 8) {
                        Text(t.name.sub ?? "Every sheet in it").font(.nx(.subheadline)).foregroundStyle(Kit.muted).lineLimit(1)
                        Spacer(minLength: 8)
                        Image(systemName: "chevron.right").imageScale(.small).foregroundStyle(Kit.faint).accessibilityHidden(true)
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint("Every sheet in it")
                .accessibilityIdentifier("study-theme-" + t.code)
                ForEach(t.units) { u in row(u, now: u.code == now) }
            }
            .padding(.bottom, 12)
        }
    }

    private func theme(_ t: StudyUnits.Theme, now: String?) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Button { openTheme(t.code) } label: {
                Text(t.name.sub.map { t.name.main + ", " + $0 } ?? t.name.main)
                    .font(.nx(.footnote)).foregroundStyle(Kit.muted).lineLimit(1)
                    .frame(maxWidth: .infinity, minHeight: space.tap, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Every sheet in it")
            .accessibilityIdentifier("study-theme-" + t.code)
            ForEach(t.units) { u in row(u, now: u.code == now) }
        }
    }

    private func row(_ u: StudyUnits.Unit, now: Bool) -> some View {
        let on = u.code == picked
        return Button { pick(u.code) } label: {
            HStack(spacing: 10) {
                StudyMark(status: u.status)
                Text(u.code).font(.nx(.subheadline).monospacedDigit()).foregroundStyle(Kit.muted).frame(minWidth: 36, alignment: .leading)
                Text(u.title).font(.nx(.callout)).foregroundStyle(Kit.ink).lineLimit(Device.isPhone ? 2 : 1)
                Spacer(minLength: 4)
                if withVideo.contains(u.code.uppercased()) { Image(systemName: "play.rectangle").imageScale(.small).foregroundStyle(Kit.faint) }
                if now { Text("now").font(.nx(.footnote)).foregroundStyle(Theme.accent) }
            }
            .padding(.horizontal, 8)
            .frame(minHeight: max(space.tap, space.row - 8))
            .background(on ? Kit.selected : .clear, in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.horizontal, -8)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(words(u, now: now))
        .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
        .accessibilityIdentifier("study-unit-" + u.code)
    }

    private func words(_ u: StudyUnits.Unit, now: Bool) -> String {
        var parts = [u.code, u.title, StudyUnits.statusLabel(u.status)]
        if now { parts.append("now") }
        if let b = StandLibrary.shared.stands[study.id]?.units[u.code], b.questions > 0 { parts.append(b.facts) }
        if withVideo.contains(u.code.uppercased()) { parts.append("Has a lesson video") }
        return parts.filter { !$0.isEmpty }.joined(separator: ", ")
    }
}
