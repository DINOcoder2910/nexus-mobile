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

    /// Dec 22 2026: what he set for a job on any computer is in background.json, so a device can change it too
    func testAJobsSwitchTimesModelAndHisWords() throws {
        let before = #"{"mode":"api","prefs":{"claudeSweep":false,"sweepTimes":["07:30"],"claudeBgModel":"sonnet","odd":1},"notes":{"sweep":"Skip newsletters."},"other":"kept"}"#
        var s = ClaudeJobs.settings(before)
        XCTAssertFalse(ClaudeJobs.isOn(s, "claudeSweep"))
        XCTAssertTrue(ClaudeJobs.isOn(s, "mailSuggest"), "on until he turns it off")
        XCTAssertEqual(ClaudeJobs.times(s), ["07:30"])
        XCTAssertNil(ClaudeJobs.times(ClaudeJobs.settings(nil)))
        XCTAssertEqual(ClaudeJobs.model(s, "sweep"), "sonnet", "the brief follows the others until it has its own")
        XCTAssertEqual(ClaudeJobs.model(ClaudeJobs.settings(nil), "mail"), "haiku")
        XCTAssertEqual(s.notes, ["sweep": "Skip newsletters."])
        var text = ClaudeJobs.setPref(before, "sweepModel", .string("opus"))
        text = ClaudeJobs.setPref(text, "sweepTimes", .array(ClaudeJobs.cleanTimes(["21:00", "07:15", "21:00", ""]).map { .string($0) }))
        text = ClaudeJobs.setPref(text, "claudeSweep", .bool(true))
        text = ClaudeJobs.setNote(text, "mail", "  Always mention chemistry.\n")
        text = ClaudeJobs.setNote(text, "sweep", "  ")
        s = ClaudeJobs.settings(text)
        XCTAssertTrue(ClaudeJobs.isOn(s, "claudeSweep"))
        XCTAssertEqual(ClaudeJobs.times(s), ["07:15", "21:00"])
        XCTAssertEqual(ClaudeJobs.model(s, "sweep"), "opus")
        XCTAssertEqual(ClaudeJobs.model(s, "mail"), "sonnet")
        XCTAssertEqual(s.notes, ["mail": "Always mention chemistry."])
        let v = try JSONValue.parse(text)
        XCTAssertEqual(v["other"]?.string, "kept")
        XCTAssertEqual(v["prefs"]?["odd"]?.number, 1, "a key a device can't change stays as it was")
        XCTAssertNil(try JSONValue.parse(ClaudeJobs.setPref(nil, "claudeMode", .string("api")))["prefs"], "only the jobs' own")
    }

    func testThePromptAJobLastSent() {
        XCTAssertNil(ClaudeJobs.lastPrompt(nil))
        XCTAssertNil(ClaudeJobs.lastPrompt("null"), "it hasn't run since prompts are kept")
        let p = ClaudeJobs.lastPrompt(#"{"at":5,"device":"LostConnection","model":"claude-haiku-5-5","system":"You sort.","prompt":"These came in"}"#)
        XCTAssertEqual(p?.text, "You sort.\n\nThese came in")
        XCTAssertEqual(p?.device, "LostConnection")
    }

    /// a change to a cloud job waits in cloud-edits.json with what it was; wanted as listed, it has no entry
    func testACloudJobsChangeWaitsForTheDailyRun() throws {
        let listing = #"{"updated":"2026-12-21T02:00:00Z","jobs":[{"id":"t1","name":"Daily run","when":"7:30 AM","model":"Opus","prompt":"Audit the asks.","enabled":true},{"name":"Old listing","when":"later"}]}"#
        let job = try XCTUnwrap(ClaudeJobs.cloud(listing)?.jobs.first)
        XCTAssertEqual(job.id, "t1")
        XCTAssertNil(job.edit)
        let now = Date(timeIntervalSince1970: 1000)
        var edits = try ClaudeJobs.editCloud(nil, job, when: "8:00 AM ", prompt: "Audit the asks.", on: false, now: now)
        let e = try JSONValue.parse(edits)["edits"]?["t1"]
        XCTAssertEqual(e?["when"]?.string, "8:00 AM")
        XCTAssertNil(e?["prompt"], "the prompt is as listed")
        XCTAssertEqual(e?["on"]?.bool, false)
        XCTAssertEqual(e?["was"]?["when"]?.string, "7:30 AM")
        XCTAssertEqual(e?["at"]?.number, 1_000_000)
        let waiting = try XCTUnwrap(ClaudeJobs.cloud(listing, edits: edits)?.jobs.first)
        XCTAssertEqual(waiting.whenNow, "8:00 AM")
        XCTAssertFalse(waiting.onNow)
        XCTAssertEqual(waiting.promptNow, "Audit the asks.")
        edits = try ClaudeJobs.editCloud(edits, waiting, when: "7:30 AM", prompt: job.prompt, on: true, now: now)
        XCTAssertNil(try JSONValue.parse(edits)["edits"]?["t1"], "back as listed: nothing waits")
        XCTAssertThrowsError(try ClaudeJobs.editCloud(nil, job, when: "", prompt: "  ", on: true, now: now))
        XCTAssertNil(ClaudeJobs.cloud(listing)?.jobs.last?.key, "a job listed without its id can only be shown")
    }

    func testWindowsTasksFromEachComputersNewestMonth() {
        let files = [
            "duo-2026-12.json": #"{"device":"Duo","runs":{"a":{"task":"\\Nexus\\Backup","start":"2026-12-20T07:00:00Z"},"b":{"task":"\\Nexus\\Backup","start":"2026-12-21T07:00:00Z","failed":"exit 1"}}}"#,
            "duo-2026-11.json": #"{"device":"Duo","runs":{"a":{"task":"Gone","start":"2026-11-20T07:00:00Z"}}}"#,
        ]
        let t = ClaudeJobs.windowsTasks(files)
        XCTAssertEqual(t, [ClaudeJobs.WindowsTask(name: "Nexus\\Backup", device: "Duo", last: "2026-12-21T07:00:00Z", failed: "exit 1", runs: 2)])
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
