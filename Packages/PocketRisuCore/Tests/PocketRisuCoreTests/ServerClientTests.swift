import XCTest
@testable import PocketRisuCore

final class ServerClientTests: XCTestCase {
    let base = URL(string: "http://laptop:6001")!
    var transport: MockTransport!
    var clock: TestClock!

    override func setUp() {
        transport = MockTransport()
        clock = TestClock()
    }

    func makeClient(password: String? = "pw") -> ServerClient {
        let clock = self.clock!
        return ServerClient(baseURL: base, password: password, transport: transport, now: { clock.now })
    }

    func assertThrows(_ expected: ServerError, _ body: () async throws -> Void,
                      file: StaticString = #filePath, line: UInt = #line) async {
        do {
            try await body()
            XCTFail("expected \(expected), got success", file: file, line: line)
        } catch {
            XCTAssertEqual(error as? ServerError, expected, file: file, line: line)
        }
    }

    // MARK: probe

    func testProbeAcceptsPocketRisu() async throws {
        transport.on("GET /api/test_auth", .fixture(200, "test-auth-incorrect"))
        try await makeClient().probe()
        XCTAssertEqual(transport.keys, ["GET /api/test_auth"])
    }

    func testProbeRejectsOtherServer() async {
        transport.on("GET /api/test_auth", .status(200, "<html>hello</html>"))
        await assertThrows(.notPocketRisu) { try await self.makeClient().probe() }
    }

    func testUnreachableMapsToUnreachable() async {
        transport.on("GET /api/test_auth", .failure(.timedOut))
        await assertThrows(.unreachable) { try await self.makeClient().probe() }
        transport.on("POST /api/login", .failure(.cannotConnectToHost))
        await assertThrows(.unreachable) { try await self.makeClient().verifyPassword() }
    }

    // MARK: login

    func testWrongPassword() async {
        transport.on("POST /api/login", .status(400, #"{"error":"Password incorrect"}"#))
        await assertThrows(.wrongPassword) { try await self.makeClient().verifyPassword() }
        let login = transport.requests.first
        let body = try? JSONSerialization.jsonObject(with: login?.httpBody ?? Data()) as? [String: String]
        XCTAssertEqual(body?["password"], "pw")
        XCTAssertEqual(login?.value(forHTTPHeaderField: "Content-Type"), "application/json")
    }

    func testPasswordNotSet() async {
        transport.on("POST /api/login", .status(400, #"{"error":"Password not set"}"#))
        await assertThrows(.passwordNotSet) { try await self.makeClient().verifyPassword() }
    }

    // MARK: jobs

    func testActiveJobsSendsAuthHeader() async throws {
        transport.on("POST /api/login", .fixture(200, "login"))
        transport.on("GET /api/model-jobs?active=1", .fixture(200, "model-jobs-active"))
        _ = try await makeClient().activeMainJobs()
        let jobRequest = try XCTUnwrap(transport.requests.last)
        XCTAssertEqual(MockTransport.key(for: jobRequest), "GET /api/model-jobs?active=1")
        XCTAssertEqual(jobRequest.value(forHTTPHeaderField: "risu-auth"), "login-token-1")
    }

    func testActiveJobsFiltersAuxJobs() async throws {
        transport.on("POST /api/login", .fixture(200, "login"))
        transport.on("GET /api/model-jobs?active=1", .fixture(200, "model-jobs-active"))
        let jobs = try await makeClient().activeMainJobs()
        XCTAssertEqual(jobs.map(\.id), ["6f1c2a9e-3b7d-4c1e-9a52-0d8e7f4b2c11"])
        XCTAssertEqual(jobs.first?.status, .running)
    }

    func testJobDecodesTerminalStatus() async throws {
        transport.on("POST /api/login", .fixture(200, "login"))
        transport.on("GET /api/model-jobs/6f1c2a9e-3b7d-4c1e-9a52-0d8e7f4b2c11", .fixture(200, "model-job-done"))
        let job = try await makeClient().job(id: "6f1c2a9e-3b7d-4c1e-9a52-0d8e7f4b2c11")
        XCTAssertEqual(job?.status, .done)
        XCTAssertEqual(job?.isTerminal, true)
    }

    func testExpiredTokenRefreshesAndRetries() async throws {
        transport.on("POST /api/login", .fixture(200, "login"))
        transport.on("GET /api/model-jobs?active=1",
                     .status(400, #"{"error":"Token Expired"}"#),
                     .fixture(200, "model-jobs-active"))
        transport.on("POST /api/token/refresh", .fixture(200, "refresh"))
        let jobs = try await makeClient().activeMainJobs()
        XCTAssertEqual(jobs.count, 1)
        XCTAssertEqual(transport.keys, ["POST /api/login", "GET /api/model-jobs?active=1",
                                        "POST /api/token/refresh", "GET /api/model-jobs?active=1"])
        guard transport.requests.count == 4 else { return }
        XCTAssertEqual(transport.requests[2].value(forHTTPHeaderField: "risu-auth"), "login-token-1")
        XCTAssertEqual(transport.requests[3].value(forHTTPHeaderField: "risu-auth"), "refreshed-token-2")
    }

    func testRefreshFailureFallsBackToLogin() async throws {
        transport.on("POST /api/login", .fixture(200, "login"), .fixture(200, "login"))
        transport.on("GET /api/model-jobs?active=1",
                     .status(400, #"{"error":"Token Expired"}"#),
                     .fixture(200, "model-jobs-active"))
        transport.on("POST /api/token/refresh", .status(400, #"{"error":"Invalid Signature"}"#))
        let jobs = try await makeClient().activeMainJobs()
        XCTAssertEqual(jobs.count, 1)
        XCTAssertEqual(transport.keys, ["POST /api/login", "GET /api/model-jobs?active=1",
                                        "POST /api/token/refresh", "POST /api/login",
                                        "GET /api/model-jobs?active=1"])
    }

    func testRefreshesProactivelyAfter240s() async throws {
        transport.on("POST /api/login", .fixture(200, "login"))
        transport.on("GET /api/model-jobs?active=1",
                     .fixture(200, "model-jobs-active"), .fixture(200, "model-jobs-active"))
        transport.on("POST /api/token/refresh", .fixture(200, "refresh"))
        let client = makeClient()
        _ = try await client.activeMainJobs()
        clock.advance(241)
        _ = try await client.activeMainJobs()
        XCTAssertEqual(transport.keys, ["POST /api/login", "GET /api/model-jobs?active=1",
                                        "POST /api/token/refresh", "GET /api/model-jobs?active=1"])
    }

    func testMissingJobReturnsNil() async throws {
        transport.on("POST /api/login", .fixture(200, "login"))
        transport.on("GET /api/model-jobs/gone", .status(404, #"{"error":"Job not found"}"#))
        let job = try await makeClient().job(id: "gone")
        XCTAssertNil(job)
    }

    func testOnlyAllowedPathsAreCalled() async throws {
        transport.on("GET /api/test_auth", .fixture(200, "test-auth-success"))
        transport.on("POST /api/login", .fixture(200, "login"), .fixture(200, "login"))
        transport.on("GET /api/model-jobs?active=1",
                     .status(400, #"{"error":"Token Expired"}"#), .fixture(200, "model-jobs-active"))
        transport.on("POST /api/token/refresh", .fixture(200, "refresh"))
        transport.on("GET /api/model-jobs/x", .fixture(200, "model-job-done"))
        let client = makeClient()
        try await client.probe()
        try await client.verifyPassword()
        _ = try await client.activeMainJobs()
        _ = try await client.job(id: "x")
        let allowed: Set<String> = ["GET /api/test_auth", "POST /api/login", "POST /api/token/refresh",
                                    "GET /api/model-jobs?active=1", "GET /api/model-jobs/x"]
        XCTAssertFalse(transport.keys.isEmpty)
        for key in transport.keys { XCTAssertTrue(allowed.contains(key), "unexpected call \(key)") }
        for request in transport.requests {
            XCTAssertNil(request.value(forHTTPHeaderField: "x-session-id"))
            XCTAssertNil(request.value(forHTTPHeaderField: "x-user-active"))
        }
    }
}
