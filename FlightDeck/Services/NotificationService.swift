import Foundation
import UserNotifications

/// Flight alerts, delivered without a server.
///
/// The app has no push certificate and no backend. What *is* possible, and
/// what this does, is hand iOS the whole schedule up front as local
/// notifications: boarding, gate close, push-back, an hour before landing,
/// touchdown, bags. Those fire on time whether or not the app is running,
/// because the system owns them once they're scheduled.
///
/// The honest gap: **change** alerts (a new delay, a gate move, a
/// cancellation) can only be noticed while the app is awake to refresh. There
/// is no background push to wake it. Settings says so in as many words rather
/// than letting people assume they'll be told about a gate change from their
/// pocket. A flight followed live is the exception: `PushAlerts`.
@MainActor
final class NotificationService: ObservableObject {
    static let shared = NotificationService()

    @Published private(set) var authorization: UNAuthorizationStatus = .notDetermined
    /// What's currently handed to iOS — surfaced in Settings so the schedule
    /// isn't a black box.
    @Published private(set) var scheduledCount: Int = 0

    /// iOS keeps at most 64 pending local notifications per app and silently
    /// drops the rest. Staying under it deliberately, nearest first, means the
    /// alerts that get dropped are always the ones furthest away.
    private static let maxPending = 56

    /// Every request this app creates is prefixed, so a cleanup can never
    /// touch anything it didn't schedule.
    private static let prefix = "flightdeck."

    private let center = UNUserNotificationCenter.current()
    private let foregroundPresenter = ForegroundPresenter()

    /// Called with the flight whose alert was tapped. A tap can start the app,
    /// arriving before anyone is listening, so the last one is kept.
    var onOpen: ((UUID) -> Void)? {
        didSet {
            guard let id = tappedFlight, let onOpen else { return }
            tappedFlight = nil
            onOpen(id)
        }
    }
    private var tappedFlight: UUID?

    private init() {
        center.delegate = foregroundPresenter
        foregroundPresenter.onTap = { [weak self] id in
            guard let self else { return }
            if let onOpen = self.onOpen { onOpen(id) } else { self.tappedFlight = id }
        }
    }

    // MARK: - Authorization

    func refreshAuthorization() async {
        authorization = await center.notificationSettings().authorizationStatus
    }

    /// Returns whether alerts are usable afterwards. A second call once the
    /// user has denied does nothing — iOS only ever shows the prompt once, and
    /// the UI sends them to system Settings instead.
    @discardableResult
    func requestAuthorization() async -> Bool {
        do {
            let granted = try await center.requestAuthorization(options: [.alert, .sound, .badge])
            await refreshAuthorization()
            return granted
        } catch {
            await refreshAuthorization()
            return false
        }
    }

    var isAuthorized: Bool {
        authorization == .authorized || authorization == .provisional || authorization == .ephemeral
    }

    // MARK: - Scheduled alerts

    private var latestSync = 0
    private var syncing: Task<Void, Never>?

    /// Rebuild the entire pending schedule from the current flights.
    ///
    /// Idempotent by construction: everything this app scheduled is cleared and
    /// re-derived, so a flight that moved by an hour doesn't leave a stale
    /// boarding alert behind. Cheap enough to call on every store mutation.
    func sync(flights: [Flight], preferences: NotificationPreferences) async {
        // One at a time, and only the newest list counts. Overlapping passes
        // could leave behind an alert for a flight that was just deleted.
        latestSync += 1
        let mine = latestSync, previous = syncing
        let task = Task {
            await previous?.value
            guard mine == latestSync else { return }
            await rebuild(flights: flights, preferences: preferences)
        }
        syncing = task
        await task.value
    }

    private func rebuild(flights: [Flight], preferences: NotificationPreferences) async {
        let pending = await center.pendingNotificationRequests()
        let now = Date.now
        let ours = pending.map(\.identifier).filter { $0.hasPrefix(Self.prefix) }
        if !ours.isEmpty { center.removePendingNotificationRequests(withIdentifiers: ours) }

        guard preferences.isEnabled, isAuthorized else {
            scheduledCount = 0
            return
        }

        let candidates = planned(for: flights, preferences: preferences, now: now)
        for candidate in candidates {
            let trigger = UNTimeIntervalNotificationTrigger(
                timeInterval: max(candidate.date.timeIntervalSince(now), 1),
                repeats: false)
            let request = UNNotificationRequest(identifier: candidate.identifier,
                                                content: candidate.content,
                                                trigger: trigger)
            try? await center.add(request)
        }
        scheduledCount = candidates.count
    }

    /// What iOS is given to deliver by itself for this list, soonest first.
    func planned(for flights: [Flight], preferences: NotificationPreferences, now: Date = .now) -> [Candidate] {
        let candidates = flights
            // A made-up flight must never buzz like a real one.
            .filter { $0.phase != .cancelled && $0.phase != .diverted && !$0.isSample }
            .flatMap { scheduledRequests(for: $0, preferences: preferences, now: now) }
            .sorted { $0.date < $1.date }
        return Array(candidates.prefix(Self.maxPending))
    }

    struct Candidate {
        var identifier: String
        var date: Date
        var content: UNNotificationContent
    }

    private func scheduledRequests(for flight: Flight,
                                   preferences: NotificationPreferences,
                                   now: Date) -> [Candidate] {
        // Nothing further out than a week: iOS's pending budget is small, and
        // a schedule that far ahead will have moved before it fires anyway.
        let horizon = now.addingTimeInterval(7 * 24 * 3600)
        var candidates: [Candidate] = []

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
            candidates.append(Candidate(
                identifier: "\(Self.prefix)\(flight.id.uuidString).\(alert.rawValue)",
                date: date,
                content: content))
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

    // MARK: - Change alerts

    /// Deliver immediately. Only reachable while the app is running — see the
    /// note at the top of this file.
    func announce(_ changes: [FlightChange],
                  for flight: Flight,
                  preferences: NotificationPreferences) async {
        guard preferences.isEnabled, isAuthorized else { return }
        for change in changes where preferences.allows(change.alert) {
            let content = UNMutableNotificationContent()
            content.title = change.title
            content.body = change.body
            content.sound = .default
            content.threadIdentifier = flight.id.uuidString
            content.interruptionLevel = change.alert.isTimeSensitive ? .timeSensitive : .active
            // A nil trigger fires as soon as it's accepted; the UUID means two
            // identical changes seconds apart can't collapse into one.
            let request = UNNotificationRequest(
                identifier: "\(Self.prefix)\(flight.id.uuidString).\(change.alert.rawValue).\(UUID().uuidString)",
                content: content,
                trigger: nil)
            try? await center.add(request)
        }
    }

    // MARK: - Diagnostics

    /// Fires in five seconds so there's time to background the app and see it
    /// arrive the way a real alert would.
    func sendTestAlert() async {
        guard isAuthorized else { return }
        let content = UNMutableNotificationContent()
        content.title = "Flight Dash alerts are on"
        content.body = "This is what a boarding alert will look like."
        content.sound = .default
        let request = UNNotificationRequest(
            identifier: "\(Self.prefix)test.\(UUID().uuidString)",
            content: content,
            trigger: UNTimeIntervalNotificationTrigger(timeInterval: 5, repeats: false))
        try? await center.add(request)
    }

    func cancelAll() {
        center.removeAllPendingNotificationRequests()
        scheduledCount = 0
    }
}

/// Without a delegate, iOS suppresses notifications while the app is
/// foregrounded — which is exactly when someone sitting on the flight page
/// most wants to see the gate change.
///
/// With completion handlers, not `async`: iOS insists on the answer to a tap on
/// the main thread, and an `async` version gives it on another one, which ends
/// the app.
private final class ForegroundPresenter: NSObject, UNUserNotificationCenterDelegate {
    var onTap: (@MainActor (UUID) -> Void)?

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        // Every alert is threaded by its flight.
        let id = UUID(uuidString: response.notification.request.content.threadIdentifier)
        Task { @MainActor in
            if let id { onTap?(id) }
            completionHandler()
        }
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound, .list])
    }
}
