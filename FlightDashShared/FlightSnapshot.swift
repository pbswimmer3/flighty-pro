import Foundation

/// What the widgets and the Live Activity know about a flight.
///
/// The app writes a short list of these; the extension only ever reads them. A
/// widget has no database of airports, no network and a few milliseconds, so
/// everything it prints is worked out beforehand.
struct FlightSnapshot: Codable, Hashable, Identifiable {
    enum Phase: String, Codable {
        case scheduled, boarding, inAir, landed, cancelled, diverted
    }

    var id: UUID
    /// "DL 482"
    var number: String
    var airlineName: String
    var origin: String
    var destination: String
    var originCity: String
    var destinationCity: String
    var originTimeZone: String
    var destinationTimeZone: String

    var scheduledDeparture: Date
    var scheduledArrival: Date
    /// Best known times: actual, then estimated, then scheduled.
    var departure: Date
    var arrival: Date

    var phase: Phase
    var terminal: String?
    var gate: String?
    var baggage: String?
    var seat: String?
    var isSample: Bool
    /// When anything last told the app about this flight. Shown when it is old,
    /// because these times can only move while the app is running.
    var updated: Date

    // Added later, so both must stay optional: a widget can wake up to a list
    // written by the version before them.

    /// Where the times come from, which decides what may be said about them.
    enum TimesSource: String, Codable {
        /// Something live has answered about this flight.
        case live
        /// Typed in, or read off a pass, an email or a calendar.
        case ticket
        /// What this flight number usually does.
        case timetable
    }
    var timesFrom: TimesSource?

    /// When boarding is expected to start. The app works this out (long and
    /// international flights board earlier), so the widget doesn't have to.
    var boarding: Date?

    var departureDelayMinutes: Int { Int(departure.timeIntervalSince(scheduledDeparture) / 60) }
    var arrivalDelayMinutes: Int { Int(arrival.timeIntervalSince(scheduledArrival) / 60) }

    func progress(at date: Date) -> Double {
        switch phase {
        case .landed: return 1
        case .cancelled: return 0
        default:
            guard arrival > departure else { return 0 }
            return min(max(date.timeIntervalSince(departure) / arrival.timeIntervalSince(departure), 0), 1)
        }
    }

    /// Opens this flight in the app.
    var url: URL { URL(string: "flightdash://flight/\(id.uuidString)")! }

    /// The snapshot list, newest write wins. Upcoming and in-air flights only,
    /// soonest first.
    static func save(_ flights: [FlightSnapshot]) {
        guard let data = try? JSONEncoder().encode(flights) else { return }
        SharedKeychain.set(data, for: .widgetSnapshot)
    }

    static func load() -> [FlightSnapshot] {
        guard let data = SharedKeychain.data(for: .widgetSnapshot) else { return [] }
        return (try? JSONDecoder().decode([FlightSnapshot].self, from: data)) ?? []
    }
}
