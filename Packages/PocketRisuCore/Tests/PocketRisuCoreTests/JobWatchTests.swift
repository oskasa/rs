import XCTest
@testable import PocketRisuCore

final class JobWatchTests: XCTestCase {
    let t0 = Date(timeIntervalSince1970: 1_796_860_800)

    func job(_ id: String, _ status: ModelJob.Status) -> Result<ModelJob?, Error> {
        .success(ModelJob(id: id, status: status))
    }

    func testDoneJobNotifiesOnceAndStops() {
        var watch = JobWatch(tracked: ["a"], startedAt: t0, alreadyNotified: [])
        XCTAssertEqual(watch.apply(["a": job("a", .done)], at: t0 + 3),
                       [.notifyDone(id: "a"), .stop(reason: .allFinished)])
        XCTAssertTrue(watch.isFinished)
        XCTAssertEqual(watch.notifiedIDs, ["a"])
        XCTAssertEqual(watch.apply(["a": job("a", .done)], at: t0 + 6), [])
    }

    func testFailedJobNotifiesFailure() {
        var watch = JobWatch(tracked: ["a"], startedAt: t0, alreadyNotified: [])
        XCTAssertEqual(watch.apply(["a": job("a", .failed)], at: t0 + 3),
                       [.notifyFailed(id: "a"), .stop(reason: .allFinished)])
    }

    func testAbortedJobStopsWithoutNotification() {
        var watch = JobWatch(tracked: ["a"], startedAt: t0, alreadyNotified: [])
        XCTAssertEqual(watch.apply(["a": job("a", .aborted)], at: t0 + 3), [.stop(reason: .allFinished)])
        XCTAssertTrue(watch.notifiedIDs.isEmpty)
    }

    func testRunningJobKeepsWatching() {
        var watch = JobWatch(tracked: ["a"], startedAt: t0, alreadyNotified: [])
        XCTAssertEqual(watch.apply(["a": job("a", .running)], at: t0 + 3), [])
        XCTAssertFalse(watch.isFinished)
    }

    func testPollErrorsKeepWatching() {
        var watch = JobWatch(tracked: ["a"], startedAt: t0, alreadyNotified: [])
        for i in 1...10 {
            XCTAssertEqual(watch.apply(["a": .failure(URLError(.notConnectedToInternet))], at: t0 + Double(i * 3)), [])
        }
        XCTAssertFalse(watch.isFinished)
        XCTAssertEqual(watch.apply(["a": job("a", .done)], at: t0 + 40),
                       [.notifyDone(id: "a"), .stop(reason: .allFinished)])
    }

    func testMissingJobNotifiesFailureOnce() {
        var watch = JobWatch(tracked: ["a"], startedAt: t0, alreadyNotified: [])
        XCTAssertEqual(watch.apply(["a": .success(nil)], at: t0 + 3),
                       [.notifyFailed(id: "a"), .stop(reason: .allFinished)])
        XCTAssertEqual(watch.apply(["a": .success(nil)], at: t0 + 6), [])
    }

    func testAlreadyNotifiedIsNotRepeated() {
        var watch = JobWatch(tracked: ["a"], startedAt: t0, alreadyNotified: ["a"])
        XCTAssertEqual(watch.apply(["a": job("a", .done)], at: t0 + 3), [.stop(reason: .allFinished)])
    }

    func testTwoJobsStopOnlyAfterBoth() {
        var watch = JobWatch(tracked: ["a", "b"], startedAt: t0, alreadyNotified: [])
        XCTAssertEqual(watch.apply(["a": job("a", .done), "b": job("b", .running)], at: t0 + 3),
                       [.notifyDone(id: "a")])
        XCTAssertFalse(watch.isFinished)
        XCTAssertEqual(watch.apply(["b": job("b", .done)], at: t0 + 6),
                       [.notifyDone(id: "b"), .stop(reason: .allFinished)])
        XCTAssertEqual(watch.notifiedIDs, ["a", "b"])
    }

    func testServerUnreachableFor5MinutesStops() {
        var watch = JobWatch(tracked: ["a"], startedAt: t0, alreadyNotified: [])
        let down: Result<ModelJob?, Error> = .failure(ServerError.unreachable)
        XCTAssertEqual(watch.apply(["a": down], at: t0 + 150), [])
        XCTAssertEqual(watch.apply(["a": down], at: t0 + 299), [])
        XCTAssertEqual(watch.apply(["a": down], at: t0 + 301), [.stop(reason: .serverUnreachable)])
        XCTAssertTrue(watch.isFinished)
        XCTAssertTrue(watch.notifiedIDs.isEmpty)
    }

    func testShortOutagesResetOnContact() {
        var watch = JobWatch(tracked: ["a"], startedAt: t0, alreadyNotified: [])
        let down: Result<ModelJob?, Error> = .failure(ServerError.unreachable)
        XCTAssertEqual(watch.apply(["a": down], at: t0 + 240), [])
        XCTAssertEqual(watch.apply(["a": job("a", .running)], at: t0 + 243), [])
        XCTAssertEqual(watch.apply(["a": down], at: t0 + 480), [])
        XCTAssertFalse(watch.isFinished)
    }

    func testTimeoutAfter3900s() {
        var watch = JobWatch(tracked: ["a"], startedAt: t0, alreadyNotified: [])
        XCTAssertEqual(watch.apply(["a": job("a", .running)], at: t0 + 3901), [.stop(reason: .timedOut)])
        XCTAssertTrue(watch.isFinished)
    }
}
