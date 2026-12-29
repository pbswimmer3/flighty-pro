import CoreLocation
import Foundation

/// Works out what a flight is doing from where its aircraft is.
///
/// With no schedule service there is still one live fact available to every
/// install for free: the position the aircraft broadcasts. That is enough to
/// know it has taken off, when it should land, and that it has landed. It is
/// not enough to know a gate, a cancellation or a delay announced while the
/// aircraft is still parked somewhere else, and nothing here pretends it is.
///
/// Pure value logic. `nil` means "this report is not evidence about this
/// flight", which happens more than you'd think: airlines reuse one flight
/// number for both legs of a rotation, and for yesterday's late departure.
enum LiveStatusEstimator {

    enum Limits {
        /// Within this of an airport, on the ground, counts as being at it.
        static let atAirportMiles = 5.0
        /// How much longer than the direct route origin → aircraft →
        /// destination may be before this has to be some other flight.
        static let detourRatio = 1.35
        static let detourSlackMiles = 120.0
        /// Before this, an aircraft using the callsign is the previous one.
        static let earliestDeparture: TimeInterval = -45 * 60
        /// Below this height and this close, the climb has only just started,
        /// so the takeoff time worked back from the distance is good to a
        /// minute or two.
        static let freshTakeoffFeet = 15_000
        static let freshTakeoffMiles = 100.0
        /// Inside this of an airport an aircraft may point anywhere while it
        /// is lined up, so climbing or descending says which way it's going.
        static let terminalMiles = 80.0
        static let climbingFPM = 300
        /// Landed without the flight ever being seen: only believable near the
        /// time it was due, and only for a flight long enough that the same
        /// number's previous leg can't still be sitting there.
        static let unseenLandingLead: TimeInterval = 30 * 60
        static let unseenLandingDuration: TimeInterval = 2 * 3600
        /// Seen flying this recently, an aircraft found at its gate has only
        /// just got there.
        static let watchedGap: TimeInterval = 15 * 60
        /// Moving on the ground at the destination this long after it was due,
        /// it may as well be leaving again under the same number.
        static let taxiInWindow: TimeInterval = 20 * 60
        /// Below this its speed says little about how long the rest will take.
        static let cruiseFeet = 25_000
    }

    /// Real tracks are longer than great circles.
    private static let routing = 1.03
    /// Slowing down, lining up and landing, on top of cruise time.
    private static let approach: TimeInterval = 7 * 60
    private static let milesPerNauticalMile = 1.15078

    static func apply(_ report: TrafficReport, to flight: Flight, at now: Date = .now) -> Flight? {
        guard flight.phase != .cancelled, flight.phase != .diverted,
              let origin = flight.originAirport, let destination = flight.destinationAirport,
              now >= flight.bestDeparture.addingTimeInterval(Limits.earliestDeparture)
        else { return nil }

        let flown = GreatCircle.distanceMiles(from: origin.coordinate, to: report.coordinate)
        let remaining = GreatCircle.distanceMiles(from: report.coordinate, to: destination.coordinate)
        let direct = GreatCircle.distanceMiles(from: origin.coordinate, to: destination.coordinate)

        var updated = flight
        updated.lastUpdated = now
        // Saved before sources were recorded. Such a flight is told from the
        // old sample trip by its tail number, and it may be about to get one
        // the sample trip used.
        if updated.source == nil, !flight.isSample, !flight.isLiveData { updated.source = .manual }
        if updated.registration == nil { updated.registration = report.registration }
        if updated.aircraftType == nil, updated.registration == report.registration {
            updated.aircraftModel = AircraftTypes.name(for: report.icaoType)
        }

        if report.onGround {
            let wasWatched = flight.phase == .enRoute && now.timeIntervalSince(flight.lastUpdated) < Limits.watchedGap
            return onGround(&updated, report: report, wasKnownBefore: flight.registration != nil, wasWatched: wasWatched,
                            flown: flown, remaining: remaining, now: now)
        }

        // In the air again after landing is the number's next leg.
        guard !flight.phase.isComplete,
              flown + remaining <= direct * Limits.detourRatio + Limits.detourSlackMiles,
              isHeadingToDestination(report, flown: flown, remaining: remaining, from: origin.coordinate, to: destination.coordinate),
              hasBeenSeen(flight) || isOnItsWay(report, flown: flown, remaining: remaining, direct: direct, from: origin.coordinate),
              !isLeavingAgain(report, flight: flight, flown: flown, remaining: remaining, now: now)
        else { return nil }

        let cruise = cruiseSpeed(forMiles: direct)
        if flight.actualDeparture == nil, flight.phase != .enRoute {
            let sinceTakeoff = timeSinceTakeoff(miles: flown, speedMPH: speed(of: report, cruise: cruise))
            let pushback = now.addingTimeInterval(-sinceTakeoff - Flight.taxiOutAllowance)
            if flown < Limits.freshTakeoffMiles, (report.altitudeFeet ?? .max) < Limits.freshTakeoffFeet {
                updated.actualDeparture = pushback
            } else {
                // Already well on its way when first seen: a fair estimate,
                // not something the app watched happen. Winds make it too
                // rough to claim an early start.
                updated.estimatedDeparture = max(pushback, flight.scheduledDeparture)
            }
        }

        updated.phase = .enRoute
        updated.actualArrival = nil
        // Scheduled arrival is a gate time, so the estimate has to be one too.
        updated.estimatedArrival = now.addingTimeInterval(
            timeToLand(miles: remaining, speedMPH: speed(of: report, cruise: cruise)) + Flight.taxiInAllowance)
        // Nobody has felt the wind yet. A typical speed makes a long flight
        // west look half an hour early, so until it is at cruise the airline's
        // own flying time is the least it can take.
        if flown < remaining, (report.altitudeFeet ?? .max) < Limits.cruiseFeet, let estimate = updated.estimatedArrival {
            let planned = flight.scheduledArrival.timeIntervalSince(flight.scheduledDeparture)
            updated.estimatedArrival = max(estimate, updated.bestDeparture.addingTimeInterval(planned))
        }
        return updated
    }

    // MARK: - On the ground

    /// `wasKnownBefore`: the aircraft had been matched to this flight before
    /// this report, which only happens at the origin or on the way.
    /// `wasWatched`: it was seen flying minutes ago.
    private static func onGround(_ flight: inout Flight, report: TrafficReport, wasKnownBefore: Bool, wasWatched: Bool,
                                 flown: Double, remaining: Double, now: Date) -> Flight? {
        if remaining <= Limits.atAirportMiles {
            // At the destination before it could have flown there: this is the
            // aircraft about to operate some other leg.
            guard now > flight.bestDeparture.addingTimeInterval(flight.duration * 0.5) else { return nil }
            // It must be this flight that landed, not the same number's leg
            // out of here, running late and still at the gate. Either it was
            // seen flying, or it is the aircraft that was seen at the origin.
            guard hasBeenSeen(flight)
                    || (flight.registration != nil && flight.registration == report.registration && wasKnownBefore)
                    || (now > flight.bestArrival.addingTimeInterval(-Limits.unseenLandingLead)
                        && flight.duration >= Limits.unseenLandingDuration)
            else { return nil }
            flight.phase = .landed
            guard flight.actualArrival == nil else { return flight }
            let isDue = now < flight.bestArrival.addingTimeInterval(Limits.taxiInWindow)
            if wasWatched || (!report.isStationary && isDue) {
                flight.actualArrival = report.isStationary ? now : now.addingTimeInterval(Flight.taxiInAllowance)
            } else if flight.bestArrival > now {
                // Here before it was due.
                flight.estimatedArrival = now
            }
            // Otherwise it has been there for who knows how long. Calling
            // that "now" would write a delay that never happened into the
            // logbook, so the last estimate stands, if there was one.
            return flight
        }
        guard flown <= Limits.atAirportMiles else { return nil }

        // Still on the ground after it should have left. Each look moves the
        // estimate on, so the delay on screen grows with the real one.
        //
        // Moving is not leaving: the same number often arrives here first, and
        // an aircraft taxiing in looks exactly like one taxiing out. Only the
        // climb settles it. If it is taxiing out it left the gate a while ago,
        // which on most days was on time.
        let soonest = now.addingTimeInterval(report.isStationary ? 10 * 60 : -Flight.taxiOutAllowance)
        guard !hasBeenSeen(flight), soonest > flight.bestDeparture.addingTimeInterval(5 * 60) else { return flight }
        let slip = soonest.timeIntervalSince(flight.bestDeparture)
        flight.estimatedArrival = flight.bestArrival.addingTimeInterval(slip)
        flight.estimatedDeparture = soonest
        return flight
    }

    // MARK: - In the air

    /// Whether this flight, and not another with its number, was seen flying.
    private static func hasBeenSeen(_ flight: Flight) -> Bool {
        flight.actualDeparture != nil || flight.phase == .enRoute || flight.phase.isComplete
    }

    /// Close in, an aircraft may be pointing anywhere while it is sequenced.
    private static func isHeadingToDestination(_ report: TrafficReport, flown: Double, remaining: Double,
                                               from origin: CLLocationCoordinate2D, to destination: CLLocationCoordinate2D) -> Bool {
        guard remaining > Limits.terminalMiles, let heading = report.headingDegrees else { return true }
        let offCourse = turn(from: heading, to: GreatCircle.bearing(from: report.coordinate, to: destination))
        guard flown > Limits.terminalMiles else { return offCourse < 100 }
        return offCourse < min(100, turn(from: heading, to: GreatCircle.bearing(from: report.coordinate, to: origin)))
    }

    /// The first sight of a flight has to rule out the same number's other
    /// legs: one coming in to the origin, and one going out from the
    /// destination.
    private static func isOnItsWay(_ report: TrafficReport, flown: Double, remaining: Double, direct: Double,
                                   from origin: CLLocationCoordinate2D) -> Bool {
        // Further from the destination than the origin is: not there yet.
        guard remaining <= direct + 30 else { return false }
        if flown <= Limits.terminalMiles, flown <= remaining {
            if let rate = report.verticalRateFPM { return rate >= Limits.climbingFPM }
            guard let heading = report.headingDegrees else { return false }
            return turn(from: heading, to: GreatCircle.bearing(from: report.coordinate, to: origin)) > 90
        }
        if remaining <= Limits.terminalMiles {
            if let rate = report.verticalRateFPM { return rate < Limits.climbingFPM }
        }
        return true
    }

    /// Climbing away from the destination after it was due there: it landed
    /// unseen, and this is the number's next leg.
    private static func isLeavingAgain(_ report: TrafficReport, flight: Flight, flown: Double, remaining: Double, now: Date) -> Bool {
        remaining <= Limits.terminalMiles && flown > remaining && now > flight.bestArrival
            && (report.verticalRateFPM ?? 0) >= Limits.climbingFPM
    }

    /// Whether the aircraft using this flight's callsign is this flight, so
    /// that a map may call it that. `apply` is the judge of anything it can
    /// still learn from; the rest is what it has already learned.
    static func isAircraft(of flight: Flight, _ report: TrafficReport, at now: Date = .now) -> Bool {
        // Without both airports there is nothing to judge by.
        guard flight.originAirport != nil, flight.destinationAirport != nil else { return true }
        if flight.phase.isComplete { return report.onGround }
        if flight.phase == .diverted || (flight.phase == .enRoute && now < flight.bestArrival) { return true }
        return apply(report, to: flight, at: now) != nil
    }

    /// Degrees between two directions, 0 to 180.
    private static func turn(from a: Double, to b: Double) -> Double {
        abs((a - b + 540).truncatingRemainder(dividingBy: 360) - 180)
    }

    /// The climb costs a few minutes over covering the same ground at cruise.
    private static func timeSinceTakeoff(miles: Double, speedMPH: Double) -> TimeInterval {
        miles * routing / speedMPH * 3600 + 6 * 60 * min(miles / 100, 1)
    }

    /// Typical block-cruise speed in mph. Short hops never get up to speed.
    static func cruiseSpeed(forMiles miles: Double) -> Double {
        switch miles {
        case ..<250: return 330
        case ..<600: return 430
        default: return 510
        }
    }

    /// Ground speed carries the wind, so it beats a typical figure once the
    /// aircraft is at cruise. During the climb it would only say "slow".
    private static func speed(of report: TrafficReport, cruise: Double) -> Double {
        guard let knots = report.groundSpeedKts, (report.altitudeFeet ?? 0) >= Limits.cruiseFeet else { return cruise }
        return min(max(knots * milesPerNauticalMile, cruise * 0.7), 720)
    }

    private static func timeToLand(miles: Double, speedMPH: Double) -> TimeInterval {
        // The allowance fades out over the last 60 miles, where the aircraft
        // is already on its approach.
        let share = min(miles / 60, 1)
        return miles * routing / speedMPH * 3600 + approach * share + 2 * 60 * (1 - share)
    }
}
