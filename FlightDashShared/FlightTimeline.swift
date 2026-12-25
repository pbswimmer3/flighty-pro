import Foundation

/// Which flight a widget shows, and when that picture changes.
///
/// The system draws a widget ahead of time from a list of dates, so every
/// moment something on it will differ has to be known in advance.
enum FlightTimeline {
    /// Drawing further ahead than this is wasted: the app will have been opened
    /// or the widget reloaded by then.
    static let horizonDays = 4

    // MARK: - Which flight

    /// The flight to show at `date`: the soonest that isn't over. Samples only
    /// count while there are no real flights at all.
    static func next(in flights: [FlightSnapshot], at date: Date) -> FlightSnapshot? {
        let real = flights.filter { !$0.isSample }
        let current = (real.isEmpty ? flights : real)
            .filter { date < $0.endsAt }
            .sorted { $0.departure < $1.departure }
        return current.first { !stepsAside($0, for: current, at: date) }
    }

    /// Two cases where the soonest flight isn't the one that matters: it has
    /// landed and the connection is boarding, or it was cancelled and another
    /// flight out of the same airport has taken its place.
    private static func stepsAside(_ flight: FlightSnapshot, for others: [FlightSnapshot], at date: Date) -> Bool {
        others.contains { other in
            guard other.id != flight.id, other.phase != .cancelled else { return false }
            switch flight.moment(at: date) {
            case .down:
                let moment = other.moment(at: date)
                return other.departure > flight.departure && (moment == .boarding || moment == .underway)
            case .cancelled:
                return other.origin == flight.origin
                    && abs(other.departure.timeIntervalSince(flight.scheduledDeparture)) < 24 * 3600
            default:
                return false
            }
        }
    }

    // MARK: - When it changes

    /// `now`, then every later moment worth a redraw, soonest first.
    static func moments(for flights: [FlightSnapshot], from now: Date, limit: Int = 90) -> [Date] {
        let horizon = now.addingTimeInterval(TimeInterval(horizonDays) * 24 * 3600)
        let later = Set(flights.flatMap { changes(of: $0, from: now) }).filter { $0 > now && $0 <= horizon }
        return [now] + later.sorted().prefix(limit - 1)
    }

    /// When to ask for a new timeline. `nil` once nothing is left to show: the
    /// app reloads the widget as soon as there is.
    static func reloadDate(after moments: [Date], for flights: [FlightSnapshot]) -> Date? {
        guard let first = moments.first, let last = moments.last, next(in: flights, at: last) != nil else { return nil }
        return max(last, first.addingTimeInterval(15 * 60))
    }

    private static func changes(of flight: FlightSnapshot, from now: Date) -> [Date] {
        // "Tomorrow" becomes "Today" at midnight where the flight leaves from.
        let calendar = FlightWords.calendar(flight.originTimeZone)
        let today = calendar.startOfDay(for: now)
        let midnights = (1...horizonDays).compactMap { calendar.date(byAdding: .day, value: $0, to: today) }
            .filter { $0 < flight.endsAt }
        guard flight.phase != .cancelled else { return midnights + [flight.endsAt] }

        let departure = flight.departure
        var dates = midnights
        // Every ten minutes for the last three hours. The countdown on screen
        // runs by itself; the one VoiceOver reads is only as fresh as the entry.
        dates += stride(from: FlightSnapshot.soonLead, to: 0, by: -600).map { departure.addingTimeInterval(-$0) }
        // One redraw as each dash of the progress bar fills.
        let dashes = dashCount(for: flight.duration)
        dates += (1..<dashes).map { departure.addingTimeInterval(flight.duration * Double($0) / Double(dashes)) }

        dates.append(departure.addingTimeInterval(-FlightSnapshot.countdownLead))
        dates.append(flight.boardsAt)
        dates.append(departure)
        dates.append(departure.addingTimeInterval(FlightSnapshot.taxiOut))
        dates.append(flight.arrival)
        dates.append(flight.endsAt)
        // Where "As of 2:40 PM" appears.
        dates.append(flight.updated.addingTimeInterval(FlightSnapshot.staysFresh))
        return dates
    }

    /// The same rule as `DashBar.dashCount`, which belongs to a view and so to
    /// the main thread; a widget's timeline is built off it. A test keeps the
    /// two together.
    static func dashCount(for duration: TimeInterval) -> Int {
        let minutes = max(duration / 60, 0)
        let perDash: Double = minutes <= 300 ? 10 : minutes <= 600 ? 20 : 30
        return min(max(Int((minutes / perDash).rounded()), 3), 36)
    }

    // MARK: - Smart Stack

    /// How much a Smart Stack should want this on top.
    static func relevance(of flight: FlightSnapshot?, at date: Date) -> Float {
        switch flight?.moment(at: date) {
        case nil: return 0
        case .ahead: return 10
        case .soon, .cancelled, .diverted: return 60
        case .boarding, .underway, .down: return 100
        }
    }
}

extension FlightSnapshot {
    static let widgetKind = "NextFlight"

    /// The saved list, or `nil` when there isn't one to read: the app has never
    /// run, or the phone restarted and hasn't been unlocked yet. That is not
    /// the same as having no flights, and the widget must not say it is.
    static func stored() -> [FlightSnapshot]? {
        SharedKeychain.data(for: .widgetSnapshot)
            .flatMap { try? JSONDecoder().decode([FlightSnapshot].self, from: $0) }
    }
}
