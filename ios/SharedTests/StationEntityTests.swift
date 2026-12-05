import XCTest
@testable import SharedKit

final class StationEntityTests: XCTestCase {
    private var session: URLSession!
    private var suiteName: String!
    private var defaults: UserDefaults!

    override func setUp() {
        super.setUp()
        URLProtocolStub.reset()

        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [URLProtocolStub.self]
        session = URLSession(configuration: configuration)

        suiteName = "StationEntityTests.\(UUID().uuidString)"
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

    func testEntitiesMatchingTrimsQueryAndMapsStations() async throws {
        try enqueueFixture("locations")
        let query = makeQuery()

        let entities = try await query.entities(matching: "  Basel HB  ")

        XCTAssertEqual(entities.map(\.id), ["8590140", "8500010"])
        XCTAssertEqual(entities.map(\.name), ["Basel, Peter-Merian", "Basel SBB"])

        let components = try requestComponents(path: "/v1/locations")
        XCTAssertEqual(queryValue("query", in: components), "Basel HB")
        XCTAssertEqual(queryValue("type", in: components), "station")
    }

    func testEntitiesMatchingBlankQuerySkipsNetwork() async throws {
        let entities = try await makeQuery().entities(matching: " \n ")

        XCTAssertTrue(entities.isEmpty)
        XCTAssertTrue(URLProtocolStub.requests.isEmpty)
    }

    func testEntitiesMatchingDropsDuplicateIdentifiers() async throws {
        let json = #"""
        {"stations":[
          {"id":"8500010","name":"Basel SBB"},
          {"id":"8500010","name":"Basel SBB"}
        ]}
        """#
        URLProtocolStub.enqueue(data: Data(json.utf8))

        let entities = try await makeQuery().entities(matching: "Basel")

        XCTAssertEqual(entities.map(\.id), ["8500010"])
        XCTAssertEqual(entities.map(\.name), ["Basel SBB"])
    }

    func testEntitiesForReturnsCachedStationsWithoutAnotherRequest() async throws {
        try enqueueFixture("locations")
        let query = makeQuery()
        _ = try await query.entities(matching: "Basel")

        let entities = try await query.entities(for: ["8590140", "8500010"])

        XCTAssertEqual(entities.map(\.id), ["8590140", "8500010"])
        XCTAssertEqual(entities.map(\.name), ["Basel, Peter-Merian", "Basel SBB"])
        XCTAssertEqual(URLProtocolStub.requests.count, 1)
    }

    func testEntitiesForRestoresNamesFromDiskWithoutNetwork() async throws {
        try enqueueFixture("locations")
        _ = try await makeQuery().entities(matching: "Basel")

        // A new query with a new cache simulates the widget extension after a
        // cold launch: only the persisted directory is available.
        let entities = try await makeQuery().entities(for: ["8500010"])

        XCTAssertEqual(entities.map(\.name), ["Basel SBB"])
        XCTAssertEqual(URLProtocolStub.requests.count, 1)
    }

    func testEntitiesForResolvesSavedStationsWithoutNetwork() async throws {
        _ = await makeSavedStations().add(
            SavedStation(id: "8500010", name: "Basel SBB")
        )

        let entities = try await makeQuery().entities(for: ["8500010"])

        XCTAssertEqual(entities.map(\.name), ["Basel SBB"])
        XCTAssertTrue(URLProtocolStub.requests.isEmpty)
    }

    func testEntitiesForPrefersSavedNameOverCachedName() async throws {
        try enqueueFixture("locations")
        _ = try await makeQuery().entities(matching: "Basel")
        _ = await makeSavedStations().add(
            SavedStation(id: "8500010", name: "Basel Hauptbahnhof")
        )

        let entities = try await makeQuery().entities(for: ["8500010"])

        XCTAssertEqual(entities.map(\.name), ["Basel Hauptbahnhof"])
        XCTAssertEqual(URLProtocolStub.requests.count, 1)
    }

    func testEntitiesForLabelsUnknownIdentifiersWithoutNetwork() async throws {
        let entities = try await makeQuery().entities(for: ["999"])

        XCTAssertEqual(entities.map(\.id), ["999"])
        XCTAssertEqual(entities.map(\.name), ["Unknown station (999)"])
        XCTAssertTrue(URLProtocolStub.requests.isEmpty)
    }

    func testEntitiesForDropsDuplicateAndBlankIdentifiers() async throws {
        try enqueueFixture("locations")
        let query = makeQuery()
        _ = try await query.entities(matching: "Basel")

        let entities = try await query.entities(for: ["8500010", "8500010", "  "])

        XCTAssertEqual(entities.map(\.name), ["Basel SBB"])
        XCTAssertEqual(URLProtocolStub.requests.count, 1)
    }

    func testUnknownIdentifiersAreNotPersistedAsSuggestions() async throws {
        let query = makeQuery()
        _ = try await query.entities(for: ["999"])

        let suggestions = try await query.suggestedEntities()

        XCTAssertTrue(suggestions.isEmpty)
    }

    func testResolvedSearchResultsAreNotSuggestedUntilSaved() async throws {
        let query = makeQuery()
        try enqueueFixture("locations")
        _ = try await query.entities(matching: "Basel")

        let suggestions = try await query.suggestedEntities()
        XCTAssertTrue(suggestions.isEmpty)

        _ = await makeSavedStations().add(
            SavedStation(id: "8500010", name: "Basel SBB")
        )
        let savedSuggestions = try await query.suggestedEntities()
        XCTAssertEqual(savedSuggestions.map(\.name), ["Basel SBB"])
    }

    func testSuggestedEntitiesReturnsSavedStationsSortedByName() async throws {
        let suggestions = makeSavedStations()
        _ = await suggestions.add(
            SavedStation(id: "8590140", name: "Basel, Peter-Merian")
        )
        _ = await suggestions.add(
            SavedStation(id: "8500010", name: "Basel SBB")
        )

        let entities = try await makeQuery().suggestedEntities()

        XCTAssertEqual(entities.map(\.id), ["8500010", "8590140"])
        XCTAssertEqual(entities.map(\.name), ["Basel SBB", "Basel, Peter-Merian"])
        XCTAssertTrue(URLProtocolStub.requests.isEmpty)
    }

    func testEntityIdentityUsesIdentifierOnly() {
        let original = StationEntity(id: "8500010", name: "Basel SBB")
        let renamed = StationEntity(id: "8500010", name: "Basel Hauptbahnhof")

        XCTAssertEqual(original, renamed)
        XCTAssertEqual(Set([original, renamed]).count, 1)
    }

    func testEntitiesMatchingPropagatesCancellation() async {
        let query = makeQuery()
        let gate = AsyncGate()
        let task = Task {
            await gate.wait()
            return try await query.entities(matching: "Basel")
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

    private func makeQuery() -> StationEntityQuery {
        // A fresh defaults instance per query exercises the same path a cold
        // widget-extension launch takes after the previous process wrote names.
        let cacheDefaults = UserDefaults(suiteName: suiteName)!

        return StationEntityQuery(
            api: SBBAPI(
                session: session,
                locationsURL: "https://example.test/v1/locations",
                stationboardURL: "https://example.test/v1/stationboard",
                maxAttempts: 3,
                retryBaseDelay: .zero,
                sleep: { _ in }
            ),
            cache: StationEntityCache(defaults: cacheDefaults),
            savedStations: makeSavedStations()
        )
    }

    private func makeSavedStations() -> SavedStationsStore {
        SavedStationsStore(defaults: UserDefaults(suiteName: suiteName)!)
    }

    private func enqueueFixture(_ name: String) throws {
        URLProtocolStub.enqueue(statusCode: 200, data: try Fixtures.data(name))
    }
}
