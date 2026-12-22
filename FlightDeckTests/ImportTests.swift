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
