import XCTest
@testable import FlightDeck

/// Bringing flights in: passes, calendar files, pasted emails.
final class ImportTests: XCTestCase {
    private let now = ISO8601DateFormatter().date(from: "2026-12-21T20:00:00Z")!

    // MARK: - Wallet passes

    func testReadsAPassWhetherOrNotItIsCompressed() throws {
        for archive in [Self.storedPass, Self.deflatedPass] {
            let data = try XCTUnwrap(Data(base64Encoded: archive))
            let drafts = try FlightImporter.drafts(fromPass: data, now: now)
            XCTAssertEqual(drafts.count, 1)
            let draft = try XCTUnwrap(drafts.first)
            XCTAssertEqual(draft.airlineCode, "UA")
            XCTAssertEqual(draft.flightNumber, "123")
            XCTAssertEqual([draft.originIATA, draft.destinationIATA], ["SFO", "JFK"])
            XCTAssertEqual(draft.departure, .init(hour: 8, minute: 15))
            XCTAssertEqual(draft.arrival, .init(hour: 16, minute: 45))
            XCTAssertEqual(draft.gate, "F12")
            XCTAssertEqual(draft.day?.day, 28)
            XCTAssertTrue(draft.isComplete)
        }
    }

    func testDamagedArchivesAreRefusedNotCrashedOn() throws {
        let whole = try XCTUnwrap(Data(base64Encoded: Self.deflatedPass))
        XCTAssertNil(ZipReader.entry(named: "missing.json", in: whole))
        XCTAssertNil(ZipReader.entry(named: "pass.json", in: Data()))
        for length in stride(from: 0, to: whole.count - 1, by: 7) {
            XCTAssertNil(ZipReader.entry(named: "pass.json", in: whole.prefix(length)))
        }
        // Every byte wrong in turn: any answer is fine except a crash.
        for index in whole.indices {
            var damaged = whole
            damaged[index] ^= 0xFF
            _ = ZipReader.entry(named: "pass.json", in: damaged)
        }
        XCTAssertThrowsError(try FlightImporter.drafts(fromPass: Data("not a zip".utf8), now: now))
    }

    // MARK: - Calendar files

    func testCalendarEventTimesWinOverItsText() throws {
        let file = """
        BEGIN:VCALENDAR\r
        BEGIN:VEVENT\r
        SUMMARY:Flight to New York (UA 123)\r
        LOCATION:San Francisco SFO\r
        DESCRIPTION:UA 123 SFO to JFK\\nSeat 12A\\, window and a line that is long enough\r
          to be folded\r
        DTSTART:20261228T161500Z\r
        DTEND:20261228T214500Z\r
        END:VEVENT\r
        END:VCALENDAR\r
        """
        let drafts = try FlightImporter.drafts(fromCalendarFile: file, now: now)
        let draft = try XCTUnwrap(drafts.first)
        XCTAssertEqual(drafts.count, 1)
        XCTAssertEqual([draft.originIATA, draft.destinationIATA], ["SFO", "JFK"])
        XCTAssertEqual(draft.departure, .init(hour: 8, minute: 15))
        XCTAssertEqual(draft.arrival, .init(hour: 16, minute: 45))
    }

    func testCalendarWithoutFlightsFindsNothing() {
        let file = "BEGIN:VCALENDAR\nBEGIN:VEVENT\nSUMMARY:Dentist\nDTSTART:20261228T161500Z\nEND:VEVENT\nEND:VCALENDAR"
        XCTAssertThrowsError(try FlightImporter.drafts(fromCalendarFile: file, now: now))
    }

    func testTheSameFlightFromTwoCalendarsIsOne() {
        var bare = FlightDraft()
        bare.airlineCode = "UA"; bare.flightNumber = "123"
        bare.day = DateComponents(year: 2026, month: 12, day: 28)
        var full = bare
        full.originIATA = "SFO"; full.destinationIATA = "JFK"
        full.departure = .init(hour: 8, minute: 15); full.arrival = .init(hour: 16, minute: 45)
        XCTAssertEqual(FlightImporter.unique([bare, full]), [full])
        XCTAssertEqual(FlightImporter.unique([full, bare]), [full])
        var nextDay = full
        nextDay.day?.day = 29
        XCTAssertEqual(FlightImporter.unique([full, nextDay]).count, 2)
    }

    // MARK: - Pasted text

    func testReadsAConfirmationEmail() throws {
        let email = """
        Your trip is confirmed
        Confirmation: ABC123
        Monday, December 28, 2026
        Flight UA 123
        San Francisco (SFO) 8:15 AM
        New York (JFK) 4:45 PM
        Seat 12A
        """
        let found = ItineraryParser.flights(in: email, now: now)
        let flight = try XCTUnwrap(found.first)
        XCTAssertEqual(found.count, 1)
        XCTAssertEqual(flight.airlineCode + flight.flightNumber, "UA123")
        XCTAssertEqual(flight.originIATA, "SFO")
        XCTAssertEqual(flight.destinationIATA, "JFK")
        XCTAssertEqual(flight.day?.day, 28)
        XCTAssertEqual(flight.departure, .init(hour: 8, minute: 15))
        XCTAssertEqual(flight.arrival, .init(hour: 16, minute: 45))
    }

    func testOrdinaryTextHoldsNoFlights() {
        for text in ["Lunch at 12:30 PM on Monday", "Order 66 shipped, total $123.45", ""] {
            XCTAssertTrue(ItineraryParser.flights(in: text, now: now).isEmpty, text)
        }
    }

    /// USA is an airport code too: Concord, North Carolina.
    func testACountryIsNotAnAirport() {
        let text = "Flight UA 123, Dec 28, 2026. San Francisco, USA SFO 8:15 AM to New York, USA JFK 4:45 PM"
        XCTAssertEqual(legs(text), ["UA123 SFOJFK 2026-12-28 8:15 16:45"])
    }

    // MARK: - Pasted text with more than one flight

    /// The parts that go wrong when a detail is handed to the wrong flight.
    private func legs(_ text: String, now: Date? = nil) -> [String] {
        ItineraryParser.flights(in: text, now: now ?? self.now).map { flight in
            func clock(_ time: ItineraryParser.Candidate.Clock?) -> String { time.map { String(format: "%d:%02d", $0.hour, $0.minute) } ?? "-" }
            let day = flight.day.map { "\($0.year ?? 0)-\($0.month ?? 0)-\($0.day ?? 0)" } ?? "-"
            return "\(flight.airlineCode)\(flight.flightNumber) \(flight.originIATA ?? "-")\(flight.destinationIATA ?? "-") "
                + "\(day) \(clock(flight.departure)) \(clock(flight.arrival))"
        }
    }

    func testDetailsGoToTheirOwnFlightWhicheverSideTheyAreOn() {
        let out = "DL482 SFOJFK 2026-12-28 8:15 16:45", back = "DL90 JFKSFO 2027-1-5 18:00 21:30"
        // Date above, the rest below.
        XCTAssertEqual(legs("Mon 28 Dec\nDL 482 SFO to JFK 8:15 AM - 4:45 PM\nTue 5 Jan\nDL 90 JFK to SFO 6:00 PM - 9:30 PM"), [out, back])
        // Everything below.
        XCTAssertEqual(legs("DL 482 28 Dec SFO to JFK 8:15 AM - 4:45 PM\nDL 90 5 Jan JFK to SFO 6:00 PM - 9:30 PM"), [out, back])
        // Everything above.
        XCTAssertEqual(legs("28 Dec SFO - JFK 08:15 16:45 DL 482\n5 Jan JFK - SFO 18:00 21:30 DL 90"), [out, back])
        // A trip heading, then each flight.
        XCTAssertEqual(legs("Your trip SFO - JFK, 28 Dec to 5 Jan\nDL 482 Mon 28 Dec SFO to JFK 8:15 AM - 4:45 PM\nDL 90 Tue 5 Jan JFK to SFO 6:00 PM - 9:30 PM"), [out, back])
    }

    func testTwoFlightsUnderOneDate() {
        XCTAssertEqual(legs("Mon 28 Dec\nDL 482 SFO to JFK 8:15 AM - 4:45 PM\nDL 1 JFK to LHR 7:30 PM - 7:30 AM"),
                       ["DL482 SFOJFK 2026-12-28 8:15 16:45", "DL1 JFKLHR 2026-12-28 19:30 7:30"])
    }

    func testAFlightCanLandAtTheTimeItLeft() {
        XCTAssertEqual(legs("DL 7 28 Dec ATL BHM 9:05 AM 9:05 AM"), ["DL7 ATLBHM 2026-12-28 9:05 9:05"])
    }

    func testAirportsEitherSideOfTheNumber() {
        XCTAssertEqual(legs("28 Dec SFO UA 123 JFK 8:15 AM 4:45 PM"), ["UA123 SFOJFK 2026-12-28 8:15 16:45"])
    }

    func testWordsAfterATimeAreNotAMOrPM() {
        XCTAssertEqual(legs("UA 123 28 Dec departs 18:30 at SFO, arrives 12:45 at LHR"), ["UA123 SFOLHR 2026-12-28 18:30 12:45"])
        XCTAssertEqual(legs("UA 123 28 Dec SFO JFK departs 12:30 and arrives 21:10"), ["UA123 SFOJFK 2026-12-28 12:30 21:10"])
        XCTAssertEqual(legs("UA 123 28 Dec SFO JFK 8:15a 4:45p"), ["UA123 SFOJFK 2026-12-28 8:15 16:45"])
        XCTAssertEqual(legs("UA 123 28 Dec SFO JFK Boarding 7:25 AM, Departs 8:05 AM, Arrives 4:30 PM"), ["UA123 SFOJFK 2026-12-28 8:05 16:30"])
    }

    func testATimeBeforeADateIsNotPartOfIt() {
        XCTAssertEqual(legs("UA 123 SFO 7:15 Dec 28, 2026 JFK 15:45 Dec 28, 2026"), ["UA123 SFOJFK 2026-12-28 7:15 15:45"])
        XCTAssertEqual(legs("UA 123 SFO JFK 10:05 Dec 28 18:35"), ["UA123 SFOJFK 2026-12-28 10:05 18:35"])
    }

    func testBookingDatesAreNotFlightDates() {
        XCTAssertEqual(legs("28 Dec\nUA 123 SFO JFK 8:15 AM 4:45 PM\nBooked on 1 Dec 2026"), ["UA123 SFOJFK 2026-12-28 8:15 16:45"])
    }

    func testAircraftTypesAndWordsAreNotFlights() {
        XCTAssertEqual(legs("AA 100 Aircraft: Airbus A320 JFK to LAX Dec 28 8:15 AM 11:45 AM"), ["AA100 JFKLAX 2026-12-28 8:15 11:45"])
        XCTAssertEqual(legs("UA 123 SFO JFK BOEING B737 DEPARTS ON 28 DEC AT 10:05 ARRIVES AT 18:35"), ["UA123 SFOJFK 2026-12-28 10:05 18:35"])
        XCTAssertEqual(legs("Flight AT 201 JFK CMN 28 Dec 19:30 08:05"), ["AT201 JFKCMN 2026-12-28 19:30 8:05"])
        XCTAssertEqual(legs("AS 30 SEA JFK 28 Dec 8:15 AM 4:45 PM"), ["AS30 SEAJFK 2026-12-28 8:15 16:45"])
    }

    func testInJanuaryLastMonthWasLastYear() throws {
        let january = try XCTUnwrap(ISO8601DateFormatter().date(from: "2027-01-05T20:00:00Z"))
        XCTAssertEqual(legs("UA 123 SFO JFK Dec 28 8:15 AM 4:45 PM", now: january), ["UA123 SFOJFK 2026-12-28 8:15 16:45"])
        XCTAssertEqual(legs("UA 123 SFO JFK Feb 3 8:15 AM 4:45 PM", now: january), ["UA123 SFOJFK 2027-2-3 8:15 16:45"])
        XCTAssertEqual(legs("UA 123 SFO JFK Jan 9 8:15 AM 4:45 PM"), ["UA123 SFOJFK 2027-1-9 8:15 16:45"])
    }

    // MARK: - More calendar files

    private func event(_ lines: String) -> String { "BEGIN:VCALENDAR\nBEGIN:VEVENT\n\(lines)\nEND:VEVENT\nEND:VCALENDAR" }

    func testAnEventAboutAFlightIsNotTheFlight() throws {
        let file = event("SUMMARY:Pick up Mom\\, UA 123 from SFO at JFK\nDTSTART:20261229T010000Z\nDTEND:20261229T020000Z")
        let draft = try XCTUnwrap(try FlightImporter.drafts(fromCalendarFile: file, now: now).first)
        XCTAssertNil(draft.departure)
        XCTAssertFalse(draft.isComplete)
    }

    func testTimesWithAnUnknownZoneAreTheClockAtTheAirport() throws {
        for zone in ["", ";TZID=Somewhere Odd"] {
            let file = event("SUMMARY:UA 123 JFK to ORD\nDTSTART\(zone):20261228T080000\nDTEND\(zone):20261228T094500")
            let draft = try XCTUnwrap(try FlightImporter.drafts(fromCalendarFile: file, now: now).first)
            XCTAssertEqual(draft.departure, .init(hour: 8, minute: 0), zone)
            XCTAssertEqual(draft.arrival, .init(hour: 9, minute: 45), zone)
        }
    }

    func testOutlookZoneNamesAreUnderstood() throws {
        let file = event("SUMMARY:UA 123 JFK to LAX\nDTSTART;TZID=Eastern Standard Time:20261228T080000\nDTEND;TZID=Eastern Standard Time:20261228T141500")
        let draft = try XCTUnwrap(try FlightImporter.drafts(fromCalendarFile: file, now: now).first)
        XCTAssertEqual(draft.departure, .init(hour: 8, minute: 0))
        XCTAssertEqual(draft.arrival, .init(hour: 11, minute: 15))
    }

    func testAReminderDoesNotReplaceTheEventsText() throws {
        let file = event("SUMMARY:Trip\nDESCRIPTION:UA 123 SFO to JFK\nDTSTART:20261228T161500Z\nDTEND:20261228T214500Z\nBEGIN:VALARM\nDESCRIPTION:Reminder\nEND:VALARM")
        XCTAssertEqual(try FlightImporter.drafts(fromCalendarFile: file, now: now).first?.originIATA, "SFO")
    }

    // MARK: - Fixtures
    // An invented passenger, in a pass made for this test.

    private static let storedPass =
        "UEsDBBQAAAAAANB8lV1Dv6ajAgAAAAIAAAANAAAAbWFuaWZlc3QuanNvbnt9UEsDBBQAAAAAANB8lV1I53GhcQIAAHECAAAJAAAAcGFzcy5qc2"
        + "9ueyJmb3JtYXRWZXJzaW9uIjogMSwgImJhcmNvZGVzIjogW3siZm9ybWF0IjogIlBLQmFyY29kZUZvcm1hdEF6dGVjIiwgIm1lc3NhZ2UiOiAi"
        + "TTFET0UvSkFORSAgICAgICAgICAgIEVBQkMxMjMgU0ZPSkZLVUEgMDEyMyAzNjJZMDEyQTAwMzQgMTAwIn1dLCAic2VtYW50aWNzIjogeyJvcm"
        + "lnaW5hbERlcGFydHVyZURhdGUiOiAiMjAyNi0xMi0yOFQwODoxNS0wODowMCIsICJvcmlnaW5hbEFycml2YWxEYXRlIjogIjIwMjYtMTItMjhU"
        + "MTY6NDUtMDU6MDAiLCAiZGVwYXJ0dXJlR2F0ZSI6ICJGMTIiLCAiZGVwYXJ0dXJlVGVybWluYWwiOiAiMyJ9LCAicGFkZGluZyI6ICJ4eHh4eH"
        + "h4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4"
        + "eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eH"
        + "h4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4"
        + "eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHgifVBLAQIUAxQAAAAAANB8lV1Dv6ajAgAAAAIAAAANAAAAAA"
        + "AAAAAAAACAAQAAAABtYW5pZmVzdC5qc29uUEsBAhQDFAAAAAAA0HyVXUjncaFxAgAAcQIAAAkAAAAAAAAAAAAAAIABLQAAAHBhc3MuanNvblBL"
        + "BQYAAAAAAgACAHIAAADFAgAAAAA="

    private static let deflatedPass =
        "UEsDBBQAAAAIANB8lV1Dv6ajBAAAAAIAAAANAAAAbWFuaWZlc3QuanNvbquuBQBQSwMEFAAAAAgA0HyVXUjncaHfAAAAcQIAAAkAAABwYXNzLm"
        + "pzb27tTc1Kw0AQfpVlzgZ3N20ouW2bRGixFaxCEQ/bZA0LJimzaykNeXdnawqKFx/A7zDMfH/Tw1uHjfbPBp3tWkiZuGGw11h2lXF0vvSjg3Z4"
        + "WM2/lOJCqbM3JZC/Mc7p2gTLvcg2+e1SrXP2DbmaL4SM2WOxWRarJ8V4uOJE7mhRnMcTJjiH4ZXKnGl0620ZvvfQoa1tq98zc9DoP9Bk2l8eSS"
        + "6TSMhIzrZ8loppRJMqqOAaUYj2SMnfAZGkEwpMx0B17b4brYWQP/itwSY0Bi2GgaSDrirb1oE4/ePPgOETUEsBAhQDFAAAAAgA0HyVXUO/pqME"
        + "AAAAAgAAAA0AAAAAAAAAAAAAAIABAAAAAG1hbmlmZXN0Lmpzb25QSwECFAMUAAAACADQfJVdSOdxod8AAABxAgAACQAAAAAAAAAAAAAAgAEvAA"
        + "AAcGFzcy5qc29uUEsFBgAAAAACAAIAcgAAADUBAAAAAA=="
}
