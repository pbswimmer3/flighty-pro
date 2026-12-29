import XCTest
@testable import FlightDeck

/// Checks against the bundled database. They ask for things that stay true when
/// the data is refreshed, not for particular numbers.
final class OnTimeHistoryTests: XCTestCase {

    private func bundled() throws -> OnTimeHistory {
        let history = OnTimeHistory.shared
        XCTAssertFalse(history.coverage.isEmpty, "ontime.sqlite is not in the app bundle")
        return history
    }

    // MARK: - Lookups

    func testBusyRouteListsFlightsInDepartureOrder() throws {
        let flights = try bundled().flights(from: "atl", to: "LGA")
        XCTAssertGreaterThan(flights.count, 5)
        XCTAssertEqual(flights.map(\.departureMinutes), flights.map(\.departureMinutes).sorted())
        XCTAssertTrue(flights.contains { $0.airlineCode == "DL" })
        XCTAssertEqual(Set(flights.map(\.id)).count, flights.count)
        for flight in flights {
            XCTAssertEqual(flight.origin, "ATL")
            XCTAssertEqual(flight.destination, "LGA")
            XCTAssertTrue((0..<1440).contains(flight.departureMinutes))
            XCTAssertTrue((0..<1440).contains(flight.arrivalMinutes))
            XCTAssertFalse(flight.weekdays.isEmpty)
            XCTAssertTrue(flight.weekdays.isSubset(of: Set(1...7)))
            XCTAssertTrue((1...12).contains(flight.lastSeen.month))
            XCTAssertGreaterThanOrEqual(flight.record.arrived + flight.record.diverted, 8)
            XCTAssertNotEqual(flight.operatedBy, flight.airlineCode)
        }
    }

    func testFlightNumberFindsTheSameLeg() throws {
        let history = try bundled()
        let known = try XCTUnwrap(history.flights(from: "ATL", to: "LGA").first)
        let legs = history.flights(airline: known.airlineCode.lowercased(), number: " \(known.number) ")
        XCTAssertTrue(legs.contains(known))
    }

    func testRegionalPartnerFlightsAreListedUnderTheAirlineOnTheTicket() throws {
        let flights = try bundled().flights(from: "ORD", to: "MSN")
        XCTAssertTrue(flights.contains { $0.airlineCode == "UA" && $0.operatedBy != nil })
    }

    func testLegsOfOneNumberFollowOnFromEachOther() throws {
        let history = try bundled()
        // Southwest numbers often make several stops; find one.
        var chained: [OnTimeHistory.UsualFlight] = []
        for first in history.flights(from: "DAL", to: "HOU") + history.flights(from: "HOU", to: "DAL") {
            let legs = history.flights(airline: first.airlineCode, number: first.number)
            if legs.count > 1, zip(legs, legs.dropFirst()).allSatisfy({ $0.destination == $1.origin }) {
                chained = legs
                break
            }
        }
        XCTAssertGreaterThan(chained.count, 1)
    }

    func testDestinations() throws {
        let destinations = try bundled().destinations(from: "atl")
        XCTAssertGreaterThan(destinations.count, 100)
        XCTAssertTrue(destinations.contains("LGA"))
        XCTAssertEqual(destinations, destinations.sorted())
    }

    func testCoverageNamesTwoMonths() throws {
        let coverage = try bundled().coverage
        XCTAssertNotNil(coverage.range(of: #"^[A-Z][a-z]{2} \d{4} to [A-Z][a-z]{2} \d{4}$"#,
                                       options: .regularExpression), coverage)
    }

    func testUnknownThingsComeBackEmpty() throws {
        let history = try bundled()
        XCTAssertTrue(history.flights(airline: "ZZ", number: "1").isEmpty)
        XCTAssertTrue(history.flights(airline: "DL", number: "abc").isEmpty)
        XCTAssertTrue(history.flights(from: "ZZZ", to: "LGA").isEmpty)
        XCTAssertTrue(history.destinations(from: "' OR 1=1 --").isEmpty)
        XCTAssertNil(history.profile(airline: "BA", number: "117", from: "LHR", to: "CDG",
                                     departureHour: 8, month: 6))
    }

    // MARK: - Odds

    func testProfileForAKnownFlightRestsOnThatFlight() throws {
        let history = try bundled()
        let flight = try XCTUnwrap(history.flights(from: "ATL", to: "LGA")
            .first { $0.record.total >= Double(OnTimeHistory.minimumEvidence) })
        let answer = try XCTUnwrap(history.profile(
            airline: flight.airlineCode, number: flight.number, from: "ATL", to: "LGA",
            departureHour: flight.departureMinutes / 60, month: 7))
        XCTAssertEqual(answer.basis, .flight(count: Int(flight.record.total)))
        XCTAssertEqual(answer.profile.total, flight.record.total + OnTimeHistory.flightStrength, accuracy: 1e-6)
        XCTAssertTrue((0.3...0.99).contains(answer.profile.chanceOnTime))
        XCTAssertTrue((0.0...0.2).contains(answer.profile.chanceCancelled))
    }

    func testProfileFallsBackOneLevelAtATime() throws {
        let history = try bundled()
        func basis(_ airline: String?, _ number: String?, _ from: String, _ to: String) -> OnTimeHistory.Basis? {
            history.profile(airline: airline, number: number, from: from, to: to,
                            departureHour: nil, month: nil)?.basis
        }
        guard case .some(.route) = basis(nil, nil, "ATL", "LGA") else { return XCTFail("expected route") }
        guard case .some(.route) = basis("DL", "999999", "ATL", "LGA") else { return XCTFail("expected route") }
        // Nobody flies from an airport to itself, so only the airport is left.
        guard case .some(.airport) = basis("DL", nil, "ATL", "ATL") else { return XCTFail("expected airport") }
        // Only the far end is known: nothing local to go on.
        XCTAssertEqual(basis(nil, nil, "ZZZ", "ATL"), .national)
    }

    func testAnHourWithNoDeparturesUsesTheWholeAirport() throws {
        let history = try bundled()
        let quiet = history.profile(airline: nil, number: nil, from: "MSN", to: "MSN",
                                    departureHour: 2, month: nil)
        let whole = history.profile(airline: nil, number: nil, from: "MSN", to: "MSN",
                                    departureHour: nil, month: nil)
        XCTAssertEqual(quiet?.profile, whole?.profile)
    }

    // MARK: - Damaged files

    func testMissingFileGivesNil() {
        XCTAssertNil(OnTimeHistory(url: temporaryFile("nothing-here.sqlite")))
    }

    func testFileThatIsNotADatabaseGivesNil() throws {
        let url = temporaryFile("junk.sqlite")
        try Data(repeating: 0x5A, count: 20_000).write(to: url)
        XCTAssertNil(OnTimeHistory(url: url))
        try Data().write(to: url)
        XCTAssertNil(OnTimeHistory(url: url))
    }

    func testTruncatedAndScribbledCopiesDoNotCrash() throws {
        let source = try XCTUnwrap(Bundle.main.url(forResource: "ontime", withExtension: "sqlite"))
        let good = try Data(contentsOf: source)
        var scribbled = good
        for start in stride(from: 8192, to: scribbled.count - 600, by: 12_288) {
            scribbled.replaceSubrange(start..<start + 600, with: repeatElement(UInt8(0xFF), count: 600))
        }
        for (name, data) in [("cut.sqlite", Data(good.prefix(good.count / 3))), ("scribbled.sqlite", scribbled)] {
            let url = temporaryFile(name)
            try data.write(to: url)
            guard let damaged = OnTimeHistory(url: url) else { continue }
            _ = damaged.coverage
            _ = damaged.flights(airline: "DL", number: "100")
            _ = damaged.flights(from: "ATL", to: "LGA")
            _ = damaged.destinations(from: "ATL")
            _ = damaged.profile(airline: "DL", number: "100", from: "ATL", to: "LGA",
                                departureHour: 9, month: 3)
        }
    }

    func testAPathWithSpacesAndSymbolsOpens() throws {
        let source = try XCTUnwrap(Bundle.main.url(forResource: "ontime", withExtension: "sqlite"))
        let url = temporaryFile("a b ?#%.sqlite")
        try FileManager.default.copyItem(at: source, to: url)
        XCTAssertFalse(try XCTUnwrap(OnTimeHistory(url: url)).coverage.isEmpty)
    }

    private func temporaryFile(_ name: String) -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        return folder.appendingPathComponent(name)
    }

    func testFlightsThatStoppedAreNotOffered() throws {
        let flights = try bundled().flights(from: "ORD", to: "BOS")
        XCTAssertFalse(flights.isEmpty)
        XCTAssertEqual(Set(flights.map(\.lastSeen)).count, 1)
    }
}
