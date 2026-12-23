import XCTest
@testable import FlightDeck

final class FlightDraftTests: XCTestCase {
    private func draft(_ from: String, _ to: String, _ day: Int, _ leaves: (Int, Int), _ lands: (Int, Int)) -> FlightDraft {
        FlightDraft(airlineCode: "UA", flightNumber: "123", originIATA: from, destinationIATA: to,
                    day: DateComponents(year: 2026, month: 12, day: day),
                    departure: .init(hour: leaves.0, minute: leaves.1), arrival: .init(hour: lands.0, minute: lands.1))
    }

    private func hours(_ draft: FlightDraft) throws -> Double {
        let flight = try XCTUnwrap(draft.flight())
        return flight.scheduledArrival.timeIntervalSince(flight.scheduledDeparture) / 3600
    }

    func testEachClockIsLocalToItsAirport() throws {
        XCTAssertEqual(try hours(draft("SFO", "JFK", 28, (8, 15), (16, 45))), 5.5, accuracy: 0.01)
    }

    func testOvernight() throws {
        XCTAssertEqual(try hours(draft("SFO", "JFK", 28, (22, 0), (6, 30))), 5.5, accuracy: 0.01)
    }

    func testDateLineInBothDirections() throws {
        // Leaves Monday, lands Tuesday by the calendar.
        XCTAssertEqual(try hours(draft("SFO", "HND", 28, (11, 0), (15, 30))), 11.5, accuracy: 0.01)
        // Lands before it left, by the clock on the wall.
        XCTAssertEqual(try hours(draft("HND", "SFO", 28, (17, 0), (9, 30))), 9.5, accuracy: 0.01)
    }

    func testIncompleteDraftsMakeNoFlight() {
        var missing = draft("SFO", "JFK", 28, (8, 15), (16, 45))
        missing.arrival = nil
        XCTAssertNil(missing.flight())
        XCTAssertNil(draft("SFO", "SFO", 28, (8, 15), (16, 45)).flight())
    }

    func testEditingRoundTripChangesNothing() throws {
        let flight = try XCTUnwrap(draft("SFO", "JFK", 28, (22, 0), (6, 30)).flight())
        let same = try XCTUnwrap(FlightDraft(editing: flight).applied(to: flight))
        XCTAssertEqual(same, flight)
    }

    func testNewTimesDropWhatWasObservedForTheOldOnes() throws {
        var flight = try XCTUnwrap(draft("SFO", "JFK", 28, (8, 15), (16, 45)).flight())
        flight.actualDeparture = flight.scheduledDeparture.addingTimeInterval(600)
        flight.note = "Window"
        var edited = FlightDraft(editing: flight)
        edited.departure = .init(hour: 9, minute: 0)
        let updated = try XCTUnwrap(edited.applied(to: flight))
        XCTAssertNil(updated.actualDeparture)
        XCTAssertEqual(updated.note, "Window")
        XCTAssertEqual(updated.id, flight.id)
    }

    func testTimetableFillsOnlyWhatIsEmpty() {
        let usual = UsualFlight(airlineCode: "UA", number: "123", operatedBy: nil, origin: "SFO", destination: "JFK",
                                departureMinutes: 495, arrivalMinutes: 1005, weekdays: [2],
                                lastSeen: .init(year: 2026, month: 10), record: DelayProfile())
        var fromPass = FlightDraft(airlineCode: "UA", flightNumber: "123", originIATA: "SFO", destinationIATA: "JFK")
        XCTAssertTrue(fromPass.fillGaps(from: [usual]))
        XCTAssertEqual(fromPass.departure, .init(hour: 8, minute: 15))

        var known = draft("SFO", "JFK", 28, (9, 0), (17, 30))
        XCTAssertFalse(known.fillGaps(from: [usual]))
        XCTAssertEqual(known.departure, .init(hour: 9, minute: 0))

        var elsewhere = FlightDraft(airlineCode: "UA", flightNumber: "123", originIATA: "LAX")
        XCTAssertFalse(elsewhere.fillGaps(from: [usual]))
        XCTAssertNil(elsewhere.departure)
    }

    func testUsualTimesStayMarkedUntilSomeoneCorrectsThem() throws {
        var pass = draft("SFO", "JFK", 28, (0, 0), (0, 0))
        pass.departure = nil; pass.arrival = nil; pass.source = .boardingPass
        let usual = UsualFlight(airlineCode: "UA", number: "123", operatedBy: nil, origin: "SFO", destination: "JFK",
                                departureMinutes: 495, arrivalMinutes: 1005, weekdays: [2], lastSeen: .init(year: 2026, month: 10), record: .init())
        XCTAssertTrue(pass.fillGaps(from: [usual]))
        let flight = try XCTUnwrap(pass.flight())
        XCTAssertTrue(flight.hasUsualTimes)
        XCTAssertEqual(SnapshotPublisher.timesFrom(flight), .timetable)

        var edited = FlightDraft(editing: flight)
        edited.seat = "12A"
        XCTAssertTrue(try XCTUnwrap(edited.applied(to: flight)).hasUsualTimes)
        edited.departure = .init(hour: 8, minute: 40)
        XCTAssertFalse(try XCTUnwrap(edited.applied(to: flight)).hasUsualTimes)
    }

    func testOneTimeOnThePassMovesTheOther() {
        let usual = UsualFlight(airlineCode: "UA", number: "123", operatedBy: nil, origin: "SFO", destination: "JFK",
                                departureMinutes: 495, arrivalMinutes: 1005, weekdays: [2], lastSeen: .init(year: 2026, month: 10), record: .init())
        var leaves = draft("SFO", "JFK", 28, (9, 0), (0, 0))
        leaves.arrival = nil
        XCTAssertTrue(leaves.fillGaps(from: [usual]))
        XCTAssertEqual(leaves.arrival, .init(hour: 17, minute: 30))
        var lands = draft("SFO", "JFK", 28, (0, 0), (17, 0))
        lands.departure = nil
        XCTAssertTrue(lands.fillGaps(from: [usual]))
        XCTAssertEqual(lands.departure, .init(hour: 8, minute: 30))
    }

    func testAnotherNumberIsAnotherAircraft() throws {
        var offered = draft("SFO", "JFK", 28, (8, 15), (16, 45))
        offered.operatedBy = "OO"; offered.callSign = "SKW123"; offered.source = .timetable
        var typed = offered
        typed.seat = "12A"
        XCTAssertEqual(typed.corrected(from: offered), typed)
        typed.flightNumber = "456"
        let flight = try XCTUnwrap(typed.corrected(from: offered).flight())
        XCTAssertEqual(flight.callSign, "UAL456")
        XCTAssertNil(flight.operatedBy)
        XCTAssertFalse(flight.hasUsualTimes)
    }

    func testCorrectingTheTimeOfACancelledFlightKeepsItCancelled() throws {
        var flight = try XCTUnwrap(draft("SFO", "JFK", 28, (8, 15), (16, 45)).flight())
        flight.phase = .cancelled
        var edited = FlightDraft(editing: flight)
        edited.departure = .init(hour: 9, minute: 0)
        XCTAssertEqual(edited.applied(to: flight)?.phase, .cancelled)
        edited.day?.day = 29
        XCTAssertEqual(edited.applied(to: flight)?.phase, .scheduled)
    }

    func testLeadingZerosAreDroppedBecauseTheAircraftDoes() throws {
        var printed = draft("SFO", "JFK", 28, (8, 15), (16, 45))
        printed.flightNumber = "0482"
        let flight = try XCTUnwrap(printed.flight())
        XCTAssertEqual(flight.flightNumber, "482")
        XCTAssertEqual(flight.callSign, "UAL482")
    }

    func testYearsAreTheOnesOnTheTicket() {
        XCTAssertEqual(FlightDraft.phoneCalendar.identifier, .gregorian)
        XCTAssertEqual(FlightDraft.phoneCalendar.timeZone, .current)
    }
}
