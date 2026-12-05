import XCTest
@testable import SharedKit

final class SavedStationsStoreTests: XCTestCase {
    private var suiteName: String!
    private var defaults: UserDefaults!

    override func setUp() {
        super.setUp()
        suiteName = "SavedStationsStoreTests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
        defaults.removePersistentDomain(forName: suiteName)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        defaults = nil
        suiteName = nil
        super.tearDown()
    }

    func testAddPersistsStationsSortedByName() async {
        let store = makeStore()

        _ = await store.add(SavedStation(id: "8590140", name: "Basel, Peter-Merian"))
        _ = await store.add(SavedStation(id: "8500010", name: "Basel SBB"))

        let expected = [
            SavedStation(id: "8500010", name: "Basel SBB"),
            SavedStation(id: "8590140", name: "Basel, Peter-Merian"),
        ]
        let stations = await store.all()
        XCTAssertEqual(stations, expected)
        let restored = await makeStore().all()
        XCTAssertEqual(restored, expected)
    }

    func testAddUpdatesExistingStationInsteadOfDuplicating() async {
        let store = makeStore()
        _ = await store.add(SavedStation(id: "8500010", name: "Basel SBB"))
        _ = await store.add(SavedStation(id: "8500010", name: "Basel Hauptbahnhof"))

        let stations = await store.all()
        XCTAssertEqual(
            stations,
            [SavedStation(id: "8500010", name: "Basel Hauptbahnhof")]
        )
    }

    func testAddTrimsWhitespace() async {
        let stations = await makeStore().add(
            SavedStation(id: "  8500010 ", name: "  Basel SBB \n")
        )

        XCTAssertEqual(
            stations,
            [SavedStation(id: "8500010", name: "Basel SBB")]
        )
    }

    func testEmptyIdentifierOrNameIsIgnored() async {
        let store = makeStore()

        _ = await store.add(SavedStation(id: "", name: "Basel SBB"))
        _ = await store.add(SavedStation(id: "8500010", name: "   "))

        let stations = await store.all()
        XCTAssertTrue(stations.isEmpty)
    }

    func testRemoveForgetsOnlyThatStation() async {
        let store = makeStore()
        _ = await store.add(SavedStation(id: "8500010", name: "Basel SBB"))
        _ = await store.add(SavedStation(id: "8590140", name: "Basel, Peter-Merian"))

        let remaining = await store.remove(id: "8500010")

        XCTAssertEqual(
            remaining,
            [SavedStation(id: "8590140", name: "Basel, Peter-Merian")]
        )
        let restored = await makeStore().all()
        XCTAssertEqual(restored, remaining)
    }

    func testContainsMatchesOnlySavedIdentifiers() async {
        let store = makeStore()
        _ = await store.add(SavedStation(id: "8500010", name: "Basel SBB"))

        let saved = await store.contains(id: "8500010")
        let missing = await store.contains(id: "8590140")

        XCTAssertTrue(saved)
        XCTAssertFalse(missing)
    }

    func testCorruptStorageIsIgnoredAndReplaced() async {
        defaults.set(
            Data("not json".utf8),
            forKey: SavedStationsStore.storageKey
        )

        let store = makeStore()
        let initial = await store.all()
        XCTAssertTrue(initial.isEmpty)

        let replacement = SavedStation(id: "8500010", name: "Basel SBB")
        _ = await store.add(replacement)

        let restored = await makeStore().all()
        XCTAssertEqual(restored, [replacement])
    }

    func testDuplicateAndInvalidStoredEntriesAreCollapsed() async throws {
        let stored = [
            SavedStation(id: "8500010", name: "Basel SBB"),
            SavedStation(id: " 8500010 ", name: " Basel SBB "),
            SavedStation(id: "", name: "Nowhere"),
            SavedStation(id: "8590140", name: "Basel, Peter-Merian"),
            SavedStation(id: "   ", name: "Blank"),
        ]
        defaults.set(
            try JSONEncoder().encode(stored),
            forKey: SavedStationsStore.storageKey
        )

        let stations = await makeStore().all()

        XCTAssertEqual(
            stations,
            [
                SavedStation(id: "8500010", name: "Basel SBB"),
                SavedStation(id: "8590140", name: "Basel, Peter-Merian"),
            ]
        )
    }

    func testMalformedStoredRecordDoesNotDiscardValidOnes() async {
        let json = #"""
        [
          {"id":"8500010","name":"Basel SBB"},
          {"id":123,"name":true},
          {"id":"8590140","name":"Basel, Peter-Merian"}
        ]
        """#
        defaults.set(
            Data(json.utf8),
            forKey: SavedStationsStore.storageKey
        )

        let stations = await makeStore().all()

        XCTAssertEqual(
            stations,
            [
                SavedStation(id: "8500010", name: "Basel SBB"),
                SavedStation(id: "8590140", name: "Basel, Peter-Merian"),
            ]
        )
    }

    func testSeparateStoresSeeEachOthersWrites() async {
        let writer = makeStore()
        let reader = makeStore()

        _ = await writer.add(SavedStation(id: "8500010", name: "Basel SBB"))

        let stations = await reader.all()
        XCTAssertEqual(stations, [SavedStation(id: "8500010", name: "Basel SBB")])
    }

    private func makeStore() -> SavedStationsStore {
        // A fresh store per call exercises the same path as a cold launch in
        // another process, where only the shared container survives.
        SavedStationsStore(defaults: UserDefaults(suiteName: suiteName)!)
    }
}
