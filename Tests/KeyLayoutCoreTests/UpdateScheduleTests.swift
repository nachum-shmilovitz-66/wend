import XCTest
@testable import KeyLayoutCore

final class UpdateScheduleTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)
    private func after(hours: Double) -> Date { start.addingTimeInterval(hours * 3600) }
    private func v(_ s: String) -> AppVersion { AppVersion(s)! }

    // MARK: When a check is due

    func testDueAtFirstStart() {
        XCTAssertTrue(UpdateSchedule(lastAnswer: nil).isDue(at: start))
    }

    /// Every start checks, even soon after the last run's check.
    func testDueAtEveryStart() {
        XCTAssertTrue(UpdateSchedule(lastAnswer: start).isDue(at: after(hours: 1)))
    }

    func testOnceADayAfterAnAnswer() {
        var schedule = UpdateSchedule(lastAnswer: nil)
        schedule.recordAnswer(at: start)
        XCTAssertFalse(schedule.isDue(at: start))
        XCTAssertFalse(schedule.isDue(at: after(hours: 23.9)))
        XCTAssertTrue(schedule.isDue(at: after(hours: 24)))
    }

    func testFailureIsRetriedInAnHourAndKeepsTheLastAnswer() {
        var schedule = UpdateSchedule(lastAnswer: start)
        schedule.recordFailure(at: after(hours: 30))
        XCTAssertEqual(schedule.lastAnswer, start)
        XCTAssertFalse(schedule.isDue(at: after(hours: 30.9)))
        XCTAssertTrue(schedule.isDue(at: after(hours: 31)))
    }

    func testAnswerClearsAFailure() {
        var schedule = UpdateSchedule(lastAnswer: nil)
        schedule.recordFailure(at: start)
        XCTAssertNil(schedule.lastAnswer)
        schedule.recordAnswer(at: after(hours: 1))
        XCTAssertNil(schedule.lastFailure)
        XCTAssertFalse(schedule.isDue(at: after(hours: 2)))
    }

    /// A clock set back must not postpone the next check until it catches up.
    func testClockSetBack() {
        var schedule = UpdateSchedule(lastAnswer: nil)
        schedule.recordAnswer(at: after(hours: 1000))
        XCTAssertTrue(schedule.isDue(at: start))
        schedule.recordFailure(at: after(hours: 1000))
        XCTAssertTrue(schedule.isDue(at: start))
    }

    func testSummaryTellsAFailureFromAnAnswer() {
        var schedule = UpdateSchedule(lastAnswer: nil)
        XCTAssertEqual(schedule.summary { _ in "today" }, "Not checked for updates yet")
        schedule.recordFailure(at: start)
        XCTAssertEqual(schedule.summary { _ in "today" }, "Last update check failed")
        schedule.recordAnswer(at: start)
        XCTAssertEqual(schedule.summary { _ in "today" }, "Last checked for updates today")
        schedule.recordFailure(at: after(hours: 24))
        XCTAssertEqual(schedule.summary { _ in "today" }, "Last update check failed; last worked today")
    }

    // MARK: Reading the answer

    private func outcome(_ httpStatus: Int, _ body: String) -> UpdateOutcome {
        UpdateCheck.outcome(httpStatus: httpStatus, body: Data(body.utf8),
                            current: v("1.2.9"), platform: .windows)
    }

    private func isFailure(_ outcome: UpdateOutcome) -> Bool {
        if case .failed = outcome { return true }
        return false
    }

    func testOutcomeOfAReadableAnswer() {
        XCTAssertEqual(outcome(200, "[]"), .status(.noRelease))
        let body = """
            [{"tag_name": "v1.3.0", "draft": false, "prerelease": false, "html_url": "page",
              "assets": [{"name": "Wend-1.3.0-windows-x64.msi", "browser_download_url": "msi"}]}]
            """
        guard case .status(.available(let release)) = outcome(200, body) else { return XCTFail("not available") }
        XCTAssertEqual(release.version, v("1.3.0"))
        XCTAssertEqual(release.pageURL, "page")
    }

    func testOutcomeOfAFailedCheck() {
        XCTAssertTrue(isFailure(outcome(500, "[]")))
        XCTAssertTrue(isFailure(outcome(200, "<html>sign in to the hotel Wi-Fi</html>")))
        XCTAssertTrue(isFailure(outcome(200, "")))
        guard case .failed(let reason, let log) = outcome(403, "{}") else { return XCTFail("not a failure") }
        XCTAssertTrue(reason.contains("an hour"))
        XCTAssertEqual(log, "HTTP 403")
    }

    // MARK: The notice

    func testAnnouncesEachVersionOnce() {
        XCTAssertTrue(UpdateCheck.shouldAnnounce(v("1.3.0"), lastAnnounced: nil))
        XCTAssertFalse(UpdateCheck.shouldAnnounce(v("1.3.0"), lastAnnounced: "1.3.0"))
        XCTAssertTrue(UpdateCheck.shouldAnnounce(v("1.3.1"), lastAnnounced: "1.3.0"))
        XCTAssertTrue(UpdateCheck.shouldAnnounce(v("1.3.0"), lastAnnounced: "garbage"))
    }

    func testOnlyWendsOwnReleaseLinksAreTrusted() {
        let base = "https://github.com/nachum-shmilovitz-66/wend/releases"
        for good in [UpdateCheck.releasesPage, base + "/tag/v1.3.0", base + "/download/v1.3.0/Wend-1.3.0-macOS.pkg"] {
            XCTAssertEqual(UpdateCheck.trustedLink(good)?.absoluteString, good)
        }
        for bad in [
            "", "file:///Applications", "http://github.com/nachum-shmilovitz-66/wend/releases",
            "https://github.com/someone/else/releases/tag/v1", "https://github.com.example.test/nachum-shmilovitz-66/wend/releases",
            "https://github.com@example.test/nachum-shmilovitz-66/wend/releases", "https://me@github.com/nachum-shmilovitz-66/wend/releases",
            base + "-evil", base + "/../../../someone/else", base + "/%2e%2e/%2e%2e/x",
        ] {
            XCTAssertNil(UpdateCheck.trustedLink(bad), bad)
        }
    }
}
