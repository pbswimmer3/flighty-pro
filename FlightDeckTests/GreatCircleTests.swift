import CoreLocation
import XCTest
@testable import FlightDeck

/// Routes on a flat map, above all those over the date line.
final class GreatCircleTests: XCTestCase {
    private let honolulu = CLLocationCoordinate2D(latitude: 21.32, longitude: -157.92)
    private let tokyo = CLLocationCoordinate2D(latitude: 35.55, longitude: 139.78)
    private let seattle = CLLocationCoordinate2D(latitude: 47.45, longitude: -122.31)

    /// The map showed Africa for this one.
    func testTheMiddleOfAFlightOverTheDateLineIsInThePacific() {
        for (a, b) in [(honolulu, tokyo), (tokyo, honolulu)] {
            let extent = GreatCircle.extent(from: a, to: b)
            XCTAssertEqual(extent.middle.longitude, 170.93, accuracy: 0.01)
            XCTAssertEqual(extent.longitude, 62.3, accuracy: 0.01)
        }
    }

    func testOtherFlightsAreFramedAsBefore() {
        let extent = GreatCircle.extent(from: honolulu, to: seattle)
        XCTAssertEqual(extent.middle.longitude, -140.115, accuracy: 0.001)
        XCTAssertEqual(extent.middle.latitude, 34.385, accuracy: 0.001)
        XCTAssertEqual(extent.longitude, 35.61, accuracy: 0.001)
    }

    func testARouteIsCutAtTheDateLineAndNowhereElse() throws {
        for (a, b) in [(honolulu, tokyo), (tokyo, honolulu)] {
            let lines = GreatCircle.lines(from: a, to: b)
            XCTAssertEqual(lines.count, 2)
            let end = try XCTUnwrap(lines[0].last), start = try XCTUnwrap(lines[1].first)
            XCTAssertEqual(abs(end.longitude), 180)
            XCTAssertEqual(start.longitude, -end.longitude)
            XCTAssertEqual(start.latitude, end.latitude)
            XCTAssertEqual(try XCTUnwrap(lines[0].first).longitude, a.longitude, accuracy: 0.001)
            XCTAssertEqual(try XCTUnwrap(lines[1].last).longitude, b.longitude, accuracy: 0.001)
            for line in lines {
                for (p, q) in zip(line, line.dropFirst()) { XCTAssertLessThan(abs(p.longitude - q.longitude), 5) }
            }
        }
        XCTAssertEqual(GreatCircle.lines(from: honolulu, to: seattle).count, 1)
    }
}
