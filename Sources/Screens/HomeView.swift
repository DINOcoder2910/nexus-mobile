import SwiftUI
import NexusCore

/// Home, the laptop's first screen (its `Home.tsx`, redrawn Dec 28 2026): the day as a sky, edge to edge (HomeSky.swift: the greeting,
/// the day in two lines that open the day brief, where things stand, the day's line, Any time today); then what needs him
/// (HomeNeedsYou.swift) beside what is coming up (HomeComingUp.swift), one under the other where the page is narrow; then the finals.
struct HomeView: View {
    @Environment(NexusStore.self) private var store
    @Environment(CalendarStore.self) private var calendar
    @Environment(\.space) private var space
    @Environment(\.horizontalSizeClass) private var across
    var go: (Screen) -> Void = { _ in }

    private var phone: Bool { Device.isPhonePage(across) }

    var body: some View {
        GeometryReader { geo in
            let width: CGFloat = geo.size.width
            // the laptop's: from 760 wide two halves, Needs you the wider (an iPhone on its side is 640 to 830 wide)
            let two: Bool = width >= (Device.isPhone ? 640 : 760)
            let side: CGFloat = width < 500 ? space.colPad : space.colPad + 12
            let gap: CGFloat = side + 10
            let whole: CGFloat = max(0, width - 2 * side)
            let left: CGFloat = two ? ((whole - gap) * 1.12 / 2.12).rounded() : whole
            let right: CGFloat = two ? whole - gap - left : whole
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    HomeSkyView(width: width, inset: side, go: go)
                    VStack(alignment: .leading, spacing: phone ? 6 : space.partGap) {
                        above
                        if two {
                            HStack(alignment: .top, spacing: gap) {
                                HomeNeedsYou(go: go, roomy: left > 480).frame(width: left)
                                HomeComingUp(go: go, width: right).frame(width: right)
                            }
                        } else {
                            HomeNeedsYou(go: go, roomy: left > 480)
                            HomeComingUp(go: go, width: right)
                        }
                        if !DayLibrary.shared.paperToday { FinalsStrip(go: go, folds: phone, page: "home") }
                    }
                    .padding(.horizontal, side)
                    .padding(.top, phone ? 8 : space.partGap)
                    .padding(.bottom, 90) // clear of the iPhone's floating +
                }
            }
            .refreshable { store.reload() }
            .task { await MailService.shared.lookNeedsReply() }
            .task(id: store.today) { await DayLibrary.shared.load(store) }
            // the day's brief is written before he opens it (DayBriefCard.swift)
            .task(id: store.today) { DayBriefWriter.shared.ensure(store, calendar: calendar) }
            // the class row's minute (ClassCard.swift): Next class turns into In class now by itself
            .task {
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(60))
                    await DayLibrary.shared.refreshSchool(store)
                }
            }
            // what came in, what Claude changed and what is new since he last looked (WhatChanged.swift)
            .task(id: store.snapshot.loadedAt) { await WhatChangedModel.shared.load(store) }
            // the homework radar's To confirm (RadarCard.swift)
            .task(id: store.snapshot.loadedAt) { await RadarModel.shared.load(store) }
        }
        .background(Kit.page)
        .navigationTitle("Home")
        .navigationBarTitleDisplayMode(.inline)
        .phoneName("Home", taken: 24)
        .plainPhoneBar(phone)
    }

    /// Right under the sky, and mostly nothing: what Plan with Claude did, with its Undo; this install stops in 2 days or less
    /// (Sources/Common/ThisInstall.swift); a paper is today, and the finals lead.
    @ViewBuilder
    private var above: some View {
        if PlanWithClaude.shared.run != nil { PlanWithClaudeButton(buttonShown: false) }
        InstallExpiryCard()
        if DayLibrary.shared.paperToday { FinalsStrip(go: go, folds: phone, page: "home") }
    }

    static func kicker(_ iso: String) -> String {
        guard let d = Days.date(iso) else { return iso }
        let f = DateFormatter()
        f.dateFormat = "EEEE d MMMM"
        return f.string(from: d)
    }
}
