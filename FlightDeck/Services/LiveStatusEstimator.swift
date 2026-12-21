import CoreLocation
import Foundation

/// Works out what a flight is doing from where its aircraft is.
///
/// With no schedule service there is still one live fact available to every
/// install for free: the position the aircraft broadcasts. That is enough to
/// know it has pushed back, when it should land, and that it has landed. It is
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
        /// Below this height the climb has only just started, so the takeoff
        /// time worked back from the distance flown is good to a minute or two.
        static let freshTakeoffFeet = 15_000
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
        if updated.registration == nil { updated.registration = report.registration }

        if report.onGround {
            return onGround(&updated, report: report, flown: flown, remaining: remaining, now: now)
        }

        guard flown + remaining <= direct * Limits.detourRatio + Limits.detourSlackMiles,
              isHeadingToDestination(report, remaining: remaining, destination: destination.coordinate)
        else { return nil }

        let cruise = cruiseSpeed(forMiles: direct)
        if flight.actualDeparture == nil {
            let sinceTakeoff = flown * routing / (cruise * 0.8) * 3600
            let pushback = now.addingTimeInterval(-sinceTakeoff - Flight.taxiOutAllowance)
            if (report.altitudeFeet ?? .max) < Limits.freshTakeoffFeet {
                updated.actualDeparture = pushback
            } else {
                // Already well on its way when first seen: a fair estimate,
                // not something the app watched happen.
                updated.estimatedDeparture = pushback
            }
        }

        updated.phase = .enRoute
        updated.actualArrival = nil
        // Scheduled arrival is a gate time, so the estimate has to be one too.
        updated.estimatedArrival = now.addingTimeInterval(
            timeToLand(miles: remaining, speedMPH: speed(of: report, cruise: cruise)) + Flight.taxiInAllowance)
        return updated
    }

    // MARK: - On the ground

    private static func onGround(_ flight: inout Flight, report: TrafficReport,
                                 flown: Double, remaining: Double, now: Date) -> Flight? {
        if remaining <= Limits.atAirportMiles {
            // At the destination before it could have flown there: this is the
            // aircraft about to operate some other leg.
            guard now > flight.bestDeparture.addingTimeInterval(flight.duration * 0.5) else { return nil }
            flight.phase = .landed
            if flight.actualArrival == nil {
                // Parked means it reached the gate; moving means it will soon.
                flight.actualArrival = report.isStationary ? now : now.addingTimeInterval(Flight.taxiInAllowance)
            }
            return flight
        }
        guard flown <= Limits.atAirportMiles else { return nil }

        if report.isStationary {
            // Still at the gate after it should have left. Each look moves the
            // estimate on, so the delay on screen grows with the real one.
            let soonest = now.addingTimeInterval(10 * 60)
            guard flight.actualDeparture == nil, soonest > flight.bestDeparture.addingTimeInterval(5 * 60)
            else { return flight }
            let slip = soonest.timeIntervalSince(flight.bestDeparture)
            flight.estimatedArrival = flight.bestArrival.addingTimeInterval(slip)
            flight.estimatedDeparture = soonest
        } else if flight.actualDeparture == nil {
            let slip = now.timeIntervalSince(flight.bestDeparture)
            flight.actualDeparture = now
            flight.estimatedArrival = flight.bestArrival.addingTimeInterval(slip)
        }
        return flight
    }

    // MARK: - In the air

    /// Close in, an aircraft may be pointing anywhere while it is sequenced.
    private static func isHeadingToDestination(_ report: TrafficReport, remaining: Double,
                                               destination: CLLocationCoordinate2D) -> Bool {
        guard remaining > 80, let heading = report.headingDegrees else { return true }
        let wanted = GreatCircle.bearing(from: report.coordinate, to: destination)
        let difference = abs((heading - wanted + 540).truncatingRemainder(dividingBy: 360) - 180)
        return difference < 100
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
        guard let knots = report.groundSpeedKts, (report.altitudeFeet ?? 0) >= 25_000 else { return cruise }
        return min(max(knots * milesPerNauticalMile, cruise * 0.7), 720)
    }

    private static func timeToLand(miles: Double, speedMPH: Double) -> TimeInterval {
        // The allowance fades out over the last 60 miles, where the aircraft
        // is already on its approach.
        let share = min(miles / 60, 1)
        return miles * routing / speedMPH * 3600 + approach * share + 2 * 60 * (1 - share)
    }
}
