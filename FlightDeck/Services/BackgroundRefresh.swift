import BackgroundTasks
import Foundation

/// Asks iOS for a moment to check on a flight while the app is closed.
///
/// iOS decides when, and may never. Nothing the user is told depends on it:
/// timed alerts are scheduled ahead, and this only makes times fresher.
enum BackgroundRefresh {
    /// Also listed in `Config/FlightDeck-Info.plist`; iOS refuses any other.
    static let identifier = "com.personal.flightdeck.refresh"

    /// Before this there is nothing new to learn about a flight.
    static let leadTime: TimeInterval = 3 * 3600
    /// adsb.lol is run by volunteers and iOS rations these anyway.
    static let shortestGap: TimeInterval = 15 * 60

    /// When it's next worth looking, or `nil` with no real flight ahead.
    static func nextDate(for flights: [Flight], after now: Date) -> Date? {
        flights
            .filter { !$0.isSample && $0.phase != .cancelled && !$0.phase.isComplete && now < $0.archivesAt }
            .map { max($0.bestDeparture.addingTimeInterval(-leadTime), now.addingTimeInterval(shortestGap)) }
            .min()
    }

    static func schedule(for flights: [Flight], now: Date = .now) {
        schedule(at: nextDate(for: flights, after: now))
    }

    static func schedule(at date: Date?) {
        BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: identifier)
        guard let date else { return }
        let request = BGAppRefreshTaskRequest(identifier: identifier)
        request.earliestBeginDate = date
        // Throws in the simulator and when Background App Refresh is off.
        // Either way the app simply updates when it is opened.
        try? BGTaskScheduler.shared.submit(request)
    }
}
