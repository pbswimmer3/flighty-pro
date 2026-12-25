import ActivityKit
import Foundation

/// What a Live Activity carries: who the flight is, fixed when it starts, and
/// what may still change.
///
/// Only the app can update it, and only while the app is running. There is no
/// server to push from. So the state says when its times were last heard, and
/// `staleDate` tells the system when to stop taking them at face value.
struct FlightActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var phase: FlightSnapshot.Phase
        var scheduledDeparture: Date
        var scheduledArrival: Date
        var departure: Date
        var arrival: Date
        var boarding: Date?
        var terminal: String?
        var gate: String?
        var baggage: String?
        var timesFrom: FlightSnapshot.TimesSource?
        /// When anything last told the app about this flight.
        var updated: Date
        /// When the app wrote this state. The words on the activity are chosen
        /// then, so this tells the app when they need choosing again.
        var written: Date
    }

    var flightID: UUID
    var number: String
    var airlineName: String
    var origin: String
    var destination: String
    var originCity: String
    var destinationCity: String
    var originTimeZone: String
    var destinationTimeZone: String
    var isSample: Bool
    /// The system ends an activity eight hours after this.
    var started: Date
}

extension FlightActivityAttributes {
    init(_ flight: FlightSnapshot, started: Date) {
        self.init(flightID: flight.id, number: flight.number, airlineName: flight.airlineName,
                  origin: flight.origin, destination: flight.destination,
                  originCity: flight.originCity, destinationCity: flight.destinationCity,
                  originTimeZone: flight.originTimeZone, destinationTimeZone: flight.destinationTimeZone,
                  isSample: flight.isSample, started: started)
    }

    /// Attributes can't be updated, so an edited number or route needs a new
    /// activity.
    func describes(_ flight: FlightSnapshot) -> Bool {
        let fresh = FlightActivityAttributes(flight, started: started)
        return flightID == fresh.flightID && number == fresh.number && airlineName == fresh.airlineName
            && origin == fresh.origin && destination == fresh.destination
    }

    /// Put back together so the activity is drawn by the same code as the
    /// widgets.
    func snapshot(_ state: ContentState) -> FlightSnapshot {
        FlightSnapshot(id: flightID, number: number, airlineName: airlineName,
                       origin: origin, destination: destination,
                       originCity: originCity, destinationCity: destinationCity,
                       originTimeZone: originTimeZone, destinationTimeZone: destinationTimeZone,
                       scheduledDeparture: state.scheduledDeparture, scheduledArrival: state.scheduledArrival,
                       departure: state.departure, arrival: state.arrival,
                       phase: state.phase, terminal: state.terminal, gate: state.gate, baggage: state.baggage,
                       seat: nil, isSample: isSample, updated: state.updated,
                       timesFrom: state.timesFrom, boarding: state.boarding)
    }
}

extension FlightActivityAttributes.ContentState {
    init(_ flight: FlightSnapshot, at now: Date) {
        self.init(phase: flight.phase,
                  scheduledDeparture: flight.scheduledDeparture, scheduledArrival: flight.scheduledArrival,
                  departure: flight.departure, arrival: flight.arrival, boarding: flight.boarding,
                  terminal: flight.terminal, gate: flight.gate, baggage: flight.baggage,
                  timesFrom: flight.timesFrom, updated: flight.updated, written: now)
    }
}

extension FlightSnapshot {
    /// When a Live Activity showing this should stop being believed.
    ///
    /// The stale date is also the only redraw the system does without the app,
    /// so it falls no later than the next moment the wording would be wrong:
    /// "Departs in" at departure, "Lands in" at arrival. Live times go stale
    /// sooner, once nothing has checked them for a while. `nil` when nothing
    /// shown can change.
    func staleDate(from now: Date) -> Date? {
        // Ticket and timetable times never were live, so they don't go off.
        let isLive = !isSample && (timesFrom == .live || timesFrom == nil)
        let freshUntil: Date = isLive ? updated.addingTimeInterval(Self.staysFresh) : .distantFuture
        switch moment(at: now) {
        case .cancelled: return nil
        case .down where phase == .landed: return nil
        case .down: return now
        case .ahead, .soon, .boarding: return max(min(departure, freshUntil), now)
        case .underway: return max(min(arrival, freshUntil), now)
        case .diverted: return isLive ? max(freshUntil, now) : nil
        }
    }
}
