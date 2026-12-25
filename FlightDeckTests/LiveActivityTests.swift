import XCTest
@testable import FlightDeck

final class LiveActivityTests: XCTestCase {
    private let departure = SnapshotFixture.departure
    private let hour = SnapshotFixture.hour

    // MARK: - What it carries

    func testStateAndAttributesRebuildTheFlight() {
        let flight = SnapshotFixture.snapshot(phase: .inAir)
        let attributes = FlightActivityAttributes(flight, started: departure)
        XCTAssertEqual(attributes.snapshot(.init(flight, at: departure)), flight)
    }

    func testFitsWellUnderTheSystemLimit() throws {
        let flight = SnapshotFixture.snapshot()
        let attributes = try JSONEncoder().encode(FlightActivityAttributes(flight, started: departure))
        let state = try JSONEncoder().encode(FlightActivityAttributes.ContentState(flight, at: departure))
        XCTAssertLessThan(attributes.count + state.count, 2_048, "iOS refuses more than 4 KB")
    }

    // MARK: - Going stale

    func testLiveTimesGoStaleUnlessCheckedAgain() {
        let now = departure.addingTimeInterval(-2 * hour)
        XCTAssertEqual(SnapshotFixture.snapshot(updated: now).staleDate(from: now), now.addingTimeInterval(FlightSnapshot.staysFresh))
        XCTAssertEqual(SnapshotFixture.snapshot(updated: now.addingTimeInterval(-hour)).staleDate(from: now), now,
                       "already old: stale from the start")
    }

    func testDepartureAndArrivalAreAlwaysRedrawn() {
        let nearDeparture = departure.addingTimeInterval(-10 * 60)
        XCTAssertEqual(SnapshotFixture.snapshot(updated: nearDeparture).staleDate(from: nearDeparture), departure)
        XCTAssertEqual(SnapshotFixture.snapshot(timesFrom: .ticket).staleDate(from: departure.addingTimeInterval(-3 * hour)), departure)

        let inAir = SnapshotFixture.snapshot(phase: .inAir, updated: departure.addingTimeInterval(5.4 * hour))
        XCTAssertEqual(inAir.staleDate(from: inAir.updated), inAir.arrival)
    }

    func testFinalStatesNeverGoStale() {
        let landed = SnapshotFixture.snapshot(phase: .landed)
        XCTAssertNil(landed.staleDate(from: landed.arrival))
        XCTAssertNil(SnapshotFixture.snapshot(phase: .cancelled).staleDate(from: departure))
    }

    func testStaleWordingSaysWhenAndWhatToDo() throws {
        let heard = departure.addingTimeInterval(-2 * hour)
        let now = heard.addingTimeInterval(hour)
        let live = FlightFace(flight: SnapshotFixture.snapshot(updated: heard), now: now)
        XCTAssertEqual(live.note(isStale: true), "Times as of \(FlightWords.asOf(heard, now: now)) · open to update")
        XCTAssertTrue(live.spoken(relative: false, isStale: true).contains("Times as of"))

        let ticket = FlightFace(flight: SnapshotFixture.snapshot(timesFrom: .ticket), now: now)
        XCTAssertEqual(ticket.note(isStale: false), "Ticket times")
        XCTAssertEqual(ticket.note(isStale: true), "Ticket times · open to update")

        let fresh = FlightFace(flight: SnapshotFixture.snapshot(updated: now), now: now)
        XCTAssertNil(fresh.note(isStale: false))
    }

    // MARK: - Starting

    func testCanStartFourHoursBeforeDeparture() {
        let flight = SnapshotFixture.snapshot()
        func availability(_ hoursBefore: Double, isAllowed: Bool = true) -> LiveActivityPolicy.Availability {
            LiveActivityPolicy.availability(of: flight, at: departure.addingTimeInterval(-hoursBefore * hour), isAllowed: isAllowed)
        }
        XCTAssertEqual(availability(5), .tooEarly(from: departure.addingTimeInterval(-4 * hour)))
        XCTAssertEqual(availability(3.5), .ready)
        XCTAssertEqual(availability(-1), .ready, "in the air counts too")
        XCTAssertEqual(availability(3.5, isAllowed: false), .turnedOff)
        XCTAssertEqual(availability(5, isAllowed: false), .tooEarly(from: departure.addingTimeInterval(-4 * hour)))
        XCTAssertEqual(availability(-6), .over)
    }

    func testCancelledAndLandedFlightsCannotStart() {
        for phase in [FlightSnapshot.Phase.cancelled, .diverted, .landed] {
            XCTAssertEqual(LiveActivityPolicy.availability(of: SnapshotFixture.snapshot(phase: phase),
                                                           at: departure.addingTimeInterval(-hour), isAllowed: true), .over)
        }
    }

    func testMessagesExplainTheLimits() {
        func message(hours: Double, hoursBefore: Double) -> String? {
            let flight = SnapshotFixture.snapshot(hours: hours)
            let now = departure.addingTimeInterval(-hoursBefore * hour)
            let availability = LiveActivityPolicy.availability(of: flight, at: now, isAllowed: true)
            return SnapshotFixture.plain(LiveActivityPolicy.message(for: availability, flight: flight, at: now))
        }
        XCTAssertEqual(message(hours: 5.5, hoursBefore: 5),
                       "You can start this 4 hours before departure, today at 11:00 AM SFO time.")
        XCTAssertEqual(message(hours: 5.5, hoursBefore: 1), "Times update when you open Flight Dash.")
        // Eight hours from here ends an hour and a half before landing.
        XCTAssertEqual(message(hours: 5.5, hoursBefore: 4),
                       "iPhone ends this after 8 hours. Start it after 12:30 PM SFO time and it lasts until you land.")
        XCTAssertEqual(message(hours: 14, hoursBefore: 1),
                       "iPhone ends this after 8 hours, before you land. To see the landing too, start it again 6 hr into the flight.")
    }

    func testRunningMessageAdmitsWhenItWillStopEarly() {
        let flight = SnapshotFixture.snapshot()
        XCTAssertEqual(LiveActivityPolicy.runningMessage(for: flight, started: departure.addingTimeInterval(-hour)),
                       "Times update when you open Flight Dash.")
        XCTAssertTrue(LiveActivityPolicy.runningMessage(for: flight, started: departure.addingTimeInterval(-4 * hour))
            .contains("about 1 hr 30 min before you land"))
    }

    // MARK: - Keeping it right

    private func step(_ flight: FlightSnapshot?, was old: FlightSnapshot, writtenAt written: Date, at now: Date) -> LiveActivityPolicy.Step {
        LiveActivityPolicy.step(for: flight, showing: FlightActivityAttributes(old, started: written),
                                state: .init(old, at: written), at: now)
    }

    func testDeletedFlightLeavesAtOnce() {
        XCTAssertEqual(step(nil, was: SnapshotFixture.snapshot(), writtenAt: departure, at: departure), .removeNow)
    }

    func testCancelledFlightGetsALastWord() {
        let old = SnapshotFixture.snapshot()
        var cancelled = old
        cancelled.phase = .cancelled
        let now = departure.addingTimeInterval(-hour)
        XCTAssertEqual(step(cancelled, was: old, writtenAt: now, at: now), .finish(removeAt: now.addingTimeInterval(30 * 60)))
    }

    func testLandedFlightLeavesHalfAnHourLater() {
        let old = SnapshotFixture.snapshot(phase: .inAir)
        var landed = old
        landed.phase = .landed
        XCTAssertEqual(step(landed, was: old, writtenAt: departure, at: old.arrival.addingTimeInterval(60)),
                       .finish(removeAt: old.arrival.addingTimeInterval(30 * 60)))
        // Never confirmed, but half an hour past its time.
        XCTAssertEqual(step(old, was: old, writtenAt: departure, at: old.arrival.addingTimeInterval(31 * 60)), .removeNow)
    }

    func testAFlightMovedToAnotherDayLeaves() {
        let old = SnapshotFixture.snapshot()
        let now = departure.addingTimeInterval(-hour)
        var moved = old
        moved.departure = old.departure.addingTimeInterval(24 * hour)
        moved.arrival = old.arrival.addingTimeInterval(24 * hour)
        XCTAssertEqual(step(moved, was: old, writtenAt: now, at: now), .removeNow)
        // A long delay is still today's flight.
        moved.departure = old.departure.addingTimeInterval(9 * hour)
        moved.arrival = old.arrival.addingTimeInterval(9 * hour)
        XCTAssertEqual(step(moved, was: old, writtenAt: now, at: now), .update)
    }

    func testOnlyRealChangesAreSent() {
        let now = departure.addingTimeInterval(-2 * hour)
        let old = SnapshotFixture.snapshot(updated: now)
        XCTAssertEqual(step(old, was: old, writtenAt: now, at: now.addingTimeInterval(60)), .leave)

        var checked = old
        checked.updated = now.addingTimeInterval(2 * 60)
        XCTAssertEqual(step(checked, was: old, writtenAt: now, at: checked.updated), .leave)
        checked.updated = now.addingTimeInterval(6 * 60)
        XCTAssertEqual(step(checked, was: old, writtenAt: now, at: checked.updated), .update, "pushes the stale date on")

        var moved = old
        moved.gate = "C12"
        XCTAssertEqual(step(moved, was: old, writtenAt: now, at: now.addingTimeInterval(60)), .update)
    }

    func testWordsAreChosenAgainWhenTheFlightMovesOn() {
        let flight = SnapshotFixture.snapshot(timesFrom: .ticket)
        let written = departure.addingTimeInterval(-hour)
        XCTAssertEqual(step(flight, was: flight, writtenAt: written, at: departure.addingTimeInterval(-30 * 60)), .update,
                       "boarding has started since")
    }

    func testAnEditedRouteNeedsANewActivity() {
        let old = SnapshotFixture.snapshot()
        var edited = old
        edited.destination = "EWR"
        let now = departure.addingTimeInterval(-hour)
        XCTAssertEqual(step(edited, was: old, writtenAt: now, at: now), .replace)
    }
}
