import Foundation

enum FlightDataError: LocalizedError, Equatable {
    case notFound
    case missingAPIKey
    case network(String)
    /// The body came back in a shape we couldn't read. Carries a short excerpt
    /// so the screen can say *what* arrived instead of shrugging — the old
    /// "unexpected response" told nobody anything, least of all whether the
    /// problem was the date, the plan, or the flight number.
    case decoding(String?)
    /// The service answered, and its answer was an error message. Shown as-is:
    /// "date is out of range for your subscription" is far more useful than
    /// anything this app could infer.
    case service(String)
    /// The requested date is beyond what the live feed answers for, and the
    /// flight number didn't turn up this week either, so there was no
    /// timetable to project from.
    case dateOutOfRange
    /// The bundled timetable covers the larger US airlines' domestic flights.
    case notInTimetable
    /// The timetable doesn't have it, and the live service couldn't be asked.
    case notLookedUp
    /// The same, because of a limit. Says which, and what helps.
    case lookUpsUsed(String)

    var errorDescription: String? {
        switch self {
        case .notFound:
            return "No flight found for that number and date."
        case .missingAPIKey:
            return "AeroDataBox didn't accept your key. Check it in Settings."
        case .network(let msg):
            return "Network error: \(msg)"
        case .decoding(let excerpt):
            guard let excerpt, !excerpt.isEmpty else {
                return "The flight data service returned an empty response."
            }
            return "Couldn't read the flight data service's reply: \(excerpt)"
        case .service(let message):
            return message
        case .dateOutOfRange:
            return "The live feed doesn't have that date yet, and this flight number didn't turn up in this week's schedule to copy from. Check the number, or add it manually below."
        case .lookUpsUsed(let reason):
            return "\(reason) That number isn't in the built-in timetable, which covers flights within the US on \(OnTimeHistory.airlineNames). Or enter the times from your ticket and Flight Dash will follow it on the day."
        case .notInTimetable:
            return "That number isn't in the built-in timetable, which covers flights within the US on \(OnTimeHistory.airlineNames). Enter the times from your ticket and Flight Dash will follow it on the day."
        case .notLookedUp:
            return "The live service couldn't be asked just now, and that number isn't in the built-in timetable, which covers flights within the US on \(OnTimeHistory.airlineNames). Try again in a while, or enter the times from your ticket and Flight Dash will follow it on the day."
        }
    }

    /// Whether offering "add it manually" is the useful next step. A missing
    /// key or a dropped connection is worth fixing instead.
    var isWorthAddingManually: Bool {
        switch self {
        case .notFound, .decoding, .service, .dateOutOfRange, .notInTimetable, .notLookedUp, .lookUpsUsed: return true
        case .missingAPIKey, .network: return false
        }
    }
}

/// Where flight times and status come from. `OnDeviceProvider` is what every
/// install uses; `AeroDataBoxProvider` adds gates, delays and cancellations
/// when there is a key or a hosted service to ask.
protocol FlightDataProvider {
    /// Look up flights by designator (e.g. "DL 482" or "UA1")
    /// on a given calendar date (interpreted in the departure airport's zone
    /// by the backing service).
    func searchFlights(number: String, date: Date) async throws -> [Flight]

    /// Refresh a previously fetched flight. Returns an updated copy.
    func refresh(flight: Flight) async throws -> Flight
}
