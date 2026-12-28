import NexusCore
import SwiftUI

/// The Weekly review's Report card tab: the week in a sentence and figures, the hours with their goals, and the card itself (ReportCard.swift). This week's only.
struct ReviewCardPage: View {
    let v: JSONValue
    let card: JSONValue?
    let best: String?
    let busiest: WeekPlan.Day?
    let wide: Bool
    @Environment(NexusStore.self) private var store
    @Environment(\.space) private var space

    var body: some View {
        if wide {
            HStack(alignment: .top, spacing: space.colPad * 2) {
                left.frame(maxWidth: .infinity, alignment: .topLeading)
                if let card { ReportCardParts(card: card).frame(maxWidth: .infinity, alignment: .topLeading) }
            }
        } else {
            VStack(alignment: .leading, spacing: space.partGap) {
                left
                if let card { ReportCardParts(card: card) }
            }
        }
    }

    private var left: some View {
        VStack(alignment: .leading, spacing: space.partGap) {
            ReviewHead(v: v, card: card, best: best, busiest: busiest)
            ReviewHours(v: v, card: card, past: false, full: true)
            bySubject
        }
    }

    /// how many of each subject, by name (the week's own list has only its colour)
    @ViewBuilder private var bySubject: some View {
        let groups: [JSONValue] = v["done"]?.array ?? []
        if !groups.isEmpty {
            ReviewPart("Done by subject", id: "review-done-subjects") {
                ForEach(Array(groups.enumerated()), id: \.offset) { _, g in
                    HStack(spacing: 8) {
                        SubjectDot(color: store.color(workstream: g["ws"]?["id"]?.string), size: 8)
                        Text(g["ws"]?["name"]?.string ?? "").foregroundStyle(Kit.ink)
                        Spacer(minLength: 8)
                        Text("\(g["items"]?.array?.count ?? 0)").foregroundStyle(Kit.muted).monospacedDigit()
                    }
                    .font(.nx(.subheadline))
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }
}

/// The week in a sentence and three figures: studied (against the same days last week), done and slipped.
private struct ReviewHead: View {
    let v: JSONValue
    let card: JSONValue?
    let best: String?
    let busiest: WeekPlan.Day?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) { words; figures(.leading) }
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: 4) {
            sentence.font(.nx(.body)).foregroundStyle(Kit.ink)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("review-sum")
        }
    }

    private var sentence: Text {
        let done: Int = v["doneCount"]?.int ?? 0
        let coming: Int = v["coming"]?.array?.count ?? 0
        var a: String = done > 0 ? DayWords.plural(done, "task") + " done" : "Nothing ticked off this week yet"
        if done > 0, let best { a += ", the most on " + TodayView.weekday(best) }
        var b: String = coming > 0 ? DayWords.plural(coming, "deadline") + " by " + DayWords.day(v["next"]?["to"]?.string ?? "") : "No deadlines by next Sunday"
        if let d = busiest, d.load > 0 { b += ", and next week's busiest day is " + TodayView.weekday(d.date) }
        return Text(a + ". ").fontWeight(.semibold) + Text(b + ".")
    }

    /// "+5m on this day last week"
    private var change: String? {
        let toDay: Bool = card?["toDay"]?.bool == true
        let now: Double = card?["studyMs"]?.number ?? v["trackedMs"]?.number ?? 0
        let last: Double = card?["lastStudyMs"]?.number ?? v["lastWeekMs"]?.number ?? 0
        guard last > 0 else { return nil }
        let more = Int(((now - last) / 60_000).rounded())
        let by: String = more == 0 ? "0m" : TimeWords.dur(abs(more))
        return (more >= 0 ? "+" : "−") + by + (toDay ? " on this day last week" : " on last week")
    }

    private func figures(_ side: HorizontalAlignment) -> some View {
        let mins = Int(((v["trackedMs"]?.number ?? 0) / 60_000).rounded())
        return HStack(alignment: .top, spacing: 24) {
            figure(mins > 0 ? TimeWords.dur(mins) : "0m", "studied", change, side)
            figure("\(v["doneCount"]?.int ?? 0)", "done", nil, side)
            figure("\(v["slipped"]?.array?.count ?? 0)", "slipped", nil, side)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("review-figs")
    }

    private func figure(_ n: String, _ word: String, _ small: String?, _ side: HorizontalAlignment) -> some View {
        VStack(alignment: side, spacing: 1) {
            Text(n).font(.nx(size: 26, .bold, display: true, relativeTo: .title)).foregroundStyle(Kit.ink)
            Text(word).font(.nx(.footnote, .medium)).foregroundStyle(Kit.ink)
            if let small { Text(small).font(.nx(.caption)).foregroundStyle(Kit.muted) }
        }
        .accessibilityElement(children: .combine)
    }
}
