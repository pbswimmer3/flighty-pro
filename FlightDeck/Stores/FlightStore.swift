import Foundation
import Combine

/// Source of truth for the user's tracked flights. Persists to a JSON file in
/// Application Support and periodically refreshes active flights.
@MainActor
final class FlightStore: ObservableObject {
    @Published private(set) var flights: [Flight] = []
    @Published var lastRefresh: Date?

    /// Advanced on a timer purely so time-based sectioning re-renders. Without
    /// it a flight that crosses its archive threshold while the app sits open
    /// would stay in Today until something else happened to publish a change.
    @Published private(set) var clock: Date = .now

    /// The flight just deleted, while it can still be taken back.
    @Published private(set) var lastRemoved: Flight?
    /// It was followed live until the app left the screen.
    private var letGo: UUID?

    private let settings: SettingsStore
    private let history: DelayHistoryStore
    private let fileURL: URL
    /// Until the log has been read, nothing may be written over it.
    private(set) var isLoaded = false
    private var isRefreshing = false
    private var refreshTimer: Timer?
    private var clockTimer: Timer?

    /// When each projected flight last asked the provider for its real
    /// schedule. In memory only: a relaunch is a fine reason to try again.
    private var lastConfirmationAttempt: [UUID: Date] = [:]

    /// The refresh timer fires every 90 seconds; a flight number that genuinely
    /// isn't in the feed yet would otherwise spend the free tier's monthly
    /// quota in a day.
    private static let confirmationRetryInterval: TimeInterval = 6 * 3600

    init(settings: SettingsStore, history: DelayHistoryStore, fileURL: URL = FlightStore.defaultFileURL) {
        self.settings = settings
        self.history = history
        self.fileURL = fileURL
        loadIfNeeded()
        Task { @MainActor [weak self] in
            guard let self, await self.confirmProjectedFlights() else { return }
            self.sort()
            self.save()
        }

        // Re-evaluate live flights every 90 seconds while the app is open.
        refreshTimer = Timer.scheduledTimer(withTimeInterval: 90, repeats: true) { [weak self] _ in
            Task { @MainActor in await self?.refreshActive() }
        }
        // Half-minute resolution on the "30 minutes after landing" rule is
        // plenty, and costs nothing.
        clockTimer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
    }

    deinit {
        refreshTimer?.invalidate()
        clockTimer?.invalidate()
    }

    /// Publish a new instant and sweep any flight that just finished into the
    /// punctuality record.
    private func tick() {
        clock = .now
        recordCompletedFlights()
        guard isLoaded, !ScreenshotMode.isActive else { return }
        // Time alone moves a Live Activity on, and ends it.
        let current = flights
        Task { await LiveActivityController.shared.sync(current) }
    }

    // MARK: - Mutations

    func add(_ flight: Flight) {
        guard !flights.contains(where: { $0.id == flight.id }) else { return }
        flights.append(flight)
        retireSamples()
        sort()
        save()
    }

    /// Add several at once (an import), skipping any already in the list.
    /// Returns how many were new.
    @discardableResult
    func add(_ incoming: [Flight]) -> Int {
        var known = Set(flights.map(Self.legKey))
        let new = incoming.filter { known.insert(Self.legKey($0)).inserted }
        guard !new.isEmpty else { return 0 }
        flights += new
        retireSamples()
        sort()
        recordCompletedFlights()
        save()
        return new.count
    }

    func contains(sameLegAs flight: Flight) -> Bool {
        let key = Self.legKey(flight)
        return flights.contains { Self.legKey($0) == key }
    }

    /// The same number on the same route on the same local day is one flight,
    /// however it was added.
    private static func legKey(_ flight: Flight) -> String {
        let day = FlightDraft.calendar(at: flight.originIATA)
            .dateComponents([.year, .month, .day], from: flight.scheduledDeparture)
        return "\(flight.airlineCode)\(flight.flightNumber) \(flight.originIATA)\(flight.destinationIATA) "
            + "\(day.year ?? 0)-\(day.month ?? 0)-\(day.day ?? 0) \(flight.isSample)"
    }

    /// Samples are there to show an empty app off. Once there is a real flight
    /// they are only something to mistake for one.
    private func retireSamples() {
        guard flights.contains(where: { !$0.isSample }) else { return }
        flights.removeAll(where: \.isSample)
    }

    /// Build 10 added another sample trip at every start, and saved them. One
    /// may have been asked for, more can't have been: `addSampleTrip` never
    /// repeats a flight.
    private func keepOneSampleTrip() {
        var seen: Set<String> = []
        let kept = Set(flights.filter(\.isSample)
            .sorted { $0.scheduledDeparture > $1.scheduledDeparture }
            .filter { seen.insert("\($0.displayNumber) \($0.originIATA)").inserted }
            .map(\.id))
        flights.removeAll { $0.isSample && !kept.contains($0.id) }
    }

    var showsSamples: Bool { flights.contains(where: \.isSample) }

    func removeSamples() {
        flights.removeAll(where: \.isSample)
        save()
    }

    func remove(_ flight: Flight) {
        guard let current = flights.first(where: { $0.id == flight.id }) else { return }
        flights.removeAll { $0.id == flight.id }
        lastRemoved = current
        save()
    }

    /// It can't be taken back any more, so nobody needs to follow it either.
    func forgetRemoved() async {
        guard lastRemoved != nil else { return }
        lastRemoved = nil
        // In a task of its own: whoever asked may be gone in a moment.
        await Task { await syncLive() }.value
    }

    /// The app is leaving the screen, and with it closed nothing would end a
    /// deleted flight's alerts. It is no longer followed, but it can still be
    /// taken back, with everything typed into it.
    func letGoOfRemoved() async {
        guard isLoaded, let live = settings.live, let removed = lastRemoved, live.isFollowing(removed) else { return }
        letGo = removed.id
        await Task { [flights] in await live.refresh(flights: flights) }.value
    }

    /// Tells the live service what became of the list. Not before the list is
    /// read: that would end every follow.
    func syncLive() async {
        guard isLoaded, let live = settings.live else { return }
        await live.refresh(flights: flights, removed: lastRemoved)
    }

    /// Replace a flight in place — used for user-supplied details the provider
    /// can't know, like the seat.
    func update(_ flight: Flight) {
        guard let idx = flights.firstIndex(where: { $0.id == flight.id }) else { return }
        flights[idx] = flight
        // Its day may be the thing that changed.
        sort()
        save()
    }

    // MARK: - Alerts

    /// Hand the whole upcoming schedule to iOS. Called after anything that
    /// could move a milestone; `NotificationService.sync` clears and rebuilds,
    /// so calling it too often is wasteful but never wrong.
    private func syncNotifications() {
        let snapshot = flights
        let preferences = settings.notifications
        keepFollowed()
        Task { await NotificationService.shared.sync(flights: snapshot, preferences: preferences) }
    }

    /// The followed flights, for the extension that comes with an alert. What
    /// isn't in the list any more it can't bring back.
    func keepFollowed() {
        guard isLoaded, !ScreenshotMode.isActive, let live = settings.live, live.isAvailable else { return }
        // Someone's own service goes first, and then nobody listens to this one.
        KeptFlights.keep(settings.ownService == nil ? flights.filter(live.hears) : [], preferences: settings.notifications)
    }

    /// Takes in what alerts brought while the app wasn't running, before anyone
    /// is asked: there may be no connection. Nothing is announced, because the
    /// alert has said it.
    func takeNews() {
        guard isLoaded, settings.ownService == nil, let live = settings.live, live.isInUse, let kept = KeptFlights.load() else { return }
        let updated = flights.map { live.keptNews(about: $0, in: kept) ?? $0 }
        guard updated != flights else { return }
        flights = updated
        sort()
        save()
    }

    /// Re-derive the alert schedule from outside, whenever the user changes
    /// notification settings.
    func refreshNotificationSchedule() {
        guard isLoaded else { return }
        syncNotifications()
    }

    /// Bring everything the app shows outside itself in line with the list:
    /// alerts, widgets and Live Activities. Not before the log is read, or an
    /// unread list would clear them all.
    func syncOutside() {
        guard isLoaded, !ScreenshotMode.isActive else { return }
        syncNotifications()
        SnapshotPublisher.publish(flights)
        let current = flights
        Task { await LiveActivityController.shared.sync(current) }
    }

    func setSeat(_ seat: String?, for flight: Flight) {
        guard var updated = flights.first(where: { $0.id == flight.id }) else { return }
        let trimmed = seat?.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        updated.seat = (trimmed?.isEmpty ?? true) ? nil : trimmed
        update(updated)
    }

    func addSampleTrip() {
        for f in DemoFlightProvider.sampleFlights() {
            // Skip duplicates by designator + origin.
            if !flights.contains(where: { $0.displayNumber == f.displayNumber && $0.originIATA == f.originIATA }) {
                flights.append(f)
            }
        }
        sort()
        save()
    }

    /// Put back a flight that was just deleted.
    func restore(_ flight: Flight) {
        lastRemoved = nil
        add(flight)
        guard letGo == flight.id else { return }
        letGo = nil
        settings.live?.wantBack(flight.id)
        Task { await syncLive() }
    }

    func clearAll() {
        flights.removeAll()
        lastRemoved = nil
        save()
    }

    // MARK: - Refresh

    /// iOS gave the closed app a few seconds.
    func refreshInBackground() async {
        // This process may have started before the first unlock, with every
        // alert switched on and no key, because no setting could be read.
        FreshInstall.clearLeftovers()
        settings.reload()
        settings.live?.reload()
        loadIfNeeded()
        takeNews()
        guard isLoaded else {
            // The phone hasn't been unlocked since it started. Try once more
            // later rather than never.
            BackgroundRefresh.schedule(at: .now.addingTimeInterval(BackgroundRefresh.shortestGap))
            return
        }
        // Before anything slow: iOS may end this at any moment, and without a
        // next one booked the app would stay silent until it is opened.
        BackgroundRefresh.schedule(for: flights)
        await NotificationService.shared.refreshAuthorization()
        await refreshActive()
        // Saving starts this without waiting. Cut off halfway, it would leave
        // the phone with its alerts cleared and not put back.
        await NotificationService.shared.sync(flights: flights, preferences: settings.notifications)
        SnapshotPublisher.publish(flights)
        await LiveActivityController.shared.sync(flights)
        BackgroundRefresh.schedule(for: flights)
        // A flight deleted just before the app was closed is still followed.
        await syncLive()
    }

    /// Refresh every flight that's in its live window.
    func refreshActive() async {
        // Requests are spaced out when the day's allowance runs low, and a
        // second round behind the first would only make both later.
        guard !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }
        takeNews()
        var changed = false
        for flight in flights where flight.isActive || settings.live?.isDue(flight) == true {
            guard let updated = try? await settings.provider(for: flight).refresh(flight: flight),
                  let idx = indexIfUntouched(flight)
            else { continue }
            let previous = flights[idx]
            flights[idx] = updated
            changed = true
            await announceChanges(from: previous, to: updated)
        }
        if await confirmProjectedFlights() { changed = true }
        lastRefresh = .now
        if changed { sort(); save() }
    }

    /// Swap projected schedules for real ones once the live feed can answer.
    ///
    /// A flight added months out carries a timetable copied from a nearer week
    /// (`ScheduleProjection`). The active-window refresh above only touches
    /// flights within hours of departure, which would leave a projection
    /// standing until the day of travel — so this pass asks as soon as the
    /// flight is inside the provider's live window, and keeps asking, slowly,
    /// until the answer is a real flight. Returns whether anything changed.
    private func confirmProjectedFlights(now: Date = .now) async -> Bool {
        guard let reach = settings.confirmsWithinDays else { return false }
        let due = flights.filter { flight in
            guard flight.isScheduleProjected, !flight.isActive,
                  AeroDataBoxProvider.daysAhead(of: flight.scheduledDeparture, now: now) <= reach
            else { return false }
            guard let last = lastConfirmationAttempt[flight.id] else { return true }
            return now.timeIntervalSince(last) >= Self.confirmationRetryInterval
        }
        guard !due.isEmpty else { return false }

        var changed = false
        for flight in due {
            lastConfirmationAttempt[flight.id] = now
            // Inside the window the provider never projects, so a result is
            // either the real flight or an error — but check anyway rather
            // than trade one guess for another.
            guard let updated = try? await settings.confirmingProvider(for: flight).refresh(flight: flight),
                  !updated.isScheduleProjected,
                  let idx = indexIfUntouched(flight)
            else { continue }
            let previous = flights[idx]
            flights[idx] = updated
            changed = true
            await announceChanges(from: previous, to: updated)
        }
        return changed
    }

    /// Where a flight is, unless it was deleted or changed while a request
    /// about it was out. An answer is a whole flight built on the old copy, so
    /// writing it then would undo a seat or a time someone just saved. The
    /// next refresh starts from the new copy.
    private func indexIfUntouched(_ asked: Flight) -> Int? {
        flights.firstIndex { $0.id == asked.id && $0 == asked }
    }

    enum RefreshResult { case updated, nothingNew, unreachable }

    /// Flights followed live, when someone is looking: the app was opened, or
    /// an alert was tapped.
    func refreshLive() async {
        takeNews()
        for flight in flights where settings.ownService == nil && settings.live?.isDue(flight, isAsked: true) == true {
            _ = await refresh(flight)
        }
    }

    @discardableResult
    func refresh(_ flight: Flight) async -> RefreshResult {
        guard let asked = flights.first(where: { $0.id == flight.id }) else { return .nothingNew }
        let updated: Flight
        do { updated = try await settings.provider(for: asked, isAsked: true).refresh(flight: asked) }
        catch FlightDataError.notFound { return .nothingNew }
        catch { return .unreachable }
        guard let idx = indexIfUntouched(asked) else {
            // Changed underneath: by its own position report, usually.
            return flights.contains { $0.id == flight.id && $0.lastUpdated > asked.lastUpdated } ? .updated : .nothingNew
        }
        let previous = flights[idx]
        flights[idx] = updated
        save()
        await announceChanges(from: previous, to: updated)
        return .updated
    }

    /// Live updates just began, with this as the first answer.
    func beginLive(_ first: Flight) {
        guard let idx = flights.firstIndex(where: { $0.id == first.id }) else { return }
        flights[idx] = first.keepingOwnDetails(of: flights[idx])
        sort()
        save()
    }

    /// Live updates ended. What is known stays, but from here on it is only as
    /// good as the day it was heard, and can be edited like any other.
    func endLive(_ id: UUID) {
        if let removed = lastRemoved, removed.id == id, !removed.hasFlown() { lastRemoved?.isLiveData = false }
        guard let idx = flights.firstIndex(where: { $0.id == id }), flights[idx].isLiveData, !flights[idx].hasFlown() else { return }
        flights[idx].isLiveData = false
        save()
    }

    /// The flight page already follows the aircraft every few seconds. Feeding
    /// that into the times saves a second request and keeps the page, the
    /// list and the alerts telling one story.
    func ingest(_ report: TrafficReport, for id: UUID) {
        guard let idx = flights.firstIndex(where: { $0.id == id }), !flights[idx].isSample,
              // A schedule service knows more than a position does.
              !settings.isKeptUpToDate(flights[idx]),
              let updated = LiveStatusEstimator.apply(report, to: flights[idx], at: .now)
        else { return }
        let previous = flights[idx]
        // An estimate that wobbles by seconds isn't news, and every save
        // rewrites the file and the whole alert schedule.
        guard previous.phase != updated.phase
                || previous.registration != updated.registration
                || abs(previous.bestArrival.timeIntervalSince(updated.bestArrival)) >= 60
                || abs(previous.bestDeparture.timeIntervalSince(updated.bestDeparture)) >= 60
        else { return }
        flights[idx] = updated
        save()
        Task { await announceChanges(from: previous, to: updated) }
    }

    /// A refresh is the only moment the app can notice a gate move or a new
    /// delay — there's no background push to tell it. Whatever the diff finds
    /// goes out as a notification immediately.
    private func announceChanges(from previous: Flight, to updated: Flight) async {
        let isFollowedLive = settings.live?.isFollowing(updated) == true && settings.ownService == nil
        // The service has sent these already.
        guard !(isFollowedLive && settings.live?.announces(updated.id) == true) else { return }
        let changes = FlightChange.between(previous, updated, isFollowedLive: isFollowedLive)
        guard !changes.isEmpty, !updated.isSample else { return }
        await NotificationService.shared.announce(changes,
                                                  for: updated,
                                                  preferences: settings.notifications)
    }

    // MARK: - Sections for the list UI

    /// Everything still ahead of the user or in the air — the live list.
    ///
    /// The dividing line is landing plus 30 minutes, not the calendar day: a
    /// red-eye that touches down at 06:00 shouldn't vanish at midnight while
    /// it's still in the air, and a flight that landed an hour ago shouldn't
    /// still be sitting at the top of the screen.
    var activeFlights: [Flight] {
        flights.filter { !$0.isArchived(at: clock) }
    }

    var todayFlights: [Flight] {
        activeFlights.filter { isToday($0) }
    }

    var upcomingFlights: [Flight] {
        activeFlights.filter { !isToday($0) }
    }

    /// Leaves today, or should have left already. The second half keeps an
    /// 11:50 PM departure on screen after midnight while it waits at the gate.
    private func isToday(_ flight: Flight) -> Bool {
        Calendar.current.isDate(flight.scheduledDeparture, inSameDayAs: clock) || flight.scheduledDeparture <= clock
            || flight.effectivePhase.isAirborne
    }

    /// Archived flights, newest first. A flight lands here automatically 30
    /// minutes after arrival — see `Flight.archivesAt`.
    var pastFlights: [Flight] {
        flights
            .filter { $0.isArchived(at: clock) }
            .sorted { $0.bestDeparture > $1.bestDeparture }
    }

    /// The next flight to leave, if any — the headline of the Flights tab.
    var nextFlight: Flight? {
        activeFlights
            .filter { !$0.effectivePhase.isComplete }
            .min { $0.bestDeparture < $1.bestDeparture }
    }

    // MARK: - Logbook

    /// Screenshot harness only (see `ScreenshotMode`): adds flights in memory,
    /// skipping any already present. Deliberately not persisted.
    func seedScreenshotFlights(_ seeds: [Flight]) {
        let have = Set(flights.map(\.id))
        flights += seeds.filter { !have.contains($0.id) }
        sort()
        recordCompletedFlights()
    }

    func passport(scope: PassportStats.Scope = .allTime) -> PassportStats {
        PassportStats.build(from: flights, scope: scope, now: clock)
    }

    // MARK: - Punctuality record

    /// Fold every finished flight into the delay history. Idempotent: the
    /// history store de-duplicates by leg and day.
    private func recordCompletedFlights(at now: Date = .now) {
        let finished = flights.filter { $0.phase == .cancelled || $0.hasFlown(at: now) }
        guard !finished.isEmpty else { return }
        let observations = finished.compactMap {
            DelayObservation(observed: $0, source: .flown, at: now)
        }
        history.ingest(observations)
    }

    // MARK: - Connection detection

    /// Flight pairs that look like connections: leg 1 arrives where leg 2
    /// departs, within the gap window in `ConnectionRules`. The upper bound
    /// matters — without it an overnight stay in a city reads as a layover.
    var detectedConnections: [(inbound: Flight, outbound: Flight)] {
        var pairs: [(Flight, Flight)] = []
        let minGap = TimeInterval(ConnectionRules.minGapMinutes * 60)
        let maxGap = TimeInterval(ConnectionRules.maxConnectionMinutes * 60)
        let sorted = flights.sorted { $0.scheduledDeparture < $1.scheduledDeparture }
        for (i, a) in sorted.enumerated() {
            for b in sorted.dropFirst(i + 1) {
                let gap = b.scheduledDeparture.timeIntervalSince(a.scheduledArrival)
                if a.destinationIATA == b.originIATA, gap > minGap, gap <= maxGap {
                    pairs.append((a, b))
                }
            }
        }
        return pairs
    }

    // MARK: - Persistence

    nonisolated static var defaultFileURL: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("flights.json")
    }

    private func sort() {
        flights.sort { $0.sortDate < $1.sortDate }
    }

    private func save() {
        guard isLoaded else { return }
        FlightFile.write(flights, to: fileURL)
        // Every path that changes a flight goes through here, which makes this
        // the one place alerts and widgets can't be forgotten.
        syncOutside()
    }

    /// Earlier versions advanced a flight typed in by hand by the clock alone
    /// and saved the result. Here a saved "landed" means something saw it land,
    /// so those go back to what is really known: the schedule. Everything this
    /// version learns records its source.
    private static func withoutClockworkPhase(_ flight: Flight) -> Flight {
        guard flight.source == nil, !flight.isLiveData, !flight.isSample,
              flight.phase != .cancelled, flight.phase != .diverted else { return flight }
        var flight = flight
        flight.phase = .scheduled
        return flight
    }

    /// Read the log, unless that has already worked.
    func loadIfNeeded() {
        guard !isLoaded, let stored = FlightFile.read(from: fileURL) else { return }
        isLoaded = true
        flights = stored.map(Self.withoutClockworkPhase)
        retireSamples()
        keepOneSampleTrip()
        sort()
        recordCompletedFlights()
    }
}
