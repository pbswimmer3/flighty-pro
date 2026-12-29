import Foundation

/// Real flights with no account, no key and no server.
///
/// Finding a flight uses the timetable that ships in the app. Following one
/// uses the position its aircraft broadcasts. Between them they answer "when
/// does it usually leave", "has it pushed back", "when will it land" and "has
/// it landed". They can't answer "which gate" or "has it been cancelled", and
/// the screens that use this say so.
struct OnDeviceProvider: FlightDataProvider {
    var history: OnTimeHistory = .shared
    /// Injected so the rules below can be tested without a network.
    var report: (String) async throws -> TrafficReport? = { try await AdsbService.shared.report(callSign: $0) }
    var now: () -> Date = { .now }

    /// The usual times for this number, placed on the chosen day. They are
    /// marked `.timetable`, which every screen shows as "usual times": the
    /// table says when this flight normally runs, not that it runs that day.
    func searchFlights(number: String, date: Date) async throws -> [Flight] {
        guard let designator = FlightDesignator(number) else { throw FlightDataError.notFound }
        let code = AirlineDirectory.airline(icao: designator.airlineCode)?.iata ?? designator.airlineCode
        let usual = history.flights(airline: code, number: designator.number)

        // The picker hands over an instant; what the user chose is a day.
        let day = FlightDraft.phoneCalendar.dateComponents([.year, .month, .day, .weekday], from: date)
        let onThisWeekday = usual.filter { leg in day.weekday.map(leg.weekdays.contains) ?? true }
        let flights = (onThisWeekday.isEmpty ? usual : onThisWeekday).compactMap { Self.flight($0, on: day) }
        guard !flights.isEmpty else { throw FlightDataError.notInTimetable }
        return flights
    }

    /// Said next to a search result on a day this leg isn't known to fly. The
    /// timetable may have changed, so the flight is still offered.
    static func weekdayNote(for flight: Flight, history: OnTimeHistory = .shared) -> String? {
        let legs = history.flights(airline: flight.airlineCode, number: flight.flightNumber)
            .filter { $0.origin == flight.originIATA && $0.destination == flight.destinationIATA }
        let weekday = flight.departureWeekday
        guard flight.source == .timetable, !legs.isEmpty, !legs.contains(where: { $0.weekdays.contains(weekday) }) else { return nil }
        return "In the records, \(flight.displayNumber) doesn't fly on a \(Calendar.current.weekdaySymbols[weekday - 1]). Check the date on your ticket."
    }

    static func flight(_ usual: UsualFlight, on day: DateComponents) -> Flight? {
        FlightDraft(airlineCode: usual.airlineCode, flightNumber: usual.number,
                    originIATA: usual.origin, destinationIATA: usual.destination,
                    day: DateComponents(year: day.year, month: day.month, day: day.day),
                    departure: .init(minutesAfterMidnight: usual.departureMinutes),
                    arrival: usual.arrivalClock(on: day),
                    operatedBy: usual.operatedBy, source: .timetable).flight()
    }

    /// Ask where the aircraft is, and only when an answer could mean something:
    /// the anonymous feed allows 500 requests a day.
    func refresh(flight: Flight) async throws -> Flight {
        let now = now()
        guard Self.isWorthAsking(about: flight, at: now) else { throw FlightDataError.notFound }
        for callSign in Self.callSigns(for: flight) {
            guard let report = try await report(callSign) else { continue }
            guard var updated = LiveStatusEstimator.apply(report, to: flight, at: now) else { continue }
            updated.callSign = callSign
            return updated
        }
        throw FlightDataError.notFound
    }

    static func isWorthAsking(about flight: Flight, at now: Date) -> Bool {
        guard flight.phase != .cancelled, flight.phase != .diverted, !flight.phase.isComplete else { return false }
        return now >= flight.bestDeparture.addingTimeInterval(LiveStatusEstimator.Limits.earliestDeparture)
            && now <= flight.bestArrival.addingTimeInterval(3 * 3600)
    }

    /// Who the aircraft might say it is. A regional partner flies "DL 4012" as
    /// "SKW4012", so the operator's name goes first when it's known.
    static func callSigns(for flight: Flight) -> [String] {
        let candidates = [
            flight.callSign,
            flight.operatedBy.flatMap { AirlineDirectory.callsign(airlineCode: $0, number: flight.flightNumber) },
            AirlineDirectory.callsign(airlineCode: flight.airlineCode, number: flight.flightNumber),
        ].compactMap { $0?.trimmingCharacters(in: .whitespaces).uppercased() }.filter { !$0.isEmpty }
        return candidates.reduce(into: []) { if !$0.contains($1) { $0.append($1) } }
    }
}

/// Sample flights move with the clock and never touch the network.
struct SampleProvider: FlightDataProvider {
    func searchFlights(number: String, date: Date) async throws -> [Flight] { throw FlightDataError.notFound }

    func refresh(flight: Flight) async throws -> Flight {
        var updated = flight
        updated.phase = flight.effectivePhase
        updated.lastUpdated = .now
        return updated
    }
}
