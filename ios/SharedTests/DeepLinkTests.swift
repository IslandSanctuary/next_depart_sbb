import XCTest
@testable import SharedKit

final class DeepLinkTests: XCTestCase {
    func testStationURLRoundTrips() throws {
        let url = try XCTUnwrap(DeepLink.stationURL(id: "8500010"))

        XCTAssertEqual(url.absoluteString, "nextdepart://station/8500010")
        XCTAssertEqual(DeepLink.stationID(from: url), "8500010")
    }

    func testStationURLTrimsWhitespaceAndRejectsBlankIdentifiers() {
        XCTAssertEqual(
            DeepLink.stationURL(id: " 8500010 ")?.absoluteString,
            "nextdepart://station/8500010"
        )
        XCTAssertNil(DeepLink.stationURL(id: " "))
    }

    func testStationIDRejectsForeignURLs() {
        let urls = [
            "https://example.com/station/8500010",
            "nextdepart://other/8500010",
            "nextdepart://station/",
            "nextdepart://station",
        ]

        for raw in urls {
            let url = URL(string: raw)!
            XCTAssertNil(DeepLink.stationID(from: url), raw)
        }
    }
}
