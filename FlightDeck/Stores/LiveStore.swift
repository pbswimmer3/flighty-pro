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
    /// What was asked for, to notice when the flight is changed in the app.
    var leg: String
}

/// Which flights are followed live, and everything said to the service.
///
/// `isAvailable` is false without a server address. Nothing here then does
/// anything, and nothing about it is shown.
@MainActor
final class LiveStore: ObservableObject {
    @Published private(set) var follows: [UUID: LiveFollow]
    /// `nil` until the service has been asked. It isn't, before someone wants
    /// a flight followed.
    @Published private(set) var freeLeft: Int?
    /// Whether the last request got an answer.
    @Published private(set) var isReachable = true
    /// The service answers but takes on nothing new: switched off, or the
    /// month's budget is used.
    @Published private(set) var isFull = false
    /// A source that asks to be named next to its data, by flight.
    @Published private(set) var credits: [UUID: String] = [:]

    /// Called with the first live answer about a flight.
    var onBegin: (Flight) -> Void = { _ in }
    /// Called for a flight that is no longer followed.
    var onEnd: (UUID) -> Void = { _ in }

    /// The subscription, if there is or was one. Set by the app.
    private(set) var purchase: LivePlanStore.Proof?
    private(set) var isSubscribed = false
    /// Flights a subscriber chose not to follow.
    private var declined: Set<UUID>
    /// When a flight couldn't be followed by itself, so it isn't tried at every
    /// opening of the app.
    private var failedAt: [UUID: Date] = [:]

    private let client: LiveClient?
    private let proof: () async -> String?
    private let defaults: UserDefaults
    private let now: () -> Date
    /// Follows to end once the service can be reached.
    private var stops: [String]
    private var askedAt: [UUID: Date] = [:]
    private var heardAt: [UUID: Date] = [:]
    private var isRefreshing = false

    static let freeFlights = 2
    /// The service keeps this many per person.
    static let mostFollows = 20

    init(client: LiveClient? = LiveService.address.map { LiveClient(address: $0) }, defaults: UserDefaults = .standard,
         proof: @escaping () async -> String? = LiveService.deviceProof, now: @escaping () -> Date = { .now }) {
        self.client = client
        self.defaults = defaults
        self.proof = proof
        self.now = now
        follows = defaults.data(forKey: Keys.follows).flatMap { try? JSONDecoder().decode([UUID: LiveFollow].self, from: $0) } ?? [:]
        stops = defaults.stringArray(forKey: Keys.stops) ?? []
        freeLeft = defaults.object(forKey: Keys.freeLeft) as? Int
        declined = Set((defaults.stringArray(forKey: Keys.declined) ?? []).compactMap(UUID.init))
    }

    private enum Keys {
        static let follows = "liveFollows", stops = "liveStops", freeLeft = "liveFreeLeft", declined = "liveDeclined", shown = "liveShownPurchase"
    }

    var isAvailable: Bool { client != nil }
    var isInUse: Bool { isAvailable && !follows.isEmpty }

    func isFollowing(_ flight: Flight) -> Bool { isAvailable && follows[flight.id] != nil }

    /// Whether following it could still tell anyone something.
    func canFollow(_ flight: Flight) -> Bool {
        isAvailable && !flight.isSample && flight.timesAreGuessed != true && flight.phase != .cancelled && !flight.phase.isComplete
            && now() < flight.bestArrival && flight.scheduledDeparture < now().addingTimeInterval(360 * 86_400)
    }

    // MARK: - Following

    /// Starts live updates for a flight. Returns it with what is known now, or
    /// `nil` when that comes later.
    @discardableResult
    func follow(_ flight: Flight) async throws -> Flight? {
        guard isAvailable else { throw LiveError.unavailable }
        declined.remove(flight.id)
        // A subscriber needs no free flight, and so no word from Apple. Someone
        // whose subscription ran out unnoticed does.
        let device = await proof()
        let request = LiveClient.FollowRequest(
            number: flight.airlineCode + flight.flightNumber, day: Self.day(of: flight), from: flight.originIATA, to: flight.destinationIATA,
            flight: flight.id.uuidString, departure: flight.scheduledDeparture, arrival: flight.scheduledArrival, device: device)
        do {
            let made = try await ask { try await $0.follow(request, pass: $1) }
            follows[flight.id] = LiveFollow(id: made.id, kind: made.kind, state: made.state, leg: Self.leg(of: flight))
            save()
            await readStatus()
            guard let found = made.flight.flatMap(AeroDataBoxProvider.convert) else { return nil }
            hear(made.flight, about: flight.id)
            let first = found.keepingOwnDetails(of: flight)
            onBegin(first)
            return first
        } catch LiveError.trialUsed {
            freeLeft = 0
            save()
            throw LiveError.trialUsed
        }
    }

    func stop(_ id: UUID) async {
        guard let follow = follows[id] else { return }
        declined.insert(id)
        stops.append(follow.id)
        end(id)
        await sendStops()
        await readStatus()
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
        for id in stops {
            do { try await ask { try await $0.stop(id, pass: $1) } } catch { return }
            stops.removeAll { $0 == id }
        }
        save()
    }

    /// Brings both sides in line. Called when the app opens, and does nothing
    /// for someone who has never used it.
    func refresh(flights: [Flight], removed: Flight? = nil) async {
        guard isAvailable, !isRefreshing, isInUse || isSubscribed || !stops.isEmpty else { return }
        isRefreshing = true
        defer { isRefreshing = false }
        // A deleted flight can be brought back for a few seconds.
        for (id, follow) in follows where id != removed?.id {
            guard let flight = flights.first(where: { $0.id == id }), Self.leg(of: flight) == follow.leg else {
                stops.append(follow.id)
                end(id)
                continue
            }
        }
        await sendStops()
        await readStatus()
        await followAll(flights)
    }

    /// A subscription covers every flight ahead, soonest first.
    private func followAll(_ flights: [Flight]) async {
        guard isSubscribed, isReachable, !isFull else { return }
        let waiting = flights
            .filter { canFollow($0) && follows[$0.id] == nil && !declined.contains($0.id) }
            .filter { now().timeIntervalSince(failedAt[$0.id] ?? .distantPast) > 6 * 3600 }
            .sorted { $0.scheduledDeparture < $1.scheduledDeparture }
        for flight in waiting.prefix(Self.mostFollows - follows.count) {
            do { try await follow(flight) }
            catch LiveError.notFound, LiveError.outOfReach { failedAt[flight.id] = now() }
            // Anything else would be the answer for the next one too.
            catch { failedAt[flight.id] = now(); return }
        }
    }

    /// The subscription began, was renewed, ended or was refunded.
    func use(_ purchase: LivePlanStore.Proof?, isActive: Bool) async {
        self.purchase = purchase
        isSubscribed = isActive
        guard let client, let purchase, defaults.string(forKey: Keys.shown) != purchase.id else { return }
        // The pass is what the service knows the purchase by.
        guard (try? await newPass(client)) != nil else { return }
        failedAt = [:]
        await readStatus()
    }

    /// Whether the service is there and taking on flights, before money is
    /// asked for it.
    func checkService() async {
        guard isAvailable else { return }
        await readStatus()
    }

    private func readStatus() async {
        guard let status = try? await ask({ try await $0.status(pass: $1) }) else { return }
        freeLeft = status.free.left
        isFull = status.service != "working"
        let known = Dictionary(status.follows.map { ($0.id, $0) }) { $1 }
        for (id, follow) in follows {
            // Ended over there: landed two days ago, or no longer paid for.
            guard let current = known[follow.id] else { end(id); continue }
            follows[id]?.state = current.state
        }
        save()
    }

    /// Deletes what the service holds about this phone.
    func forgetMe() async -> Bool {
        guard isAvailable else { return true }
        if SharedKeychain.string(for: .livePass) != nil {
            do { try await ask { try await $0.forget(pass: $1) } } catch { return false }
        }
        follows.keys.forEach(end)
        stops = []
        freeLeft = nil
        save()
        defaults.removeObject(forKey: Keys.shown)
        SharedKeychain.set(nil as String?, for: .livePass)
        return true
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
        askedAt[flight.id] = now()
        let route = (from: flight.originIATA, to: flight.destinationIATA)
        let found = try await ask { try await $0.flights(number: flight.airlineCode + flight.flightNumber, day: Self.day(of: flight), route: route, pass: $1) }
        let live = found.filter { $0.live == true }
        guard let updated = live.compactMap(AeroDataBoxProvider.convert).nearest(to: flight) else {
            // It answers, but not as for a flight it follows for us.
            await readStatus()
            throw LiveError.notFound
        }
        hear(live.first, about: flight.id)
        return updated.keepingOwnDetails(of: flight)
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
        let made = try await client.session(device: await proof(), purchase: purchase?.signed, pass: SharedKeychain.string(for: .livePass))
        SharedKeychain.set(made.pass, for: .livePass)
        if let purchase { defaults.set(purchase.id, forKey: Keys.shown) }
        return made.pass
    }

    private func save() {
        defaults.set(try? JSONEncoder().encode(follows), forKey: Keys.follows)
        defaults.set(stops, forKey: Keys.stops)
        defaults.set(freeLeft, forKey: Keys.freeLeft)
        defaults.set(declined.map(\.uuidString), forKey: Keys.declined)
    }

    private static func day(of flight: Flight) -> String {
        let day = flight.originCalendar.dateComponents([.year, .month, .day], from: flight.scheduledDeparture)
        return String(format: "%04d-%02d-%02d", day.year ?? 0, day.month ?? 0, day.day ?? 0)
    }

    private static func leg(of flight: Flight) -> String {
        "\(flight.airlineCode)\(flight.flightNumber) \(day(of: flight)) \(flight.originIATA)-\(flight.destinationIATA)"
    }
}
