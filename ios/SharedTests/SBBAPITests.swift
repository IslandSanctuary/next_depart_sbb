import XCTest
@testable import SharedKit

final class SBBAPITests: XCTestCase {
    private var session: URLSession!

    override func setUp() {
        super.setUp()
        URLProtocolStub.reset()

        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [URLProtocolStub.self]
        session = URLSession(configuration: configuration)
    }

    override func tearDown() {
        session.invalidateAndCancel()
        session = nil
        URLProtocolStub.reset()
        super.tearDown()
    }

    func testStationsBuildsQueryAndDropsInvalidEntries() async throws {
        try enqueueFixture("locations")

        let stations = try await makeAPI().stations(matching: "Basel HB")

        XCTAssertEqual(stations.map(\.id), ["8590140", "8500010"])
        XCTAssertEqual(stations.map(\.name), ["Basel, Peter-Merian", "Basel SBB"])

        let components = try requestComponents(path: "/v1/locations")
        XCTAssertEqual(queryValue("query", in: components), "Basel HB")
        XCTAssertEqual(queryValue("type", in: components), "station")
        XCTAssertEqual(URLProtocolStub.requests.first?.timeoutInterval, 15)
    }

    func testDeparturesRequestsLimitTenAndDecodes() async throws {
        try enqueueFixture("stationboard")

        let departures = try await makeAPI().departures(stationID: "8500010")

        XCTAssertEqual(departures.count, 4)
        XCTAssertEqual(departures[0].to, "Olten")
        XCTAssertEqual(
            departures[0].stop.prognosis?.departure,
            Date(timeIntervalSince1970: 1_796_410_020)
        )

        let components = try requestComponents(path: "/v1/stationboard")
        XCTAssertEqual(queryValue("station", in: components), "8500010")
        XCTAssertEqual(queryValue("limit", in: components), "10")
    }

    func testRetriesServerErrorsThenSucceeds() async throws {
        URLProtocolStub.enqueue(statusCode: 502)
        URLProtocolStub.enqueue(statusCode: 503)
        try enqueueFixture("locations")

        let stations = try await makeAPI().stations(matching: "Basel")

        XCTAssertEqual(stations.count, 2)
        XCTAssertEqual(URLProtocolStub.requests.count, 3)
    }

    func testTransportErrorThenSuccess() async throws {
        URLProtocolStub.enqueue(failure: URLError(.networkConnectionLost))
        try enqueueFixture("locations")

        let stations = try await makeAPI().stations(matching: "Basel")

        XCTAssertEqual(stations.count, 2)
        XCTAssertEqual(URLProtocolStub.requests.count, 2)
    }

    func testServerErrorFollowedByClientErrorStopsRetrying() async {
        URLProtocolStub.enqueue(statusCode: 503)
        URLProtocolStub.enqueue(statusCode: 400)

        await assertAPIError(.httpStatus(400)) {
            _ = try await self.makeAPI().stations(matching: "Basel")
        }
        XCTAssertEqual(URLProtocolStub.requests.count, 2)
    }

    func testRetriesUseExpectedBackoff() async throws {
        URLProtocolStub.enqueue(statusCode: 500)
        URLProtocolStub.enqueue(statusCode: 500)
        try enqueueFixture("locations")

        let recorder = SleepRecorder()
        let api = makeAPI(
            retryBaseDelay: .milliseconds(500),
            sleep: { recorder.record($0) }
        )

        _ = try await api.stations(matching: "Basel")

        XCTAssertEqual(recorder.delays, [.milliseconds(500), .seconds(1)])
    }

    func testDoesNotRetryClientErrors() async {
        URLProtocolStub.enqueue(statusCode: 404)

        await assertAPIError(.httpStatus(404)) {
            _ = try await self.makeAPI().stations(matching: "Basel")
        }
        XCTAssertEqual(URLProtocolStub.requests.count, 1)
    }

    func testStopsAfterMaxAttempts() async {
        for _ in 0..<3 {
            URLProtocolStub.enqueue(statusCode: 500)
        }

        await assertAPIError(.exhausted(attempts: 3, last: .httpStatus(500))) {
            _ = try await self.makeAPI().stations(matching: "Basel")
        }
        XCTAssertEqual(URLProtocolStub.requests.count, 3)
    }

    func testRetriesTransportErrors() async {
        for _ in 0..<3 {
            URLProtocolStub.enqueue(failure: URLError(.timedOut))
        }

        await assertAPIError(.exhausted(attempts: 3, last: .transport(.timedOut))) {
            _ = try await self.makeAPI().stations(matching: "Basel")
        }
        XCTAssertEqual(URLProtocolStub.requests.count, 3)
    }

    func testMalformedJSONIsNotRetried() async {
        URLProtocolStub.enqueue(data: Data("this is not json".utf8))

        await assertAPIError(.decoding) {
            _ = try await self.makeAPI().stations(matching: "Basel")
        }
        XCTAssertEqual(URLProtocolStub.requests.count, 1)
    }

    func testOversizedResponseIsRejectedWithoutRetry() async {
        let name = String(repeating: "a", count: 1_048_577)
        let body = Data(#"{"stations":[{"id":"1","name":"\#(name)"}]}"#.utf8)
        URLProtocolStub.enqueue(data: body)

        await assertAPIError(.decoding) {
            _ = try await self.makeAPI().stations(matching: "Basel")
        }
        XCTAssertEqual(URLProtocolStub.requests.count, 1)
    }

    func testCancellationStopsBeforeAnyRequest() async {
        let api = makeAPI()
        let gate = AsyncGate()
        let task = Task {
            await gate.wait()
            return try await api.stations(matching: "Basel")
        }

        task.cancel()
        await gate.open()

        do {
            _ = try await task.value
            XCTFail("Expected cancellation")
        } catch is CancellationError {
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
        XCTAssertTrue(URLProtocolStub.requests.isEmpty)
    }

    func testInvalidURLIsRejectedBeforeRequesting() async {
        let api = SBBAPI(
            session: session,
            locationsURL: "http://[",
            stationboardURL: "http://[",
            maxAttempts: 3,
            retryBaseDelay: .zero,
            sleep: { _ in }
        )

        await assertAPIError(.invalidURL) {
            _ = try await api.stations(matching: "Basel")
        }
        XCTAssertTrue(URLProtocolStub.requests.isEmpty)
    }

    private func makeAPI(
        retryBaseDelay: Duration = .zero,
        sleep: @escaping @Sendable (Duration) async throws -> Void = { _ in }
    ) -> SBBAPI {
        SBBAPI(
            session: session,
            locationsURL: "https://example.test/v1/locations",
            stationboardURL: "https://example.test/v1/stationboard",
            maxAttempts: 3,
            retryBaseDelay: retryBaseDelay,
            sleep: sleep
        )
    }

    private func enqueueFixture(_ name: String, statusCode: Int = 200) throws {
        URLProtocolStub.enqueue(statusCode: statusCode, data: try Fixtures.data(name))
    }

    private func requestComponents(
        path: String,
        file: StaticString = #filePath,
        line: UInt = #line
    ) throws -> URLComponents {
        let request = try XCTUnwrap(URLProtocolStub.requests.first, file: file, line: line)
        let url = try XCTUnwrap(request.url, file: file, line: line)
        let components = try XCTUnwrap(
            URLComponents(url: url, resolvingAgainstBaseURL: false),
            file: file,
            line: line
        )
        XCTAssertEqual(components.path, path, file: file, line: line)
        return components
    }

    private func queryValue(_ name: String, in components: URLComponents) -> String? {
        components.queryItems?.first(where: { $0.name == name })?.value
    }

    private func assertAPIError<T>(
        _ expected: SBBAPIError,
        file: StaticString = #filePath,
        line: UInt = #line,
        _ operation: () async throws -> T
    ) async {
        do {
            _ = try await operation()
            XCTFail("Expected \(expected)", file: file, line: line)
        } catch let error as SBBAPIError {
            XCTAssertEqual(error, expected, file: file, line: line)
        } catch {
            XCTFail("Unexpected error: \(error)", file: file, line: line)
        }
    }
}
