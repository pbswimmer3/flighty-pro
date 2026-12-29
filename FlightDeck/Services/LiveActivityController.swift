import ActivityKit
import Combine
import Foundation

/// The rules for Live Activities, kept apart from ActivityKit so they can be
/// tested.
enum LiveActivityPolicy {
    /// iOS ends an activity after eight hours, whatever the app wants.
    static let maximumLife: TimeInterval = 8 * 3600
    static let earliestStart: TimeInterval = 4 * 3600
    /// How long the last word on a cancelled flight stays on the Lock Screen.
    static let cancelledStays: TimeInterval = 30 * 60

    // MARK: - Starting

    enum Availability: Equatable {
        case ready
        case tooEarly(from: Date)
        /// Switched off for this app in iOS Settings.
        case turnedOff
        /// Landed, cancelled or diverted: nothing left to follow.
        case over
    }

    static func availability(of flight: FlightSnapshot, at now: Date, isAllowed: Bool) -> Availability {
        switch flight.moment(at: now) {
        case .down, .cancelled, .diverted: return .over
        case .ahead, .soon, .boarding, .underway: break
        }
        let from = flight.departure.addingTimeInterval(-earliestStart)
        if now < from { return .tooEarly(from: from) }
        return isAllowed ? .ready : .turnedOff
    }

    /// The line under the button. The eight-hour limit is explained only to
    /// the flights it cuts short.
    static func message(for availability: Availability, flight: FlightSnapshot, at now: Date) -> String {
        switch availability {
        case .over: return ""
        case .turnedOff: return "Live Activities are off for Flight Dash. You can turn them on in iOS Settings."
        case .tooEarly(let from):
            let time = "\(FlightWords.time(from, in: flight.originTimeZone)) \(flight.origin) time"
            let day = FlightWords.day(from, in: flight.originTimeZone, now: now)
            return "You can start this 4 hours before departure, \(day.lowercasedIfRelative) at \(time)."
        case .ready:
            let reachesLanding = flight.arrival.addingTimeInterval(-maximumLife)
            if now >= reachesLanding { return "Times update when you open Flight Dash." }
            if reachesLanding < flight.departure {
                let time = FlightWords.time(reachesLanding, in: flight.originTimeZone)
                return "iPhone ends this after 8 hours. Start it after \(time) \(flight.origin) time and it lasts until you land."
            }
            let into = FlightWords.short(minutes: Int((reachesLanding.timeIntervalSince(flight.departure) / 60).rounded(.up)))
            return "iPhone ends this after 8 hours, before you land. To see the landing too, start it again \(into) into the flight."
        }
    }

    static func runningMessage(for flight: FlightSnapshot, started: Date) -> String {
        let end = started.addingTimeInterval(maximumLife)
        guard end < flight.arrival else { return "Times update when you open Flight Dash." }
        let short = FlightWords.short(minutes: Int(flight.arrival.timeIntervalSince(end) / 60))
        return "iPhone ends this after 8 hours, about \(short) before you land. Start it again during the flight to see the landing."
    }

    // MARK: - Keeping it right

    enum Step: Equatable {
        case leave
        case update
        /// The number or route was edited. Those can't be updated.
        case replace
        /// Show the last word, then let the system take it away at this time.
        case finish(removeAt: Date)
        case removeNow
    }

    /// What one running activity needs. `flight` is `nil` once it's deleted.
    static func step(for flight: FlightSnapshot?, showing attributes: FlightActivityAttributes,
                     state: FlightActivityAttributes.ContentState, at now: Date) -> Step {
        guard let flight else { return .removeNow }
        if flight.phase == .cancelled { return .finish(removeAt: now.addingTimeInterval(cancelledStays)) }
        // Nothing wakes the app half an hour after landing, so the moment it
        // knows about the landing it hands the removal to the system.
        if now >= flight.endsAt { return .removeNow }
        if flight.phase == .landed { return .finish(removeAt: flight.endsAt) }
        // Moved to another day. It shows times without a date, so it would read
        // as today's flight.
        if flight.departure.timeIntervalSince(now) > FlightSnapshot.countdownLead { return .removeNow }
        guard attributes.describes(flight) else { return .replace }
        return needsUpdate(from: state, to: flight, showing: attributes, at: now) ? .update : .leave
    }

    /// New facts, a fresher "as of", or simply that time has moved the flight
    /// on: the words were chosen when the state was written.
    private static func needsUpdate(from state: FlightActivityAttributes.ContentState, to flight: FlightSnapshot,
                                    showing attributes: FlightActivityAttributes, at now: Date) -> Bool {
        var fresh = FlightActivityAttributes.ContentState(flight, at: now)
        fresh.updated = state.updated
        fresh.written = state.written
        if fresh != state || flight.updated.timeIntervalSince(state.updated) >= 5 * 60 { return true }
        let shown = FlightFace(flight: attributes.snapshot(state), now: state.written)
        let current = FlightFace(flight: flight, now: now)
        return shown.moment != current.moment || shown.status != current.status
    }
}

private extension String {
    /// "Today" and "Tomorrow" lose their capital mid-sentence; "Wed, Dec 23"
    /// keeps it.
    var lowercasedIfRelative: String { self == "Today" || self == "Tomorrow" ? lowercased() : "on \(self)" }
}

/// Starts, updates and ends the Live Activities.
///
/// The app is the only thing that can change one, and only while it runs.
/// Everything here is therefore driven by `sync`, called whenever the flights
/// change, when the app opens and when iOS grants it a background refresh.
@MainActor
final class LiveActivityController: ObservableObject {
    static let shared = LiveActivityController()

    typealias FlightActivity = Activity<FlightActivityAttributes>

    /// Flights on the Lock Screen now, and when each one was started.
    @Published private(set) var running: [UUID: Date] = [:]
    @Published private(set) var isAllowed = ActivityAuthorizationInfo().areActivitiesEnabled

    private let authorization = ActivityAuthorizationInfo()
    private var watchers: [String: Task<Void, Never>] = [:]
    private var allowedWatcher: Task<Void, Never>?
    /// Numbers each sync, so one that is still waiting on the system gives way
    /// to a newer one instead of finishing with older times.
    private var latestSync = 0

    private init() {}

    /// Pick up activities that outlived the last run. Call once at launch,
    /// before the first `sync`.
    func restore() {
        for activity in FlightActivity.activities { watch(activity) }
        refreshRunning()
        guard allowedWatcher == nil else { return }
        let updates = authorization.activityEnablementUpdates
        allowedWatcher = Task { [weak self] in
            for await isAllowed in updates { self?.isAllowed = isAllowed }
        }
    }

    /// Only works while the app is in the foreground; iOS refuses otherwise.
    /// Returns whether it is now showing.
    @discardableResult
    func start(_ flight: Flight, at now: Date = .now) -> Bool {
        let snapshot = SnapshotPublisher.snapshot(of: flight, at: now)
        if running[flight.id] != nil { return true }
        guard LiveActivityPolicy.availability(of: snapshot, at: now, isAllowed: isAllowed) == .ready else { return false }

        // One that iOS has already ended can sit on the Lock Screen for hours.
        // Two cards for one flight would be worse than none.
        let leftovers = FlightActivity.activities.filter { $0.attributes.flightID == flight.id }
        Task { for old in leftovers { await old.end(nil, dismissalPolicy: .immediate) } }
        return request(snapshot, at: now)
    }

    func stop(_ flightID: UUID) {
        running[flightID] = nil
        let activities = FlightActivity.activities.filter { $0.attributes.flightID == flightID }
        Task {
            for activity in activities { await activity.end(nil, dismissalPolicy: .immediate) }
            refreshRunning()
        }
    }

    /// Bring every activity in line with the list. Safe to call often: it does
    /// nothing when nothing needs doing.
    func sync(_ flights: [Flight], at now: Date = .now) async {
        latestSync += 1
        let mine = latestSync

        for activity in FlightActivity.activities where activity.activityState != .dismissed {
            guard mine == latestSync else { return }
            let flight = flights.first { $0.id == activity.attributes.flightID }
            let snapshot = flight.map { SnapshotPublisher.snapshot(of: $0, at: now) }
            let isRunning = activity.activityState == .active || activity.activityState == .stale
            // An ended one still on screen needs nothing more, unless its
            // flight was deleted.
            guard isRunning || snapshot == nil else { continue }

            let step = LiveActivityPolicy.step(for: snapshot, showing: activity.attributes,
                                               state: activity.content.state, at: now)
            switch step {
            case .leave:
                break
            case .update:
                if let snapshot { await activity.update(Self.content(snapshot, at: now)) }
            case .replace:
                await activity.end(nil, dismissalPolicy: .immediate)
                if let snapshot { request(snapshot, at: now) }
            case .finish(let removeAt):
                let last = snapshot.map { Self.content($0, at: now) }
                await activity.end(last, dismissalPolicy: .after(removeAt))
            case .removeNow:
                await activity.end(nil, dismissalPolicy: .immediate)
            }
        }
        refreshRunning()
    }

    // MARK: - ActivityKit

    @discardableResult
    private func request(_ snapshot: FlightSnapshot, at now: Date) -> Bool {
        let attributes = FlightActivityAttributes(snapshot, started: now)
        guard let activity = try? FlightActivity.request(attributes: attributes, content: Self.content(snapshot, at: now))
        else { return false }
        watch(activity)
        refreshRunning()
        return true
    }

    private static func content(_ snapshot: FlightSnapshot, at now: Date)
        -> ActivityContent<FlightActivityAttributes.ContentState> {
        ActivityContent(state: FlightActivityAttributes.ContentState(snapshot, at: now),
                        staleDate: snapshot.staleDate(from: now))
    }

    /// People can swipe an activity away, and iOS ends it after eight hours.
    /// Neither comes through the app, so listen for it.
    private func watch(_ activity: FlightActivity) {
        let id = activity.id
        guard watchers[id] == nil else { return }
        let updates = activity.activityStateUpdates
        watchers[id] = Task { [weak self] in
            for await _ in updates { self?.refreshRunning() }
            self?.watchers[id] = nil
        }
    }

    private func refreshRunning() {
        let active = FlightActivity.activities.filter { $0.activityState == .active || $0.activityState == .stale }
        let current = Dictionary(active.map { ($0.attributes.flightID, $0.attributes.started) }, uniquingKeysWith: max)
        if current != running { running = current }
    }
}
