import XCTest
@testable import FlightDeck

final class BoardingPassParserTests: XCTestCase {
    /// The worked example in IATA's own implementation guide.
    private let single = "M1DESMARAIS/LUC       EABC123 YULFRAAC 0834 226F001A0025 100"

    func testSingleLeg() {
        XCTAssertEqual(BoardingPassParser.legs(from: single), [
            .init(originIATA: "YUL", destinationIATA: "FRA", airlineCode: "AC", flightNumber: "834",
                  dayOfYear: 226, seat: "1A", cabin: "First"),
        ])
    }

    func testSecondLegIsFoundAfterTheVariablePart() {
        let first = "ABC123 YULFRAAC 0834 226F001A0025 105" + "12345"
        let second = "DEF456 FRAGVALH 3664 227C012C0002 100"
        let legs = BoardingPassParser.legs(from: "M2DESMARAIS/LUC       E" + first + second)
        XCTAssertEqual(legs.map(\.destinationIATA), ["FRA", "GVA"])
        XCTAssertEqual(legs.map(\.airlineCode), ["AC", "LH"])
        XCTAssertEqual(legs.last?.seat, "12C")
        XCTAssertEqual(legs.last?.dayOfYear, 227)
    }

    func testRejectsOtherBarcodes() {
        XCTAssertTrue(BoardingPassParser.legs(from: "").isEmpty)
        XCTAssertTrue(BoardingPassParser.legs(from: "https://example.com/a/very/long/link/that/is/not/a/boarding/pass/at/all").isEmpty)
        XCTAssertTrue(BoardingPassParser.legs(from: String(repeating: "M", count: 80)).isEmpty)
        XCTAssertTrue(BoardingPassParser.legs(from: String(single.prefix(59))).isEmpty, "cut short")
    }

    func testPassWithoutASeat() {
        let standby = single.replacingOccurrences(of: "001A", with: "0000")
        XCTAssertNil(BoardingPassParser.legs(from: standby).first?.seat)
    }

    func testDayOfYearPicksTheNearestYear() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "UTC"))
        func day(_ y: Int, _ m: Int, _ d: Int) -> Date {
            calendar.date(from: DateComponents(year: y, month: m, day: d))!
        }
        func resolve(_ n: Int, _ now: Date) -> Date? {
            BoardingPassParser.date(dayOfYear: n, near: now, calendar: calendar)
        }
        XCTAssertEqual(resolve(3, day(2026, 12, 30)), day(2027, 1, 3))
        XCTAssertEqual(resolve(360, day(2027, 1, 4)), day(2026, 12, 26))
        XCTAssertEqual(resolve(226, day(2026, 8, 14)), day(2026, 8, 14))
        XCTAssertEqual(resolve(366, day(2028, 12, 30)), day(2028, 12, 31))
        // An old pass scanned at Christmas is last spring's, not next spring's.
        XCTAssertEqual(resolve(121, day(2026, 12, 22)), day(2026, 5, 1))
    }
}
