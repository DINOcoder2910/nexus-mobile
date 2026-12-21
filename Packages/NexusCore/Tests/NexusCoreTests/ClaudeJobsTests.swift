import XCTest
@testable import NexusCore

/// The Claude place's On its own on the iPad (ClaudeJobs, the laptop's bgclaude.rs): background.json's defaults, each job's pick and
/// the chip the iPad lights, a tap's write keeping the file's other keys, the cap over every computer's spend, the cloud's jobs, and
/// the brief's name and next time in the laptop's words.
final class ClaudeJobsTests: XCTestCase {
    func testDefaultsAreAPIWithAFiveDollarCapAndTheG14First() {
        let s = ClaudeJobs.settings(nil)
        XCTAssertEqual(s, ClaudeJobs.Settings(mode: .api, cap: 5, g14First: true, jobs: [:]))
        XCTAssertEqual(ClaudeJobs.settings("not json"), s)
        XCTAssertEqual(ClaudeJobs.wanted(s, "sweep"), .api)
        XCTAssertEqual(ClaudeJobs.wanted(s, "links"), .local, "a picking job asks the G14 first")
        XCTAssertEqual(ClaudeJobs.shown(s, "links"), .api, "the iPad has no Local chip: the switch's side is lit")
    }

    func testAJobKeepsItsOwnPickAndLocalIsOnlyForPickingJobs() {
        let s = ClaudeJobs.settings(#"{"mode":"plan","cap":3,"g14First":false,"jobs":{"mail":"api","sweep":"local","links":"local","odd":7}}"#)
        XCTAssertEqual(s.mode, .plan)
        XCTAssertEqual(s.cap, 3)
        XCTAssertFalse(s.g14First)
        XCTAssertEqual(ClaudeJobs.wanted(s, "mail"), .api)
        XCTAssertEqual(ClaudeJobs.wanted(s, "sweep"), .plan, "Local isn't a writing job's pick")
        XCTAssertEqual(ClaudeJobs.wanted(s, "links"), .local)
        XCTAssertEqual(ClaudeJobs.shown(s, "links"), .plan)
    }

    func testATapWritesOnlyWhatChangedAndTheSwitchesSideClearsTheJob() throws {
        let before = #"{"mode":"api","cap":5,"jobs":{"sweep":"plan"},"note":"kept"}"#
        var s = ClaudeJobs.settings(before)
        // mail onto the plan: its own pick
        let pick = ClaudeJobs.pick(s, "mail", .plan)
        XCTAssertEqual(pick, .plan)
        var text = ClaudeJobs.set(before, job: ("mail", pick))
        s = ClaudeJobs.settings(text)
        XCTAssertEqual(s.jobs["mail"], .plan)
        XCTAssertEqual(s.jobs["sweep"], .plan)
        XCTAssertEqual(try JSONValue.parse(text)["note"]?.string, "kept", "a key the iPad doesn't know stays")
        // the brief back onto API, the switch's side: its pick goes, so it follows the switch again
        XCTAssertNil(ClaudeJobs.pick(s, "sweep", .api))
        text = ClaudeJobs.set(text, job: ("sweep", nil))
        s = ClaudeJobs.settings(text)
        XCTAssertNil(s.jobs["sweep"])
        XCTAssertEqual(ClaudeJobs.wanted(s, "sweep"), .api)
        // links on G14 first: the switch's side keeps Local first, the other side is its own pick
        XCTAssertNil(ClaudeJobs.pick(s, "links", .api))
        XCTAssertEqual(ClaudeJobs.pick(s, "links", .plan), .plan)
        // the switch, the cap (kept between 0 and 1000), G14 first; an unknown job is left alone
        text = ClaudeJobs.set(text, mode: .plan, cap: 5000, g14First: false, job: ("nope", .api))
        s = ClaudeJobs.settings(text)
        XCTAssertEqual(s.mode, .plan)
        XCTAssertEqual(s.cap, 1000)
        XCTAssertFalse(s.g14First)
        XCTAssertNil(s.jobs["nope"])
        XCTAssertEqual(ClaudeJobs.set(nil, mode: .local), "{}\n", "Local is never the switch")
    }

    func testTheCapCountsEveryComputer() {
        let files = [
            "bg-zephyrus-duo-16.json": #"{"months":{"2026-12":{"usd":1.25,"calls":30},"2026-11":{"usd":9,"calls":1}}}"#,
            "bg-lostconnection.json": #"{"months":{"2026-12":{"usd":3.8,"calls":80}}}"#,
            "tokens.json": #"{"months":{"2026-12":{"usd":50}}}"#,
        ]
        XCTAssertEqual(ClaudeJobs.spent(files, month: "2026-12"), 5.05, accuracy: 1e-9)
        let s = ClaudeJobs.settings(nil)
        XCTAssertEqual(ClaudeJobs.why(s, "mail", spent: 5.05), "past the $5 a month, so your plan until the month turns")
        XCTAssertNil(ClaudeJobs.why(s, "mail", spent: 4.99))
        XCTAssertNil(ClaudeJobs.why(ClaudeJobs.settings(#"{"mode":"plan"}"#), "mail", spent: 9), "a plan job has no cap")
    }

    func testTheCloudsJobs() {
        XCTAssertNil(ClaudeJobs.cloud(nil))
        let c = ClaudeJobs.cloud(#"{"updated":"2026-12-21T02:00:00Z","jobs":[{"name":"Daily run","what":"audits the asks","when":"7:30 AM","last":"Dec 21","ok":true,"model":"Opus"},{"name":"Bedtime briefing","when":"11:14 PM"},{"when":"no name"}]}"#)
        XCTAssertEqual(c?.updated, "2026-12-21T02:00:00Z")
        XCTAssertEqual(c?.jobs.map(\.name), ["Daily run", "Bedtime briefing"])
        XCTAssertEqual(c?.jobs.first?.ok, true)
        XCTAssertEqual(c?.jobs.last?.model, "Plan", "a job with no model is on the plan")
    }

    func testTheBriefsNameAndNextTime() {
        XCTAssertEqual(ClaudeJobs.briefName(day: "2026-12-21", slot: "07:30", today: "2026-12-21"), "This morning’s brief")
        XCTAssertEqual(ClaudeJobs.briefName(day: "2026-12-21", slot: "21:00", today: "2026-12-21"), "Tonight’s brief")
        XCTAssertEqual(ClaudeJobs.briefName(day: "2026-12-20", slot: "21:00", today: "2026-12-21"), "Sunday’s evening brief")
        XCTAssertEqual(ClaudeJobs.nextBrief(["21:00", "07:30"], minutes: 8 * 60)?.time, "21:00")
        XCTAssertEqual(ClaudeJobs.nextBrief(["21:00", "07:30"], minutes: 22 * 60)?.time, "07:30")
        XCTAssertEqual(ClaudeJobs.nextBrief(["21:00", "07:30"], minutes: 22 * 60)?.tomorrow, true)
        XCTAssertNil(ClaudeJobs.nextBrief([], minutes: 0))
    }
}
