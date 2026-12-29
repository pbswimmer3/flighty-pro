import Foundation
import WidgetKit

/// Hands the widgets the next few flights.
///
/// A widget can't look anything up, so what it will need is worked out here:
/// cities, time zones, when boarding starts, and whether anything has actually
/// confirmed where the flight is. That last one matters most. The app's own
/// screens move with the clock and can explain themselves; a widget is read
/// hours later with nobody there to ask.
enum SnapshotPublisher {
    /// More than a widget will get through before the app is opened again.
    static let limit = 5

    /// Save the list and redraw the widgets, if there is anything to redraw.
    /// Cheap to call after every change.
    static func publish(_ flights: [Flight], at now: Date = .now) {
        let latest = snapshots(from: flights, at: now)
        let stored = FlightSnapshot.stored()
        // An empty list still has to be written once: until then the widget
        // can't tell "no flights" from "never opened".
        // Saved only when drawn. Saving in between would leave nothing to tell
        // that the "as of" on screen has fallen behind.
        guard isVisiblyDifferent(latest, from: stored) else { return }
        FlightSnapshot.save(latest)
        WidgetCenter.shared.reloadTimelines(ofKind: FlightSnapshot.widgetKind)
    }

    /// One flight has changed, and the rest of the list isn't known here. One
    /// that the widgets don't have stays out of them.
    static func update(_ flight: Flight, at now: Date = .now) {
        guard var list = FlightSnapshot.stored(), let index = list.firstIndex(where: { $0.id == flight.id }) else { return }
        let old = list
        if flight.isArchived(at: now) { list.remove(at: index) } else { list[index] = snapshot(of: flight, at: now) }
        list.sort { $0.departure < $1.departure }
        guard isVisiblyDifferent(list, from: old) else { return }
        FlightSnapshot.save(list)
        WidgetCenter.shared.reloadTimelines(ofKind: FlightSnapshot.widgetKind)
    }

    /// Flights still ahead or in the air, soonest first. Samples only when
    /// there is no real flight in the list at all.
    static func snapshots(from flights: [Flight], at now: Date) -> [FlightSnapshot] {
        let hasRealFlight = flights.contains { !$0.isSample }
        let ahead = flights
            .filter { !$0.isArchived(at: now) && !(hasRealFlight && $0.isSample) }
            .sorted { $0.bestDeparture < $1.bestDeparture }
        return ahead.prefix(limit).map { snapshot(of: $0, at: now) }
    }

    /// A widget prints times to the minute, so an estimate that wobbles by
    /// seconds isn't a change. Nor is a refresh that only confirms what was
    /// known. That one is worth a redraw now and then, because old times are
    /// marked as old, but not every 90 seconds.
    static func isVisiblyDifferent(_ new: [FlightSnapshot], from old: [FlightSnapshot]?) -> Bool {
        guard let old, old.count == new.count else { return true }
        return zip(new, old).contains { new, old in
            asPrinted(new) != asPrinted(old) || abs(new.updated.timeIntervalSince(old.updated)) >= 10 * 60
        }
    }

    private static func asPrinted(_ flight: FlightSnapshot) -> FlightSnapshot {
        func minute(_ date: Date) -> Date {
            Date(timeIntervalSinceReferenceDate: (date.timeIntervalSinceReferenceDate / 60).rounded(.down) * 60)
        }
        var printed = flight
        printed.departure = minute(flight.departure)
        printed.arrival = minute(flight.arrival)
        printed.boarding = flight.boarding.map(minute)
        printed.updated = .distantPast
        return printed
    }

    static func snapshot(of flight: Flight, at now: Date) -> FlightSnapshot {
        let origin = flight.originAirport, destination = flight.destinationAirport
        return FlightSnapshot(
            id: flight.id,
            number: flight.displayNumber,
            airlineName: flight.airlineName,
            origin: flight.originIATA,
            destination: flight.destinationIATA,
            originCity: origin?.city ?? flight.originIATA,
            destinationCity: destination?.city ?? flight.destinationIATA,
            originTimeZone: origin?.tz ?? TimeZone.current.identifier,
            destinationTimeZone: destination?.tz ?? TimeZone.current.identifier,
            scheduledDeparture: flight.scheduledDeparture,
            scheduledArrival: flight.scheduledArrival,
            departure: flight.bestDeparture,
            arrival: flight.bestArrival,
            phase: phase(of: flight, at: now),
            terminal: text(flight.departureTerminal),
            gate: text(flight.departureGate),
            baggage: text(flight.baggageClaim),
            // Left out on purpose: anyone can read a Lock Screen.
            seat: nil,
            isSample: flight.isSample,
            updated: flight.lastUpdated,
            timesFrom: timesFrom(flight),
            boarding: flight.boardingStartsAt)
    }

    // MARK: - What is known

    /// The phase something reported, not the one the clock suggests.
    ///
    /// `Flight.effectivePhase` calls a flight "en route" once its departure
    /// time passes. Here that stays `.scheduled` until a schedule service or
    /// the aircraft's own signal says otherwise, and the widget words it as
    /// "due" in the meantime.
    static func phase(of flight: Flight, at now: Date) -> FlightSnapshot.Phase {
        switch flight.phase {
        case .cancelled: return .cancelled
        case .diverted: return .diverted
        default: break
        }
        // A sample's day is made up from the clock, so the clock is the source.
        if flight.isSample { return samplePhase(flight.stage(at: now).phase) }
        // Found parked at the destination: it has landed, though nobody can
        // say when, so there may be no live time to go with it.
        if flight.phase.isComplete { return .landed }
        guard hasLiveTimes(flight) else { return .scheduled }

        if let landed = flight.actualArrival, landed <= now { return .landed }
        if flight.phase == .enRoute { return .inAir }
        if let left = flight.actualDeparture, left <= now { return .inAir }
        return flight.phase == .boarding ? .boarding : .scheduled
    }

    private static func samplePhase(_ phase: FlightPhase) -> FlightSnapshot.Phase {
        switch phase {
        case .scheduled: return .scheduled
        case .boarding: return .boarding
        case .enRoute: return .inAir
        case .landed, .arrived: return .landed
        case .cancelled: return .cancelled
        case .diverted: return .diverted
        }
    }

    static func timesFrom(_ flight: Flight) -> FlightSnapshot.TimesSource {
        if hasLiveTimes(flight) { return .live }
        return flight.isScheduleProjected || flight.hasUsualTimes ? .timetable : .ticket
    }

    /// Whether anything live has ever answered about this flight: a lookup for
    /// its own date, or a position that moved one of its times.
    private static func hasLiveTimes(_ flight: Flight) -> Bool {
        if flight.isScheduleProjected { return false }
        return flight.isLiveData
            || flight.estimatedDeparture != nil || flight.actualDeparture != nil
            || flight.estimatedArrival != nil || flight.actualArrival != nil
    }

    private static func text(_ value: String?) -> String? {
        guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else { return nil }
        return trimmed
    }
}
