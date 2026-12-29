import XCTest
@testable import FlightDeck

final class FlightDesignatorTests: XCTestCase {
    private func parse(_ raw: String) -> String? { FlightDesignator(raw)?.display }

    func testEverydayForms() {
        XCTAssertEqual(parse("DL 482"), "DL 482")
        XCTAssertEqual(parse("dl482"), "DL 482")
        XCTAssertEqual(parse("DL0482"), "DL 482")
        XCTAssertEqual(parse("UA1"), "UA 1")
        XCTAssertEqual(parse("BAW117"), "BAW 117")
    }

    func testAirlineCodesWithADigit() {
        XCTAssertEqual(parse("B6 123"), "B6 123")
        XCTAssertEqual(parse("F91234"), "F9 1234")
        XCTAssertEqual(parse("U2-8001"), "U2 8001")
        XCTAssertEqual(parse("5J 12"), "5J 12")
    }

    func testSuffixLetter() { XCTAssertEqual(parse("QF 12A"), "QF 12A") }

    func testRejectsWhatIsNotAFlight() {
        for text in ["", "DL", "12345", "DL 0000", "HELLO", "DL 12345", "N512DA", "JFK"] {
            XCTAssertNil(parse(text), text)
        }
    }
}
