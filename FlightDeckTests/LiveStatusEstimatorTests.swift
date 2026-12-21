import CoreLocation
import XCTest
@testable import FlightDeck

final class LiveStatusEstimatorTests: XCTestCase {
    private let departure = Date(timeIntervalSince1970: 1_800_000_000)

    /// SFO → JFK, scheduled for 5 h 30 min.
    private func flight() -> Flight {
        Flight(airlineName: "Delta Air Lines", airlineCode: "DL", flightNumber: "482", callSign: "DAL482",
               originIATA: "SFO", destinationIATA: "JFK",
               scheduledDeparture: departure, scheduledArrival: departure.addingTimeInterval(5.5 * 3600))
    }

    private func report(_ latitude: Double, _ longitude: Double, onGround: Bool = false, feet: Int? = 35_000,
                        knots: Double? = 460, heading: Double? = 80, at now: Date) -> TrafficReport {
        TrafficReport(hex: "a1", callsign: "DAL482", registration: "N512DA", icaoType: "A21N",
                      coordinate: CLLocationCoordinate2D(latitude: latitude, longitude: longitude),
                      onGround: onGround, altitudeFeet: onGround ? nil : feet, groundSpeedKts: knots,
                      headingDegrees: heading, verticalRateFPM: nil, accuracyMetres: 10, fixAge: 1,
                      isMLAT: false, distanceNM: nil, receivedAt: now)
    }

    func testMidFlightGivesAnArrivalNearTheRealOne() throws {
        // Over Nebraska, about 1,190 miles left to run.
        let now = departure.addingTimeInterval(3 * 3600)
        let updated = try XCTUnwrap(LiveStatusEstimator.apply(report(41.1, -96.5, at: now), to: flight(), at: now))
        XCTAssertEqual(updated.phase, .enRoute)
        let hoursLeft = try XCTUnwrap(updated.estimatedArrival).timeIntervalSince(now) / 3600
        XCTAssertEqual(hoursLeft, 2.55, accuracy: 0.25)
        XCTAssertNil(updated.actualDeparture, "first seen at cruise: the departure is only an estimate")
        XCTAssertNotNil(updated.estimatedDeparture)
        XCTAssertEqual(updated.registration, "N512DA")
    }

    func testFreshTakeoffRecordsTheDeparture() throws {
        // Twenty-odd miles out of SFO and climbing, 50 minutes behind schedule.
        let now = departure.addingTimeInterval(70 * 60)
        let updated = try XCTUnwrap(LiveStatusEstimator.apply(
            report(37.75, -122.0, feet: 9_000, knots: 300, at: now), to: flight(), at: now))
        XCTAssertEqual(try XCTUnwrap(updated.actualDeparture).timeIntervalSince(departure) / 60, 52, accuracy: 6)
        XCTAssertGreaterThan(updated.arrivalDelayMinutes, 15, "a late departure shows up in the arrival")
    }

    func testIgnoresTheOtherLegOfTheSameNumber() {
        // Right corridor, pointing the wrong way.
        let now = departure.addingTimeInterval(2 * 3600)
        XCTAssertNil(LiveStatusEstimator.apply(report(41.1, -96.5, heading: 262, at: now), to: flight(), at: now))
    }

    func testIgnoresAnAircraftNowhereNearTheRoute() {
        let now = departure.addingTimeInterval(2 * 3600)
        XCTAssertNil(LiveStatusEstimator.apply(report(25.8, -80.2, at: now), to: flight(), at: now))
    }

    func testIgnoresYesterdaysFlightBeforeOursIsDue() {
        let now = departure.addingTimeInterval(-3 * 3600)
        XCTAssertNil(LiveStatusEstimator.apply(report(41.1, -96.5, at: now), to: flight(), at: now))
    }

    func testParkedAtTheGateAfterDepartureTimeGrowsTheDelay() throws {
        let now = departure.addingTimeInterval(25 * 60)
        let updated = try XCTUnwrap(LiveStatusEstimator.apply(
            report(37.615, -122.39, onGround: true, knots: 0, at: now), to: flight(), at: now))
        XCTAssertEqual(updated.departureDelayMinutes, 35)
        XCTAssertEqual(updated.arrivalDelayMinutes, 35)
        XCTAssertNil(updated.actualDeparture)
    }

    func testTaxiingOutIsTheDeparture() throws {
        let now = departure.addingTimeInterval(4 * 60)
        let updated = try XCTUnwrap(LiveStatusEstimator.apply(
            report(37.615, -122.38, onGround: true, knots: 14, at: now), to: flight(), at: now))
        XCTAssertEqual(updated.actualDeparture, now)
    }

    func testLandingIsRecordedOnceAndKept() throws {
        var inAir = flight()
        inAir.actualDeparture = departure
        let landed = departure.addingTimeInterval(5.2 * 3600)
        let first = try XCTUnwrap(LiveStatusEstimator.apply(
            report(40.64, -73.78, onGround: true, knots: 18, at: landed), to: inAir, at: landed))
        XCTAssertEqual(first.phase, .landed)
        XCTAssertEqual(first.actualArrival, landed.addingTimeInterval(Flight.taxiInAllowance))
        let later = landed.addingTimeInterval(15 * 60)
        let second = try XCTUnwrap(LiveStatusEstimator.apply(
            report(40.64, -73.78, onGround: true, knots: 0, at: later), to: first, at: later))
        XCTAssertEqual(second.actualArrival, first.actualArrival, "sitting at the gate must not move the arrival")
    }

    func testParkedAtTheDestinationBeforeDepartureIsNotAnArrival() {
        let now = departure.addingTimeInterval(20 * 60)
        XCTAssertNil(LiveStatusEstimator.apply(
            report(40.64, -73.78, onGround: true, knots: 0, at: now), to: flight(), at: now))
    }

    func testCancelledFlightsAreLeftAlone() {
        var cancelled = flight()
        cancelled.phase = .cancelled
        let now = departure.addingTimeInterval(3600)
        XCTAssertNil(LiveStatusEstimator.apply(report(41.1, -96.5, at: now), to: cancelled, at: now))
    }
}
