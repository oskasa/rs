import XCTest
@testable import PocketRisuCore

/// Hands out scripted fetch outcomes in order and counts sleeps.
final class ScriptedFetch: @unchecked Sendable {
    enum Step { case jobs([ModelJob]), error }
    private let lock = NSLock()
    private var steps: [Step]
    private(set) var calls = 0
    private(set) var sleeps = 0

    init(_ steps: [Step]) { self.steps = steps }

    func fetch() async throws -> [ModelJob] {
        let step: Step = lock.withLock {
            calls += 1
            return steps.isEmpty ? .jobs([]) : steps.removeFirst()
        }
        switch step {
        case .jobs(let jobs): return jobs
        case .error: throw ServerError.unreachable
        }
    }

    func sleep(_ d: Duration) async { lock.withLock { sleeps += 1 } }
}

final class JobDiscoveryTests: XCTestCase {
    let running = ModelJob(id: "a", status: .running)
    let delays: [Duration] = [.seconds(2), .seconds(3), .seconds(5)]

    func run(_ script: ScriptedFetch) async -> DiscoveryResult {
        await JobDiscovery.discover(retryDelays: delays, sleep: { await script.sleep($0) }, fetch: { try await script.fetch() })
    }

    func testReturnsJobsImmediately() async {
        let script = ScriptedFetch([.jobs([running])])
        let result = await run(script)
        XCTAssertEqual(result, .jobs([running]))
        XCTAssertEqual(script.calls, 1)
        XCTAssertEqual(script.sleeps, 0)
    }

    func testRetriesWhenEmptyThenFindsJob() async {
        let script = ScriptedFetch([.jobs([]), .jobs([running])])
        let result = await run(script)
        XCTAssertEqual(result, .jobs([running]))
        XCTAssertEqual(script.calls, 2)
    }

    func testRetriesThroughErrors() async {
        let script = ScriptedFetch([.error, .error, .jobs([running])])
        let result = await run(script)
        XCTAssertEqual(result, .jobs([running]))
        XCTAssertEqual(script.calls, 3)
    }

    func testAllErrorsIsUnreachable() async {
        let script = ScriptedFetch([.error, .error, .error, .error])
        let result = await run(script)
        XCTAssertEqual(result, .unreachable)
        XCTAssertEqual(script.calls, 4)          // first try + one per delay
        XCTAssertEqual(script.sleeps, 3)
    }

    func testEmptyStopsAfterFirstRetryOnceServerAnswered() async {
        // Empty answers mean the server is reachable; one short retry covers a job still being created.
        let script = ScriptedFetch([.jobs([]), .jobs([])])
        let result = await run(script)
        XCTAssertEqual(result, .none)
        XCTAssertEqual(script.calls, 2)
    }

    func testErrorThenEmptyIsNone() async {
        let script = ScriptedFetch([.error, .jobs([]), .jobs([])])
        let result = await run(script)
        XCTAssertEqual(result, .none)
    }
}
