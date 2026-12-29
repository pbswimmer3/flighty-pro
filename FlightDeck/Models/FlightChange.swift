import Foundation

/// Something that moved between two snapshots of the same flight, phrased the
/// way it should read on a lock screen.
///
/// A pure function over two `Flight` values, deliberately: the alerting rules
/// are the easiest part of this app to get subtly wrong, and keeping them out
/// of the store means they can be reasoned about — and eventually tested —
/// without a notification centre anywhere near them.
struct FlightChange: Identifiable, Equatable {
    var alert: FlightAlert
    var title: String
    var body: String

    var id: String { "\(alert.rawValue)-\(title)-\(body)" }

    /// How far a time has to move before it's worth a notification. Estimates
    /// jitter by a few minutes on every refresh; alerting on that would train
    /// people to ignore the app.
    static let materialMinutes = 10

    /// With no schedule service, a late departure is only an aircraft that is
    /// still on the ground, and the estimate creeps up a little with every
    /// look. Passing one of these is news; the creeping in between is not.
    private static let waitMarks = [25, 60, 120, 240]

    /// - Parameter isFollowedLive: from the app's own live service, whose rules
    ///   for these are in `server/src/changes.js`. `change-cases.json` there
    ///   holds both to the same words.
    static func between(_ old: Flight, _ new: Flight, isFollowedLive: Bool = false) -> [FlightChange] {
        var changes: [FlightChange] = []
        let number = new.displayNumber

        // MARK: Disruption

        if old.phase != .cancelled, new.phase == .cancelled {
            changes.append(FlightChange(
                alert: .disruption,
                title: "\(number) cancelled",
                body: "\(new.originIATA) → \(new.destinationIATA) has been cancelled. Check with \(new.airlineName) for rebooking."))
        }
        if isFollowedLive, old.phase == .cancelled, new.phase != .cancelled {
            changes.append(FlightChange(
                alert: .disruption,
                title: "\(number) is flying after all",
                body: "It was cancelled before. Now departing \(Fmt.time(new.bestDeparture, airportIATA: new.originIATA)) from \(new.originIATA)."))
        }
        if old.phase != .diverted, new.phase == .diverted {
            changes.append(FlightChange(
                alert: .disruption,
                title: "\(number) diverted",
                body: "The flight is no longer heading to \(new.destinationIATA)."))
        }

        // Nothing else about a flight that isn't going is worth a buzz.
        if isFollowedLive, new.phase == .cancelled { return changes }

        // MARK: Projected schedule confirmed
        //
        // A flight added months out carried a timetable copied from a nearer
        // week. When the real one arrives, delays are measured against the
        // *new* scheduled time, so nothing below would notice the airline had
        // moved the flight — this is the only place that can say so.

        if old.isScheduleProjected, !new.isScheduleProjected {
            let shift = Int(new.scheduledDeparture.timeIntervalSince(old.scheduledDeparture) / 60)
            if abs(shift) >= materialMinutes {
                let local = Fmt.time(new.scheduledDeparture, airportIATA: new.originIATA)
                let hours = abs(shift) / 60, minutes = abs(shift) % 60
                let span = hours > 0 ? "\(hours)h \(minutes)m" : "\(minutes)m"
                changes.append(FlightChange(
                    alert: .delay,
                    title: "\(number) schedule confirmed — times changed",
                    body: "Now departs \(new.originIATA) at \(local), \(span) \(shift > 0 ? "later" : "earlier") than the timetable it was added with."))
            }
        }

        // MARK: Times
        //
        // Reported against the *scheduled* time, not the previous estimate, so
        // the message says how late the flight is rather than how much the
        // guess moved since the last poll.

        // Once it has left, "now departing 8:55" is old news. What a late
        // start does to the arrival is still worth knowing.
        let hasLeft = new.actualDeparture != nil || new.phase == .enRoute || new.phase.isComplete
        let departureShift = hasLeft ? 0 : new.departureDelayMinutes - old.departureDelayMinutes
        if !new.isLiveData {
            if !hasLeft, new.phase != .cancelled,
               waitMarks.contains(where: { old.departureDelayMinutes < $0 && new.departureDelayMinutes >= $0 }) {
                let due = Fmt.time(new.scheduledDeparture, airportIATA: new.originIATA)
                changes.append(FlightChange(
                    alert: .delay,
                    title: "\(number) hasn't taken off yet",
                    body: "It was due to leave \(new.originIATA) at \(due), and its aircraft is still on the ground there."))
            }
        } else if abs(departureShift) >= materialMinutes, new.phase != .cancelled {
            let local = Fmt.time(new.bestDeparture, airportIATA: new.originIATA)
            changes.append(FlightChange(
                alert: .delay,
                title: departureShift < 0 ? "\(number) is leaving earlier"
                    : new.departureDelayMinutes > 0 ? "\(number) delayed \(Fmt.span(new.departureDelayMinutes))"
                    // It was going to be earlier than this.
                    : "\(number) is leaving \(Fmt.delta(new.departureDelayMinutes))",
                body: "Now departing \(local) from \(new.originIATA)."))
        }

        let arrivalShift = new.arrivalDelayMinutes - old.arrivalDelayMinutes
        // Only worth its own alert when the departure didn't already explain it.
        if abs(arrivalShift) >= materialMinutes,
           abs(arrivalShift - departureShift) >= materialMinutes,
           new.phase != .cancelled, !(isFollowedLive && (new.phase.isComplete || new.phase == .diverted)) {
            let local = Fmt.time(new.bestArrival, airportIATA: new.destinationIATA)
            changes.append(FlightChange(
                alert: .delay,
                title: arrivalShift > 0
                    ? "\(number) arriving \(Fmt.delta(new.arrivalDelayMinutes))"
                    : "\(number) arriving earlier",
                body: "New arrival \(local) at \(new.destinationIATA)."))
        }

        // MARK: Gates

        if let gate = new.departureGate, gate != old.departureGate, !(isFollowedLive && hasLeft) {
            let terminal = new.departureTerminal.map { "Terminal \(GroundDetails.plain($0)), " } ?? ""
            changes.append(FlightChange(
                alert: .gateChange,
                title: old.departureGate == nil
                    ? "\(number) gate assigned"
                    : "\(number) gate change",
                body: old.departureGate.map { "\(terminal)gate \(gate) — moved from \($0)." }
                    ?? "\(terminal)gate \(gate) at \(new.originIATA)."))
        }
        // Often moved hours before there is a gate, and a long way to walk.
        else if let terminal = new.departureTerminal, let before = old.departureTerminal,
                GroundDetails.plain(terminal) != GroundDetails.plain(before), !hasLeft, new.phase != .cancelled {
            changes.append(FlightChange(
                alert: .gateChange,
                title: "\(number) terminal change",
                body: "Now leaving \(new.originIATA) from Terminal \(GroundDetails.plain(terminal)), not Terminal \(GroundDetails.plain(before)). "
                    + (new.departureGate.map { "The gate is \($0)." } ?? "It has no gate yet.")))
        }
        if let gate = new.arrivalGate, gate != old.arrivalGate, old.arrivalGate != nil {
            changes.append(FlightChange(
                alert: .gateChange,
                title: "\(number) arrival gate change",
                body: "Now arriving at gate \(gate) in \(new.destinationIATA)."))
        }

        // MARK: Bags

        // Live data has belts planned hours ahead and moved about. The one that
        // counts is the one it has once the aircraft is down.
        if let belt = new.baggageClaim,
           isFollowedLive ? new.phase.isComplete && (belt != old.baggageClaim || !old.phase.isComplete) : belt != old.baggageClaim {
            changes.append(FlightChange(
                alert: .bags,
                title: "Baggage claim \(belt)",
                body: "\(number) bags are coming out at claim \(belt) in \(new.destinationIATA)."))
        }

        // MARK: Aircraft

        if isFollowedLive && hasLeft {
            // Whoever is on board knows which aircraft it is.
        } else if let tail = new.tailNumber, tail != old.tailNumber, old.tailNumber != nil {
            let type = new.aircraftType.map { " (\($0))" } ?? ""
            changes.append(FlightChange(
                alert: .aircraft,
                title: "\(number) aircraft change",
                body: "Now operated by \(tail)\(type)."))
        } else if let type = new.aircraftType, type != old.aircraftType, old.aircraftType != nil {
            changes.append(FlightChange(
                alert: .aircraft,
                title: "\(number) aircraft change",
                body: "Now scheduled to be a \(type)."))
        }

        // MARK: Inbound aircraft
        //
        // The single biggest predictor of a departure delay, and worth an
        // alert of its own, well before the airline moves the departure time.

        if let inbound = new.inbound,
           inbound.isDelayed,
           inbound.delayMinutes - (old.inbound?.delayMinutes ?? 0) >= materialMinutes,
           !new.effectivePhase.isAirborne {
            changes.append(FlightChange(
                alert: .inbound,
                title: "Your inbound aircraft is late",
                body: "\(inbound.flightNumber) from \(inbound.originIATA) is running \(Fmt.delta(inbound.delayMinutes)) into \(new.originIATA). \(number) may be affected."))
        }

        return changes
    }
}
