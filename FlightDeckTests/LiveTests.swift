import XCTest
@testable import FlightDeck

/// The app's side of the live service, against answers made up here. Nothing
/// goes over the network.
@MainActor
final class LiveTests: XCTestCase {
    let suite = "LiveTests"
    var defaults: UserDefaults!
    var file: URL!
    var server: FakeServer!
    var clock = Date.now

    /// Answers like `server/`, and remembers what it was asked.
    final class FakeServer {
        struct Asked { var method: String; var path: String; var query: String?; var body: [String: Any]; var pass: String? }
        var asked: [Asked] = []
        var isDown = false
        /// Set to make every request about flights fail this way.
        var refusal: (status: Int, code: String)?
        /// What it says besides the code.
        var details: [String: Any] = [:]
        var refusesPassOnce = false
        var freeLeft = 2
        var follows: [(id: String, flight: String)] = []
        /// A subscription's live flights in one month, and those used so far.
        var perMonth = 10
        var months: [String: Int] = [:]
        var counted: Set<String> = []
        /// What the service makes of the purchase it was shown.
        var hasPaid = false
        /// A purchase it is shown counts.
        var knowsPurchases = false
        /// It does what it was asked, but the answer never arrives.
        var losesAnswers = false
        /// How long a stop is on its way.
        var stopTakes: Duration?
        /// Runs once, while the first question about the state is open.
        var meanwhile: (() async -> Void)?
        var gate: String? = "B36"
        var terminal: String?
        /// It knows a flight someone followed before: the same follow if that one
        /// still runs, and never a second free flight.
        var knowsLegs = false
        /// Whether live updates begin as soon as a flight is followed, or only
        /// two days before it leaves. Until then a stop gives everything back.
        var begins = true
        private var legs: [String: String] = [:], begun: Set<String> = [], made = 0
        var isLive = true
        var status = "Expected"
        /// A new departure time, and what its airline is called if not by name.
        var leavesAt: Date?
        var landsAt: Date?
        var airline = "British Airways"
        /// Where it goes now, and under which number, if not as it was followed.
        var goesTo: String?
        var number = "BA 117"
        var room = "working"
        /// What it says stays counted.
        var counts: Set<String> = []
        /// How it calls a followed flight's state, and follows only it knows of.
        var state = "live"
        var strangers: [[String: Any]] = []
        /// When it was told what it says.
        var told: Date?
        var flight: Flight!

        func load(_ request: URLRequest) async throws -> (Data, URLResponse) {
            let url = request.url!
            let body = request.httpBody.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [:]
            asked.append(Asked(method: request.httpMethod ?? "GET", path: url.path(), query: url.query(), body: body,
                               pass: request.value(forHTTPHeaderField: "Authorization")))
            if isDown { throw URLError(.timedOut) }
            if let stopTakes, request.httpMethod == "DELETE" { try await Task.sleep(for: stopTakes) }
            try Task.checkCancellation()
            func answer(_ status: Int, _ object: Any = [String: Any]()) throws -> (Data, URLResponse) {
                (try JSONSerialization.data(withJSONObject: object), HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)!)
            }
            if url.path() == "/v1/session", knowsPurchases, body["purchase"] is String { hasPaid = true }
            if url.path() == "/v1/session" { return try answer(200, ["pass": "pass-\(asked.count)", "until": "2030-01-01T00:00:00Z"]) }
            if url.path() == "/v1/service" {
                return try answer(200, ["service": room, "plan": ["flightsPerMonth": perMonth]])
            }
            if url.path() == "/v1/push" { return try answer(200, ["on": body["token"] as? String != ""]) }
            if refusesPassOnce { refusesPassOnce = false; return try answer(401, ["error": ["code": "no_pass"]]) }
            if url.path() == "/v1/status" {
                if let work = meanwhile { meanwhile = nil; await work() }
                return try answer(200, ["service": room, "free": ["limit": 2, "left": freeLeft], "plan": ["flightsPerMonth": perMonth],
                                        "subscription": hasPaid ? ["active": true, "until": "2030-01-01T00:00:00Z", "months": months] : NSNull(),
                                        "counted": counts.map { leg in Dictionary(uniqueKeysWithValues: zip(["number", "day", "from", "to"], leg.components(separatedBy: " "))) },
                                        "follows": follows.map { ["id": $0.id, "flight": $0.flight, "kind": "free", "state": state] } + strangers])
            }
            if request.httpMethod == "DELETE" {
                let gone = follows.filter { url.path() == "/v1/me" || url.path().hasSuffix($0.id) }.map(\.id)
                follows.removeAll { gone.contains($0.id) }
                if url.path() == "/v1/me" { counts = [] }
                if !begins, !hasPaid { freeLeft += gone.count }
                return try answer(204)
            }
            if let refusal { return try answer(refusal.status, ["error": details.merging(["code": refusal.code]) { $1 }]) }
            if url.path() == "/v1/follows" {
                let leg = ["number", "day", "from", "to"].map { body[$0] as? String ?? "" }.joined(separator: " ")
                if knowsLegs, let id = legs[leg], let place = follows.firstIndex(where: { $0.id == id }) {
                    follows[place].flight = body["flight"] as? String ?? ""
                    return try answer(200, ["id": id, "kind": hasPaid ? "paid" : "free", "state": state, "flight": state == "waiting" ? NSNull() as Any : wire()])
                }
                guard hasPaid || freeLeft > 0 || knowsLegs && begun.contains(leg) else { return try answer(402, ["error": ["code": "trial_used"]]) }
                let which = body["flight"] as? String ?? ""
                if hasPaid, !counted.contains(which) {
                    let month = String((body["day"] as? String ?? "").prefix(7))
                    guard months[month, default: 0] < perMonth else {
                        return try answer(429, ["error": ["code": "month_limit", "limit": perMonth, "month": month, "again": "a day"]])
                    }
                    months[month, default: 0] += 1
                    counted.insert(which)
                }
                made += 1
                let id = "f\(made)"   // never one that was used before
                legs[leg] = id
                follows.append((id, body["flight"] as? String ?? ""))
                if !hasPaid, !(knowsLegs && begun.contains(leg)) { freeLeft -= 1 }
                if begins { begun.insert(leg); counts.insert(leg) }
                if losesAnswers { throw URLError(.timedOut) }
                return try answer(200, ["id": id, "kind": hasPaid ? "paid" : "free", "state": state, "flight": state == "waiting" ? NSNull() as Any : wire()])
            }
            return try answer(200, [wire()])
        }

        func wire() -> [String: Any] {
            func time(_ date: Date) -> [String: Any] {
                let format = DateFormatter()
                format.locale = Locale(identifier: "en_US_POSIX"); format.timeZone = .gmt; format.dateFormat = "yyyy-MM-dd HH:mm'Z'"
                return ["utc": format.string(from: date)]
            }
            var departure: [String: Any] = ["airport": ["iata": flight.originIATA], "scheduledTime": time(flight.scheduledDeparture)]
            if isLive, let gate { departure["gate"] = gate }
            if isLive, let terminal { departure["terminal"] = terminal }
            if let leavesAt { departure["revisedTime"] = time(leavesAt) }
            var arrival: [String: Any] = ["airport": ["iata": goesTo ?? flight.destinationIATA], "scheduledTime": time(flight.scheduledArrival)]
            if let landsAt { arrival["revisedTime"] = time(landsAt) }
            var answer: [String: Any] = ["number": number, "airline": ["name": airline, "iata": "BA"], "live": isLive, "status": status, "departure": departure, "arrival": arrival]
            if let told { answer["updated"] = told.formatted(Date.ISO8601FormatStyle(includingFractionalSeconds: true)) }
            return answer
        }
    }

    override func setUp() async throws {
        defaults = UserDefaults(suiteName: suite)
        defaults.removePersistentDomain(forName: suite)
        SharedKeychain.set(nil as String?, for: .livePass)
        KeptFlights.clear()
        file = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).json")
        server = FakeServer()
        clock = .now
        server.flight = try flight()
    }

    override func tearDown() async throws {
        defaults.removePersistentDomain(forName: suite)
        SharedKeychain.set(nil as String?, for: .livePass)
        KeptFlights.clear()
        PushDelegate.onAlert = nil
        try? FileManager.default.removeItem(at: file)
        try? FileManager.default.removeItem(at: FlightFile.backupURL(for: file))
    }

    func flight(hoursAhead: Double = 30) throws -> Flight {
        let leaves = Date(timeIntervalSince1970: (Date.now.timeIntervalSince1970 / 300).rounded() * 300 + hoursAhead * 3600)
        var flight = Flight(airlineName: "British Airways", airlineCode: "BA", flightNumber: "117", originIATA: "LHR", destinationIATA: "JFK",
                            scheduledDeparture: leaves, scheduledArrival: leaves + 8 * 3600)
        flight.source = .manual
        return flight
    }

    func live() -> LiveStore {
        LiveStore(client: LiveClient(address: URL(string: "https://live.example")!, load: { [server] in try await server!.load($0) }),
                  defaults: defaults, proof: { "phone" }, now: { [weak self] in self?.clock ?? .now })
    }

    func app(_ live: LiveStore?) -> (settings: SettingsStore, store: FlightStore) {
        let settings = SettingsStore(defaults: defaults)
        settings.usesOwnKey = false
        settings.live = live
        let store = FlightStore(settings: settings, history: DelayHistoryStore(), fileURL: file)
        if let live { LiveWiring.connect(live, to: store, settings: settings) }
        return (settings, store)
    }

    // MARK: No server

    /// With an address, the build has to say what it sends; without one, there
    /// is nothing to say. `scripts/switch_live_on.py` changes both together.
    func testTheBuildSaysWhatItSends() throws {
        let manifest = try XCTUnwrap(Bundle.main.url(forResource: "PrivacyInfo", withExtension: "xcprivacy"))
        let contents = try PropertyListSerialization.propertyList(from: Data(contentsOf: manifest), format: nil) as? [String: Any]
        let declared = (contents?["NSPrivacyCollectedDataTypes"] as? [[String: Any]])?.compactMap { $0["NSPrivacyCollectedDataType"] as? String }
        let modes = Bundle.main.object(forInfoDictionaryKey: "UIBackgroundModes") as? [String]
        guard let address = Bundle.main.object(forInfoDictionaryKey: "FDLiveServiceURL") as? String else {
            XCTAssertEqual(declared, [])
            XCTAssertEqual(modes, ["fetch"], "asks iOS for something this build has no use for")
            return
        }
        XCTAssertNotNil(LiveService.address(from: address), "not a secure address")
        XCTAssertEqual(modes, ["fetch", "remote-notification"])
        XCTAssertEqual(Set(try XCTUnwrap(declared)), ["NSPrivacyCollectedDataTypeDeviceID", "NSPrivacyCollectedDataTypePurchaseHistory", "NSPrivacyCollectedDataTypeOtherDataTypes"])
    }

    func testOnlyASecureAddressCounts() {
        XCTAssertNil(LiveService.address(from: nil))
        XCTAssertNil(LiveService.address(from: ""))
        XCTAssertNil(LiveService.address(from: "http://live.example"))
        XCTAssertNil(LiveService.address(from: "https://"))
        XCTAssertEqual(LiveService.address(from: "https://live.example")?.host(), "live.example")
    }

    /// Everything is chosen as it was before there was a service.
    func testWithoutAServerTheAppWorksAsBefore() async throws {
        let none = LiveStore(client: nil, defaults: defaults, proof: { XCTFail("asked Apple"); return nil })
        let (settings, _) = app(none)
        let flight = try flight()
        XCTAssertFalse(none.isAvailable)
        XCTAssertFalse(none.canFollow(flight))
        XCTAssertFalse(settings.hasScheduleService)
        XCTAssertNil(settings.confirmsWithinDays)
        XCTAssertTrue(settings.searchProvider is OnDeviceProvider)
        XCTAssertTrue(settings.provider(for: flight) is OnDeviceProvider)
        await none.refresh(flights: [flight])
        do { _ = try await none.follow(flight); XCTFail("followed by nobody") } catch { XCTAssertEqual(error as? LiveError, .unavailable) }
    }

    func testAnOwnKeyStillComesFirst() async throws {
        let live = live()
        let (settings, _) = app(live)
        let flight = try flight()
        try await live.follow(flight)
        settings.aeroDataBoxKey = "made-up"
        settings.usesOwnKey = true
        defer { settings.aeroDataBoxKey = "" }
        XCTAssertTrue(settings.provider(for: flight) is AeroDataBoxProvider)
        XCTAssertTrue(settings.searchProvider is AeroDataBoxProvider)
        XCTAssertEqual(settings.confirmsWithinDays, AeroDataBoxProvider.liveWindowDays)
    }

    /// Someone who never asks for live updates is never heard of.
    func testNothingIsSentBeforeSomeoneWantsIt() async throws {
        let live = live()
        await live.refresh(flights: [try flight()])
        XCTAssertTrue(server.asked.isEmpty)
    }

    // MARK: Following

    func testFollowingBringsTheGateAndKeepsWhatOnlyThePersonKnows() async throws {
        let live = live()
        let (settings, store) = app(live)
        var flight = try flight()
        flight.seat = "14A"; flight.note = "Window, please"; flight.operatedBy = "Partner Air"; flight.callSign = "PTR117"
        store.add(flight)
        try await live.follow(flight)
        var kept = try XCTUnwrap(store.flights.first)
        XCTAssertEqual(kept.departureGate, "B36")
        XCTAssertTrue(kept.isLiveData)
        XCTAssertTrue(settings.hasScheduleService)
        XCTAssertEqual(live.freeLeft, 1)

        clock += 3600
        server.gate = "C62"
        let result = await store.refresh(kept)
        XCTAssertEqual(result, .updated)
        kept = try XCTUnwrap(store.flights.first)
        XCTAssertEqual(kept.departureGate, "C62")
        XCTAssertEqual([kept.id.uuidString, kept.seat, kept.note, kept.operatedBy, kept.callSign],
                       [flight.id.uuidString, "14A", "Window, please", "Partner Air", "PTR117"])
        XCTAssertEqual(server.asked.last?.path, "/flights/number/BA117/\(dayText(flight))")
        XCTAssertEqual(server.asked.last?.query, "from=LHR&to=JFK")
    }

    func testAnOwnKeysAnswerKeepsThemToo() throws {
        var old = try flight()
        old.seat = "2C"; old.note = "Mum"; old.operatedBy = "Partner Air"
        let new = try flight().keepingOwnDetails(of: old)
        XCTAssertEqual([new.id.uuidString, new.seat, new.note, new.operatedBy], [old.id.uuidString, "2C", "Mum", "Partner Air"])
    }

    func testItAsksNowAndThenNotAllTheTime() async throws {
        let live = live()
        let flight = try flight(hoursAhead: 5)
        server.flight = flight
        XCTAssertFalse(live.isDue(flight))
        try await live.follow(flight)
        XCTAssertFalse(live.isDue(flight))
        clock += 60
        XCTAssertFalse(live.isDue(flight))
        XCTAssertTrue(live.isDue(flight, isAsked: true), "pulling down asks again")
        clock += 15 * 60
        XCTAssertTrue(live.isDue(flight))
        XCTAssertTrue(live.hasFreshNews(of: flight.id))
        clock += 10 * 60
        XCTAssertFalse(live.hasFreshNews(of: flight.id))
    }

    /// The airline moves it past midnight: the same flight, on another day. Only
    /// a change made in the app makes it a different one.
    func testAFlightMovedPastMidnightIsStillFollowed() async throws {
        let live = live()
        let (settings, store) = app(live)
        var london = Calendar(identifier: .gregorian)
        london.timeZone = TimeZone(identifier: "Europe/London")!
        let midnight = london.startOfDay(for: .now.addingTimeInterval(36 * 3600))
        var flight = try flight()
        flight.scheduledDeparture = midnight - 600
        flight.scheduledArrival = midnight + 8 * 3600
        server.flight = flight
        store.add([flight])
        try await live.follow(flight)

        server.flight.scheduledDeparture = midnight + 1200
        clock += 7200
        let moved = try await settings.provider(for: flight).refresh(flight: flight)
        XCTAssertEqual(moved.scheduledDeparture, midnight + 1200)
        await live.refresh(flights: [moved])
        XCTAssertTrue(live.isFollowing(moved))
        XCTAssertEqual(server.follows.count, 1)

        // The service still knows it under its first day.
        clock += 7200
        _ = try await settings.provider(for: moved).refresh(flight: moved)
        let asked = server.asked.filter { $0.path.hasPrefix("/flights/") }.map(\.path)
        XCTAssertEqual(asked.count, 2)
        XCTAssertEqual(Set(asked).count, 1)

        var edited = moved
        edited.scheduledDeparture += 3 * 86_400
        edited.scheduledArrival += 3 * 86_400
        await live.refresh(flights: [edited])
        XCTAssertFalse(live.isFollowing(edited))
        XCTAssertTrue(server.follows.isEmpty)
    }

    /// An alert was tapped: the page has to show what it said, however lately
    /// the service was asked.
    func testATappedAlertBringsTheNewGate() async throws {
        let live = live()
        let (_, store) = app(live)
        let flight = try flight()
        store.add([flight])
        try await live.follow(flight)
        XCTAssertEqual(store.flights.first?.departureGate, "B36")
        server.gate = "C9"
        await store.refreshLive()
        XCTAssertEqual(store.flights.first?.departureGate, "B36", "asked a moment ago")
        live.expectNews(of: flight.id)
        await store.refreshLive()
        XCTAssertEqual(store.flights.first?.departureGate, "C9")

        // Opening the app some minutes later asks again, too.
        server.gate = "C12"
        clock += 120
        await store.refreshLive()
        XCTAssertEqual(store.flights.first?.departureGate, "C12")
    }

    func testDeletingAFlightEndsItsFollowOnceUndoIsOver() async throws {
        let live = live()
        let flight = try flight()
        try await live.follow(flight)
        await live.refresh(flights: [], removed: flight)
        XCTAssertTrue(live.isFollowing(flight))
        await live.refresh(flights: [])
        XCTAssertFalse(live.isFollowing(flight))
        XCTAssertTrue(server.follows.isEmpty)
    }

    func testStoppingWhileOfflineIsMadeGoodLater() async throws {
        let live = live()
        let flight = try flight()
        try await live.follow(flight)
        server.isDown = true
        await live.stop(flight.id)
        XCTAssertFalse(live.isFollowing(flight))
        XCTAssertEqual(server.follows.count, 1)
        server.isDown = false
        await self.live().refresh(flights: [flight])
        XCTAssertTrue(server.follows.isEmpty)
    }

    func testWhenTheServiceEndsItTheFlightStaysAndCanBeEdited() async throws {
        let live = live()
        let (_, store) = app(live)
        let flight = try flight()
        store.add(flight)
        try await live.follow(flight)
        server.follows = []
        await live.refresh(flights: store.flights)
        XCTAssertFalse(live.isFollowing(flight))
        XCTAssertEqual(store.flights.count, 1)
        XCTAssertEqual(store.flights.first?.isLiveData, false)
        XCTAssertEqual(store.flights.first?.departureGate, "B36")
    }

    // MARK: No answer

    private struct Phone: FlightDataProvider {
        var searched: [Flight] = []
        func searchFlights(number: String, date: Date) async throws -> [Flight] {
            guard !searched.isEmpty else { throw FlightDataError.notInTimetable }
            return searched
        }
        func refresh(flight: Flight) async throws -> Flight {
            var seen = flight
            seen.note = "from the phone"
            return seen
        }
    }

    /// Down, refused, out of budget: each time the phone's own way goes on.
    func testWhateverGoesWrongThePhoneTakesOver() async throws {
        let live = live()
        let flight = try flight(hoursAhead: 2)
        server.flight = flight
        try await live.follow(flight)
        let provider = LiveProvider(live: live, phone: Phone())
        let refusals: [(Int, String)?] = [nil, (401, "no_proof"), (404, "not_found"), (429, "daily_limit"), (503, "budget_used"), (503, "paused"), (500, "failed")]
        for refusal in refusals {
            clock += 1800
            server.isDown = refusal == nil
            server.refusal = refusal.map { (status: $0.0, code: $0.1) }
            let updated = try await provider.refresh(flight: flight)
            XCTAssertEqual(updated.note, "from the phone", "\(String(describing: refusal))")
            XCTAssertEqual(live.isReachable, refusal.map { $0.0 != 500 && $0.1 != "paused" } ?? false, "\(String(describing: refusal))")
            XCTAssertTrue(live.isFollowing(flight))
        }
        // Between two failed tries the phone goes on as well.
        clock += 90
        let between = try await provider.refresh(flight: flight)
        XCTAssertEqual(between.note, "from the phone")
        server.refusal = nil
        clock += 1800
        let back = try await provider.refresh(flight: flight)
        XCTAssertNil(back.note)
        XCTAssertEqual(back.departureGate, "B36")
        XCTAssertTrue(live.isReachable)
    }

    func testAnOldPassIsRenewedOnce() async throws {
        let live = live()
        let flight = try flight()
        try await live.follow(flight)
        server.asked = []
        server.refusesPassOnce = true
        clock += 7200
        _ = try await live.latest(for: flight)
        XCTAssertEqual(server.asked.map(\.path).filter { $0 == "/v1/session" }.count, 1)
        XCTAssertNotEqual(server.asked.first?.pass, server.asked.last?.pass)
    }

    func testARefusedFollowSaysWhyAndChangesNothing() async throws {
        let live = live()
        let flight = try flight()
        let cases: [(Int, String, LiveError)] = [(402, "trial_used", .trialUsed), (503, "budget_used", .budgetUsed), (503, "paused", .unavailable),
                                                 (429, "daily_limit", .limit), (429, "too_many", .tooMany),
                                                 (429, "month_limit", .monthLimit), (404, "not_found", .notFound), (401, "no_proof", .noProof)]
        for (status, code, expected) in cases {
            server.refusal = (status, code)
            do { try await live.follow(flight); XCTFail(code) } catch { XCTAssertEqual(error as? LiveError, expected) }
            XCTAssertFalse(live.isFollowing(flight))
            XCTAssertFalse(LiveCard.explain(expected, flight: flight, limit: 10).isEmpty)
        }
        XCTAssertEqual(live.freeLeft, 0, "both are used")
        XCTAssertEqual(LiveStore(client: nil, defaults: defaults).freeLeft, 0, "and still are after a relaunch")
    }

    func testLiveError() {
        XCTAssertEqual(LiveError(status: 404, code: nil), .unavailable, "a web server's own 404 isn't about the flight")
        XCTAssertEqual(LiveError(status: 502, code: nil), .unavailable)
        XCTAssertEqual(LiveError(status: 401, code: "no_pass"), .noPass)
        XCTAssertEqual(LiveError(status: 429, code: "network_limit"), .networkLimit)
        XCTAssertEqual(LiveError(status: 503, code: "guests_full"), .guestsFull)
        XCTAssertEqual(LiveError(status: 429, code: "searches_used", limit: 30, again: "2027-02-01"), .searchesUsed(limit: 30, again: "2027-02-01"))
        XCTAssertEqual(LiveError(status: 429, code: "searches_used"), .limit, "without a day, it can't say which")
    }

    // MARK: Free flights and the subscription

    func proof(_ id: String) -> LivePlanStore.Proof { .init(id: id, signed: "a.\(id).c") }

    func testTwoFreeFlightsThenTheThirdIsRefused() async throws {
        let live = live()
        XCTAssertNil(live.freeLeft, "not asked before it matters")
        for left in [1, 0] {
            try await live.follow(try flight())
            XCTAssertEqual(live.freeLeft, left)
        }
        do { try await live.follow(try flight()); XCTFail("a third free one") } catch { XCTAssertEqual(error as? LiveError, .trialUsed) }
        XCTAssertEqual(live.follows.count, 2, "the two go on")
    }

    /// Deleted and installed again: the service knows from Apple, and says so.
    func testAReinstallHearsThatTheFreeFlightsAreUsed() async throws {
        server.freeLeft = 0
        let live = live()
        do { try await live.follow(try flight()); XCTFail("free again") } catch { XCTAssertEqual(error as? LiveError, .trialUsed) }
        XCTAssertEqual(server.asked.first?.body["device"] as? String, "phone")
        XCTAssertEqual(live.freeLeft, 0)
    }

    func testASubscriberGetsEveryFlightAheadFollowed() async throws {
        server.hasPaid = true
        server.freeLeft = 0
        let live = live()
        let (_, store) = app(live)
        var past = try flight(hoursAhead: -40), sample = try flight()
        past.phase = .arrived; sample.source = .sample
        let ahead = [try flight(hoursAhead: 30), try flight(hoursAhead: 300)]
        store.seedScreenshotFlights(ahead + [past, sample])
        await live.use(proof("1"), isActive: true)
        XCTAssertTrue(server.asked.isEmpty, "nothing is sent before there is a flight to follow")
        await live.refresh(flights: store.flights)
        XCTAssertEqual(server.asked.first?.body["purchase"] as? String, "a.1.c")
        XCTAssertEqual(Set(live.follows.keys), Set(ahead.map(\.id)))
        XCTAssertTrue(store.flights.first { $0.id == ahead[0].id }?.isLiveData == true)

        // One they turned off stays off.
        await live.stop(ahead[1].id)
        await live.refresh(flights: store.flights)
        XCTAssertEqual(Array(live.follows.keys), [ahead[0].id])

        // Shown once is enough, until it changes.
        let sessions = server.asked.filter { $0.path == "/v1/session" }.count
        await live.use(proof("1"), isActive: true)
        XCTAssertEqual(server.asked.filter { $0.path == "/v1/session" }.count, sessions)
        await live.use(proof("1 refunded"), isActive: false)
        XCTAssertEqual(server.asked.filter { $0.path == "/v1/session" }.count, sessions + 1)
    }

    /// What a subscription includes is counted in the month a flight leaves.
    func testAFullMonthLeavesTheRestAsTheyAreAndTheNextMonthGoesOn() async throws {
        let january = try XCTUnwrap(Calendar(identifier: .gregorian).date(from: DateComponents(timeZone: .gmt, year: 2027, month: 1, day: 15, hour: 10)))
        clock = january.addingTimeInterval(-86_400)
        func flight(day: Double) throws -> Flight {
            var flight = try self.flight()
            flight.scheduledDeparture = january.addingTimeInterval(day * 86_400)
            flight.scheduledArrival = flight.scheduledDeparture.addingTimeInterval(8 * 3600)
            return flight
        }
        server.hasPaid = true
        server.freeLeft = 0
        server.perMonth = 2
        let flights = [try flight(day: 0), try flight(day: 1), try flight(day: 2), try flight(day: 3), try flight(day: 20)]
        let live = live()
        XCTAssertEqual(live.flightsPerMonth, 10, "what it says before the service has been asked")
        await live.use(proof("1"), isActive: true)
        await live.refresh(flights: flights)
        XCTAssertEqual(Set(live.follows.keys), Set([flights[0], flights[1], flights[4]].map(\.id)), "two in January, and February's")
        XCTAssertEqual([live.isMonthUsed(for: flights[0]), live.isMonthUsed(for: flights[2]), live.isMonthUsed(for: flights[3])], [false, true, true])
        XCTAssertEqual([live.flightsPerMonth, live.used(inMonthOf: flights[2]), live.used(inMonthOf: flights[4]), live.usedThisMonth], [2, 2, 1, 2])

        // Knowing that, it doesn't ask again at every opening, also after a relaunch.
        func requests() -> Int { server.asked.filter { $0.path == "/v1/follows" }.count }
        XCTAssertEqual(requests(), 3)
        let again = self.live()
        await again.use(proof("1"), isActive: true)
        XCTAssertTrue(again.isMonthUsed(for: flights[2]))
        await again.refresh(flights: flights)
        XCTAssertEqual(requests(), 3)

        let words = LiveCard.monthUsed(flights[2], limit: again.flightsPerMonth)
        for part in ["2 live flights", "for January are used", "leaving from February 1", "stays in your list"] { XCTAssertTrue(words.contains(part), words) }

        // One that was stopped may still be counted, so it can be followed again.
        await again.stop(flights[0].id)
        XCTAssertFalse(again.isMonthUsed(for: flights[0]))
        await again.refresh(flights: flights)
        XCTAssertFalse(again.isFollowing(flights[0]), "not by itself")
        try await again.follow(flights[0])
        XCTAssertEqual(again.used(inMonthOf: flights[0]), 2)

        // The service allows more, or a place came back: the rest follow.
        server.perMonth = 10
        await again.refresh(flights: flights)
        XCTAssertEqual(again.follows.count, 5)
        // Without a subscription there is no month to fill.
        await again.use(proof("1 ended"), isActive: false)
        XCTAssertFalse(again.isMonthUsed(for: flights[2]))
    }

    /// The first it hears of a full month can be the refusal itself.
    func testARefusalForTheMonthIsNotTriedForTheNextFlight() async throws {
        let live = live()
        server.hasPaid = true
        await live.use(proof("1"), isActive: true)
        try await live.follow(try flight())
        server.refusal = (429, "month_limit")
        var two = [try flight(), try flight()]
        two[0].flightNumber = "175"; two[1].flightNumber = "177"
        await live.refresh(flights: two)
        func asked() -> Int { server.asked.filter { $0.path == "/v1/follows" }.count }
        XCTAssertEqual(asked(), 2)
        XCTAssertTrue(two.allSatisfy { live.isMonthUsed(for: $0) })

        // One that was followed before is tried, because it is counted already.
        // If the service says otherwise, it is right, and isn't asked again.
        let again = try flight()
        XCTAssertFalse(live.isMonthUsed(for: again))
        await live.refresh(flights: [again])
        XCTAssertEqual(asked(), 3)
        XCTAssertTrue(live.isMonthUsed(for: again))
        await live.refresh(flights: [again])
        XCTAssertEqual(asked(), 3)
    }

    func testAFlightAddedDuringARefreshIsFollowedToo() async throws {
        server.hasPaid = true
        let live = live()
        let (_, store) = app(live)
        let first = try flight(hoursAhead: 30), second = try flight(hoursAhead: 300)
        store.seedScreenshotFlights([first])
        await live.use(proof("1"), isActive: true)
        server.meanwhile = { await live.refresh(flights: [first, second]) }
        await live.refresh(flights: [first])
        XCTAssertEqual(Set(live.follows.keys), [first.id, second.id])
        XCTAssertEqual(server.follows.count, 2, "each once")
    }

    /// Paid for while the service was away. Without another word from the
    /// App Store, it still has to find out.
    func testAPurchaseTheServiceMissedIsShownAtTheNextChance() async throws {
        server.freeLeft = 0
        server.knowsPurchases = true
        server.isDown = true
        let live = live()
        let first = try flight(), second = try flight(hoursAhead: 40)
        await live.use(proof("1"), isActive: true)
        server.isDown = false
        try await live.follow(first)
        XCTAssertEqual(live.follows[first.id]?.kind, .paid)

        // Or it was shown, and the service has lost track of it since.
        server.hasPaid = false
        try await live.follow(second)
        XCTAssertEqual(live.follows.count, 2)
    }

    func testAPurchaseTheServiceWontHaveIsSaidOnce() async throws {
        server.freeLeft = 0
        let live = live()
        await live.use(proof("1"), isActive: true)
        do { try await live.follow(try flight()); XCTFail("followed for nothing") } catch { XCTAssertEqual(error as? LiveError, .trialUsed) }
        XCTAssertEqual(server.asked.filter { $0.path == "/v1/follows" }.count, 2, "tried again once, not for ever")
    }

    /// The connection broke after the service had counted a free flight.
    func testAFollowWhoseAnswerNeverCameIsTakenUp() async throws {
        server.losesAnswers = true
        let live = live()
        let flight = try flight()
        do { try await live.follow(flight); XCTFail("no answer came") } catch { XCTAssertEqual(error as? LiveError, .unavailable) }
        XCTAssertFalse(live.isFollowing(flight))
        server.losesAnswers = false

        // The app is opened again.
        let next = self.live()
        await next.refresh(flights: [flight])
        XCTAssertTrue(next.isFollowing(flight))
        XCTAssertEqual(next.freeLeft, 1)
        XCTAssertEqual(server.follows.count, 1)
        let asked = server.asked.count
        await next.stop(flight.id)
        await next.refresh(flights: [flight])
        XCTAssertGreaterThan(server.asked.count, asked)
        XCTAssertTrue(server.follows.isEmpty)
    }

    func testAFollowWhoseAnswerNeverCameEndsWithItsFlight() async throws {
        server.losesAnswers = true
        let live = live()
        _ = try? await live.follow(try flight())
        XCTAssertEqual(server.follows.count, 1)
        await live.refresh(flights: [])
        XCTAssertTrue(server.follows.isEmpty)
        XCTAssertFalse(live.isInUse)
    }

    /// The app gave up waiting before the service was done.
    func testAFollowTheServiceIsStillWorkingOnIsTakenUpLater() async throws {
        server.losesAnswers = true
        let live = live()
        let flight = try flight()
        _ = try? await live.follow(flight)
        let started = server.follows
        server.follows = []
        clock += 30
        await live.refresh(flights: [flight])
        XCTAssertFalse(live.isFollowing(flight))
        server.follows = started
        clock += 30
        await live.refresh(flights: [flight])
        XCTAssertTrue(live.isFollowing(flight))

        // And one that never started isn't asked about for ever.
        await live.stop(flight.id)
        _ = try? await live.follow(flight)
        server.follows = []
        clock += 300
        await live.refresh(flights: [flight])
        let asked = server.asked.count
        await live.refresh(flights: [flight])
        XCTAssertEqual(server.asked.count, asked)
    }

    func testAfterItEndsNothingNewIsFollowedAndTheFlightsStay() async throws {
        server.hasPaid = true
        server.freeLeft = 0
        let live = live()
        let (settings, store) = app(live)
        let soon = try flight(hoursAhead: 5), later = try flight(hoursAhead: 24 * 30)
        store.add([soon, later])
        await live.use(proof("1"), isActive: true)
        await live.refresh(flights: store.flights)
        XCTAssertEqual(live.follows.count, 2)

        // It ran out; the service sees the first one through and lets the
        // other go.
        server.hasPaid = false
        server.follows.removeAll { $0.flight == later.id.uuidString }
        await live.use(proof("1"), isActive: false)
        await live.refresh(flights: store.flights)
        XCTAssertEqual(Array(live.follows.keys), [soon.id])
        XCTAssertEqual(store.flights.count, 2)
        XCTAssertTrue(settings.provider(for: later) is OnDeviceProvider)
        XCTAssertTrue(settings.provider(for: soon) is LiveProvider)
        do { try await live.follow(later); XCTFail("followed for nothing") } catch { XCTAssertEqual(error as? LiveError, .trialUsed) }
    }

    func testDeletingEverythingTheServiceHolds() async throws {
        let live = live()
        let flight = try flight()
        try await live.follow(flight)
        server.isDown = true
        let failed = await live.forgetMe()
        XCTAssertFalse(failed)
        XCTAssertTrue(live.isFollowing(flight), "nothing half done")
        server.isDown = false
        let deleted = await live.forgetMe()
        XCTAssertTrue(deleted)
        XCTAssertEqual(server.asked.last?.path, "/v1/me")
        XCTAssertFalse(live.isInUse)
        XCTAssertNil(SharedKeychain.string(for: .livePass))
    }

    /// It would all be back at the next start.
    func testAfterDeletingASubscriptionSendsNothingByItself() async throws {
        server.hasPaid = true
        let live = live()
        let first = try flight(), second = try flight(hoursAhead: 40)
        await live.use(proof("1"), isActive: true)
        await live.refresh(flights: [first])
        XCTAssertEqual(live.follows.count, 1)
        let deleted = await live.forgetMe()
        XCTAssertTrue(deleted)

        let asked = server.asked.count, next = self.live()
        await next.use(proof("1"), isActive: true)
        await next.refresh(flights: [first])
        XCTAssertEqual(server.asked.count, asked)
        // A new flight is a new wish.
        await next.refresh(flights: [first, second])
        XCTAssertEqual(Array(next.follows.keys), [second.id])
    }

    // MARK: Search

    func testSearchAsksTheServiceOnlyWhenThePhoneDoesNotKnow() async throws {
        server.isLive = false
        let known = LiveSearchProvider(live: live(), phone: Phone(searched: [try flight()]))
        _ = try await known.searchFlights(number: "BA117", date: .now)
        XCTAssertTrue(server.asked.isEmpty)

        let tomorrow = server.flight.scheduledDeparture
        let found = try await LiveSearchProvider(live: live(), phone: Phone()).searchFlights(number: "baw 117", date: tomorrow)
        XCTAssertEqual(found.first?.originIATA, "LHR")
        XCTAssertEqual(found.first?.source, .liveLookup)
        XCTAssertEqual(found.first?.isLiveData, false, "a schedule, not live data")
        XCTAssertTrue(server.asked.last?.path.hasPrefix("/flights/number/BA117/") == true)
        XCTAssertNil(server.asked.last?.query)
    }

    func testAFlightWeeksAheadGetsThisWeeksTimesMarkedAsSuch() async throws {
        server.isLive = false
        server.flight = try flight(hoursAhead: 26)
        let far = Calendar.current.date(byAdding: .day, value: 40, to: .now)!
        let found = try await LiveSearchProvider(live: live(), phone: Phone()).searchFlights(number: "BA117", date: far)
        let flight = try XCTUnwrap(found.first)
        XCTAssertTrue(flight.isScheduleProjected)
        XCTAssertGreaterThan(flight.scheduledDeparture, .now.addingTimeInterval(38 * 86_400))
    }

    func testSearchWithoutAnAnswerSaysThatItCouldNotAsk() async throws {
        let search = LiveSearchProvider(live: live(), phone: Phone())
        func outcome() async -> FlightDataError? {
            do { _ = try await search.searchFlights(number: "BA117", date: .now); return nil } catch { return error as? FlightDataError }
        }
        server.isDown = true
        var answer = await outcome()
        XCTAssertEqual(answer, .notLookedUp)
        server.isDown = false
        for refusal in [(503, "source_down"), (401, "no_proof")] {
            server.refusal = (refusal.0, refusal.1)
            answer = await outcome()
            XCTAssertEqual(answer, .notLookedUp, refusal.1)
        }
        // Trying again in a while wouldn't help, so it says what would.
        for (status, code, words) in [(429, "daily_limit", "tomorrow"), (429, "network_limit", "cellular data"), (503, "guests_full", "for everyone"), (503, "budget_used", "for everyone")] {
            server.refusal = (status, code)
            answer = await outcome()
            let said = answer?.errorDescription ?? ""
            XCTAssertTrue(said.contains(words), "\(code): \(said)")
            XCTAssertTrue(said.contains(". Enter the times from your ticket"), said)
            XCTAssertEqual(answer?.isWorthAddingManually, true)
        }
        // Whose limit it is, and when it ends.
        server.refusal = (429, "searches_used")
        server.details = ["limit": 30, "again": "2027-02-01"]
        answer = await outcome()
        let said = answer?.errorDescription ?? ""
        for words in ["your subscription", "30 look-ups", "February 1", "Enter the times from your ticket"] { XCTAssertTrue(said.contains(words), said) }
        server.details = [:]
        server.refusal = (404, "out_of_reach")
        answer = await outcome()
        XCTAssertEqual(answer, .notInTimetable, "it did answer")
        server.refusal = (404, "not_found")
        answer = await outcome()
        XCTAssertEqual(answer, .notFound)
    }

    private func dayText(_ flight: Flight) -> String {
        let day = flight.originCalendar.dateComponents([.year, .month, .day], from: flight.scheduledDeparture)
        return String(format: "%04d-%02d-%02d", day.year!, day.month!, day.day!)
    }
}
