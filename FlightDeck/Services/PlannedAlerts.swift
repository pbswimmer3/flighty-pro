import Foundation
import UserNotifications

/// The alerts that iOS delivers by itself: boarding, doors, landing, bags.
///
/// Two processes plan them, the app and the extension that iOS runs with an
/// alert from the live service. Both come here for what is due, when, and in
/// which words, so that neither leaves behind what the other would not.
enum PlannedAlerts {
    /// iOS keeps at most 64 pending local notifications per app and silently
    /// drops the rest. Staying under it deliberately, nearest first, means the
    /// alerts that get dropped are always the ones furthest away.
    static let maxPending = 56

    /// Every request this app creates is prefixed, so a cleanup can never
    /// touch anything it didn't schedule.
    static let prefix = "flightdeck."

    struct Alert {
        var identifier: String
        var date: Date
        var content: UNNotificationContent

        func request(from now: Date) -> UNNotificationRequest {
            UNNotificationRequest(
                identifier: identifier, content: content,
                trigger: UNTimeIntervalNotificationTrigger(timeInterval: max(date.timeIntervalSince(now), 1), repeats: false))
        }
    }

    private static func identifier(_ alert: FlightAlert, for flight: UUID) -> String { "\(prefix)\(flight.uuidString).\(alert.rawValue)" }

    /// Everything that can have been planned for a flight. An alert about a
    /// change has a longer name, so none of those is among them.
    static func identifiers(for flight: UUID) -> [String] {
        FlightAlert.allCases.filter(\.isScheduled).map { identifier($0, for: flight) }
    }

    /// What iOS is given to deliver by itself for this list, soonest first.
    static func list(for flights: [Flight], preferences: NotificationPreferences, now: Date = .now) -> [Alert] {
        let candidates = flights
            // A made-up flight must never buzz like a real one.
            .filter { $0.phase != .cancelled && $0.phase != .diverted && !$0.isSample }
            .flatMap { due(for: $0, preferences: preferences, now: now) }
            .sorted { $0.date < $1.date }
        return Array(candidates.prefix(maxPending))
    }

    /// Plans one flight anew and leaves the rest alone.
    ///
    /// The new ones go in before the old ones go. iOS may end the extension at
    /// any moment, and an alert too many is better than none.
    static func replace(for flight: Flight, preferences: NotificationPreferences, in center: any PlannedAlertCenter, now: Date) async {
        let own = Set(identifiers(for: flight.id))
        let waiting = await center.plannedIdentifiers()
        let others = waiting.filter { $0.hasPrefix(prefix) && !own.contains($0) }.count
        let new = list(for: [flight], preferences: preferences, now: now).prefix(max(maxPending - others, 0))
        for alert in new { try? await center.add(alert.request(from: now)) }
        let names = Set(new.map(\.identifier))
        center.removePendingNotificationRequests(withIdentifiers: waiting.filter { own.contains($0) && !names.contains($0) })
        // Removing returns before it is done. Asking again waits for it.
        _ = await center.plannedIdentifiers()
    }

    private static func due(for flight: Flight, preferences: NotificationPreferences, now: Date) -> [Alert] {
        // Nothing further out than a week: iOS's pending budget is small, and
        // a schedule that far ahead will have moved before it fires anyway.
        let horizon = now.addingTimeInterval(7 * 24 * 3600)
        var candidates: [Alert] = []

        func add(_ alert: FlightAlert, at date: Date, title: String, body: String) {
            guard preferences.allows(alert),
                  // The copy iOS held was just cleared, so one due in a few
                  // seconds has to go back too.
                  date > now,
                  date < horizon else { return }
            let content = UNMutableNotificationContent()
            content.title = title
            content.body = body
            content.sound = .default
            content.threadIdentifier = flight.id.uuidString   // one thread per flight
            content.interruptionLevel = alert.isTimeSensitive ? .timeSensitive : .active
            candidates.append(Alert(identifier: identifier(alert, for: flight.id), date: date, content: content))
        }

        let number = flight.displayNumber
        let route = "\(flight.originIATA) → \(flight.destinationIATA)"
        let gate = flight.departureGate.map { "Gate \($0) at \(flight.originIATA)." }
            ?? "Check the screens at \(flight.originIATA) for your gate."
        let departsLocal = Fmt.time(flight.bestDeparture, airportIATA: flight.originIATA)
        let arrivesLocal = Fmt.time(flight.bestArrival, airportIATA: flight.destinationIATA)

        add(.checkIn, at: flight.checkInOpensAt,
            title: "Check in for \(number)",
            body: "\(route) tomorrow, departing \(departsLocal). Check-in should be open now.")

        add(.boarding, at: flight.boardingStartsAt,
            title: "\(number) should be boarding",
            body: "\(gate) Departs \(departsLocal).")

        add(.gateClose, at: flight.gateClosesAt,
            title: "\(number) doors close soon",
            body: "\(gate) Departs \(departsLocal).")

        add(.departure, at: flight.bestDeparture,
            title: "\(number) is due to depart",
            body: "From \(flight.originIATA), landing \(arrivesLocal) at \(flight.destinationIATA).")

        // Seen on the ground already, it has nothing left to announce but bags.
        if !flight.phase.isComplete {
            add(.landingSoon, at: flight.bestArrival.addingTimeInterval(-3600),
                title: "\(number) should land in about an hour",
                body: "Arriving \(arrivesLocal) at \(flight.destinationIATA).")

            add(.landing, at: flight.bestArrival,
                title: "\(number) should be landing",
                body: "Due \(arrivesLocal) at \(flight.destinationIATA)."
                    + (flight.arrivalGate.map { " Gate \($0)." } ?? ""))
        }

        add(.bags, at: flight.bagsExpectedAt,
            title: flight.baggageClaim.map { "Bags at claim \($0)" } ?? "Bags should be out",
            body: "\(number) baggage at \(flight.destinationIATA) around now.")

        return candidates
    }
}

/// iOS's list of alerts to come, or a test's.
protocol PlannedAlertCenter {
    func plannedIdentifiers() async -> [String]
    func add(_ request: UNNotificationRequest) async throws
    func removePendingNotificationRequests(withIdentifiers identifiers: [String])
}

extension UNUserNotificationCenter: PlannedAlertCenter {
    func plannedIdentifiers() async -> [String] { await pendingNotificationRequests().map(\.identifier) }
}
