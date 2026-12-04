import XCTest
@testable import SharedKit

final class ModelsTests: XCTestCase {
    func testDecodesStationboardFixture() throws {
        let response = try JSONDecoder().decode(
            StationboardResponse.self,
            from: Fixtures.data("stationboard")
        )

        XCTAssertEqual(response.stationboard.count, 4)

        let first = response.stationboard[0]
        XCTAssertEqual(first.name, "S3")
        XCTAssertEqual(first.category, "S")
        XCTAssertEqual(first.number, "3")
        XCTAssertEqual(first.to, "Olten")
        XCTAssertEqual(first.stop.departure, Date(timeIntervalSince1970: 1_796_409_900))
        XCTAssertEqual(first.stop.departureTimestamp, 1_796_409_900)
        XCTAssertEqual(
            first.stop.prognosis?.departure,
            Date(timeIntervalSince1970: 1_796_410_020)
        )
    }

    func testDecodesLocationsFixtureIncludingInvalidEntries() throws {
        let response = try JSONDecoder().decode(
            LocationsResponse.self,
            from: Fixtures.data("locations")
        )

        XCTAssertEqual(response.stations.count, 4)
        XCTAssertEqual(response.stations[0].id, "8590140")
        XCTAssertEqual(response.stations[2].id, "")
        XCTAssertEqual(response.stations[3].name, "")
    }

    func testMissingFieldsDefaultToEmpty() throws {
        let json = #"{"stationboard":[{"to":"Nowhere","stop":{}}]}"#
        let response = try JSONDecoder().decode(StationboardResponse.self, from: Data(json.utf8))
        let departure = try XCTUnwrap(response.stationboard.first)

        XCTAssertEqual(departure.name, "")
        XCTAssertEqual(departure.category, "")
        XCTAssertEqual(departure.number, "")
        XCTAssertEqual(departure.to, "Nowhere")
        XCTAssertNil(departure.stop.departure)
        XCTAssertNil(departure.stop.departureTimestamp)
        XCTAssertNil(departure.stop.prognosis)
    }

    func testMalformedDatesAreIgnored() throws {
        let json = #"""
        {"stationboard":[{"stop":{"departure":"not a timestamp","prognosis":{"departure":""}}}]}
        """#
        let response = try JSONDecoder().decode(StationboardResponse.self, from: Data(json.utf8))
        let departure = try XCTUnwrap(response.stationboard.first)

        XCTAssertNil(departure.stop.departure)
        XCTAssertNil(departure.stop.prognosis?.departure)
    }

    func testDecodesUnixDepartureTimestampOnly() throws {
        let json = #"{"stationboard":[{"stop":{"departureTimestamp":1796410200}}]}"#
        let response = try JSONDecoder().decode(StationboardResponse.self, from: Data(json.utf8))
        let departure = try XCTUnwrap(response.stationboard.first)

        XCTAssertEqual(departure.stop.departureTimestamp, 1_796_410_200)
        XCTAssertEqual(
            DepartureLogic.departureTime(for: departure),
            Date(timeIntervalSince1970: 1_796_410_200)
        )
    }

    func testMissingResponseArraysDecodeAsEmpty() throws {
        let empty = Data("{}".utf8)

        let locations = try JSONDecoder().decode(LocationsResponse.self, from: empty)
        XCTAssertTrue(locations.stations.isEmpty)

        let stationboard = try JSONDecoder().decode(StationboardResponse.self, from: empty)
        XCTAssertTrue(stationboard.stationboard.isEmpty)
    }

    func testNullResponseArraysDecodeAsEmpty() throws {
        let locations = try JSONDecoder().decode(
            LocationsResponse.self,
            from: Data(#"{"stations":null}"#.utf8)
        )
        XCTAssertTrue(locations.stations.isEmpty)

        let stationboard = try JSONDecoder().decode(
            StationboardResponse.self,
            from: Data(#"{"stationboard":null}"#.utf8)
        )
        XCTAssertTrue(stationboard.stationboard.isEmpty)
    }

    func testDecodesNegativeOffsetDates() throws {
        let json = #"""
        {"stationboard":[{"stop":{"departure":"2026-12-04T13:45:00-0500"}}]}
        """#
        let response = try JSONDecoder().decode(StationboardResponse.self, from: Data(json.utf8))
        let departure = try XCTUnwrap(response.stationboard.first)

        XCTAssertEqual(departure.stop.departure, Date(timeIntervalSince1970: 1_796_409_900))
    }
}
