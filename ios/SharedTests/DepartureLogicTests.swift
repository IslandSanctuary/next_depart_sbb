import XCTest
@testable import SharedKit

final class DepartureLogicTests: XCTestCase {
    func testLineLabelTable() {
        let cases: [(name: String, departure: Departure, expected: String)] = [
            ("tram", Departure(category: "T", number: "10"), "10"),
            ("bus", Departure(category: "B", number: "50"), "50"),
            ("s-bahn", Departure(category: "S", number: "3"), "S3"),
            ("leading zero", Departure(category: "T", number: "010"), "10"),
            ("number only", Departure(number: "10"), "10"),
            ("category only", Departure(category: "EC", number: "000"), "EC"),
            ("all zeros falls back to name", Departure(name: "Walk", number: "000"), "Walk"),
            ("name fallback", Departure(name: "Walk"), "Walk"),
            ("whitespace", Departure(category: " T ", number: " 010 "), "10"),
        ]

        for test in cases {
            XCTAssertEqual(
                DepartureLogic.lineLabel(for: test.departure),
                test.expected,
                test.name
            )
        }
    }

    func testDepartureTimePrecedence() {
        let scheduled = Date(timeIntervalSince1970: 1_796_409_900)
        let timestamped = Date(timeIntervalSince1970: 1_796_410_020)
        let realtime = Date(timeIntervalSince1970: 1_796_410_050)

        let cases: [(name: String, stop: Stop, expected: Date?)] = [
            (
                "prognosis wins",
                Stop(
                    departure: scheduled,
                    departureTimestamp: 1_796_410_020,
                    prognosis: Prognosis(departure: realtime)
                ),
                realtime
            ),
            (
                "timestamp before scheduled date",
                Stop(departure: scheduled, departureTimestamp: 1_796_410_020),
                timestamped
            ),
            (
                "scheduled date fallback",
                Stop(departure: scheduled),
                scheduled
            ),
            ("no usable time", Stop(), nil),
        ]

        for test in cases {
            XCTAssertEqual(
                DepartureLogic.departureTime(for: Departure(stop: test.stop)),
                test.expected,
                test.name
            )
        }
    }

    func testTimedDeparturesDropMissingTimesAndSortStably() {
        let base: Int64 = 1_800_000_000
        let first = Departure(name: "first", stop: Stop(departureTimestamp: base + 60))
        let tie = Departure(name: "tie", stop: Stop(departureTimestamp: base + 60))
        let second = Departure(name: "second", stop: Stop(departureTimestamp: base + 30))
        let missing = Departure(name: "missing", stop: Stop())

        let timed = DepartureLogic.timedDepartures([first, missing, tie, second])

        XCTAssertEqual(timed.map(\.departure.name), ["second", "first", "tie"])
        XCTAssertEqual(
            timed.map(\.date),
            [
                Date(timeIntervalSince1970: 1_800_000_030),
                Date(timeIntervalSince1970: 1_800_000_060),
                Date(timeIntervalSince1970: 1_800_000_060),
            ]
        )
    }

    func testCountdownTable() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let cases: [(name: String, offset: TimeInterval, expected: String)] = [
            ("five minutes", 300, "5'"),
            ("rounds down", 330, "5'"),
            ("under a minute", 30, "0'"),
            ("exactly now", 0, "0'"),
            ("past", -30, "now"),
        ]

        for test in cases {
            XCTAssertEqual(
                DepartureLogic.countdown(
                    until: now.addingTimeInterval(test.offset),
                    now: now
                ),
                test.expected,
                test.name
            )
        }
    }

    func testRoundedCountdownTable() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let cases: [(name: String, offset: TimeInterval, expected: String)] = [
            ("two minutes fourteen", 134, "2'"),
            ("two minutes thirty-three", 153, "3'"),
            ("rounds down below the half minute", 149, "2'"),
            ("rounds up at the half minute", 150, "3'"),
            ("whole minute", 120, "2'"),
            ("half a minute rounds up", 30, "1'"),
            ("just under half a minute rounds down", 29, "0'"),
            ("hour", 3_600, "60'"),
            ("exactly now", 0, "now"),
            ("past", -30, "now"),
        ]

        for test in cases {
            XCTAssertEqual(
                DepartureLogic.roundedCountdown(
                    until: now.addingTimeInterval(test.offset),
                    now: now
                ),
                test.expected,
                test.name
            )
        }
    }
}
