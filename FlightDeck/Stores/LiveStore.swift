import Foundation

/// One flight the service follows for this phone.
struct LiveFollow: Codable, Equatable {
    enum Kind: String, Codable { case free, paid }
    /// `waiting`: still too far ahead for anyone to have live data about it.
    enum State: String, Codable { case live, waiting }

    /// The service's name for it.
    var id: String
    var kind: Kind
    var state: State
    /// What was asked for, and what the service still calls it.
    var leg: String
    /// The same flight as the service last described it. An airline can move
    /// one past midnight; that isn't someone changing it in the app.
    var movedTo: String?

    func covers(_ leg: String) -> Bool { leg == self.leg || leg == movedTo }
}

/// Which flights are followed live, and everything said to the service.
///
/// `isAvailable` is false without a server address. Nothing here then does
/// anything, and nothing about it is shown.
@MainActor
final class LiveStore: ObservableObject {
    @Published private(set) var follows: [UUID: LiveFollow] = [:] {
        didSet { if follows.keys != oldValue.keys { onFollowsChange() } }
    }
    /// Whether the service holds anything about this phone: it does from the
    /// first search or follow until that is deleted.
    @Published private(set) var isKnown = false
    /// Whether a flight was ever followed. Before that, nothing is looked up
    /// that the person didn't look up themselves.
    @Published private(set) var hasFollowed = false
    /// `nil` until the service has said so. It isn't asked before someone wants
    /// a flight looked up or followed.
    @Published private(set) var freeLeft: Int?
    /// Whether the last request got an answer.
    @Published private(set) var isReachable = true
    /// The service answers but takes on nothing new: switched off, or the
    /// month's budget is used.
    @Published private(set) var isFull = false
    /// Live flights a subscription includes, counted in the month they leave.
    @Published private(set) var flightsPerMonth = LiveStore.usualFlightsPerMonth
    /// How many of them are used, by month ("2027-01").
    @Published private(set) var usedInMonth: [String: Int] = [:]
    /// A source that asks to be named next to its data, by flight.
    @Published private(set) var credits: [UUID: String] = [:]

    /// The service sends alerts to this phone itself, so the app doesn't. Kept,
    /// because an alert is often what starts the app.
    @Published private(set) var sendsAlerts = false
    /// What it was last told about where and which.
    private var alertSetup: LiveClient.AlertSetup?

    /// Waits, not for long, until the App Store has said what was bought. On a
    /// new iPhone that takes a moment, and a subscriber would lose a free flight.
    var purchasesAreKnown: () async -> Void = {}

    /// Called with the first live answer about a flight.
    var onBegin: (Flight) -> Void = { _ in }
    /// Called for a flight that is no longer followed.
    var onEnd: (UUID) -> Void = { _ in }

    /// Called when a flight began or ceased to be followed.
    var onFollowsChange: () -> Void = {}

    /// The subscription, if there is or was one. Set by the app.
    private(set) var purchase: LivePlanStore.Proof?
    private(set) var isSubscribed = false
    /// Flights that the service has counted for good, as it said last. It counts
    /// each once, so these can be followed again without using another.
    private var counted: Set<String> = []
    /// What stopped flights were followed as.
    private var stopped: [UUID: LiveFollow] = [:]
    /// Flights a subscriber chose not to follow.
    private var declined: Set<UUID> = []
    /// Flights to follow again: deleted, let go of, and taken back.
    private var wanted: Set<UUID> = []
    /// When a flight couldn't be followed by itself, so it isn't tried at every
    /// opening of the app.
    private var failedAt: [UUID: Date] = [:]
    /// Flights the service didn't know when the app asked by itself, and when.
    /// Each question is one of the month's look-ups, so one a day has to do,
    /// also when iOS has ended the app in between.
    private var unknownAt: [String: Date] = [:]

    private let client: LiveClient?
    private let proof: () async -> String?
    private let defaults: UserDefaults
    private let now: () -> Date
    /// Follows to end once the service can be reached.
    private var stops: [String] = []
    /// Flights asked for without hearing back, and when. The service may have
    /// started them, and a free one may be counted.
    private var unsure: [UUID: Date] = [:]
    /// How long the service may still be working on one of those.
    private static let settling: TimeInterval = 120
    private var askedAt: [UUID: Date] = [:]
    private var heardAt: [UUID: Date] = [:]
    private var isRefreshing = false
    /// Whether anything saved was found, or has been saved since.
    private var hasRead = false
    /// The last follow or stop that was sent.
    private var turn: Task<Void, Never>?
    /// The list changed while the last one was still being worked through.
    private var next: (flights: [Flight], removed: Flight?)?

    static let freeFlights = 2
    /// The service keeps this many per person.
    static let mostFollows = 20
    /// Until the service has said it. `FLIGHTS_PER_BUYER` in server/wrangler.toml.
    static let usualFlightsPerMonth = 10

    init(client: LiveClient? = LiveService.address.map { LiveClient(address: $0) }, defaults: UserDefaults = .standard,
         proof: @escaping () async -> String? = LiveService.deviceProof, now: @escaping () -> Date = { .now }) {
        self.client = client
        self.defaults = defaults
        self.proof = proof
        self.now = now
        read()
    }

    /// iOS can start the app before the iPhone is first unlocked, when nothing
    /// saved can be read. Called with the other settings' `reload()`, so that
    /// a stopped flight isn't taken for a new one.
    func reload() {
        if isAvailable, !hasRead || !isKnown { read() }
    }

    private func read() {
        hasRead = defaults.object(forKey: Keys.follows) != nil
        isKnown = SharedKeychain.string(for: .livePass) != nil
        // A backup brings this to a new iPhone, but not the pass, and the
        // service's alerts still go to the old one.
        sendsAlerts = isKnown && defaults.bool(forKey: Keys.sends)
        hasFollowed = defaults.bool(forKey: Keys.followed)
        follows = defaults.data(forKey: Keys.follows).flatMap { try? JSONDecoder().decode([UUID: LiveFollow].self, from: $0) } ?? [:]
        stops = defaults.stringArray(forKey: Keys.stops) ?? []
        // On another iPhone, a backup's word for what was counted isn't true.
        counted = isKnown ? Set(defaults.stringArray(forKey: Keys.counted) ?? []) : []
        stopped = (isKnown ? defaults.data(forKey: Keys.stopped) : nil).flatMap { try? JSONDecoder().decode([UUID: LiveFollow].self, from: $0) } ?? [:]
        unknownAt = defaults.dictionary(forKey: Keys.unknown) as? [String: Date] ?? [:]
        freeLeft = defaults.object(forKey: Keys.freeLeft) as? Int
        flightsPerMonth = defaults.object(forKey: Keys.flightsPerMonth) as? Int ?? Self.usualFlightsPerMonth
        usedInMonth = defaults.dictionary(forKey: Keys.usedInMonth) as? [String: Int] ?? [:]
        declined = Set((defaults.stringArray(forKey: Keys.declined) ?? []).compactMap(UUID.init))
        unsure = defaults.data(forKey: Keys.unsure).flatMap { try? JSONDecoder().decode([UUID: Date].self, from: $0) } ?? [:]
    }

    private enum Keys {
        static let follows = "liveFollows", stops = "liveStops", stopped = "liveStopped", counted = "liveCounted", unknown = "liveUnknown", freeLeft = "liveFreeLeft", declined = "liveDeclined", unsure = "liveUnsure", shown = "liveShownPurchase", alerts = "liveAlerts"
        static let flightsPerMonth = "liveFlightsPerMonth", usedInMonth = "liveUsedInMonth", sends = "liveSendsAlerts", followed = "liveHasFollowed"
    }

    var isAvailable: Bool { client != nil }
    var isInUse: Bool { isAvailable && !follows.isEmpty }

    func isFollowing(_ flight: Flight) -> Bool { isAvailable && follows[flight.id] != nil }

    /// Whether what the service says is about this flight: not when it was
    /// changed into another one a moment ago.
    func hears(about flight: Flight) -> Bool { isAvailable && follows[flight.id]?.covers(Self.leg(of: flight)) == true }

    /// Whether following it could still tell anyone something.
    func canFollow(_ flight: Flight) -> Bool {
        isAvailable && !flight.isSample && flight.timesAreGuessed != true && flight.phase != .cancelled && !flight.phase.isComplete
            && now() < flight.bestArrival && flight.scheduledDeparture < now().addingTimeInterval(360 * 86_400)
    }

    /// Whether the subscription has no live flight left for the month this one
    /// leaves in. One that is followed goes on, and one that was stopped may
    /// be counted already: the service knows.
    func isMonthUsed(for flight: Flight) -> Bool {
        isSubscribed && follows[flight.id] == nil && !isCounted(flight) && !declined.contains(flight.id) && !wanted.contains(flight.id) && used(inMonthOf: flight) >= flightsPerMonth
    }
    func used(inMonthOf flight: Flight) -> Int { usedInMonth[Self.month(of: flight)] ?? 0 }
    var usedThisMonth: Int { usedInMonth[String(Self.day(of: now(), in: Calendar(identifier: .gregorian)).prefix(7))] ?? 0 }

    /// Whether the service has counted this flight already, so that following it
    /// uses nothing more: it was followed before, or it is in the list twice.
    func isCounted(_ flight: Flight) -> Bool { known(flight) != nil }

    /// What the service calls a flight that it has counted. Until it hears of a
    /// stop, it goes on with that one.
    private func known(_ flight: Flight) -> String? {
        let leg = Self.leg(of: flight)
        func isStopping(_ follow: LiveFollow) -> Bool { stops.contains(follow.id) }
        // Moved past midnight, it has the date of the next day's flight. So only
        // the flight itself can be known by another day than its own.
        if let own = follows[flight.id] ?? stopped[flight.id], own.covers(leg),
           follows[flight.id] != nil || counted.contains(own.leg) || isStopping(own) { return own.leg }
        let isKnown = counted.contains(leg) || follows.values.contains { $0.leg == leg } || stopped.values.contains { $0.leg == leg && isStopping($0) }
        return isKnown ? leg : nil
    }

    // MARK: - Following

    /// Starts live updates for a flight. Returns it with what is known now, or
    /// `nil` when that comes later.
    @discardableResult
    func follow(_ flight: Flight) async throws -> Flight? {
        guard isAvailable else { throw LiveError.unavailable }
        declined.remove(flight.id)
        save()
        if !isSubscribed { await purchasesAreKnown() }
        // A subscriber's flights are followed by themselves, this one too by now.
        guard follows[flight.id] == nil else { return nil }
        await showPurchase()
        // A subscriber needs no free flight, and so no word from Apple. Someone
        // whose subscription ran out unnoticed does.
        let device = await proof()
        // It goes on calling a flight by the day it was first followed for.
        let current = Self.leg(of: flight), leg = known(flight) ?? current, name = Self.parts(of: leg)
        let request = LiveClient.FollowRequest(
            number: name[0], day: name[1], from: name[2], to: name[3],
            flight: flight.id.uuidString, departure: flight.scheduledDeparture, arrival: flight.scheduledArrival, device: device)
        do {
            let made = try await inTurn { [self] in
                let made = try await askToFollow(request)
                // The service goes on with a follow it still has. A stop for that
                // one, waiting for a connection, would end this.
                stops.removeAll { $0 == made.id }
                // The same flight, deleted a moment ago or twice in the list. It
                // can't be followed for both: ending one would end the other.
                for (other, follow) in follows where follow.id == made.id && other != flight.id {
                    declined.insert(other)
                    end(other)
                }
                unsure[flight.id] = nil
                wanted.remove(flight.id)
                stopped = stopped.filter { $0.value.leg != leg }
                follows[flight.id] = LiveFollow(id: made.id, kind: made.kind?.value ?? (isSubscribed ? .paid : .free),
                                                state: made.state?.value ?? (made.flight == nil ? .waiting : .live), leg: leg, movedTo: leg == current ? nil : current)
                hasFollowed = true
                save()
                return made
            }
            await readStatus()
            guard let found = made.flight.flatMap(AeroDataBoxProvider.convert).flatMap({ [$0].answer(about: flight) }) else { return nil }
            hear(made.flight, about: flight.id)
            let first = found.keepingOwnDetails(of: flight)
            keepName(of: first)
            onBegin(first)
            return first
        } catch {
            // Whatever this phone remembers of it, the service has not counted it.
            if [.trialUsed, .monthLimit].contains(error as? LiveError) {
                counted.remove(leg)
                stopped = stopped.filter { $0.value.leg != leg }
            }
            if case LiveError.trialUsed = error { freeLeft = 0 }
            if case LiveError.monthLimit = error { usedInMonth[Self.month(of: flight)] = max(used(inMonthOf: flight), flightsPerMonth) }
            unsure[flight.id] = if case LiveError.unavailable = error { now() } else { nil }
            save()
            throw error
        }
    }

    private func askToFollow(_ request: LiveClient.FollowRequest) async throws -> LiveClient.Followed {
        do {
            return try await ask { try await $0.follow(request, pass: $1) }
        } catch LiveError.trialUsed where isSubscribed {
            // Paid for, and the service doesn't know: a renewal it hasn't
            // heard of, or a pass from before the purchase. Show it once more.
            defaults.removeObject(forKey: Keys.shown)
            guard await showPurchase() else { throw LiveError.trialUsed }
            return try await ask { try await $0.follow(request, pass: $1) }
        }
    }

    /// One follow or stop after the other. Whichever reached the service last
    /// would count, and that needn't be the last one asked for.
    private func inTurn<T: Sendable>(_ work: @escaping @MainActor () async throws -> T) async throws -> T {
        let before = turn
        let mine = Task { await before?.value; return try await work() }
        turn = Task { _ = try? await mine.value }
        return try await mine.value
    }

    /// Takes a flight up again that was let go of when it was deleted.
    func wantBack(_ id: UUID) { if isAvailable { wanted.insert(id) } }

    func stop(_ id: UUID) async {
        guard let follow = follows[id] else { return }
        declined.insert(id)
        letGo(follow, of: id)
        await sendStops()
        await readStatus()
    }

    private func letGo(_ follow: LiveFollow, of id: UUID) {
        stops.append(follow.id)
        stopped[id] = follow
        end(id)
    }

    /// The service forgets a flight two days after it lands. By its first day,
    /// that is at the latest four days later.
    private func forgetWhatIsOver() {
        let long = Self.day(of: now().addingTimeInterval(-4 * 86_400), in: Calendar(identifier: .gregorian))
        func isOver(_ leg: String) -> Bool { Self.parts(of: leg)[1] < long }
        guard counted.contains(where: isOver) || unknownAt.keys.contains(where: isOver) || stopped.values.contains(where: { isOver($0.leg) }) else { return }
        unknownAt = unknownAt.filter { !isOver($0.key) }
        counted = counted.filter { !isOver($0) }
        stopped = stopped.filter { !isOver($0.value.leg) }
        save()
    }

    private func end(_ id: UUID) {
        follows[id] = nil
        heardAt[id] = nil
        askedAt[id] = nil
        credits[id] = nil
        save()
        onEnd(id)
    }

    private func sendStops() async {
        guard !stops.isEmpty else { return }
        try? await inTurn { [self] in
            // Any of them may have been followed again meanwhile.
            for id in stops where stops.contains(id) {
                try await ask { try await $0.stop(id, pass: $1) }
                stops.removeAll { $0 == id }
            }
        }
        save()
    }

    /// Brings both sides in line. Called when the app opens, and does nothing
    /// for someone who has never used it.
    func refresh(flights: [Flight], removed: Flight? = nil) async {
        forgetWhatIsOver()
        guard isAvailable, isInUse || !stops.isEmpty || !unsure.isEmpty || !waiting(in: flights).isEmpty else { return }
        guard !isRefreshing else { next = (flights, removed); return }
        isRefreshing = true
        await bringInLine(flights, removed)
        while let latest = next {
            next = nil
            await bringInLine(latest.flights, latest.removed)
        }
        isRefreshing = false
    }

    private func bringInLine(_ flights: [Flight], _ removed: Flight?) async {
        // A deleted flight can be brought back for a few seconds.
        for (id, follow) in follows where id != removed?.id {
            guard let flight = flights.first(where: { $0.id == id }), follow.covers(Self.leg(of: flight)) else {
                letGo(follow, of: id)
                continue
            }
        }
        await showPurchase()
        await sendStops()
        await readStatus(settling: flights)
        await sendStops()
        await followAll(flights)
    }

    /// A subscription covers every flight ahead, soonest first.
    private func waiting(in flights: [Flight]) -> [Flight] {
        guard isSubscribed || !wanted.isEmpty else { return [] }
        return flights
            .filter { canFollow($0) && follows[$0.id] == nil && !isMonthUsed(for: $0) }
            .filter { wanted.contains($0.id) || isSubscribed && !declined.contains($0.id) }
            .filter { wanted.contains($0.id) || now().timeIntervalSince(failedAt[$0.id] ?? .distantPast) > 6 * 3600 && !isUnknown($0) }
            .sorted { $0.scheduledDeparture < $1.scheduledDeparture }
    }

    /// Whether the service said today that it doesn't know this flight. Not asked
    /// before someone's own search or tap.
    func isUnknown(_ flight: Flight) -> Bool {
        now().timeIntervalSince(unknownAt[Self.leg(of: flight)] ?? .distantPast) < 86_400
    }

    func noteUnknown(_ flight: Flight) {
        unknownAt[Self.leg(of: flight)] = now()
        save()
    }

    private func followAll(_ flights: [Flight]) async {
        guard isReachable, !isFull else { return }
        for flight in waiting(in: flights).prefix(max(0, Self.mostFollows - follows.count)) where !isMonthUsed(for: flight) {
            do { try await follow(flight) }
            // The next month may still have room.
            catch LiveError.monthLimit { continue }
            catch LiveError.notFound { noteUnknown(flight) }
            catch LiveError.outOfReach { failedAt[flight.id] = now() }
            // Anything else would be the answer for the next one too.
            catch {
                if (error as? LiveError) != .unavailable { wanted.remove(flight.id) }
                failedAt[flight.id] = now()
                return
            }
        }
    }

    /// The subscription began, was renewed, ended or was refunded.
    func use(_ purchase: LivePlanStore.Proof?, isActive: Bool) async {
        self.purchase = purchase
        isSubscribed = isActive
        // Someone the service knows nothing about is left alone until there is
        // a flight to follow. That is also anyone who had their data deleted.
        guard isInUse || isKnown, await showPurchase() else { return }
        await readStatus()
    }

    /// Shows the service a purchase it hasn't seen: the pass is what it knows
    /// the purchase by, so without one none was shown, whatever a backup says.
    /// Tried again at every chance until it has worked. Returns whether it was
    /// shown just now.
    @discardableResult
    private func showPurchase() async -> Bool {
        guard let client, let purchase, !isKnown || defaults.string(forKey: Keys.shown) != purchase.id,
              (try? await newPass(client)) != nil else { return false }
        failedAt = [:]
        return true
    }

    /// Whether the service is there and taking on flights, before money is
    /// asked for it. Someone it doesn't know yet stays unknown.
    func checkService() async {
        guard let client else { return }
        guard !isKnown else { return await readStatus() }
        do {
            let about = try await client.about()
            isReachable = true
            isFull = about.service != "working"
            flightsPerMonth = about.plan.flightsPerMonth
            save()
        } catch {
            isReachable = false
        }
    }

    /// - Parameter flights: the whole list, to settle what was asked for
    ///   without an answer.
    private func readStatus(settling flights: [Flight]? = nil) async {
        guard let status = try? await ask({ try await $0.status(pass: $1) }) else { return }
        freeLeft = status.free.left
        isFull = status.service != "working"
        if let plan = status.plan { flightsPerMonth = plan.flightsPerMonth }
        usedInMonth = status.subscription?.months ?? [:]
        counted = Set((status.counted ?? []).map { Self.leg($0.number, $0.day, $0.from, $0.to) })
        // It has lost track of the purchase, so the next chance shows it again.
        if isSubscribed, status.subscription == nil { defaults.removeObject(forKey: Keys.shown) }
        let known = Dictionary(status.follows.compactMap(\.value).map { ($0.id, $0) }) { $1 }
        for (id, follow) in follows {
            // Ended over there: landed two days ago, or no longer paid for.
            guard let current = known[follow.id] else { end(id); continue }
            if let state = current.state { follows[id]?.state = state }
        }
        if let flights { settle(flights, with: status) }
        save()
    }

    /// The answer never came, but the service follows it: take it up, or end
    /// it if the flight is gone by now.
    private func settle(_ flights: [Flight], with status: LiveClient.Status) {
        for found in status.follows.compactMap(\.value) where !stops.contains(found.id) && !follows.values.contains(where: { $0.id == found.id }) {
            guard let id = found.flight.flatMap(UUID.init), follows[id] == nil, let kind = found.kind, let state = found.state else { continue }
            if let flight = flights.first(where: { $0.id == id }) {
                follows[id] = LiveFollow(id: found.id, kind: kind, state: state, leg: Self.leg(of: flight))
                hasFollowed = true
            } else {
                stops.append(found.id)
            }
            unsure[id] = nil
        }
        unsure = unsure.filter { now().timeIntervalSince($0.value) < Self.settling }
    }

    /// Deletes what the service holds about this phone.
    func forgetMe() async -> Bool {
        guard isAvailable else { return true }
        if SharedKeychain.string(for: .livePass) != nil {
            do { try await ask { try await $0.forget(pass: $1) } } catch { return false }
        }
        // A subscription would otherwise send them all again at the next start.
        declined.formUnion(follows.keys)
        follows.keys.forEach(end)
        stops = []
        counted = []
        stopped = [:]
        unknownAt = [:]
        unsure = [:]
        // `freeLeft` stays: Apple goes on counting the free flights of this
        // iPhone, and nobody should be promised them again.
        usedInMonth = [:]
        sendsAlerts = false
        hasFollowed = false
        alertSetup = nil
        save()
        KeptFlights.clear()
        defaults.removeObject(forKey: Keys.shown)
        SharedKeychain.set(nil as String?, for: .livePass)
        isKnown = false
        return true
    }

    // MARK: - Alerts with the app closed

    /// - Parameter address: Apple's for this app on this iPhone, or `nil` for
    ///   no alerts from the service.
    func setAlerts(address: String?, preferences: NotificationPreferences) async {
        // A phone that never had any has nothing to call off.
        guard isAvailable, SharedKeychain.string(for: .livePass) != nil, address != nil || alertSetup != nil || defaults.bool(forKey: Keys.alerts) else { return }
        #if DEBUG
        let env = "development"
        #else
        let env = "production"
        #endif
        let setup = LiveClient.AlertSetup(token: address ?? "", env: env, off: preferences.disabledGroups.map(\.rawValue).sorted(),
                                          is24h: !(DateFormatter.dateFormat(fromTemplate: "j", options: 0, locale: .current) ?? "").contains("a"))
        guard setup != alertSetup || !sendsAlerts && address != nil else { return }
        guard let answer = try? await ask({ try await $0.setAlerts(setup, pass: $1) }) else { return }
        alertSetup = setup
        sendsAlerts = answer.on
        save()
        defaults.set(address != nil, forKey: Keys.alerts)
    }

    /// Whether the service tells this phone about changes to a flight, and has
    /// been heard from lately enough to trust that it does.
    func announces(_ id: UUID) -> Bool { sendsAlerts && follows[id]?.state == .live && hasFreshNews(of: id) }

    /// An alert said something changed, so the next look can't wait.
    func expectNews(of id: UUID?) {
        if let id { askedAt[id] = nil } else { askedAt = [:] }
    }

    // MARK: - Asking about flights

    /// Changes reach the service by themselves; asking it costs little, but
    /// not nothing, and before the day there is seldom anything new.
    func isDue(_ flight: Flight, isAsked: Bool = false) -> Bool {
        guard let follow = follows[flight.id] else { return false }
        let wait = flight.bestDeparture.timeIntervalSince(now())
        if follow.state == .waiting, wait > Double(LiveService.reachDays) * 86_400 { return false }
        guard let last = askedAt[flight.id] else { return true }
        let gap: TimeInterval = isAsked ? 20 : wait > 24 * 3600 ? 3600 : wait > 3 * 3600 ? 900 : 270
        return now().timeIntervalSince(last) >= gap
    }

    /// Whether the service told us something recently enough to go by, rather
    /// than by where the aircraft is.
    func hasFreshNews(of id: UUID) -> Bool {
        guard follows[id] != nil, let heard = heardAt[id] else { return false }
        return now().timeIntervalSince(heard) < 20 * 60
    }

    func lastHeard(of id: UUID) -> Date? { heardAt[id] }

    func latest(for flight: Flight) async throws -> Flight {
        // Changed in the app a moment ago, so it's another flight now.
        guard let follow = follows[flight.id], follow.covers(Self.leg(of: flight)) else { throw LiveError.notFound }
        askedAt[flight.id] = now()
        let leg = Self.parts(of: follow.leg)
        guard !leg[0].isEmpty else { throw LiveError.notFound }
        let found = try await ask { try await $0.flights(number: leg[0], day: leg[1], route: (from: leg[2], to: leg[3]), pass: $1) }
        let live = found.filter { $0.live == true }
        guard let updated = live.compactMap(AeroDataBoxProvider.convert).answer(about: flight) else {
            // It answers, but not as for a flight it follows for us.
            await readStatus()
            throw LiveError.notFound
        }
        hear(live.first, about: flight.id)
        // An alert may have overtaken this answer, and been taken in already.
        if let told = updated.told, let known = flight.told, told < known { return flight }
        let latest = updated.keepingOwnDetails(of: flight)
        keepName(of: latest)
        return keptNews(about: latest) ?? latest
    }

    /// What an alert said that this flight doesn't have yet, with it filled in.
    /// The extension left it for the app.
    func keptNews(about flight: Flight, in kept: KeptFlights? = .load()) -> Flight? {
        guard hears(about: flight), let news = kept?.entries[flight.id]?.news, let updated = news.applied(to: flight) else { return nil }
        // Heard then, not now: it says nothing about when to ask again.
        heardAt[flight.id] = max(heardAt[flight.id] ?? .distantPast, news.heard)
        credits[flight.id] = news.answer.credit
        if follows[flight.id]?.state == .waiting { follows[flight.id]?.state = .live; save() }
        keepName(of: updated)
        return updated
    }

    private func keepName(of flight: Flight) {
        let leg = Self.leg(of: flight)
        guard let follow = follows[flight.id], !follow.covers(leg) else { return }
        follows[flight.id]?.movedTo = leg
        save()
    }

    private func hear(_ answer: AeroDataBoxProvider.ADBFlight?, about id: UUID) {
        askedAt[id] = now()
        heardAt[id] = now()
        credits[id] = answer?.credit
        if follows[id]?.state == .waiting { follows[id]?.state = .live; save() }
    }

    /// A number on a day, as anyone may look it up: the schedule, not live.
    func search(_ designator: FlightDesignator, on day: DateComponents) async throws -> [Flight] {
        let text = String(format: "%04d-%02d-%02d", day.year ?? 0, day.month ?? 0, day.day ?? 0)
        let found = try await ask { try await $0.flights(number: designator.airlineCode + designator.number, day: text, route: nil, pass: $1) }
        let flights = found.compactMap(AeroDataBoxProvider.convert)
        guard !flights.isEmpty else { throw LiveError.notFound }
        return flights
    }

    // MARK: - The pass

    /// Runs a request with a pass, getting one first if there is none or the
    /// old one has run out.
    private func ask<T>(_ request: (LiveClient, String) async throws -> T) async throws -> T {
        guard let client else { throw LiveError.unavailable }
        do {
            let answer: T
            if let pass = SharedKeychain.string(for: .livePass) {
                do { answer = try await request(client, pass) }
                catch LiveError.noPass { answer = try await request(client, try await newPass(client)) }
            } else {
                answer = try await request(client, try await newPass(client))
            }
            isReachable = true
            return answer
        } catch {
            isReachable = (error as? LiveError) != .unavailable
            throw error
        }
    }

    private func newPass(_ client: LiveClient) async throws -> String {
        let purchase = purchase, old = SharedKeychain.string(for: .livePass)
        let made = try await client.session(device: await proof(), purchase: purchase?.signed, pass: old)
        SharedKeychain.set(made.pass, for: .livePass)
        isKnown = true
        if let purchase { defaults.set(purchase.id, forKey: Keys.shown) }
        // Someone new to the service: a mark from a backup isn't about them.
        else if old == nil { defaults.removeObject(forKey: Keys.shown) }
        return made.pass
    }

    private func save() {
        hasRead = true
        defaults.set(sendsAlerts, forKey: Keys.sends)
        defaults.set(hasFollowed, forKey: Keys.followed)
        defaults.set(try? JSONEncoder().encode(follows), forKey: Keys.follows)
        defaults.set(stops, forKey: Keys.stops)
        defaults.set(counted.sorted(), forKey: Keys.counted)
        defaults.set(try? JSONEncoder().encode(stopped), forKey: Keys.stopped)
        defaults.set(unknownAt, forKey: Keys.unknown)
        defaults.set(freeLeft, forKey: Keys.freeLeft)
        defaults.set(flightsPerMonth, forKey: Keys.flightsPerMonth)
        defaults.set(usedInMonth, forKey: Keys.usedInMonth)
        defaults.set(declined.map(\.uuidString), forKey: Keys.declined)
        defaults.set(try? JSONEncoder().encode(unsure), forKey: Keys.unsure)
    }

    private static func day(of flight: Flight) -> String { day(of: flight.scheduledDeparture, in: flight.originCalendar) }

    private static func day(of date: Date, in calendar: Calendar) -> String {
        let day = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", day.year ?? 0, day.month ?? 0, day.day ?? 0)
    }

    private static func month(of flight: Flight) -> String { String(day(of: flight).prefix(7)) }

    private static func leg(of flight: Flight) -> String {
        leg(flight.airlineCode + flight.flightNumber, day(of: flight), flight.originIATA, flight.destinationIATA)
    }

    private static func leg(_ number: String, _ day: String, _ from: String, _ to: String) -> String { "\(number) \(day)@\(from)>\(to)" }

    /// Number, day, from and to, whatever a saved one looks like.
    private static func parts(of leg: String) -> [String] {
        let parts = leg.components(separatedBy: CharacterSet(charactersIn: " @>"))
        return parts.count == 4 ? parts : ["", "", "", ""]
    }
}
