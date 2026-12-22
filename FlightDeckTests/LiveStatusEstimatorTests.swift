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
                        knots: Double? = 460, heading: Double? = 80, climb: Int? = nil,
                        tail: String = "N512DA", at now: Date) -> TrafficReport {
        TrafficReport(hex: "a1", callsign: "DAL482", registration: tail, icaoType: "A21N",
                      coordinate: CLLocationCoordinate2D(latitude: latitude, longitude: longitude),
                      onGround: onGround, altitudeFeet: onGround ? nil : feet, groundSpeedKts: knots,
                      headingDegrees: heading, verticalRateFPM: climb, accuracyMetres: 10, fixAge: 1,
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

    /// This used to expect a departure. But the same number often flies in
    /// first, and an aircraft taxiing to its gate looks just the same.
    func testTaxiingAtTheOriginIsNotADeparture() throws {
        for minutes in [-40.0, 4, 20] {
            let now = departure.addingTimeInterval(minutes * 60)
            let updated = try XCTUnwrap(LiveStatusEstimator.apply(
                report(37.615, -122.38, onGround: true, knots: 14, at: now), to: flight(), at: now))
            XCTAssertNil(updated.actualDeparture)
            XCTAssertFalse(updated.departureIsKnown)
            XCTAssertEqual(updated.departureDelayMinutes, minutes > 5 ? Int(minutes) : 0)
        }
    }

    // MARK: - The same number's other legs

    func testTheLegComingInIsNotADeparture() {
        let now = departure.addingTimeInterval(-20 * 60)
        // Thirty miles south-east of SFO, on its way down.
        XCTAssertNil(LiveStatusEstimator.apply(
            report(37.3, -121.95, feet: 8_000, knots: 280, heading: 310, climb: -1_200, at: now), to: flight(), at: now))
        // Same place, nothing said about climbing, pointing at the airport.
        XCTAssertNil(LiveStatusEstimator.apply(
            report(37.3, -121.95, feet: 8_000, knots: 280, heading: 310, at: now), to: flight(), at: now))
        // Over the Pacific, pointing at SFO and so, just as well, at New York.
        XCTAssertNil(LiveStatusEstimator.apply(report(37.6, -127.5, heading: 80, at: now), to: flight(), at: now))
    }

    func testTheLegGoingOutOfTheDestinationIsNotAnArrival() {
        let now = departure.addingTimeInterval(4 * 3600)
        XCTAssertNil(LiveStatusEstimator.apply(
            report(40.75, -74.3, feet: 9_000, knots: 300, heading: 280, climb: 2_000, at: now), to: flight(), at: now))
    }

    /// SFO → LAX, short enough for the return leg to be hours late and still
    /// parked at LAX.
    private func hop() -> Flight {
        Flight(airlineName: "Delta Air Lines", airlineCode: "DL", flightNumber: "482", callSign: "DAL482",
               originIATA: "SFO", destinationIATA: "LAX",
               scheduledDeparture: departure, scheduledArrival: departure.addingTimeInterval(1.5 * 3600))
    }

    func testParkedAtTheDestinationCountsOnlyForTheAircraftSeenLeaving() throws {
        let now = departure.addingTimeInterval(1.4 * 3600)
        func parkedAtLAX(tail: String) -> TrafficReport { report(33.942, -118.408, onGround: true, knots: 0, tail: tail, at: now) }
        XCTAssertNil(LiveStatusEstimator.apply(parkedAtLAX(tail: "N512DA"), to: hop(), at: now))

        let atGate = departure.addingTimeInterval(-10 * 60)
        let seen = try XCTUnwrap(LiveStatusEstimator.apply(
            report(37.615, -122.39, onGround: true, knots: 0, at: atGate), to: hop(), at: atGate))
        XCTAssertNil(LiveStatusEstimator.apply(parkedAtLAX(tail: "N999XX"), to: seen, at: now))
        XCTAssertEqual(try XCTUnwrap(LiveStatusEstimator.apply(parkedAtLAX(tail: "N512DA"), to: seen, at: now)).phase, .landed)
    }

    func testAPhoneSwitchedOnAfterALongFlightStillLearnsItLanded() throws {
        let now = departure.addingTimeInterval(5.4 * 3600)
        let landed = try XCTUnwrap(LiveStatusEstimator.apply(
            report(40.64, -73.78, onGround: true, knots: 12, at: now), to: flight(), at: now))
        XCTAssertEqual(landed.phase, .landed)
    }

    func testFoundParkedLongAfterwardsIsNotALateArrival() throws {
        let atGate = departure.addingTimeInterval(-10 * 60), later = departure.addingTimeInterval(2.5 * 3600)
        let seen = try XCTUnwrap(LiveStatusEstimator.apply(
            report(37.615, -122.39, onGround: true, knots: 0, at: atGate), to: hop(), at: atGate))
        let landed = try XCTUnwrap(LiveStatusEstimator.apply(
            report(33.942, -118.408, onGround: true, knots: 0, at: later), to: seen, at: later))
        XCTAssertEqual(landed.phase, .landed)
        XCTAssertNil(landed.actualArrival)
        XCTAssertFalse(landed.hasObservedArrival, "nobody saw when, so it is not a punctuality record")

        // Watched all the way in, being parked is news.
        var flying = hop()
        flying.phase = .enRoute
        flying.lastUpdated = later.addingTimeInterval(-300)
        let arrived = try XCTUnwrap(LiveStatusEstimator.apply(
            report(33.942, -118.408, onGround: true, knots: 0, at: later), to: flying, at: later))
        XCTAssertEqual(arrived.actualArrival, later)
    }

    func testTheNextLegDoesNotUndoALanding() {
        var landed = flight()
        landed.phase = .landed
        let now = departure.addingTimeInterval(7 * 3600)
        XCTAssertNil(LiveStatusEstimator.apply(
            report(40.9, -73.4, feet: 9_000, knots: 300, heading: 60, climb: 2_000, at: now), to: landed, at: now))
    }

    func testFirstSeenOnTheWayDownGivesNoTakeoffTime() throws {
        let now = departure.addingTimeInterval(5.1 * 3600)
        let updated = try XCTUnwrap(LiveStatusEstimator.apply(
            report(41.0, -74.9, feet: 12_000, knots: 320, heading: 120, climb: -1_500, at: now), to: flight(), at: now))
        XCTAssertNil(updated.actualDeparture)
        XCTAssertEqual(updated.departureDelayMinutes, 0)
        XCTAssertEqual(updated.phase, .enRoute)
    }

    func testATailNumberTheOldSampleTripUsedDoesNotMakeAFlightASample() throws {
        // Saved by version 1.0, which didn't record where a flight came from.
        XCTAssertNil(flight().source)
        let now = departure.addingTimeInterval(3 * 3600)
        let updated = try XCTUnwrap(LiveStatusEstimator.apply(report(41.1, -96.5, at: now), to: flight(), at: now))
        XCTAssertEqual(updated.registration, "N512DA")
        XCTAssertFalse(updated.isSample)
    }

    // MARK: - Words

    func testOnlyTheAircraftCanSayItLeftOrLanded() throws {
        let during = departure.addingTimeInterval(2 * 3600), after = departure.addingTimeInterval(6 * 3600)
        XCTAssertEqual(flight().stageLabel(at: during), "Due to land")
        XCTAssertEqual(flight().stageLabel(at: after), "Was due to land")
        XCTAssertTrue(flight().stageSubtitle(at: after).hasPrefix("Landing not confirmed"))

        // Seen late at the gate, then nothing more.
        let atGate = departure.addingTimeInterval(25 * 60)
        let late = try XCTUnwrap(LiveStatusEstimator.apply(
            report(37.615, -122.39, onGround: true, knots: 0, at: atGate), to: flight(), at: atGate))
        XCTAssertEqual(late.stageLabel(at: during), "Due to land")

        let flying = try XCTUnwrap(LiveStatusEstimator.apply(report(41.1, -96.5, at: during), to: flight(), at: during))
        XCTAssertEqual(flying.stageLabel(at: during), FlightStage.airborne.label)
    }

    func testChangeAlertsDoNotAnnounceADepartureThatHasHappened() throws {
        let now = departure.addingTimeInterval(70 * 60)
        let flying = try XCTUnwrap(LiveStatusEstimator.apply(
            report(37.75, -122.0, feet: 9_000, knots: 300, climb: 2_000, at: now), to: flight(), at: now))
        let changes = FlightChange.between(flight(), flying)
        XCTAssertEqual(changes.count, 1)
        XCTAssertTrue(try XCTUnwrap(changes.first).title.contains("arriving"))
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
