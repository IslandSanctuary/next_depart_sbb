import XCTest
@testable import SharedKit

final class DeparturesEntryTests: XCTestCase {
    private let reference = Date(timeIntervalSince1970: 1_800_000_000)

    func testIsConfiguredRequiresStationID() {
        XCTAssertTrue(makeEntry(stationID: "8500010").isConfigured)
        XCTAssertFalse(makeEntry(stationID: nil).isConfigured)
    }

    func testNextRowAdvancesPastDepartedServices() {
        let entry = makeEntry(
            offsets: [-300, -60, 120, 300]
        )

        XCTAssertEqual(entry.nextRow?.direction, "Direction 3")
    }

    func testUpcomingRowsSkipDepartedServices() {
        let entry = makeEntry(offsets: [-300, -60, 120, 300])

        XCTAssertEqual(
            entry.upcomingRows.map(\.direction),
            ["Direction 3", "Direction 4"]
        )
    }

    func testUpcomingRowsFallBackWhenAllDeparted() {
        let entry = makeEntry(offsets: [-300, -60])

        XCTAssertEqual(
            entry.upcomingRows.map(\.direction),
            ["Direction 1", "Direction 2"]
        )
    }

    func testNextRowFallsBackToFirstRowWhenAllDeparted() {
        let entry = makeEntry(offsets: [-300, -60])

        XCTAssertEqual(entry.nextRow?.direction, "Direction 1")
    }

    func testNextRowIsNilWithoutRows() {
        XCTAssertNil(makeEntry(offsets: []).nextRow)
    }

    func testReplacingDateKeepsBoardAndMovesReference() {
        let entry = makeEntry(offsets: [120, 300])
        let advanced = entry.replacingDate(reference.addingTimeInterval(130))

        XCTAssertEqual(advanced.date, reference.addingTimeInterval(130))
        XCTAssertEqual(advanced.rows, entry.rows)
        XCTAssertEqual(advanced.stationID, entry.stationID)
        XCTAssertEqual(advanced.stationName, entry.stationName)
        XCTAssertEqual(advanced.fetchedAt, entry.fetchedAt)
        XCTAssertEqual(advanced.error, entry.error)
        XCTAssertEqual(advanced.isPlaceholder, entry.isPlaceholder)
        XCTAssertEqual(advanced.nextRow?.direction, "Direction 2")
    }

    func testDeepLinkUsesStationIdentifier() {
        XCTAssertEqual(
            makeEntry(stationID: "8500010").deepLinkURL?.absoluteString,
            "nextdepart://station/8500010"
        )
        XCTAssertNil(makeEntry(stationID: nil).deepLinkURL)
    }

    func testSampleCarriesEightRows() {
        let sample = DeparturesEntry.sample(date: reference)

        XCTAssertEqual(sample.rows.count, 8)
        XCTAssertEqual(sample.date, reference)
        XCTAssertEqual(sample.stationName, "Basel SBB")
        XCTAssertTrue(sample.isPlaceholder)
    }

    private func makeEntry(
        stationID: String? = "8500010",
        offsets: [TimeInterval] = [120]
    ) -> DeparturesEntry {
        DeparturesEntry(
            date: reference,
            stationID: stationID,
            stationName: "Basel SBB",
            rows: offsets.enumerated().map { index, offset in
                DepartureRow(
                    line: "\(index + 1)",
                    direction: "Direction \(index + 1)",
                    date: reference.addingTimeInterval(offset)
                )
            },
            fetchedAt: reference,
            error: nil,
            isPlaceholder: false
        )
    }
}
