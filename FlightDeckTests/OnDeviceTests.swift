import XCTest
@testable import FlightDeck

/// Finding and following flights with nothing but the app itself.
final class OnDeviceTests: XCTestCase {
    private func flight(operatedBy: String? = nil) throws -> Flight {
        try XCTUnwrap(FlightDraft(
            airlineCode: "DL", flightNumber: "4012", originIATA: "SFO", destinationIATA: "JFK",
            day: DateComponents(year: 2026, month: 12, day: 28),
            departure: .init(hour: 8, minute: 15), arrival: .init(hour: 16, minute: 45), operatedBy: operatedBy).flight())
    }

    func testPartnerFlightsAreAskedForByTheOperatorsName() throws {
        XCTAssertEqual(OnDeviceProvider.callSigns(for: try flight()), ["DAL4012"])
        XCTAssertEqual(OnDeviceProvider.callSigns(for: try flight(operatedBy: "OO")), ["SKW4012", "DAL4012"])
    }

    func testAsksOnlyAroundTheFlight() throws {
        let flight = try flight()
        XCTAssertFalse(OnDeviceProvider.isWorthAsking(about: flight, at: flight.scheduledDeparture.addingTimeInterval(-24 * 3600)))
        XCTAssertTrue(OnDeviceProvider.isWorthAsking(about: flight, at: flight.scheduledDeparture.addingTimeInterval(1800)))
        XCTAssertFalse(OnDeviceProvider.isWorthAsking(about: flight, at: flight.scheduledArrival.addingTimeInterval(6 * 3600)))
        var landed = flight
        landed.phase = .arrived
        XCTAssertFalse(OnDeviceProvider.isWorthAsking(about: landed, at: flight.scheduledDeparture.addingTimeInterval(1800)))
    }

    func testNoRequestIsMadeWhenTheAnswerCouldNotMatter() async throws {
        let flight = try flight()
        let provider = OnDeviceProvider(report: { _ in XCTFail("asked anyway"); return nil },
                                        now: { flight.scheduledDeparture.addingTimeInterval(-3 * 86_400) })
        do { _ = try await provider.refresh(flight: flight); XCTFail("should have thrown") } catch {}
    }

    func testAnUnlistedFlightSaysSoInsteadOfInventingOne() async {
        do {
            _ = try await OnDeviceProvider().searchFlights(number: "BA117", date: .now)
            XCTFail("BA 117 isn't a US domestic flight")
        } catch { XCTAssertEqual(error as? FlightDataError, .notInTimetable) }
    }

    /// The records are from October. Arizona and Hawaii don't change their
    /// clocks, so there the arrival clock differs in winter; the time in the
    /// air doesn't.
    func testClockChangesDoNotStretchAFlight() throws {
        func leg(_ from: String, _ to: String, _ leaves: Int, _ lands: Int) -> UsualFlight {
            UsualFlight(airlineCode: "AA", number: "1541", operatedBy: nil, origin: from, destination: to,
                        departureMinutes: leaves, arrivalMinutes: lands, weekdays: [1, 2, 3, 4, 5, 6, 7],
                        lastSeen: .init(year: 2026, month: 10), record: .init())
        }
        for (leg, minutes) in [(leg("LAS", "PHX", 1006, 1084), 78.0), (leg("PHX", "LAX", 600, 685), 85),
                               (leg("LAX", "HNL", 540, 718), 358), (leg("SFO", "JFK", 495, 1005), 330)] {
            for day in [DateComponents(year: 2026, month: 10, day: 20), DateComponents(year: 2026, month: 12, day: 23)] {
                let flight = try XCTUnwrap(OnDeviceProvider.flight(leg, on: day))
                XCTAssertEqual(flight.duration / 60, minutes, "\(leg.id) \(day)")
                XCTAssertEqual(FlightDraft(editing: flight).departure, .init(minutesAfterMidnight: leg.departureMinutes))
            }
        }
    }

    func testADayItDoesNotFlyIsSaid() async throws {
        let history = OnTimeHistory.shared
        // Any current leg that takes a weekday off will do.
        let leg = try XCTUnwrap(history.flights(from: "LAX", to: "SFO").first {
            history.flights(airline: $0.airlineCode, number: $0.number).count == 1 && $0.weekdays.count < 7
        })
        // Monday 28 December 2026 and the six days after it.
        for offset in 0..<7 {
            let day = try XCTUnwrap(FlightDraft.phoneCalendar.date(from: DateComponents(year: 2026, month: 12, day: 28 + offset, hour: 12)))
            let found = try await OnDeviceProvider().searchFlights(number: leg.airlineCode + leg.number, date: day)
            let flies = leg.weekdays.contains((1 + offset) % 7 + 1)
            XCTAssertEqual(OnDeviceProvider.weekdayNote(for: try XCTUnwrap(found.first)) == nil, flies, "day \(offset)")
        }
    }

    func testTheTimetableNamesItsAirlines() {
        XCTAssertTrue(OnTimeHistory.airlineNames.contains("Delta"))
        XCTAssertFalse(OnTimeHistory.airlineNames.contains("Air"))
    }

    // MARK: - Airlines and callsigns

    func testAirlineCodes() {
        XCTAssertEqual(AirlineDirectory.airline(iata: "b6")?.icao, "JBU")
        XCTAssertEqual(AirlineDirectory.airline(icao: "BAW")?.iata, "BA")
        XCTAssertNil(AirlineDirectory.airline(iata: "??"))
        XCTAssertEqual(AirlineDirectory.callsign(airlineCode: "WN", number: "972"), "SWA972")
    }

    func testCallsignsFromWhateverIsTyped() {
        XCTAssertEqual(FlightRouteService.callsign(from: "BA 117"), "BAW117")
        XCTAssertEqual(FlightRouteService.callsign(from: "baw117"), "BAW117")
        XCTAssertNil(FlightRouteService.callsign(from: "N512DA"))
        XCTAssertNil(FlightRouteService.callsign(from: ""))
    }

    func testOutAndBackIsNotASingleLeg() throws {
        let stops = ["LAX", "MCO", "LAX"].map { FlightRouteService.Airport(iata: $0) }
        let route = try XCTUnwrap(FlightRouteService.Route(callsignICAO: "DAL482", airports: stops))
        XCTAssertFalse(route.isSingleLeg)
        XCTAssertEqual(route.arrow, "LAX → MCO → LAX")
        XCTAssertEqual(route.displayNumber, "DL 482")
        XCTAssertNil(FlightRouteService.Route(callsignICAO: "DAL482", airports: [stops[0]]))
    }

    // MARK: - Forecast

    func testForecastUsesTheRecordAndNamesIt() throws {
        let flight = try flight()
        let before = flight.scheduledDeparture.addingTimeInterval(-86_400)
        func odds(late: Double) throws -> ArrivalForecast {
            let profile = DelayProfile(bins: [0, 300 - late, 0, late / 2, late / 2], cancelled: 3)
            return try XCTUnwrap(ArrivalForecaster.forecast(for: flight, history: [], record: (profile, .flight(count: 300)), now: before))
        }
        let good = try odds(late: 30), bad = try odds(late: 150)
        XCTAssertLessThan(good.probability, 0.15)
        XCTAssertGreaterThan(bad.probability, 0.4)
        XCTAssertGreaterThan(bad.lateArrival, good.lateArrival)
        XCTAssertGreaterThan(good.confidence, .none)
        // 90% of these flights land within 15 minutes of early: the window has
        // to be narrow, not the width of the worst flight on record.
        XCTAssertLessThan(good.lateArrival.timeIntervalSince(good.earlyArrival), 90 * 60)
        XCTAssertGreaterThan(good.lateArrival, good.earlyArrival)
        XCTAssertEqual(try XCTUnwrap(good.cancellationRate), 3.0 / 303, accuracy: 0.0001)
    }

    // MARK: - Odds and backups

    func testRankingPutsTheMostReliableFirst() {
        func entry(_ number: String, late: Double, at minutes: Int) -> RouteComparison.Entry {
            let record = DelayProfile(bins: [0, 100 - late, 0, late])
            return .init(flight: usual(number, at: minutes, record: record), odds: record)
        }
        let ranked = RouteComparison.ranked([entry("1", late: 30, at: 600), entry("2", late: 10, at: 900), entry("3", late: 10, at: 480)])
        XCTAssertEqual(ranked.map(\.flight.number), ["3", "2", "1"])
    }

    func testBackupsLeaveLaterOnTheSameDay() throws {
        // Monday 28 December 2026, 8:15.
        let flight = try flight()
        let options = [usual("1", at: 420), usual("2", at: 700), usual("3", at: 800, weekdays: [3]), usual("4012", at: 900)]
        XCTAssertEqual(BackupFlightsCard.backups(for: flight, in: options).map(\.number), ["2"])
    }

    func testBackupsThatHaveLeftDropOut() throws {
        // Its own time was 8:15; 9:00 and 11:40 follow. It is still at the gate at 10:15.
        let flight = try flight()
        let options = [usual("5", at: 540), usual("2", at: 700)]
        func left(after hours: Double) -> [String] {
            BackupFlightsCard.stillAhead(options, for: flight, at: flight.scheduledDeparture.addingTimeInterval(hours * 3600)).map(\.number)
        }
        XCTAssertEqual(left(after: -24), ["5", "2"])
        XCTAssertEqual(left(after: 0), ["5", "2"])
        XCTAssertEqual(left(after: 2), ["2"])
        XCTAssertEqual(left(after: 24), [])
    }

    private func usual(_ number: String, at minutes: Int, weekdays: Set<Int> = [2], record: DelayProfile = .init()) -> UsualFlight {
        UsualFlight(airlineCode: "DL", number: number, operatedBy: nil, origin: "SFO", destination: "JFK",
                    departureMinutes: minutes, arrivalMinutes: minutes + 510, weekdays: weekdays,
                    lastSeen: .init(year: 2026, month: 10), record: record)
    }
}
