import XCTest
@testable import SharedKit

final class DeparturesStoreTests: XCTestCase {
    private var session: URLSession!
    private var suiteName: String!
    private var defaults: UserDefaults!

    override func setUp() {
        super.setUp()
        URLProtocolStub.reset()

        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [URLProtocolStub.self]
        session = URLSession(configuration: configuration)

        suiteName = "DeparturesStoreTests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
        defaults.removePersistentDomain(forName: suiteName)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        defaults = nil
        suiteName = nil
        session.invalidateAndCancel()
        session = nil
        URLProtocolStub.reset()
        super.tearDown()
    }

    func testSuccessfulFetchBuildsSortedRowsAndSavesSnapshot() async throws {
        try enqueueFixture("stationboard")
        let now = Date(timeIntervalSince1970: 1_796_409_600)
        let store = makeStore()

        let data = await makeService(store: store).load(
            stationID: "8500010",
            stationName: "Basel SBB",
            now: now
        )

        XCTAssertNil(data.error)
        XCTAssertEqual(data.stationName, "Basel SBB")
        XCTAssertEqual(data.fetchedAt, now)
        XCTAssertEqual(data.rows.map(\.line), ["S3", "10", "50"])
        XCTAssertEqual(
            data.rows.map(\.direction),
            ["Olten", "Dornach, Bahnhof", "Allschwil, Dorf"]
        )
        XCTAssertEqual(
            data.rows.map(\.date),
            [
                Date(timeIntervalSince1970: 1_796_410_020),
                Date(timeIntervalSince1970: 1_796_410_200),
                Date(timeIntervalSince1970: 1_796_410_500),
            ]
        )

        let snapshot = await store.snapshot(for: "8500010")
        XCTAssertEqual(
            snapshot,
            DeparturesSnapshot(
                stationID: "8500010",
                stationName: "Basel SBB",
                rows: data.rows,
                fetchedAt: now
            )
        )
    }

    func testFailedFetchKeepsLastGoodRows() async throws {
        try enqueueFixture("stationboard")
        let firstFetch = Date(timeIntervalSince1970: 1_796_409_600)
        let store = makeStore()
        let service = makeService(store: store)
        let first = await service.load(
            stationID: "8500010",
            stationName: "Basel SBB",
            now: firstFetch
        )

        URLProtocolStub.enqueue(statusCode: 500)
        let second = await service.load(
            stationID: "8500010",
            stationName: "Unknown station (8500010)",
            now: firstFetch.addingTimeInterval(300)
        )

        XCTAssertEqual(second.rows, first.rows)
        XCTAssertEqual(second.fetchedAt, firstFetch)
        XCTAssertEqual(second.stationName, "Basel SBB")
        XCTAssertTrue(second.error?.contains("HTTP 500") == true)
    }

    func testFailedFetchAfterColdLaunchUsesPersistedRows() async throws {
        try enqueueFixture("stationboard")
        let firstFetch = Date(timeIntervalSince1970: 1_796_409_600)
        let first = await makeService(store: makeStore()).load(
            stationID: "8500010",
            stationName: "Basel SBB",
            now: firstFetch
        )

        URLProtocolStub.enqueue(statusCode: 500)
        let second = await makeService(store: makeStore()).load(
            stationID: "8500010",
            stationName: "Basel SBB",
            now: firstFetch.addingTimeInterval(300)
        )

        XCTAssertEqual(second.rows, first.rows)
        XCTAssertEqual(second.fetchedAt, firstFetch)
        XCTAssertTrue(second.error?.contains("HTTP 500") == true)
    }

    func testSuccessfulFetchKeepsCachedNameWhenIntentNameIsFallback() async throws {
        let store = makeStore()
        let service = makeService(store: store)
        try enqueueFixture("stationboard")
        _ = await service.load(
            stationID: "8500010",
            stationName: "Basel SBB",
            now: Date(timeIntervalSince1970: 1_796_409_600)
        )

        try enqueueFixture("stationboard")
        let refreshed = await service.load(
            stationID: "8500010",
            stationName: "Unknown station (8500010)",
            now: Date(timeIntervalSince1970: 1_796_409_660)
        )

        XCTAssertEqual(refreshed.stationName, "Basel SBB")
        let snapshot = await store.snapshot(for: "8500010")
        XCTAssertEqual(snapshot?.stationName, "Basel SBB")
    }

    func testSuccessfulFetchClearsPreviousError() async throws {
        URLProtocolStub.enqueue(statusCode: 500)
        let service = makeService(store: makeStore())
        let failed = await service.load(stationID: "8500010", stationName: "Basel SBB")
        XCTAssertNotNil(failed.error)

        try enqueueFixture("stationboard")
        let successDate = Date(timeIntervalSince1970: 1_796_409_700)
        let succeeded = await service.load(
            stationID: "8500010",
            stationName: "Basel SBB",
            now: successDate
        )

        XCTAssertNil(succeeded.error)
        XCTAssertEqual(succeeded.fetchedAt, successDate)
        XCTAssertFalse(succeeded.rows.isEmpty)
    }

    func testFailedFetchWithoutCacheReportsError() async {
        URLProtocolStub.enqueue(statusCode: 500)

        let data = await makeService(store: makeStore()).load(
            stationID: "8500010",
            stationName: "Basel SBB"
        )

        XCTAssertTrue(data.rows.isEmpty)
        XCTAssertNil(data.fetchedAt)
        XCTAssertTrue(data.error?.contains("HTTP 500") == true)
    }

    func testSuccessfulEmptyResponseClearsCachedRows() async throws {
        try enqueueFixture("stationboard")
        let store = makeStore()
        let service = makeService(store: store)
        _ = await service.load(stationID: "8500010", stationName: "Basel SBB")

        URLProtocolStub.enqueue(data: Data(#"{"stationboard":[]}"#.utf8))
        let data = await service.load(stationID: "8500010", stationName: "Basel SBB")

        XCTAssertTrue(data.rows.isEmpty)
        XCTAssertNil(data.error)
        let snapshot = await store.snapshot(for: "8500010")
        XCTAssertEqual(snapshot?.rows, [])
    }

    func testRowsAreSortedSoonestFirst() async {
        let json = #"""
        {"stationboard":[
          {"category":"T","number":"2","to":"Late","stop":{"departureTimestamp":300}},
          {"category":"T","number":"1","to":"Early","stop":{"departureTimestamp":200}}
        ]}
        """#
        URLProtocolStub.enqueue(data: Data(json.utf8))

        let data = await makeService(store: makeStore()).load(
            stationID: "8500010",
            stationName: "Basel SBB"
        )

        XCTAssertEqual(data.rows.map(\.line), ["1", "2"])
        XCTAssertEqual(data.rows.map(\.direction), ["Early", "Late"])
    }

    func testLimitIsAppliedToRowsAndRequest() async throws {
        try enqueueFixture("stationboard")

        let data = await makeService(store: makeStore(), limit: 2).load(
            stationID: "8500010",
            stationName: "Basel SBB"
        )

        XCTAssertEqual(data.rows.count, 2)
        let components = try requestComponents(path: "/v1/stationboard")
        XCTAssertEqual(queryValue("limit", in: components), "2")
    }

    func testSnapshotPersistsAcrossColdLaunch() async {
        let fetchedAt = Date(timeIntervalSince1970: 1_796_409_600)
        let snapshot = DeparturesSnapshot(
            stationID: "8500010",
            stationName: "Basel SBB",
            rows: [
                DepartureRow(
                    line: "S3",
                    direction: "Olten",
                    date: Date(timeIntervalSince1970: 1_796_410_020)
                )
            ],
            fetchedAt: fetchedAt
        )

        await makeStore().save(snapshot)

        let restored = await makeStore().snapshot(for: "8500010")
        XCTAssertEqual(restored, snapshot)
    }

    func testTwoStoresPersistIndependentSnapshots() async {
        let first = DeparturesSnapshot(
            stationID: "8500010",
            stationName: "Basel SBB",
            rows: [],
            fetchedAt: Date(timeIntervalSince1970: 1_796_409_600)
        )
        let second = DeparturesSnapshot(
            stationID: "8590140",
            stationName: "Basel, Peter-Merian",
            rows: [],
            fetchedAt: Date(timeIntervalSince1970: 1_796_409_601)
        )
        let firstWriter = makeStore()
        let secondWriter = makeStore()
        let reader = makeStore()

        await firstWriter.save(first)
        await secondWriter.save(second)

        let restoredFirst = await reader.snapshot(for: first.stationID)
        let restoredSecond = await reader.snapshot(for: second.stationID)
        XCTAssertEqual(restoredFirst, first)
        XCTAssertEqual(restoredSecond, second)
    }

    func testCorruptCacheIsIgnored() async {
        defaults.set(
            Data("not json".utf8),
            forKey: DeparturesStore.storagePrefix + "8500010"
        )

        let store = makeStore()

        let snapshot = await store.snapshot(for: "8500010")
        XCTAssertNil(snapshot)

        let replacement = DeparturesSnapshot(
            stationID: "8500010",
            stationName: "Basel SBB",
            rows: [],
            fetchedAt: .now
        )
        await store.save(replacement)
        let restored = await makeStore().snapshot(for: "8500010")
        XCTAssertEqual(restored, replacement)
    }

    func testRemoveSnapshotForgetsOnlyThatStation() async {
        let store = makeStore()
        let first = DeparturesSnapshot(
            stationID: "8500010",
            stationName: "Basel SBB",
            rows: [],
            fetchedAt: .now
        )
        let second = DeparturesSnapshot(
            stationID: "8590140",
            stationName: "Basel, Peter-Merian",
            rows: [],
            fetchedAt: .now
        )
        await store.save(first)
        await store.save(second)

        await store.removeSnapshot(for: "8500010")

        let firstSnapshot = await store.snapshot(for: "8500010")
        let secondSnapshot = await store.snapshot(for: "8590140")
        XCTAssertNil(firstSnapshot)
        XCTAssertEqual(secondSnapshot, second)
    }

    func testOlderFetchDoesNotOverwriteNewerSnapshot() async throws {
        let store = makeStore()
        let service = makeService(store: store)
        let newerFetch = Date(timeIntervalSince1970: 1_796_409_600)

        try enqueueFixture("stationboard")
        let newer = await service.load(
            stationID: "8500010",
            stationName: "Basel SBB",
            now: newerFetch
        )
        XCTAssertEqual(newer.fetchedAt, newerFetch)

        // A request that started earlier but finished later.
        URLProtocolStub.enqueue(data: Data(#"{"stationboard":[]}"#.utf8))
        let older = await service.load(
            stationID: "8500010",
            stationName: "Basel SBB",
            now: newerFetch.addingTimeInterval(-30)
        )

        XCTAssertEqual(older.fetchedAt, newerFetch)
        XCTAssertEqual(older.rows, newer.rows)
        let snapshot = await store.snapshot(for: "8500010")
        XCTAssertEqual(snapshot?.fetchedAt, newerFetch)
        XCTAssertEqual(snapshot?.rows, newer.rows)
    }

    func testRefreshScheduleTable() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let cases: [(name: String, offsets: [TimeInterval], expected: TimeInterval)] = [
            ("empty", [], 1_800),
            ("last departure wins", [300, 600], 660),
            ("caps at thirty minutes", [1_800, 2_700], 1_800),
            ("all departures passed", [-300, -60], 1_800),
            ("single imminent departure", [30], 90),
        ]

        for test in cases {
            let rows = test.offsets.map {
                DepartureRow(
                    line: "S3",
                    direction: "Olten",
                    date: now.addingTimeInterval($0)
                )
            }

            XCTAssertEqual(
                DeparturesRefreshSchedule.nextRefreshDate(now: now, rows: rows),
                now.addingTimeInterval(test.expected),
                test.name
            )
        }
    }

    func testEntryDatesAdvanceAtEachFutureDeparture() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let cases: [(name: String, offsets: [TimeInterval], expected: [TimeInterval])] = [
            ("empty", [], [0]),
            ("past departures ignored", [-300, -60], [0]),
            (
                "future boundaries with duplicate time",
                [300, -60, 600, 600],
                [0, 31, 91, 151, 211, 271, 301, 331, 391, 451, 511, 571, 601]
            ),
            (
                "rows beyond the refresh horizon need no entries",
                [1_900, 2_400],
                [0]
            ),
        ]

        for test in cases {
            let rows = test.offsets.map {
                DepartureRow(
                    line: "S3",
                    direction: "Olten",
                    date: now.addingTimeInterval($0)
                )
            }

            XCTAssertEqual(
                DeparturesRefreshSchedule.entryDates(now: now, rows: rows),
                test.expected.map { now.addingTimeInterval($0) },
                test.name
            )
        }
    }

    func testEntryDatesCoverEveryRoundedMinuteFlip() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let departure = now.addingTimeInterval(300)
        let rows = [DepartureRow(line: "S3", direction: "Olten", date: departure)]

        let dates = DeparturesRefreshSchedule.entryDates(now: now, rows: rows)
        let labels = dates.filter { $0 < departure }.map {
            DepartureLogic.roundedCountdown(until: departure, now: $0)
        }

        XCTAssertEqual(labels, ["5'", "4'", "3'", "2'", "1'", "0'"])
    }

    private func makeStore() -> DeparturesStore {
        DeparturesStore(defaults: UserDefaults(suiteName: suiteName)!)
    }

    private func makeService(
        store: DeparturesStore,
        limit: Int = DeparturesService.defaultLimit
    ) -> DeparturesService {
        DeparturesService(
            api: SBBAPI(
                session: session,
                locationsURL: "https://example.test/v1/locations",
                stationboardURL: "https://example.test/v1/stationboard",
                maxAttempts: 1,
                retryBaseDelay: .zero,
                sleep: { _ in }
            ),
            store: store,
            limit: limit
        )
    }

    private func enqueueFixture(_ name: String) throws {
        URLProtocolStub.enqueue(statusCode: 200, data: try Fixtures.data(name))
    }
}
