import XCTest
@testable import FlightDeck

final class FlightLogCSVTests: XCTestCase {
    private let now = ISO8601DateFormatter().date(from: "2026-12-21T20:00:00Z")!

    private func flight() throws -> Flight {
        var flight = try XCTUnwrap(FlightDraft(
            airlineCode: "UA", flightNumber: "123", originIATA: "SFO", destinationIATA: "JFK",
            day: DateComponents(year: 2026, month: 3, day: 2),
            departure: .init(hour: 22, minute: 0), arrival: .init(hour: 6, minute: 30), seat: "12A").flight())
        flight.actualArrival = flight.scheduledArrival.addingTimeInterval(1260)
        flight.actualDeparture = flight.scheduledDeparture.addingTimeInterval(300)
        flight.phase = .arrived
        flight.note = "Said \"hello\", then slept;\nwoke up"
        return flight
    }

    func testExportComesBackTheSame() throws {
        let original = try flight()
        let result = try FlightLogCSV.read(FlightLogCSV.export([original]), now: now)
        XCTAssertEqual(result.unreadable, 0)
        let copy = try XCTUnwrap(result.flights.first)
        XCTAssertEqual(copy.displayNumber, "UA 123")
        XCTAssertEqual(copy.scheduledDeparture, original.scheduledDeparture)
        XCTAssertEqual(copy.scheduledArrival, original.scheduledArrival)
        XCTAssertEqual(copy.actualDeparture, original.actualDeparture)
        XCTAssertEqual(copy.actualArrival, original.actualArrival)
        XCTAssertEqual(copy.seat, "12A")
        XCTAssertEqual(copy.note, original.note)
        XCTAssertEqual(copy.source, .importedLog)
    }

    func testUsualTimesAndThePartnerAirlineSurvive() throws {
        var original = try flight()
        original.source = .timetable
        original.operatedBy = "OO"
        let copy = try XCTUnwrap(FlightLogCSV.read(FlightLogCSV.export([original]), now: now).flights.first)
        XCTAssertTrue(copy.hasUsualTimes)
        XCTAssertEqual(copy.operatedBy, "OO")
        XCTAssertEqual(copy.callSign, "SKW123")
        XCTAssertFalse(try XCTUnwrap(FlightLogCSV.read(FlightLogCSV.export([flight()]), now: now).flights.first).hasUsualTimes)
    }

    /// When it really flew is worth keeping. How late that was, nobody said.
    func testRealTimesWithoutAScheduleAreNotADelay() throws {
        let text = """
        Date,Flight,From,To,Scheduled Departure,Scheduled Arrival,Actual Departure,Actual Arrival,Diverted To
        2024-02-03,UA1,SFO,JFK,,,23:50,08:15,
        2024-02-04,UA1,SFO,JFK,00:00,00:00,,,
        2024-02-05,UA1,SFO,JFK,08:00,16:30,,,PHL
        """
        let flights = try FlightLogCSV.read(text, now: now).flights
        XCTAssertEqual(flights.count, 3)
        XCTAssertEqual(flights[0].duration / 60, 325)
        for flight in flights.prefix(2) {
            XCTAssertEqual(flight.timesAreGuessed, true)
            XCTAssertFalse(flight.hasObservedArrival)
            XCTAssertEqual(flight.arrivalDelayMinutes, 0)
        }
        XCTAssertNil(flights[1].actualArrival)
        XCTAssertEqual(flights[2].phase, .diverted)
        let again = try FlightLogCSV.read(FlightLogCSV.export([flights[0]]), now: now).flights[0]
        XCTAssertEqual([again.actualDeparture, again.actualArrival], [flights[0].actualDeparture, flights[0].actualArrival])
        XCTAssertEqual(again.timesAreGuessed, true)
    }

    func testCancelledSurvivesAndSamplesStayBehind() throws {
        var cancelled = try flight()
        cancelled.phase = .cancelled
        var sample = try flight()
        sample.source = .sample
        let result = try FlightLogCSV.read(FlightLogCSV.export([cancelled, sample]), now: now)
        XCTAssertEqual(result.flights.map(\.phase), [.cancelled])
    }

    /// Codes in brackets, a separate date column, clock times with seconds.
    func testNamesWithCodesInBrackets() throws {
        let text = """
        Date,Flight number,From,To,Dep time,Arr time,Duration,Airline,Aircraft,Registration,Seat number
        2024-05-01,DL482,"Los Angeles / Los Angeles International (LAX/KLAX)","New York / John F. Kennedy (JFK/KJFK)",22:15:00,06:40:00,05:25:00,"Delta Air Lines (DL/DAL)",Airbus A321,N301DN,14C
        """
        let flight = try XCTUnwrap(FlightLogCSV.read(text, now: now).flights.first)
        XCTAssertEqual(flight.originIATA + flight.destinationIATA, "LAXJFK")
        XCTAssertEqual(flight.scheduledArrival.timeIntervalSince(flight.scheduledDeparture) / 60, 325, accuracy: 0.1)
        XCTAssertEqual(flight.seat, "14C")
        XCTAssertNil(flight.timesAreGuessed)
    }

    /// A three-letter airline code, a bare number and local timestamps.
    func testAirlineInItsOwnColumn() throws {
        let text = """
        Date,Airline,Flight,From,To,Canceled,Gate Departure (Scheduled),Gate Arrival (Scheduled),Gate Arrival (Actual)
        2025-08-01,BAW,117,LHR,JFK,false,2025-08-01T08:25,2025-08-01T11:20,2025-08-01T11:52
        """
        let flight = try XCTUnwrap(FlightLogCSV.read(text, now: now).flights.first)
        XCTAssertEqual(flight.displayNumber, "BA 117")
        XCTAssertEqual(flight.arrivalDelayMinutes, 32)
        XCTAssertEqual(flight.phase, .arrived)
    }

    func testDayWithoutTimesIsKeptOnlyForThePastAndMarked() throws {
        let text = "Date;Flight;From;To\n2019-06-10;AA100;JFK;LHR\n2027-06-10;AA100;JFK;LHR\n"
        let result = try FlightLogCSV.read(text, now: now)
        XCTAssertEqual(result.flights.count, 1)
        XCTAssertEqual(result.unreadable, 1)
        let flight = try XCTUnwrap(result.flights.first)
        XCTAssertEqual(flight.timesAreGuessed, true)
        XCTAssertFalse(flight.hasObservedArrival)
        XCTAssertTrue(FlightLogCSV.export([flight]).contains("2019-06-10,AA 100,American Airlines,JFK,LHR,,,"))
    }

    func testRowsThatCannotBePlacedAreCountedNotGuessed() throws {
        let text = """
        Date,Flight,From,To,Departure time,Arrival time
        2024-02-31,UA1,SFO,JFK,08:00,16:30
        03/04/2024,UA1,SFO,JFK,08:00,16:30
        2024-02-03,UA1,SFO,ZZZ,08:00,16:30
        2024-02-03,,SFO,JFK,08:00,16:30
        2024-02-03,UA1,SFO,JFK,08:00,16:30
        """
        let result = try FlightLogCSV.read(text, now: now)
        XCTAssertEqual(result.flights.count, 1)
        XCTAssertEqual(result.unreadable, 4)
    }

    func testOtherFilesAreRefused() {
        for text in ["", "hello", "Name,Amount\nCoffee,3"] {
            XCTAssertThrowsError(try FlightLogCSV.read(text, now: now), text)
        }
    }

    func testSummary() {
        let found = FlightLogCSV.Result(flights: Array(repeating: DemoFlightProvider.sampleFlights()[0], count: 3), unreadable: 1)
        XCTAssertEqual(LogbookFileMenu.summary(added: 1, of: found),
                       "Added 1 flight. 2 flights already in your logbook. 1 row left out: no flight number, airport or usable date.")
    }

    func testBareClocksAcrossTheDateLineAndMidnight() throws {
        let text = """
        Date,Flight,From,To,Departure time,Arrival time,Actual departure,Actual arrival
        2024-02-03,QF12,LAX,SYD,22:00,08:00,22:20,08:05
        2024-02-03,UA1,SFO,JFK,23:50,08:15,00:05,08:20
        """
        let flights = try FlightLogCSV.read(text, now: now).flights.sorted { $0.airlineCode < $1.airlineCode }
        XCTAssertEqual(flights.count, 2)
        XCTAssertEqual(flights[0].scheduledArrival.timeIntervalSince(flights[0].scheduledDeparture) / 3600, 15, accuracy: 0.01)
        XCTAssertEqual([flights[0].departureDelayMinutes, flights[0].arrivalDelayMinutes], [20, 5])
        XCTAssertEqual([flights[1].departureDelayMinutes, flights[1].arrivalDelayMinutes], [15, 5])
    }
}
