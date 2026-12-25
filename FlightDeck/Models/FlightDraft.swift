import Foundation

/// A flight as a ticket describes it: a day, and two clock times that are each
/// local to their own airport. Every way of adding a flight (typing it, a
/// boarding pass, a calendar event, the timetable) fills one of these in, so
/// the time-zone arithmetic exists once.
struct FlightDraft: Equatable {
    struct Clock: Hashable {
        var hour: Int
        var minute: Int

        init(hour: Int, minute: Int) { self.hour = hour; self.minute = minute }
        init(minutesAfterMidnight minutes: Int) {
            let wrapped = ((minutes % 1440) + 1440) % 1440
            self.init(hour: wrapped / 60, minute: wrapped % 60)
        }
        var minutesAfterMidnight: Int { hour * 60 + minute }
    }

    var airlineCode = ""
    var flightNumber = ""
    var originIATA = ""
    var destinationIATA = ""
    /// Local calendar day at the origin.
    var day: DateComponents?
    var departure: Clock?
    var arrival: Clock?
    var terminal = ""
    var gate = ""
    var seat = ""
    var operatedBy: String?
    var callSign: String?
    var airlineName: String?
    var source: FlightSource = .manual
    /// See `Flight.timesAreUsual`.
    var timesAreUsual = false

    var isComplete: Bool {
        !airlineCode.isEmpty && !flightNumber.isEmpty
            && originIATA.count == 3 && destinationIATA.count == 3 && originIATA != destinationIATA
            && day != nil && departure != nil && arrival != nil
    }

    /// The departure as an instant: the wall clock at the origin.
    var departureDate: Date? {
        guard let day, let departure else { return nil }
        return Self.calendar(at: originIATA).date(from: DateComponents(
            year: day.year, month: day.month, day: day.day, hour: departure.hour, minute: departure.minute))
    }

    /// The first instant after departure when the clock at the destination
    /// reads the arrival time. Overnight flights and date-line crossings fall
    /// out of this, with no "lands the next day?" switch to get wrong. It is
    /// only ambiguous for flights over 24 hours, and there are none.
    var arrivalDate: Date? {
        guard let arrival, let departureDate else { return nil }
        return Self.calendar(at: destinationIATA).nextDate(
            after: departureDate,
            matching: DateComponents(hour: arrival.hour, minute: arrival.minute, second: 0),
            matchingPolicy: .nextTime)
    }

    /// `nil` until everything a flight needs is filled in.
    func flight() -> Flight? {
        guard isComplete, let departureDate, let arrivalDate else { return nil }
        let code = airlineCode.uppercased()
        let airline = AirlineDirectory.airline(iata: code)
        // Some tickets print "DL 0482". The aircraft says "DAL482".
        let trimmed = String(flightNumber.drop { $0 == "0" })
        let number = trimmed.isEmpty ? flightNumber : trimmed
        var flight = Flight(
            airlineName: airline?.name ?? airlineName ?? code,
            airlineCode: code,
            flightNumber: number,
            callSign: callSign ?? AirlineDirectory.callsign(airlineCode: operatedBy ?? code, number: number),
            originIATA: originIATA.uppercased(),
            destinationIATA: destinationIATA.uppercased(),
            scheduledDeparture: departureDate,
            scheduledArrival: arrivalDate,
            departureTerminal: Self.cleaned(terminal),
            departureGate: Self.cleaned(gate),
            seat: Self.cleaned(seat))
        flight.source = source
        flight.operatedBy = operatedBy
        flight.timesAreUsual = timesAreUsual ? true : nil
        return flight
    }

    private static func cleaned(_ text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        return trimmed.isEmpty ? nil : trimmed
    }

    /// Picks days and times apart in the phone's time zone. Never
    /// `Calendar.current`: on a phone set to the Buddhist calendar the year
    /// 2026 is 2569, and a draft's years are the ones printed on tickets.
    static var phoneCalendar: Calendar { calendar(at: "") }

    /// An airport the app doesn't know falls back to the phone's own zone. The
    /// add screen says so when it happens.
    static func calendar(at iata: String) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = AirportDatabase.shared.airport(iata: iata)?.timeZone ?? .current
        return calendar
    }
}

extension FlightDraft {
    /// Start from a flight already in the list, to correct it.
    init(editing flight: Flight) {
        let origin = Self.calendar(at: flight.originIATA)
        let destination = Self.calendar(at: flight.destinationIATA)
        let leaves = origin.dateComponents([.year, .month, .day, .hour, .minute], from: flight.scheduledDeparture)
        let lands = destination.dateComponents([.hour, .minute], from: flight.scheduledArrival)
        self.init(airlineCode: flight.airlineCode, flightNumber: flight.flightNumber,
                  originIATA: flight.originIATA, destinationIATA: flight.destinationIATA,
                  day: DateComponents(year: leaves.year, month: leaves.month, day: leaves.day),
                  departure: Clock(hour: leaves.hour ?? 0, minute: leaves.minute ?? 0),
                  arrival: Clock(hour: lands.hour ?? 0, minute: lands.minute ?? 0),
                  terminal: flight.departureTerminal ?? "", gate: flight.departureGate ?? "",
                  seat: flight.seat ?? "", operatedBy: flight.operatedBy, callSign: flight.callSign,
                  airlineName: flight.airlineName, source: flight.source ?? .manual,
                  timesAreUsual: flight.timesAreUsual == true)
    }

    /// This draft after someone went over `offered`. What was known about the
    /// flight that was offered doesn't carry over to a different one.
    func corrected(from offered: FlightDraft) -> FlightDraft {
        var draft = self
        let isOtherNumber = airlineCode != offered.airlineCode || flightNumber != offered.flightNumber
        if isOtherNumber {
            // Or the app would go looking for the wrong aircraft.
            draft.callSign = nil
            draft.operatedBy = nil
            draft.airlineName = nil
        }
        // Times someone corrected are theirs, no longer the usual ones.
        if isOtherNumber || originIATA != offered.originIATA || destinationIATA != offered.destinationIATA
            || departure != offered.departure || arrival != offered.arrival {
            draft.timesAreUsual = false
            if draft.source == .timetable { draft.source = .manual }
        }
        return draft
    }

    /// Carry this draft's details onto an existing flight. Anything already
    /// observed about a flight whose schedule just changed no longer applies.
    func applied(to flight: Flight) -> Flight? {
        guard let fresh = self.flight() else { return nil }
        var updated = flight
        let sameFlight = fresh.airlineCode == flight.airlineCode && fresh.flightNumber == flight.flightNumber
            && fresh.originIATA == flight.originIATA && fresh.destinationIATA == flight.destinationIATA
        let sameTimes = fresh.scheduledDeparture == flight.scheduledDeparture
            && fresh.scheduledArrival == flight.scheduledArrival
        if !sameFlight {
            updated.airlineCode = fresh.airlineCode
            updated.airlineName = AirlineDirectory.airline(iata: fresh.airlineCode)?.name ?? fresh.airlineCode
            updated.flightNumber = fresh.flightNumber
            updated.originIATA = fresh.originIATA
            updated.destinationIATA = fresh.destinationIATA
            updated.operatedBy = nil
            updated.callSign = AirlineDirectory.callsign(airlineCode: fresh.airlineCode, number: fresh.flightNumber)
            updated.registration = nil
            updated.aircraftModel = nil
            updated.inbound = nil
        }
        if !sameFlight || !sameTimes {
            updated.scheduledDeparture = fresh.scheduledDeparture
            updated.scheduledArrival = fresh.scheduledArrival
            updated.estimatedDeparture = nil
            updated.actualDeparture = nil
            updated.estimatedArrival = nil
            updated.actualArrival = nil
            // Correcting the time of a flight that was cancelled doesn't bring
            // it back. On another day it is another flight.
            let isSameDay = Self.calendar(at: flight.originIATA).isDate(fresh.scheduledDeparture, inSameDayAs: flight.scheduledDeparture)
            if !(sameFlight && isSameDay && (flight.phase == .cancelled || flight.phase == .diverted)) { updated.phase = .scheduled }
            updated.projectedFrom = nil
            updated.timesAreGuessed = nil
            updated.timesAreUsual = nil
            if updated.source == .timetable { updated.source = .manual }
        }
        if !sameFlight || fresh.departureTerminal != flight.departureTerminal || fresh.departureGate != flight.departureGate { updated.gateTerminal = nil }
        updated.departureTerminal = fresh.departureTerminal
        updated.departureGate = fresh.departureGate
        updated.seat = fresh.seat
        return updated
    }

    /// The terminal, gate and seat, for a flight whose route and times a service
    /// keeps. Only what was changed, and nothing the service has named by now.
    /// - Parameter shown: the service's terminal, as the form showed it when the
    ///   gate was typed. The flight may have moved to another one since.
    func groundDetails(changedFrom offered: FlightDraft, on flight: Flight, gateIn shown: String?) -> Flight {
        var updated = flight
        if terminal != offered.terminal, !flight.isHeard(\.departureTerminal, \.departureTerminal) {
            updated.departureTerminal = Self.cleaned(terminal)
            updated.gateTerminal = nil
        }
        let place = shown ?? Self.cleaned(terminal)
        if gate != offered.gate, !flight.isHeard(\.departureGate, \.departureGate), !GroundDetails.isAnother(updated.departureTerminal, than: place) {
            updated.departureGate = Self.cleaned(gate)
            updated.gateTerminal = updated.departureTerminal == nil ? place : nil
        }
        if seat != offered.seat { updated.seat = Self.cleaned(seat) }
        return updated
    }

    /// What an import read. Missing pieces stay empty for the user to fill in.
    init(_ candidate: ItineraryParser.Candidate, source: FlightSource) {
        self.init(airlineCode: candidate.airlineCode, flightNumber: candidate.flightNumber,
                  originIATA: candidate.originIATA ?? "", destinationIATA: candidate.destinationIATA ?? "",
                  day: candidate.day,
                  departure: candidate.departure.map { Clock(hour: $0.hour, minute: $0.minute) },
                  arrival: candidate.arrival.map { Clock(hour: $0.hour, minute: $0.minute) },
                  seat: candidate.seat ?? "", source: source)
    }

    /// Fill gaps from the bundled timetable: a boarding pass has no times, and
    /// a calendar event often has no airports. Only ever fills what is empty.
    /// Returns whether any time came from the timetable, because the add
    /// screen has to say so.
    @discardableResult
    mutating func fillGaps(from usual: [UsualFlight]) -> Bool {
        let fits = usual.filter {
            (originIATA.isEmpty || $0.origin == originIATA) && (destinationIATA.isEmpty || $0.destination == destinationIATA)
        }
        // Two legs both fit: picking one would be a guess.
        guard let match = fits.first, fits.count == 1 || !originIATA.isEmpty else { return false }
        if originIATA.isEmpty { originIATA = match.origin }
        if destinationIATA.isEmpty { destinationIATA = match.destination }
        if operatedBy == nil { operatedBy = match.operatedBy }
        let missingTimes = departure == nil || arrival == nil
        // One time given and one missing: the given one says how far this day
        // is from the usual, and the flight takes as long as it always does.
        let usualDeparture = match.departureMinutes, usualArrival = match.arrivalClock(on: day).minutesAfterMidnight
        let shift = departure.map { $0.minutesAfterMidnight - usualDeparture }
            ?? arrival.map { $0.minutesAfterMidnight - usualArrival } ?? 0
        if departure == nil { departure = Clock(minutesAfterMidnight: usualDeparture + shift) }
        if arrival == nil { arrival = Clock(minutesAfterMidnight: usualArrival + shift) }
        if missingTimes { timesAreUsual = true }
        return missingTimes
    }
}

typealias UsualFlight = OnTimeHistory.UsualFlight

extension UsualFlight {
    /// What the clock at the destination reads when this flight lands on `day`.
    ///
    /// The records hold both clock times as they were in the last month flown.
    /// Where only one end changes its clocks (Arizona, Hawaii, Puerto Rico)
    /// the pair is an hour out for the other half of the year. The departure
    /// and the time it takes are what carry over, as in `ScheduleProjection`.
    func arrivalClock(on day: DateComponents?) -> FlightDraft.Clock {
        let recorded = FlightDraft.Clock(minutesAfterMidnight: arrivalMinutes)
        // Clocks change in the first half of a month, so by the 15th they have.
        var leg = FlightDraft(originIATA: origin, destinationIATA: destination,
                              day: DateComponents(year: lastSeen.year, month: lastSeen.month, day: 15),
                              departure: .init(minutesAfterMidnight: departureMinutes), arrival: recorded)
        guard let day, let left = leg.departureDate, let landed = leg.arrivalDate else { return recorded }
        leg.day = DateComponents(year: day.year, month: day.month, day: day.day)
        guard let leaves = leg.departureDate else { return recorded }
        let parts = FlightDraft.calendar(at: destination)
            .dateComponents([.hour, .minute], from: leaves.addingTimeInterval(landed.timeIntervalSince(left)))
        return .init(hour: parts.hour ?? recorded.hour, minute: parts.minute ?? recorded.minute)
    }
}
