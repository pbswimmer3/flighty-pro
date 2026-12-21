import Foundation

/// Fills in recent punctuality for a route the bundled record doesn't cover.
///
/// `OnTimeHistory` answers for flights within the US. For anywhere else, a
/// schedule service (when there is one) can say how the same flight number did
/// on recent dates, sampled rather than fetched day by day so that a forecast
/// costs a dozen calls instead of sixty.
struct DelayHistoryBackfill {

    let provider: FlightDataProvider

    /// Past dates sampled when scanning a real provider: every third day for
    /// six weeks. Enough spread to catch a weekly pattern, cheap enough to run
    /// when a flight page opens.
    private static let providerSampleDays = Array(stride(from: 2, through: 44, by: 3))

    /// Pause between provider calls. RapidAPI free tiers rate-limit hard, and
    /// this is background work — nothing on screen is waiting for it.
    private static let pauseBetweenCalls: Duration = .milliseconds(350)

    // MARK: - Entry point

    /// Deliberately sequential. Fifteen simultaneous requests is a good way to
    /// get a 429 and learn nothing; the user isn't blocked on this either way.
    func observations(for flight: Flight, now: Date = .now) async -> [DelayObservation] {
        let calendar = Calendar.current
        let designator = "\(flight.airlineCode)\(flight.flightNumber)"
        var collected: [DelayObservation] = []

        for offset in Self.providerSampleDays {
            if Task.isCancelled { break }
            guard let date = calendar.date(byAdding: .day, value: -offset, to: now) else { continue }
            guard let results = try? await provider.searchFlights(number: designator, date: date) else {
                continue
            }
            // A designator can fly several segments a day; only the one that
            // walks the same route tells us anything about this flight.
            collected += results
                .filter { $0.originIATA == flight.originIATA
                          && $0.destinationIATA == flight.destinationIATA }
                .compactMap { DelayObservation(observed: $0, source: .provider, at: now) }

            try? await Task.sleep(for: Self.pauseBetweenCalls)
        }
        return collected
    }
}
