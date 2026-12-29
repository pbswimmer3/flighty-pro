import XCTest
@testable import FlightDeck

/// SFO → JFK leaving at 3:00 PM in San Francisco on 15 January 2027 and landing
/// at 11:30 PM in New York.
enum SnapshotFixture {
    static let departure = Date(timeIntervalSince1970: 1_800_054_000)
    static let hour: TimeInterval = 3600

    static func snapshot(origin: String = "SFO", destination: String = "JFK",
                         leaving: Date = departure, hours: Double = 5.5,
                         phase: FlightSnapshot.Phase = .scheduled,
                         timesFrom: FlightSnapshot.TimesSource? = .live,
                         updated: Date? = nil, isSample: Bool = false) -> FlightSnapshot {
        let arrival = leaving.addingTimeInterval(hours * hour)
        return FlightSnapshot(id: UUID(), number: "DL 482", airlineName: "Delta Air Lines",
                              origin: origin, destination: destination,
                              originCity: "San Francisco", destinationCity: "New York",
                              originTimeZone: "America/Los_Angeles", destinationTimeZone: "America/New_York",
                              scheduledDeparture: leaving, scheduledArrival: arrival,
                              departure: leaving, arrival: arrival,
                              phase: phase, terminal: "1", gate: "C11", baggage: "7", seat: nil,
                              isSample: isSample, updated: updated ?? leaving, timesFrom: timesFrom)
    }

    static func flight(to destination: String = "JFK", leaving: Date = departure, hours: Double = 5.5,
                       source: FlightSource = .manual) -> Flight {
        var flight = Flight(airlineName: "Delta Air Lines", airlineCode: "DL", flightNumber: "482",
                            originIATA: "SFO", destinationIATA: destination,
                            scheduledDeparture: leaving, scheduledArrival: leaving.addingTimeInterval(hours * hour))
        flight.source = source
        flight.lastUpdated = leaving.addingTimeInterval(-24 * hour)
        return flight
    }

    /// The system puts a narrow no-break space before "PM".
    static func plain(_ text: String?) -> String? {
        text?.replacingOccurrences(of: "\u{202F}", with: " ").replacingOccurrences(of: "\u{00A0}", with: " ")
    }
}

final class SnapshotPublisherTests: XCTestCase {
    private let departure = SnapshotFixture.departure
    private let hour = SnapshotFixture.hour

    // MARK: - What is known

    func testTheClockAloneNeverPutsAFlightInTheAir() {
        let flight = SnapshotFixture.flight()
        let now = departure.addingTimeInterval(hour)
        XCTAssertEqual(flight.phase, .scheduled)
        let snapshot = SnapshotPublisher.snapshot(of: flight, at: now)
        XCTAssertEqual(snapshot.phase, .scheduled)
        XCTAssertEqual(snapshot.timesFrom, .ticket)

        let face = FlightFace(flight: snapshot, now: now)
        XCTAssertEqual(face.moment, .underway)
        XCTAssertEqual(face.next.label, "Due")
        XCTAssertEqual(face.status, "Not confirmed")
        XCTAssertNil(face.countdownTarget, "a running countdown would look like news")
    }

    func testAnObservedDepartureCountsAsInTheAir() {
        var flight = SnapshotFixture.flight()
        flight.actualDeparture = departure.addingTimeInterval(20 * 60)
        flight.estimatedArrival = flight.scheduledArrival.addingTimeInterval(20 * 60)
        let now = departure.addingTimeInterval(hour)
        let snapshot = SnapshotPublisher.snapshot(of: flight, at: now)
        XCTAssertEqual(snapshot.phase, .inAir)
        XCTAssertEqual(snapshot.timesFrom, .live)

        let face = FlightFace(flight: snapshot, now: now)
        XCTAssertEqual(face.next.label, "Lands")
        XCTAssertEqual(face.status, "Late 20 min")
        XCTAssertEqual(face.countdownTarget, flight.estimatedArrival)
    }

    func testLandingNeedsEvidenceToo() {
        var flight = SnapshotFixture.flight()
        let now = flight.scheduledArrival.addingTimeInterval(10 * 60)
        XCTAssertEqual(FlightFace(flight: SnapshotPublisher.snapshot(of: flight, at: now), now: now).next.label, "Was due")

        flight.phase = .landed
        flight.actualArrival = flight.scheduledArrival
        let landed = FlightFace(flight: SnapshotPublisher.snapshot(of: flight, at: now), now: now)
        XCTAssertEqual(landed.next.label, "Landed")
        XCTAssertEqual(landed.progress, 1)
    }

    /// Seen parked at the destination after it was due: landed, time unknown.
    func testALandingWithoutATimeIsStillALanding() {
        var flight = SnapshotFixture.flight()
        flight.phase = .landed
        let now = flight.scheduledArrival.addingTimeInterval(10 * 60)
        XCTAssertEqual(SnapshotPublisher.phase(of: flight, at: now), .landed)
    }

    func testCancelledAndDivertedAreCarriedOver() {
        var flight = SnapshotFixture.flight()
        flight.phase = .cancelled
        XCTAssertEqual(SnapshotPublisher.phase(of: flight, at: departure), .cancelled)
        flight.phase = .diverted
        XCTAssertEqual(SnapshotPublisher.phase(of: flight, at: departure), .diverted)
    }

    func testTimetableTimesAreCalledUsual() {
        let snapshot = SnapshotPublisher.snapshot(of: SnapshotFixture.flight(source: .timetable), at: departure)
        XCTAssertEqual(snapshot.timesFrom, .timetable)
        XCTAssertEqual(FlightFace(flight: snapshot, now: departure.addingTimeInterval(-hour)).note, "Usual times")
    }

    func testSnapshotCarriesPlacesBoardingAndNoSeat() {
        var flight = SnapshotFixture.flight(to: "LHR", hours: 10.5)
        flight.seat = "14C"
        flight.departureGate = " "
        flight.departureTerminal = "2"
        let snapshot = SnapshotPublisher.snapshot(of: flight, at: departure)
        XCTAssertNil(snapshot.seat, "anyone can read a Lock Screen")
        XCTAssertNil(snapshot.gate, "a blank gate is no gate")
        XCTAssertEqual(snapshot.terminal, "2")
        XCTAssertEqual(snapshot.destinationCity, "London")
        XCTAssertEqual(snapshot.destinationTimeZone, "Europe/London")
        XCTAssertEqual(snapshot.boarding, departure.addingTimeInterval(-50 * 60), "long flights board earlier")
    }

    // MARK: - The list

    func testListIsUpcomingSoonestFirstAndShort() {
        let flights = (0..<8).map { SnapshotFixture.flight(leaving: departure.addingTimeInterval(Double(8 - $0) * 24 * hour)) }
        let past = SnapshotFixture.flight(leaving: departure.addingTimeInterval(-24 * hour))
        let list = SnapshotPublisher.snapshots(from: flights + [past], at: departure)
        XCTAssertEqual(list.count, SnapshotPublisher.limit)
        XCTAssertEqual(list.map(\.departure), list.map(\.departure).sorted())
        XCTAssertFalse(list.contains { $0.id == past.id })
    }

    func testSamplesOnlyWithoutRealFlights() {
        let sample = SnapshotFixture.flight(source: .sample)
        let real = SnapshotFixture.flight(leaving: departure.addingTimeInterval(72 * hour))
        let before = departure.addingTimeInterval(-hour)
        XCTAssertEqual(SnapshotPublisher.snapshots(from: [sample], at: before).map(\.isSample), [true])
        XCTAssertEqual(SnapshotPublisher.snapshots(from: [sample, real], at: before).map(\.id), [real.id])
    }

    func testOnlyVisibleChangesRedraw() {
        let old = SnapshotFixture.snapshot()
        XCTAssertTrue(SnapshotPublisher.isVisiblyDifferent([old], from: nil))
        XCTAssertTrue(SnapshotPublisher.isVisiblyDifferent([], from: [old]))
        XCTAssertFalse(SnapshotPublisher.isVisiblyDifferent([old], from: [old]))

        var new = old
        new.updated = old.updated.addingTimeInterval(90)
        new.arrival = old.arrival.addingTimeInterval(20)
        XCTAssertFalse(SnapshotPublisher.isVisiblyDifferent([new], from: [old]), "nothing printed has changed")
        new.updated = old.updated.addingTimeInterval(11 * 60)
        XCTAssertTrue(SnapshotPublisher.isVisiblyDifferent([new], from: [old]))

        var moved = old
        moved.gate = "C12"
        XCTAssertTrue(SnapshotPublisher.isVisiblyDifferent([moved], from: [old]))
    }

    func testListsWrittenBeforeTheNewFieldsStillLoad() throws {
        let data = try JSONEncoder().encode([SnapshotFixture.snapshot()])
        var list = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [[String: Any]])
        list[0]["timesFrom"] = nil
        list[0]["boarding"] = nil
        let old = try JSONDecoder().decode([FlightSnapshot].self, from: JSONSerialization.data(withJSONObject: list))
        XCTAssertNil(old[0].timesFrom)
        XCTAssertEqual(old[0].boardsAt, departure.addingTimeInterval(-35 * 60))
    }

    // MARK: - Which flight is next

    func testNextFlightTakesOverHalfAnHourAfterLanding() {
        let first = SnapshotFixture.snapshot(phase: .landed)
        let second = SnapshotFixture.snapshot(origin: "JFK", destination: "LHR", leaving: first.arrival.addingTimeInterval(6 * hour))
        XCTAssertEqual(FlightTimeline.next(in: [second, first], at: first.arrival.addingTimeInterval(29 * 60))?.id, first.id)
        XCTAssertEqual(FlightTimeline.next(in: [second, first], at: first.arrival.addingTimeInterval(30 * 60))?.id, second.id)
        XCTAssertNil(FlightTimeline.next(in: [first], at: first.arrival.addingTimeInterval(30 * 60)))
    }

    func testABoardingConnectionBeatsALandedFlight() {
        let first = SnapshotFixture.snapshot(phase: .landed)
        let second = SnapshotFixture.snapshot(origin: "JFK", destination: "LHR", leaving: first.arrival.addingTimeInterval(45 * 60))
        XCTAssertEqual(FlightTimeline.next(in: [first, second], at: first.arrival.addingTimeInterval(5 * 60))?.id, first.id)
        XCTAssertEqual(FlightTimeline.next(in: [first, second], at: first.arrival.addingTimeInterval(10 * 60))?.id, second.id)
    }

    func testACancelledFlightGivesWayToItsReplacement() {
        let cancelled = SnapshotFixture.snapshot(phase: .cancelled)
        let onward = SnapshotFixture.snapshot(origin: "JFK", destination: "LHR", leaving: departure.addingTimeInterval(9 * hour))
        let replacement = SnapshotFixture.snapshot(leaving: departure.addingTimeInterval(3 * hour))
        let now = departure.addingTimeInterval(-2 * hour)
        XCTAssertEqual(FlightTimeline.next(in: [cancelled, onward], at: now)?.id, cancelled.id)
        XCTAssertEqual(FlightTimeline.next(in: [cancelled, onward, replacement], at: now)?.id, replacement.id)
    }

    func testARealFlightAlwaysBeatsASample() {
        let sample = SnapshotFixture.snapshot(isSample: true)
        let real = SnapshotFixture.snapshot(leaving: departure.addingTimeInterval(200 * hour))
        XCTAssertEqual(FlightTimeline.next(in: [sample, real], at: departure.addingTimeInterval(-hour))?.id, real.id)
        XCTAssertEqual(FlightTimeline.next(in: [sample], at: departure.addingTimeInterval(-hour))?.id, sample.id)
    }

    // MARK: - When the picture changes

    func testTimelineCoversEveryMomentOfTheDay() {
        let flight = SnapshotFixture.snapshot(updated: departure.addingTimeInterval(-5 * hour))
        let now = departure.addingTimeInterval(-5 * hour)
        let moments = FlightTimeline.moments(for: [flight], from: now)
        XCTAssertEqual(moments.first, now)
        XCTAssertEqual(moments, moments.sorted())
        XCTAssertEqual(Set(moments).count, moments.count)
        for expected: TimeInterval in [-3 * hour, -35 * 60, 0, 15 * 60, 5.5 * hour, 6 * hour] {
            XCTAssertTrue(moments.contains(departure.addingTimeInterval(expected)), "missing \(expected / 60) min from departure")
        }
        XCTAssertTrue(moments.contains(flight.updated.addingTimeInterval(FlightSnapshot.staysFresh)))
        // One redraw per dash: 330 minutes at 20 minutes a dash.
        let inFlight = moments.filter { $0 > departure && $0 < flight.arrival }
        XCTAssertGreaterThanOrEqual(inFlight.count, FlightTimeline.dashCount(for: flight.duration) - 1)
        XCTAssertNil(FlightTimeline.reloadDate(after: moments, for: [flight]), "nothing left to show after the last one")
    }

    func testAFarFlightChangesAtMidnightWhereItLeaves() {
        let now = departure.addingTimeInterval(-20 * 24 * hour)
        let flight = SnapshotFixture.snapshot(updated: now.addingTimeInterval(-hour))
        let moments = FlightTimeline.moments(for: [flight], from: now)
        XCTAssertEqual(moments.count, 1 + FlightTimeline.horizonDays)
        let calendar = FlightWords.calendar("America/Los_Angeles")
        for midnight in moments.dropFirst() {
            XCTAssertEqual(calendar.component(.hour, from: midnight), 0)
        }
        XCTAssertEqual(FlightTimeline.reloadDate(after: moments, for: [flight]), moments.last)
    }

    func testEmptyListHasOneMomentAndNoReload() {
        XCTAssertEqual(FlightTimeline.moments(for: [], from: departure), [departure])
        XCTAssertNil(FlightTimeline.reloadDate(after: [departure], for: []))
    }

    func testTimelineStaysShort() {
        let flights = (0..<5).map { SnapshotFixture.snapshot(leaving: departure.addingTimeInterval(Double($0) * 12 * hour)) }
        XCTAssertLessThanOrEqual(FlightTimeline.moments(for: flights, from: departure.addingTimeInterval(-hour)).count, 90)
    }

    @MainActor
    func testDashRuleMatchesTheBar() {
        for minutes in [0, 25, 45, 70, 299, 300, 301, 330, 600, 601, 900, 1_140] {
            let duration = TimeInterval(minutes * 60)
            XCTAssertEqual(FlightTimeline.dashCount(for: duration), DashBar.dashCount(for: duration), "\(minutes) minutes")
        }
    }

    // MARK: - Words

    func testSentenceForVoiceOver() {
        let now = departure.addingTimeInterval(-80 * 60)
        let face = FlightFace(flight: SnapshotFixture.snapshot(updated: now), now: now)
        XCTAssertEqual(SnapshotFixture.plain(face.spoken(relative: true)),
                       "Delta Air Lines 482 to New York departs in 1 hour 20 minutes, at 3:00 PM from terminal 1, gate C11.")
        XCTAssertEqual(SnapshotFixture.plain(face.spoken(relative: false)),
                       "Delta Air Lines 482 to New York departs at 3:00 PM from terminal 1, gate C11.")
    }

    func testTimesAreInTheAirportsOwnZone() {
        let flight = SnapshotFixture.snapshot(phase: .inAir)
        XCTAssertEqual(SnapshotFixture.plain(FlightFace(flight: flight, now: departure).nextTime), "11:30 PM")
        XCTAssertEqual(SnapshotFixture.plain(FlightWords.shortTime(departure, in: "America/Los_Angeles")), "3:00")
    }

    func testOldLiveTimesSayHowOldTheyAre() {
        let heard = departure.addingTimeInterval(-2 * hour)
        let flight = SnapshotFixture.snapshot(updated: heard)
        XCTAssertNil(FlightFace(flight: flight, now: heard.addingTimeInterval(44 * 60)).note)
        let later = heard.addingTimeInterval(45 * 60)
        XCTAssertEqual(FlightFace(flight: flight, now: later).note, "As of \(FlightWords.asOf(heard, now: later))")
        // Weeks out nobody takes a departure time for live news.
        XCTAssertNil(FlightFace(flight: SnapshotFixture.snapshot(updated: heard.addingTimeInterval(-48 * hour)),
                                now: heard.addingTimeInterval(-10 * hour)).note)
    }

    func testDelaysAreWords() {
        var flight = SnapshotFixture.snapshot()
        flight.departure = departure.addingTimeInterval(25 * 60)
        let now = departure.addingTimeInterval(-2 * hour)
        XCTAssertEqual(FlightFace(flight: flight, now: now).status, "Delayed 25 min")
        flight.departure = departure.addingTimeInterval(190 * 60)
        XCTAssertEqual(FlightFace(flight: flight, now: now).status, "Delayed 3 hr 10 min")
        flight.departure = departure.addingTimeInterval(8 * 60)
        XCTAssertNil(FlightFace(flight: flight, now: now).status)
    }

    func testInlineNamesASample() {
        let now = departure.addingTimeInterval(-hour)
        XCTAssertEqual(SnapshotFixture.plain(FlightFace(flight: SnapshotFixture.snapshot(isSample: true), now: now).inline),
                       "Sample: DL 482 departs 3:00 PM")
    }

    func testNextDayArrivalIsMarked() {
        XCTAssertEqual(SnapshotFixture.snapshot().arrivalDayOffset, 0)
        XCTAssertEqual(SnapshotFixture.snapshot(hours: 7).arrivalDayOffset, 1)
    }
}
