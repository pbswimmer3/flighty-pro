import Foundation

// How an answer from outside becomes part of a flight in the list. Also compiled
// into the alert extension: an alert has to leave the widget and the planned
// alerts exactly as a refresh would.

extension [Flight] {
    /// What the live service's answer says about this flight, if it is about
    /// this one at all.
    func answer(about flight: Flight) -> Flight? {
        nearest(to: flight) ?? lazy.compactMap { $0.asDiversion(of: flight) }.first
    }

    /// A number can fly several legs a day, and an answer can hold last
    /// night's flight next to tonight's.
    func nearest(to flight: Flight) -> Flight? {
        filter { $0.originIATA == flight.originIATA && $0.destinationIATA == flight.destinationIATA }
            .min { abs($0.scheduledDeparture.timeIntervalSince(flight.scheduledDeparture))
                < abs($1.scheduledDeparture.timeIntervalSince(flight.scheduledDeparture)) }
    }
}

extension Flight {
    /// The same number, leaving the same airport at the same time, for somewhere
    /// else: no aircraft can do that twice, so it is this flight, diverted.
    /// Where it lands is another airport's gate and belt, so those are left out.
    fileprivate func asDiversion(of flight: Flight) -> Flight? {
        guard displayNumber == flight.displayNumber, originIATA == flight.originIATA, destinationIATA != flight.destinationIATA,
              abs(scheduledDeparture.timeIntervalSince(flight.scheduledDeparture)) < 3600 else { return nil }
        var diverted = self
        diverted.destinationIATA = flight.destinationIATA
        diverted.scheduledArrival = flight.scheduledArrival
        diverted.estimatedArrival = nil
        diverted.actualArrival = nil
        diverted.arrivalTerminal = nil
        diverted.arrivalGate = nil
        diverted.baggageClaim = nil
        if phase != .cancelled { diverted.phase = .diverted }
        return diverted
    }

    /// An answer from outside is a whole new flight. Seat and note only the
    /// person knows. Most of what else it leaves out stays as it was: typed in,
    /// seen by the phone, or from an earlier answer. Gates are `keepGround`.
    func keepingOwnDetails(of old: Flight, at now: Date = .now) -> Flight {
        var updated = self
        updated.id = old.id
        updated.seat = old.seat
        updated.note = old.note
        if flightNumber.isEmpty { (updated.airlineCode, updated.flightNumber) = (old.airlineCode, old.flightNumber) }
        // The code stands in for a name nobody gave.
        if airlineName.isEmpty || airlineName == airlineCode { updated.airlineName = old.airlineName }
        updated.operatedBy = operatedBy ?? old.operatedBy
        updated.callSign = callSign ?? old.callSign
        updated.aircraftModel = aircraftModel ?? old.aircraftModel
        updated.registration = registration ?? old.registration
        updated.inbound = inbound ?? old.inbound
        updated.keepTimes(of: old, at: now)
        updated.keepGround(of: old, at: now)
        return updated
    }

    /// Terminals, gates and the belt. The service can take back what it said, and
    /// showing that any longer sends someone to the wrong place. What the person
    /// typed stays until the service names something else. A gate means nothing
    /// without its terminal, whoever named it, so it goes when that is another one.
    private mutating func keepGround(of old: Flight, at now: Date) {
        // An answer that has been through here once knows what is its own.
        let said = heard ?? GroundDetails(of: self), before = old.whatWasHeard
        // Without live updates, saying nothing about gates means nothing.
        heard = isLiveData ? said : old.heard

        /// - Parameter isOver: where it left from is history once it has left,
        ///   and stays in the logbook when the airport clears its board.
        func kept(_ detail: KeyPath<Flight, String?>, _ place: KeyPath<GroundDetails, String?>, isOver: Bool) -> String? {
            if let new = said[keyPath: place] { return new }
            let isTakenBack = isLiveData && !isOver && old[keyPath: detail] == before[keyPath: place]
            return isTakenBack ? nil : old[keyPath: detail]
        }
        let hasLeft = actualDeparture != nil || phase.isAirborne || phase.isComplete
        let known = old.departureTerminal ?? old.gateTerminal
        departureTerminal = kept(\.departureTerminal, \.departureTerminal, isOver: hasLeft)
        departureGate = GroundDetails.isAnother(said.departureTerminal, than: known) ? said.departureGate : kept(\.departureGate, \.departureGate, isOver: hasLeft)
        gateTerminal = departureTerminal == nil && departureGate != nil && said.departureGate == nil ? known : nil
        let hasMoved = GroundDetails.isAnother(said.arrivalTerminal, than: old.arrivalTerminal)
        arrivalTerminal = kept(\.arrivalTerminal, \.arrivalTerminal, isOver: phase.isComplete)
        arrivalGate = hasMoved ? said.arrivalGate : kept(\.arrivalGate, \.arrivalGate, isOver: phase.isComplete)
        baggageClaim = hasMoved ? said.baggageClaim : kept(\.baggageClaim, \.baggageClaim, isOver: isArchived(at: now))
    }

    /// The phone may have seen it leave or land before the airline says so.
    private mutating func keepTimes(of old: Flight, at now: Date) {
        let soon = now.addingTimeInterval(15 * 60)
        let hadLeft = old.actualDeparture != nil || old.phase.isAirborne || old.phase.isComplete
        // Still to come, or back at the gate: that is an answer. If it names no
        // new time, the old delay is over. Going by it is how someone misses a flight.
        guard phase != .cancelled, bestDeparture <= soon, hadLeft || scheduledDeparture <= now else { return }
        estimatedDeparture = estimatedDeparture ?? old.estimatedDeparture
        actualDeparture = actualDeparture ?? old.actualDeparture
        let landsLater = phase.isAirborne && estimatedArrival.map { $0 > soon } == true
        if !landsLater { actualArrival = actualArrival ?? old.actualArrival }
        estimatedArrival = estimatedArrival ?? old.estimatedArrival
        switch phase {
        case .scheduled, .boarding: if old.phase.isAirborne || old.phase.isComplete { phase = old.phase }
        case .enRoute: if old.phase.isComplete, !landsLater { phase = old.phase }
        default: break
        }
    }
}
