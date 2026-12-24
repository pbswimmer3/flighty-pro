import Foundation

/// A flight someone follows live. Asks the service when it is time to, and
/// goes by the aircraft's own signal whenever that gets no answer.
struct LiveProvider: FlightDataProvider {
    let live: LiveStore
    /// The person asked for it, by pulling down.
    var isAsked = false
    var phone: FlightDataProvider = OnDeviceProvider()

    func searchFlights(number: String, date: Date) async throws -> [Flight] {
        try await LiveSearchProvider(live: live, phone: phone).searchFlights(number: number, date: date)
    }

    func refresh(flight: Flight) async throws -> Flight {
        if await live.isDue(flight, isAsked: isAsked) {
            if let updated = try? await live.latest(for: flight) { return updated }
        } else if await live.hasFreshNews(of: flight.id) {
            throw FlightDataError.notFound
        }
        return try await phone.refresh(flight: flight)
    }
}

/// Search with the service behind the phone's own timetable: a number the
/// timetable has never leaves the phone.
struct LiveSearchProvider: FlightDataProvider {
    let live: LiveStore
    var phone: FlightDataProvider = OnDeviceProvider()
    var now: () -> Date = { .now }

    func searchFlights(number: String, date: Date) async throws -> [Flight] {
        do {
            return try await phone.searchFlights(number: number, date: date)
        } catch FlightDataError.notInTimetable {
            do { return try await search(number, on: date) }
            catch LiveError.notFound { throw FlightDataError.notFound }
            catch LiveError.outOfReach { throw FlightDataError.notInTimetable }
            // What the phone said stands, but the service may still know it.
            catch { throw FlightDataError.notLookedUp }
        }
    }

    private func search(_ number: String, on date: Date) async throws -> [Flight] {
        guard var designator = FlightDesignator(number) else { throw LiveError.notFound }
        // "BAW117" is on some tickets; the service goes by "BA117".
        if let airline = AirlineDirectory.airline(icao: designator.airlineCode)?.iata { designator.airlineCode = airline }
        let calendar = FlightDraft.phoneCalendar
        let day = calendar.dateComponents([.year, .month, .day], from: date)
        let ahead = calendar.dateComponents([.day], from: calendar.startOfDay(for: now()), to: calendar.startOfDay(for: date)).day ?? 0
        guard ahead > LiveService.reachDays else { return try await live.search(designator, on: day) }

        // Too far ahead for anyone to have a record. The times it keeps this
        // week, marked as such, until the real ones can be had.
        for offset in 1...LiveService.reachDays {
            guard let near = calendar.date(byAdding: .day, value: offset, to: now()) else { continue }
            let reference = calendar.dateComponents([.year, .month, .day], from: near)
            do {
                let found = try await live.search(designator, on: reference)
                return found.compactMap { ScheduleProjection.project($0, from: reference, onto: day) }
            } catch LiveError.notFound { continue }
        }
        throw LiveError.notFound
    }

    /// The real schedule for a flight that was added with another week's.
    func refresh(flight: Flight) async throws -> Flight {
        guard let designator = FlightDesignator(flight.airlineCode + flight.flightNumber) else { throw FlightDataError.notFound }
        let day = flight.originCalendar.dateComponents([.year, .month, .day], from: flight.scheduledDeparture)
        guard let found = try await live.search(designator, on: day).nearest(to: flight) else { throw FlightDataError.notFound }
        return found.keepingOwnDetails(of: flight)
    }
}

extension [Flight] {
    /// A number can fly several legs a day, and an answer can hold last
    /// night's flight next to tonight's.
    func nearest(to flight: Flight) -> Flight? {
        filter { $0.originIATA == flight.originIATA && $0.destinationIATA == flight.destinationIATA }
            .min { abs($0.scheduledDeparture.timeIntervalSince(flight.scheduledDeparture))
                < abs($1.scheduledDeparture.timeIntervalSince(flight.scheduledDeparture)) }
    }
}

extension Flight {
    /// An answer from outside is a whole new flight. What only the person or
    /// the app's own records know is carried over.
    func keepingOwnDetails(of old: Flight) -> Flight {
        var updated = self
        updated.id = old.id
        updated.seat = old.seat
        updated.note = old.note
        updated.operatedBy = operatedBy ?? old.operatedBy
        updated.callSign = callSign ?? old.callSign
        return updated
    }
}
