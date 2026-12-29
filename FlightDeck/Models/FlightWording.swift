import Foundation

/// What a flight is doing, in words.
///
/// One rule: the clock can say when something is *due*, but only news about
/// the flight can say that it *happened*. A timetable flight cancelled this
/// morning still reaches its departure time, so with nothing confirmed it must
/// not read "Taxiing", "In the air" or "Landed". The list, the flight page and
/// VoiceOver all take their words from here so they can't disagree.
extension Flight {
    /// Whether something other than the clock says it landed.
    var landingIsKnown: Bool { isSample || isLiveData || actualArrival != nil || phase.isComplete }

    /// Whether something other than the clock says it took off. A late
    /// estimate made while it sat at the gate isn't that.
    var departureIsKnown: Bool { landingIsKnown || actualDeparture != nil || phase == .enRoute }

    func stageLabel(at now: Date = .now) -> String {
        let stage = stage(at: now)
        switch stage {
        case .scheduled, .checkInOpen, .cancelled, .diverted:
            return stage.label
        case .boardingSoon, .boarding, .gateClosing:
            return hasLiveInformation ? stage.label : "Due to depart"
        case .taxiingOut, .airborne, .landingSoon:
            return departureIsKnown ? stage.label : "Due to land"
        case .taxiingIn, .atGate, .arrived:
            return landingIsKnown ? stage.label : "Was due to land"
        }
    }

    /// The countdown when there's something to count down to, otherwise the
    /// stage itself. "Boards in 42m" beats "Boarding soon": one of them tells
    /// you whether to get up.
    func stageHeadline(at now: Date = .now) -> String {
        let stage = stage(at: now), label = stageLabel(at: now)
        guard let next = nextMilestone(at: now) else { return label }
        let countdown = Fmt.countdown(to: next.date, from: now)
        let known = hasLiveInformation
        switch next.kind {
        case .checkIn:   return "Check-in opens in \(countdown)"
        case .boarding:  return known ? "Boards in \(countdown)" : "Due to board in \(countdown)"
        case .gateClose: return known ? "Gate closes in \(countdown)" : "Gate due to close in \(countdown)"
        case .departure: return stage == .taxiingOut ? label : known ? "Departs in \(countdown)" : "Due to depart in \(countdown)"
        case .landing:   return departureIsKnown ? "Lands in \(countdown)" : "Due to land in \(countdown)"
        case .bags:      return stage == .arrived || !landingIsKnown ? label : "Bags in \(countdown)"
        }
    }

    func stageSubtitle(at now: Date = .now) -> String {
        let lands = Fmt.time(bestArrival, airportIATA: destinationIATA)
        var parts: [String] = []
        switch stage(at: now) {
        case .cancelled:
            return "Check with \(airlineName) for rebooking"
        case .diverted:
            return "No longer routing to \(destinationIATA)"
        case .scheduled, .checkInOpen, .boardingSoon, .boarding, .gateClosing:
            parts.append("\(originIATA) departs \(Fmt.time(bestDeparture, airportIATA: originIATA))")
            if let gate = departureGate {
                parts.append("gate \(gate)")
            } else if isLiveData {
                // Only a schedule service ever posts one.
                parts.append("gate not posted")
            }
        case .taxiingOut:
            guard departureIsKnown else { return "Takeoff not confirmed · due \(lands) at \(destinationIATA)" }
            parts.append("Left the gate at \(originIATA)")
            parts.append("lands \(lands)")
        case .airborne, .landingSoon:
            guard departureIsKnown else { return "Takeoff not confirmed · due \(lands) at \(destinationIATA)" }
            parts.append("\(Int(progress(at: now) * 100))% of the way")
            parts.append("lands \(lands) at \(destinationIATA)")
        case .taxiingIn:
            guard landingIsKnown else { return "Landing not confirmed · due \(lands) at \(destinationIATA)" }
            parts.append("On the ground at \(destinationIATA)")
            if let gate = arrivalGate { parts.append("gate \(gate)") }
        case .atGate, .arrived:
            guard landingIsKnown else { return "Landing not confirmed · due \(lands) at \(destinationIATA)" }
            parts.append("Landed \(lands)")
            if let belt = baggageClaim { parts.append("claim \(belt)") }
        }
        return parts.joined(separator: " · ")
    }
}
